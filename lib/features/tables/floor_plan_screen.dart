import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../customer_qr/customer_qr_service.dart';
import '../lan_server/lan_providers.dart';
import 'qr_studio_screen.dart';
import 'table_form_dialog.dart';

/// Computed live snapshot combining a [TableModel], its active [TableSession], and linked KOTs.
class TableLiveSnapshot {
  const TableLiveSnapshot({
    required this.table,
    required this.effectiveStatus,
    required this.session,
    required this.linkedKots,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.itemCount,
    required this.elapsed,
  });

  final TableModel table;
  final TableStatus effectiveStatus;
  final TableSession? session;
  final List<KotOrder> linkedKots;
  final double subtotal;
  final double tax;
  final double total;
  final int itemCount;
  final Duration elapsed;

  /// Resolves live floor metrics for [table] against [sessions] and [kots].
  factory TableLiveSnapshot.compute({
    required TableModel table,
    required List<TableSession> sessions,
    required List<KotOrder> kots,
    required DateTime now,
  }) {
    TableSession? session;
    if (table.currentSessionId != null && table.currentSessionId!.isNotEmpty) {
      session = sessions
          .where((s) => s.sessionId == table.currentSessionId)
          .firstOrNull;
    }
    session ??= sessions
        .where((s) => s.tableId == table.id && s.isOpen)
        .firstOrNull;

    final linkedKots = kots.where((k) {
      if (k.status == KotStatus.voided) return false;
      if (session != null && k.sessionId == session.sessionId) return true;
      if (session == null &&
          k.tableId == table.id &&
          table.status != TableStatus.free) {
        return true;
      }
      return false;
    }).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    double subtotal = 0;
    double tax = 0;
    int itemCount = 0;

    if (linkedKots.isNotEmpty) {
      for (final kot in linkedKots) {
        for (final line in kot.items) {
          if (line.isVoided) continue;
          subtotal += line.lineSubtotal;
          tax += line.lineTax;
          itemCount += line.qty;
        }
      }
    } else if (session != null && session.draftItems.isNotEmpty) {
      for (final line in session.draftItems) {
        if (line.isVoided) continue;
        subtotal += line.lineSubtotal;
        tax += line.lineTax;
        itemCount += line.qty;
      }
    }

    TableStatus effectiveStatus = table.status;
    if (effectiveStatus == TableStatus.free && session != null && session.isOpen) {
      effectiveStatus = switch (session.status) {
        SessionStatus.draftQr => TableStatus.draftCart,
        SessionStatus.waiterVerified => TableStatus.activeSession,
        SessionStatus.billing => TableStatus.billPrinted,
        SessionStatus.closed => TableStatus.free,
      };
    }

    DateTime? startedAt;
    if (session != null) {
      startedAt = session.verifiedAt ?? session.createdAt;
    } else if (linkedKots.isNotEmpty) {
      startedAt = linkedKots.first.createdAt;
    }

    final elapsed =
        startedAt == null ? Duration.zero : now.difference(startedAt);

    return TableLiveSnapshot(
      table: table,
      effectiveStatus: effectiveStatus,
      session: session,
      linkedKots: linkedKots,
      subtotal: PgFormatters.roundMoney(subtotal),
      tax: PgFormatters.roundMoney(tax),
      total: PgFormatters.roundMoney(subtotal + tax),
      itemCount: itemCount,
      elapsed: elapsed.isNegative ? Duration.zero : elapsed,
    );
  }
}

/// PlateGrid Live Floor Plan with dynamic zone tabs, pulsing draft carts, timers, and quick actions.
class FloorPlanScreen extends ConsumerStatefulWidget {
  const FloorPlanScreen({
    super.key,
    this.onOpenWaiterOrder,
    this.onOpenWaiterVerify,
    this.onOpenSettlement,
    this.onOpenQrStudio,
  });

  final void Function(TableModel table)? onOpenWaiterOrder;
  final void Function(TableModel table, TableSession? session)? onOpenWaiterVerify;
  final void Function(TableModel table, TableSession? session)? onOpenSettlement;
  final void Function(TableModel table)? onOpenQrStudio;

