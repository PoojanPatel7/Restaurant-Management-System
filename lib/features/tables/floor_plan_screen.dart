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
      color: AppColors.warmIvory,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bp = PgBreakpoints.ofWidth(constraints.maxWidth);
          final pad = bp == PgBreakpoint.phone ? AppSpacing.lg : AppSpacing.xl;
          final kpiCols = bp == PgBreakpoint.phone ? 2 : 4;
          final cardCols = constraints.maxWidth >= 1120
              ? 4
              : (constraints.maxWidth >= 820
                    ? 3
                    : (constraints.maxWidth >= 560 ? 2 : 1));

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, pad, pad, AppSpacing.md),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeader(context, canManageTables, zones),
                      const SizedBox(height: AppSpacing.lg),
                      _FloorGrid(
                        columns: kpiCols,
                        spacing: AppSpacing.md,
                        children: [
                          PgStatTile(
                            label: 'Free',
                            value: freeCount.toString(),
                            numericValue: freeCount.toDouble(),
                            valueFormatter: (v) => v.round().toString(),
                            subtitle: 'Ready to seat',
                            icon: LucideIcons.checkCircle2,
                            accentColor: AppColors.deepTeal,
                          ),
                          PgStatTile(
                            label: 'Draft Cart Waiting',
                            value: draftCount.toString(),
                            numericValue: draftCount.toDouble(),
                            valueFormatter: (v) => v.round().toString(),
                            subtitle: 'Needs waiter verify',
                            icon: LucideIcons.clipboardCheck,
                            accentColor: AppColors.warmAmber,
                          ),
                          PgStatTile(
                            label: 'Active Session',
                            value: activeCount.toString(),
                            numericValue: activeCount.toDouble(),
                            valueFormatter: (v) => v.round().toString(),
                            subtitle: 'Live dining orders',
                            icon: LucideIcons.flame,
                            accentColor: AppColors.burntSaffron,
                          ),
                          PgStatTile(
                            label: 'Bill Printed',
                            value: billPrintedCount.toString(),
                            numericValue: billPrintedCount.toDouble(),
                            valueFormatter: (v) => v.round().toString(),
                            subtitle: 'Awaiting settlement',
                            icon: LucideIcons.receiptText,
                            accentColor: AppColors.textLightSecondary,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      PgCard(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _ZoneTabChip(
                                label: 'All Zones',
                                count: snapshots.length,
                                selected: activeZone == 'All',
                                onTap: () =>
                                    setState(() => _selectedZone = 'All'),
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
                    ],
                  ),
                ),
              ),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.all(pad),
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
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(pad, 0, pad, AppSpacing.xxl),
                  sliver: SliverToBoxAdapter(
                    child: AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (context, _) {
                        return _FloorGrid(
                          columns: cardCols,
                          spacing: AppSpacing.md,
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
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    bool canManageTables,
    List<String> zones,
  ) {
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
              style: AppTextStyles.h1.copyWith(color: AppColors.textLightPrimary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Tap any table for draft verification, ordering, settlement, or QR tents.',
              style: AppTextStyles.body.copyWith(
                color: AppColors.textLightSecondary,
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

class _LiveTableCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final table = snapshot.table;
    final status = snapshot.effectiveStatus;

    final Color accent = switch (status) {
      TableStatus.free => AppColors.deepTeal,
      TableStatus.draftCart => AppColors.warmAmber,
      TableStatus.activeSession => AppColors.burntSaffron,
      TableStatus.billPrinted => AppColors.textLightSecondary,
    };

    final Color bgTint = switch (status) {
      TableStatus.free => AppColors.pureSurface,
      TableStatus.draftCart => Color.lerp(
        AppColors.pureSurface,
        AppColors.warmAmberSoft,
        0.22 + (pulseValue * 0.28),
      )!,
      TableStatus.activeSession => Color.lerp(
        AppColors.pureSurface,
        AppColors.burntSaffronSoft,
        0.38,
      )!,
      TableStatus.billPrinted => AppColors.subtleLightFill,
    };

    final Color borderColor = status == TableStatus.draftCart
        ? Color.lerp(
            AppColors.warmAmber.withValues(alpha: 0.45),
            AppColors.warmAmber,
            pulseValue,
          )!
        : accent.withValues(alpha: status == TableStatus.free ? 0.35 : 0.65);

    final PgBadgeTone badgeTone = switch (status) {
      TableStatus.free => PgBadgeTone.success,
      TableStatus.draftCart => PgBadgeTone.warning,
      TableStatus.activeSession => PgBadgeTone.brand,
      TableStatus.billPrinted => PgBadgeTone.neutral,
    };

    return PgPressable(
      passThroughPointers: true,
      borderRadius: AppRadius.cardBorder,
      pressedScale: 0.985,
      child: Material(
        color: Colors.transparent,
        borderRadius: AppRadius.cardBorder,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.cardBorder,
          child: AnimatedContainer(
            duration: PgMotion.duration(context, PgMotion.fast),
            curve: PgMotion.standardEasing,
            decoration: BoxDecoration(
              color: bgTint,
              borderRadius: AppRadius.cardBorder,
              border: Border.all(
                color: borderColor,
                width: status == TableStatus.draftCart ? 2 : 1.25,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Accent top strip
                AnimatedContainer(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  height: 5,
                  color: accent,
                ),
              Padding(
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
                            color: AppColors.obsidianSlate,
                            borderRadius: AppRadius.controlBorder,
                          ),
                          child: Text(
                            table.code,
                            style: AppTextStyles.monoMedium.copyWith(
                              color: AppColors.textDarkPrimary,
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
                                  color: AppColors.textLightPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                table.zone,
                                style: AppTextStyles.caption.copyWith(
                                  color: AppColors.textLightMuted,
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
                            const Icon(
                              LucideIcons.users,
                              size: 13,
                              color: AppColors.textLightMuted,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${table.capacity}',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: AppColors.textLightSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // Status pill (with pulsing dot on draftCart)
                    Row(
                      children: [
                        if (status == TableStatus.draftCart) ...[
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: AppColors.warmAmber.withValues(
                                alpha: 0.4 + (pulseValue * 0.6),
                              ),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: PgBadge(
                            label: status.label,
                            tone: badgeTone,
                            showDot: status != TableStatus.draftCart,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const Divider(),
                    const SizedBox(height: AppSpacing.md),

                    // Dynamic bottom metric panel
                    if (status == TableStatus.free)
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.sparkles,
                            size: 15,
                            color: AppColors.deepTeal,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Ready · Tap to order or print QR',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.deepTeal,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      )
                    else ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  status == TableStatus.draftCart
                                      ? 'Est. Draft'
                                      : (status == TableStatus.billPrinted
                                            ? 'Bill Total'
                                            : 'Subtotal'),
                                  style: AppTextStyles.label.copyWith(
                                    color: AppColors.textLightMuted,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  PgFormatters.inr(
                                    status == TableStatus.billPrinted
                                        ? snapshot.total
                                        : snapshot.subtotal,
                                    symbol: currencySymbol,
                                    trimZeroDecimals: true,
                                  ),
                                  style: AppTextStyles.monoMedium.copyWith(
                                    color: AppColors.textLightPrimary,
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
                                      color: accent,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        PgFormatters.elapsed(snapshot.elapsed),
                                        style: AppTextStyles.monoSmall.copyWith(
                                          color: accent,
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
                                  status == TableStatus.draftCart
                                      ? '${snapshot.itemCount} draft item${snapshot.itemCount == 1 ? '' : 's'}'
                                      : '${snapshot.linkedKots.length} KOT · ${snapshot.itemCount} item${snapshot.itemCount == 1 ? '' : 's'}',
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: AppColors.textLightMuted,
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
                  ],
                ),
              ),
            ],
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
    final table = snapshot.table;
    final status = snapshot.effectiveStatus;
    final session = snapshot.session;
    final hasDraftCart =
        status == TableStatus.draftCart ||
        (session != null &&
            session.status == SessionStatus.draftQr &&
            session.draftItems.isNotEmpty);

    final badgeTone = switch (status) {
      TableStatus.free => PgBadgeTone.success,
      TableStatus.draftCart => PgBadgeTone.warning,
      TableStatus.activeSession => PgBadgeTone.brand,
      TableStatus.billPrinted => PgBadgeTone.neutral,
    };

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.pureSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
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
                    color: AppColors.obsidianSlate,
                    borderRadius: AppRadius.controlBorder,
                  ),
                  child: Text(
                    table.code,
                    style: AppTextStyles.monoMedium.copyWith(
                      color: AppColors.textDarkPrimary,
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
                          color: AppColors.textLightPrimary,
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
                              color: AppColors.textLightMuted,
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
                  icon: const Icon(LucideIcons.x, size: 18),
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
                color: AppColors.warmIvory,
                borderRadius: AppRadius.cardBorder,
                border: Border.all(color: AppColors.borderLight),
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
                          color: AppColors.textLightPrimary,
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
                        color: AppColors.textLightSecondary,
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
                              color: AppColors.textLightSecondary,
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
                          style: AppTextStyles.mono,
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
                              color: AppColors.textLightSecondary,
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
                          style: AppTextStyles.mono,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const Divider(),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Estimated Total',
                            style: AppTextStyles.bodyMedium.copyWith(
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
                            color: AppColors.burntSaffron,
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
                          color: AppColors.textLightMuted,
                        ),
                      ),
                    ],
                    if (session != null && session.customerNote.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Guest note: ${session.customerNote}',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textLightSecondary,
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
              const Divider(),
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
            color: selected ? AppColors.obsidianSlate : AppColors.pureSurface,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? AppColors.obsidianSlate : AppColors.borderLight,
            ),
          ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppTextStyles.bodyMedium.copyWith(
                color: selected
                    ? AppColors.textDarkPrimary
                    : AppColors.textLightPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.pureSurface.withValues(alpha: 0.16)
                    : AppColors.subtleLightFill,
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                count.toString(),
                style: AppTextStyles.monoSmall.copyWith(
                  color: selected
                      ? AppColors.textDarkPrimary
                      : AppColors.textLightSecondary,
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