  @override
  ConsumerState<FloorPlanScreen> createState() => _FloorPlanScreenState();
}

class _FloorPlanScreenState extends ConsumerState<FloorPlanScreen>
    with SingleTickerProviderStateMixin {
  static const List<String> _preferredZoneOrder = <String>[
    'Main Hall',
    'Outdoor',
    'AC Lounge',
  ];

  late final AnimationController _pulseCtrl;
  Timer? _elapsedTimer;
  DateTime _now = DateTime.now();
  String _selectedZone = 'All';

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _syncLiveEffects({
    required bool hasDraftCart,
    required bool hasTimedTable,
  }) {
    final allowAmbient = PgMotion.shouldAnimateAmbient(context);
    if (hasDraftCart && allowAmbient && !_pulseCtrl.isAnimating) {
      _pulseCtrl.repeat(reverse: true);
    } else if ((!hasDraftCart || !allowAmbient) && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
      _pulseCtrl.value = 0;
    }

    if (hasTimedTable && _elapsedTimer == null) {
      _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
    } else if (!hasTimedTable && _elapsedTimer != null) {
      _elapsedTimer?.cancel();
      _elapsedTimer = null;
    }
  }

  List<String> _buildZones(List<TableModel> tables) {
    final unique = <String>{};
    for (final t in tables) {
      final z = t.zone.trim();
      if (z.isNotEmpty) unique.add(z);
    }
    final ordered = <String>[];
    for (final pref in _preferredZoneOrder) {
      if (unique.remove(pref)) ordered.add(pref);
    }
    final rest = unique.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    ordered.addAll(rest);
    return ordered;
  }

  Future<void> _openQuickActions(
    BuildContext context,
    TableLiveSnapshot snapshot,
    bool canManageTables,
    bool canCloseSession,
    bool canVerify,
    String currencySymbol,
    List<String> zones,
  ) async {
    final isPhone = PgBreakpoints.isPhone(context);
    Widget buildContent(BuildContext ctx) => _TableQuickActionsSheet(
      snapshot: snapshot,
      canManageTables: canManageTables,
      canCloseSession: canCloseSession,
      canVerifyCustomerSession: canVerify,
      currencySymbol: currencySymbol,
      onClose: () => Navigator.of(ctx).pop(),
      onVerifyDraft: () {
        Navigator.of(ctx).pop();
        if (widget.onOpenWaiterVerify != null) {
          widget.onOpenWaiterVerify!(snapshot.table, snapshot.session);
        } else {
          _showUnwiredNotice('Waiter Verification screen is not connected yet.');
        }
      },
      onAddOrder: () {
        Navigator.of(ctx).pop();
        if (widget.onOpenWaiterOrder != null) {
          widget.onOpenWaiterOrder!(snapshot.table);
        } else {
          _showUnwiredNotice('Waiter Order screen is not connected yet.');
        }
      },
      onSettleBill: () {
        Navigator.of(ctx).pop();
        if (widget.onOpenSettlement != null) {
          widget.onOpenSettlement!(snapshot.table, snapshot.session);
        } else {
          _showUnwiredNotice('Billing & Settlement screen is not connected yet.');
        }
      },
      onViewQr: () {
        Navigator.of(ctx).pop();
        if (widget.onOpenQrStudio != null) {
          widget.onOpenQrStudio!(snapshot.table);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text('QR Studio · ${snapshot.table.code}')),
                body: QrStudioScreen(initialTableId: snapshot.table.id),
              ),
            ),
          );
        }
      },
      onFreeTable: () {
        Navigator.of(ctx).pop();
        unawaited(_confirmFreeTable(snapshot));
      },
      onEditTable: () {
        Navigator.of(ctx).pop();
        unawaited(
          TableFormDialog.show(
            context,
            existing: snapshot.table,
            suggestedZones: zones,
          ),
        );
      },
      onDeleteTable: () {
        Navigator.of(ctx).pop();
        unawaited(_confirmDeleteTable(snapshot));
      },
    );

    if (isPhone) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: buildContent(ctx),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(AppSpacing.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 720),
            child: buildContent(ctx),
          ),
        ),
      );
    }
  }

  void _showUnwiredNotice(String msg) {
    if (!mounted) return;
    PgToast.info(context, msg);
  }

  Future<void> _confirmFreeTable(TableLiveSnapshot snapshot) async {
    final currencySymbol = ref.read(restaurantConfigProvider).currencySymbol;
    final activeKots = snapshot.linkedKots
        .where((k) => k.status != KotStatus.voided)
        .length;
    final warning = activeKots > 0
        ? ' This table currently has $activeKots KOT(s) (${PgFormatters.inr(snapshot.total, symbol: currencySymbol)}). Resetting will close the session, revoke the customer QR token, and mark it Free.'
        : ' Reset "${snapshot.table.name}" back to Free?';

    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Free / Reset ${snapshot.table.code}?',
      message: warning.trim(),
      confirmLabel: 'Free Table',
      isDestructive: activeKots > 0,
    );
    if (!confirmed || !mounted) return;

    final repo = ref.read(appDataProvider.notifier);
    final currentState = ref.read(appDataProvider);
    final actor = ref.read(currentUserProvider);
    try {
      if (snapshot.session != null && snapshot.session!.isOpen) {
        final stateToken = ref.read(authTokenProvider);
        final token = (stateToken != null && stateToken.trim().isNotEmpty)
            ? stateToken.trim()
            : ref.read(lanClientServiceProvider).authToken;
        await CustomerQrService.closeCustomerSession(
          repository: repo,
          currentState: currentState,
          sessionId: snapshot.session!.sessionId,
          reason: 'Table ${snapshot.table.code} reset to Free from Floor Plan',
          actor: actor,
          authToken: token,
        );
      } else {
        await repo.upsertTable(
          snapshot.table.copyWith(
            status: TableStatus.free,
            clearSessionId: true,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
        await repo.logEvent(
          category: AuditCategory.tables,
          severity: activeKots > 0 ? AuditSeverity.warning : AuditSeverity.info,
          action: 'TABLE_RESET_FREE',
          message: 'Manually reset table ${snapshot.table.code} to Free.',
          metadata: {'tableId': snapshot.table.id, 'linkedKotCount': activeKots},
        );
      }
    } catch (e) {
      if (!mounted) return;
      PgToast.error(context, 'Could not free table: $e');
    }
  }

  Future<void> _confirmDeleteTable(TableLiveSnapshot snapshot) async {
    if (snapshot.effectiveStatus != TableStatus.free ||
        snapshot.session != null && snapshot.session!.isOpen) {
      PgToast.warning(
        context,
        'Free table ${snapshot.table.code} before deleting it.',
        dedupeKey: 'free_before_delete_${snapshot.table.id}',
      );
      return;
    }

    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete Table ${snapshot.table.code}?',
      message:
          'Remove "${snapshot.table.name}" (${snapshot.table.zone}) from the floor plan? Historical bills keep their table code.',
      confirmLabel: 'Delete Table',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;

    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.deleteTable(snapshot.table.id);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.tables,
          severity: AuditSeverity.warning,
          action: 'TABLE_DELETED',
          message: 'Deleted table ${snapshot.table.code} (${snapshot.table.name}).',
          metadata: {'tableId': snapshot.table.id, 'code': snapshot.table.code},
        );
      }
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));
    final sessions = ref.watch(sessionsProvider);
    final kots = ref.watch(kotsProvider);
    final config = ref.watch(restaurantConfigProvider);
    final currentUser = ref.watch(currentUserProvider);

    final isAdmin = currentUser?.role == UserRole.admin;
    final canManageTables =
        currentUser != null &&
        currentUser.isActive &&
        (isAdmin || currentUser.permissions.canManageTables);
    final canCloseSession =
        currentUser != null &&
        currentUser.isActive &&
        (isAdmin || currentUser.permissions.canCloseSession);
    final canVerify = canVerifyCustomerSession(currentUser);

    final zones = _buildZones(tables);
    final tokens = context.pgTokens;
    final activeZone =
        (_selectedZone == 'All' || zones.contains(_selectedZone))
        ? _selectedZone
        : 'All';

    final snapshots = tables
        .map(
          (t) => TableLiveSnapshot.compute(
            table: t,
            sessions: sessions,
            kots: kots,
            now: _now,
          ),
        )
        .toList();

    var freeCount = 0;
    var draftCount = 0;
    var activeCount = 0;
    var billPrintedCount = 0;
    for (final s in snapshots) {
      switch (s.effectiveStatus) {
        case TableStatus.free:
          freeCount++;
        case TableStatus.draftCart:
          draftCount++;
        case TableStatus.activeSession:
          activeCount++;
        case TableStatus.billPrinted:
          billPrintedCount++;
      }
    }

    _syncLiveEffects(
      hasDraftCart: draftCount > 0,
      hasTimedTable: (draftCount + activeCount + billPrintedCount) > 0,
    );

    final visible = activeZone == 'All'
        ? snapshots
        : snapshots.where((s) => s.table.zone == activeZone).toList();

    return ColoredBox(
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1440,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final gap = PgScreenMetrics.gridGapFor(constraints.maxWidth);
              final kpiCols = PgScreenMetrics.kpiColumnsFor(
                constraints.maxWidth,
              );
              final cardCols = PgScreenMetrics.columnsFor(
                constraints.maxWidth,
                minTileWidth: 230,
                minCols: 1,
                maxCols: 5,
                spacing: gap,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(context, canManageTables, zones),
                  const SizedBox(height: AppSpacing.lg),
                  _FloorGrid(
                    columns: kpiCols,
                    spacing: gap,
                    children: [
                      PgStatTile(
                        label: 'Free',
                        value: freeCount.toString(),
                        numericValue: freeCount.toDouble(),
                        valueFormatter: (v) => v.round().toString(),
                        subtitle: 'Ready to seat',
                        icon: LucideIcons.checkCircle2,
                        accentColor: tokens.textSecondary,
                      ),
                      PgStatTile(
                        label: 'Draft Cart Waiting',
                        value: draftCount.toString(),
                        numericValue: draftCount.toDouble(),
                        valueFormatter: (v) => v.round().toString(),
                        subtitle: 'Needs waiter verify',
                        icon: LucideIcons.clipboardCheck,
                        accentColor: tokens.statusDiningBg,
                      ),
                      PgStatTile(
                        label: 'Active Session',
                        value: activeCount.toString(),
                        numericValue: activeCount.toDouble(),
                        valueFormatter: (v) => v.round().toString(),
                        subtitle: 'Live dining orders',
                        icon: LucideIcons.flame,
                        accentColor: tokens.statusLiveBg,
                      ),
                      PgStatTile(
                        label: 'Bill Printed',
                        value: billPrintedCount.toString(),
                        numericValue: billPrintedCount.toDouble(),
                        valueFormatter: (v) => v.round().toString(),
                        subtitle: 'Awaiting settlement',
                        icon: LucideIcons.receiptText,
                        accentColor: tokens.statusRushBg,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: tokens.surfaceLow,
                      borderRadius: AppRadius.cardBorder,
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _ZoneTabChip(
                            label: 'All Zones',
                            count: snapshots.length,
                            selected: activeZone == 'All',
                            onTap: () => setState(() => _selectedZone = 'All'),
                          ),
                          for (final zone in zones) ...[
                            const SizedBox(width: AppSpacing.sm),
                            _ZoneTabChip(
                              label: zone,
                              count: snapshots
                                  .where((s) => s.table.zone == zone)
                                  .length,
                              selected: activeZone == zone,
                              onTap: () =>
                                  setState(() => _selectedZone = zone),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  // Architectural floor zone frame
                  Container(
                    padding: EdgeInsets.all(
                      constraints.maxWidth < 480 ? AppSpacing.md : AppSpacing.lg,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceLow,
                      borderRadius: AppRadius.cardBorder,
                      border: Border.all(color: tokens.surfaceDefault, width: 1.5),
                    ),
                    child: visible.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.xl,
                            ),
                            child: PgEmptyState(
                              title: 'No tables in this zone',
                              message:
                                  'Add a dining table to start tracking live orders and QR carts.',
                              icon: LucideIcons.layoutGrid,
                              actionLabel: canManageTables ? 'Add Table' : null,
                              onAction: canManageTables
                                  ? () => TableFormDialog.show(
                                      context,
                                      suggestedZones: zones,
                                    )
                                  : null,
                            ),
                          )
                        : AnimatedBuilder(
                            animation: _pulseCtrl,
                            builder: (context, _) {
                              return _FloorGrid(
                                columns: cardCols,
                                spacing: gap,
                                children: visible
                                    .map(
                                      (snap) => _LiveTableCard(
                                        snapshot: snap,
                                        pulseValue: _pulseCtrl.value,
                                        currencySymbol: config.currencySymbol,
                                        onTap: () => _openQuickActions(
                                          context,
                                          snap,
                                          canManageTables,
                                          canCloseSession,
                                          canVerify,
                                          config.currencySymbol,
                                          zones,
                                        ),
                                      ),
                                    )
                                    .toList(),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    bool canManageTables,
    List<String> zones,
  ) {
    final tokens = context.pgTokens;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.md,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Live Floor Plan',
              style: AppTextStyles.h1.copyWith(color: tokens.textPrimary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Tap any table for draft verification, ordering, settlement, or QR tents.',
              style: AppTextStyles.body.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            if (widget.onOpenQrStudio != null && canManageTables)
              PgButton(
                label: 'QR Studio',
                icon: LucideIcons.qrCode,
                variant: PgButtonVariant.outline,
                onPressed: () {
                  final first = ref.read(tablesProvider).firstOrNull;
                  if (first != null) widget.onOpenQrStudio!(first);
                },
              ),
            if (canManageTables)
              PgButton(
                label: 'Add Table',
                icon: LucideIcons.plus,
                onPressed: () =>
                    TableFormDialog.show(context, suggestedZones: zones),
              ),
          ],
        ),
      ],
    );
  }
}

class _LiveTableCard extends StatefulWidget {
  const _LiveTableCard({
    required this.snapshot,
    required this.pulseValue,
    required this.currencySymbol,
    required this.onTap,
  });

  final TableLiveSnapshot snapshot;
  final double pulseValue;
  final String currencySymbol;
  final VoidCallback onTap;

  @override
  State<_LiveTableCard> createState() => _LiveTableCardState();
}

class _LiveTableCardState extends State<_LiveTableCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final table = widget.snapshot.table;
    final status = widget.snapshot.effectiveStatus;

    final bool isVacant = status == TableStatus.free;
    final bool isLive = status == TableStatus.activeSession;
    final bool isDraft = status == TableStatus.draftCart;
    final bool isRush = status == TableStatus.billPrinted;

    final Color tileBg = switch (status) {
      TableStatus.free => tokens.statusVacantBg,
      TableStatus.activeSession => tokens.statusLiveBg,
      TableStatus.draftCart => tokens.statusDiningBg,
      TableStatus.billPrinted => tokens.statusRushBg,
    };

    final Color tileInk = switch (status) {
      TableStatus.free => tokens.textPrimary,
      TableStatus.activeSession => tokens.statusLiveInk,
      TableStatus.draftCart => tokens.statusDiningInk,
      TableStatus.billPrinted => tokens.statusRushInk,
    };

    final Color secondaryInk = switch (status) {
      TableStatus.free => tokens.textSecondary,
      TableStatus.activeSession =>
        tokens.statusLiveInk.withValues(alpha: 0.82),
      TableStatus.draftCart =>
        tokens.statusDiningInk.withValues(alpha: 0.82),
      TableStatus.billPrinted =>
        tokens.statusRushInk.withValues(alpha: 0.86),
    };

    final Color borderColor = isVacant
        ? (_hovered ? tokens.textPrimary : tokens.statusVacantBorder)
        : tileBg;

    final List<BoxShadow> tileShadows = switch (status) {
      TableStatus.free => const [],
      TableStatus.activeSession => tokens.glowShadow(
        tokens.statusLiveGlow,
        intensity: _hovered ? 0.95 : 0.75,
        reducedMotion: reduced,
      ),
      TableStatus.draftCart => tokens.glowShadow(
        tokens.statusDiningGlow,
        intensity: reduced ? 0.65 : (0.55 + widget.pulseValue * 0.25),
        reducedMotion: reduced,
      ),
      TableStatus.billPrinted => tokens.glowShadow(
        tokens.statusRushGlow,
        intensity: _hovered ? 0.9 : 0.7,
        reducedMotion: reduced,
      ),
    };

    final Color codeBadgeBg = isVacant
        ? tokens.surfaceHigh
        : (isRush ? AppColors.carbonInk.withValues(alpha: 0.32) : tileInk);
    final Color codeBadgeFg = isVacant
        ? tokens.textPrimary
        : (isRush ? tokens.statusRushInk : tileBg);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        passThroughPointers: true,
        borderRadius: AppRadius.cardBorder,
        pressedScale: 0.985,
        child: Material(
          color: Colors.transparent,
          borderRadius: AppRadius.cardBorder,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: AppRadius.cardBorder,
            child: AnimatedContainer(
              duration: PgMotion.duration(context, PgMotion.fast),
              curve: PgMotion.standardEasing,
              decoration: BoxDecoration(
                color: tileBg,
                borderRadius: AppRadius.cardBorder,
                border: Border.all(
                  color: borderColor,
                  width: isVacant ? 1.0 : 1.5,
                ),
                boxShadow: tileShadows,
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Code + capacity
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm + 2,
                            vertical: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: codeBadgeBg,
                            borderRadius: AppRadius.controlBorder,
                            border: isVacant
                                ? Border.all(color: tokens.hairlineBorder)
                                : null,
                          ),
                          child: Text(
                            table.code,
                            style: AppTextStyles.monoMedium.copyWith(
                              color: codeBadgeFg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                table.name,
                                style: AppTextStyles.h3.copyWith(
                                  color: tileInk,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                table.zone,
                                style: AppTextStyles.caption.copyWith(
                                  color: secondaryInk,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.users,
                              size: 13,
                              color: secondaryInk,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${table.capacity}',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: secondaryInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Status pill + LIVE badge
                    Wrap(
                      spacing: AppSpacing.xs + 2,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (isLive)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: tileInk,
                              borderRadius: AppRadius.pillBorder,
                            ),
                            child: Text(
                              'LIVE',
                              style: AppTextStyles.label.copyWith(
                                color: tileBg,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md - 2,
                            vertical: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: isVacant
                                ? tokens.surfaceHigh
                                : (isRush
                                      ? AppColors.carbonInk.withValues(alpha: 0.25)
                                      : tileInk.withValues(alpha: 0.14)),
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(
                              color: isVacant
                                  ? tokens.hairlineBorder
                                  : tileInk.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: isDraft
                                      ? tileInk.withValues(
                                          alpha: 0.45 + (widget.pulseValue * 0.55),
                                        )
                                      : (isVacant ? tokens.neonCyan : tileInk),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs + 2),
                              Flexible(
                                child: Text(
                                  status.label,
                                  style: AppTextStyles.label.copyWith(
                                    color: isVacant
                                        ? tokens.textSecondary
                                        : tileInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Divider(
                      color: isVacant
                          ? tokens.hairlineBorder
                          : tileInk.withValues(alpha: 0.22),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Dynamic bottom metric panel
                    if (isVacant)
                      Row(
                        children: [
                          Icon(
                            LucideIcons.sparkles,
                            size: 15,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Ready · Tap to order or print QR',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isDraft
                                      ? 'Est. Draft'
                                      : (isRush ? 'Bill Total' : 'Subtotal'),
                                  style: AppTextStyles.label.copyWith(
                                    color: secondaryInk,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  PgFormatters.inr(
                                    isRush
                                        ? widget.snapshot.total
                                        : widget.snapshot.subtotal,
                                    symbol: widget.currencySymbol,
                                    trimZeroDecimals: true,
                                  ),
                                  style: AppTextStyles.monoMedium.copyWith(
                                    color: tileInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.clock,
                                      size: 13,
                                      color: tileInk,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        PgFormatters.elapsed(
                                          widget.snapshot.elapsed,
                                        ),
                                        style: AppTextStyles.monoSmall.copyWith(
                                          color: tileInk,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isDraft
                                      ? '${widget.snapshot.itemCount} draft item${widget.snapshot.itemCount == 1 ? '' : 's'}'
                                      : '${widget.snapshot.linkedKots.length} KOT · ${widget.snapshot.itemCount} item${widget.snapshot.itemCount == 1 ? '' : 's'}',
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: secondaryInk,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TableQuickActionsSheet extends StatelessWidget {
  const _TableQuickActionsSheet({
    required this.snapshot,
    required this.canManageTables,
    required this.canCloseSession,
    required this.canVerifyCustomerSession,
    required this.currencySymbol,
    required this.onClose,
    required this.onVerifyDraft,
    required this.onAddOrder,
    required this.onSettleBill,
    required this.onViewQr,
    required this.onFreeTable,
    required this.onEditTable,
    required this.onDeleteTable,
  });

  final TableLiveSnapshot snapshot;
  final bool canManageTables;
  final bool canCloseSession;
  final bool canVerifyCustomerSession;
  final String currencySymbol;
  final VoidCallback onClose;
  final VoidCallback onVerifyDraft;
  final VoidCallback onAddOrder;
  final VoidCallback onSettleBill;
  final VoidCallback onViewQr;
  final VoidCallback onFreeTable;
  final VoidCallback onEditTable;
  final VoidCallback onDeleteTable;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final table = snapshot.table;
    final status = snapshot.effectiveStatus;
    final session = snapshot.session;
    final hasDraftCart =
        status == TableStatus.draftCart ||
        (session != null &&
            session.status == SessionStatus.draftQr &&
            session.draftItems.isNotEmpty);

    final badgeTone = switch (status) {
      TableStatus.free => PgBadgeTone.neutral,
      TableStatus.draftCart => PgBadgeTone.success,
      TableStatus.activeSession => PgBadgeTone.brand,
      TableStatus.billPrinted => PgBadgeTone.rush,
    };

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceHigh,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.card),
        ),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.electricApricot,
                    borderRadius: AppRadius.controlBorder,
                  ),
                  child: Text(
                    table.code,
                    style: AppTextStyles.monoMedium.copyWith(
                      color: AppColors.carbonInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        table.name,
                        style: AppTextStyles.h2.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${table.zone} · ${table.capacity} seats',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textMuted,
                            ),
                          ),
                          PgBadge(
                            label: status.label,
                            tone: badgeTone,
                            showDot: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: onClose,
                  icon: Icon(
                    LucideIcons.x,
                    size: 18,
                    color: tokens.textSecondary,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),

            // Session & KOT summary panel
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: tokens.surfaceDefault,
                borderRadius: AppRadius.cardBorder,
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Live Summary',
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      if (status != TableStatus.free)
                        PgBadge(
                          label: PgFormatters.elapsed(snapshot.elapsed),
                          icon: LucideIcons.clock,
                          monospace: true,
                          tone: badgeTone,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (status == TableStatus.free && snapshot.linkedKots.isEmpty)
                    Text(
                      'No open session. Start a waiter order or let guests scan the table QR.',
                      style: AppTextStyles.body.copyWith(
                        color: tokens.textSecondary,
                      ),
                    )
                  else ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Items (${snapshot.itemCount})',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          PgFormatters.inr(
                            snapshot.subtotal,
                            symbol: currencySymbol,
                          ),
                          style: AppTextStyles.mono.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Est. GST',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          PgFormatters.inr(
                            snapshot.tax,
                            symbol: currencySymbol,
                          ),
                          style: AppTextStyles.mono.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Divider(color: tokens.hairlineBorder),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Estimated Total',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          PgFormatters.inr(
                            snapshot.total,
                            symbol: currencySymbol,
                          ),
                          style: AppTextStyles.monoMedium.copyWith(
                            color: tokens.electricApricot,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    if (snapshot.linkedKots.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: snapshot.linkedKots.map((k) {
                          final tone = switch (k.status) {
                            KotStatus.newOrder => PgBadgeTone.warning,
                            KotStatus.preparing => PgBadgeTone.brand,
                            KotStatus.ready => PgBadgeTone.success,
                            KotStatus.served => PgBadgeTone.neutral,
                            KotStatus.voided => PgBadgeTone.danger,
                          };
                          return PgBadge(
                            label: '${k.kotNumber} · ${k.status.label}',
                            tone: tone,
                            monospace: true,
                          );
                        }).toList(),
                      ),
                    ],
                    if (session != null &&
                        session.verifiedByWaiterName != null &&
                        session.verifiedByWaiterName!.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Verified by ${session.verifiedByWaiterName}',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                    if (session != null && session.customerNote.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Guest note: ${session.customerNote}',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // Quick Actions
            if (hasDraftCart && canVerifyCustomerSession) ...[
              PgButton(
                label: 'Verify Draft Cart',
                icon: LucideIcons.clipboardCheck,
                variant: PgButtonVariant.primary,
                expand: true,
                onPressed: onVerifyDraft,
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            PgButton(
              label: status == TableStatus.free
                  ? 'Start Order'
                  : 'Add / Manage Order',
              icon: LucideIcons.shoppingBag,
              variant: hasDraftCart
                  ? PgButtonVariant.outline
                  : PgButtonVariant.primary,
              expand: true,
              onPressed: onAddOrder,
            ),
            if (canCloseSession) ...[
              const SizedBox(height: AppSpacing.sm),
              PgButton(
                label: 'Print / Settle Bill',
                icon: LucideIcons.receiptText,
                variant: PgButtonVariant.secondary,
                expand: true,
                onPressed: status == TableStatus.free ? null : onSettleBill,
              ),
            ],
            if (canManageTables) ...[
              const SizedBox(height: AppSpacing.sm),
              PgButton(
                label: 'View QR Tent',
                icon: LucideIcons.qrCode,
                variant: PgButtonVariant.outline,
                expand: true,
                onPressed: onViewQr,
              ),
            ],
            if (status != TableStatus.free &&
                (canCloseSession || canManageTables)) ...[
              const SizedBox(height: AppSpacing.sm),
              PgButton(
                label: 'Free / Reset Table',
                icon: LucideIcons.rotateCcw,
                variant: PgButtonVariant.outline,
                expand: true,
                onPressed: onFreeTable,
              ),
            ],
            if (canManageTables) ...[
              const SizedBox(height: AppSpacing.md),
              Divider(color: tokens.hairlineBorder),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: PgButton(
                      label: 'Edit Table',
                      icon: LucideIcons.pencil,
                      variant: PgButtonVariant.outline,
                      onPressed: onEditTable,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: PgButton(
                      label: 'Delete',
                      icon: LucideIcons.trash2,
                      variant: PgButtonVariant.danger,
                      onPressed: onDeleteTable,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ZoneTabChip extends StatelessWidget {
  const _ZoneTabChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgPressable(
      passThroughPointers: true,
      borderRadius: AppRadius.pillBorder,
      pressedScale: 0.96,
      child: InkWell(
        borderRadius: AppRadius.pillBorder,
        onTap: onTap,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: selected ? tokens.electricApricot : tokens.surfaceDefault,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? tokens.electricApricot : tokens.hairlineBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: selected ? AppColors.carbonInk : tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.carbonInk.withValues(alpha: 0.16)
                      : tokens.surfaceHigh,
                  borderRadius: AppRadius.pillBorder,
                ),
                child: Text(
                  count.toString(),
                  style: AppTextStyles.monoSmall.copyWith(
                    color: selected
                        ? AppColors.carbonInk
                        : tokens.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloorGrid extends StatelessWidget {
  const _FloorGrid({
    required this.columns,
    required this.spacing,
    required this.children,
  });

  final int columns;
  final double spacing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (columns <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1) SizedBox(height: spacing),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final slice = children.sublist(
        i,
        (i + columns) > children.length ? children.length : i + columns,
      );
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < columns; c++) ...[
              Expanded(child: c < slice.length ? slice[c] : const SizedBox()),
              if (c < columns - 1) SizedBox(width: spacing),
            ],
          ],
        ),
      );
      if (i + columns < children.length) {
        rows.add(SizedBox(height: spacing));
      }
    }
    return Column(children: rows);
  }
}
