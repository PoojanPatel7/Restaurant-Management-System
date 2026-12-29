import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../kds/kds_audio_chime.dart';
import '../tables/widgets/pre_book_table_dialog.dart';
import 'waiter_add_order_sheet.dart';

/// Multi-waiter live floor orders workspace (Warm Ivory Light Theme).
///
/// Surfaces:
/// - **Deep Teal `READY TO SERVE` live alert strip** for ready KOTs with one-tap Mark Served.
/// - **Waiting Customer Draft Carts strip** (pulsing Warm Amber) linking to QR verification.
/// - **Active Tables Grid** (or All Tables toggle to start fresh waiter-initiated sessions).
class WaiterOrdersScreen extends ConsumerStatefulWidget {
  const WaiterOrdersScreen({
    super.key,
    this.onOpenVerifyQr,
    this.onOpenSettlement,
    this.onOpenFloorPlan,
    this.chime,
    this.clock,
  });

  /// Optional callback invoked when a waiter taps Verify Cart QR.
  final void Function(String? sessionId)? onOpenVerifyQr;

  /// Optional callback invoked when a waiter taps Settle / Bill on a table card.
  final void Function(String tableId)? onOpenSettlement;

  /// Optional callback invoked to navigate to the full Floor Plan view.
  final VoidCallback? onOpenFloorPlan;

  /// Optional injected chime controller for READY alerts (helpful in tests).
  final KdsAudioChime? chime;

  /// Optional clock override returning current [DateTime] for tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<WaiterOrdersScreen> createState() => _WaiterOrdersScreenState();
}

class _WaiterOrdersScreenState extends ConsumerState<WaiterOrdersScreen> {
  Timer? _tickTimer;
  late DateTime _now;
  bool _pulseOn = true;
  bool _showAllTables = false;
  Set<String> _knownReadySignatures = <String>{};
  final Set<String> _dismissedReadySignatures = <String>{};

  KdsAudioChime get _chime => widget.chime ?? ref.read(kdsAudioChimeProvider);
  DateTime _readClock() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _now = _readClock();
    _knownReadySignatures = ref
        .read(appDataProvider)
        .readyPickupAlerts
        .map((a) => a.signature)
        .toSet();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = _readClock();
        _pulseOn = !_pulseOn;
      });
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  void _handleReadyAlertsChanged(
    List<ReadyPickupAlert>? previous,
    List<ReadyPickupAlert> next,
  ) {
    final nextSigs = next.map((a) => a.signature).toSet();
    final newlyReady = nextSigs.difference(_knownReadySignatures);
    _knownReadySignatures = nextSigs;
    // Prune dismissed signatures that are no longer ready.
    _dismissedReadySignatures.removeWhere((s) => !nextSigs.contains(s));
    if (newlyReady.isNotEmpty) {
      // Ensure newly ready items surface prominently in the banner.
      _dismissedReadySignatures.removeAll(newlyReady);
      unawaited(_chime.playReadyAlert());
    }
  }

  bool _canAccessWaiterPos(UserAccount? user) {
    if (user == null) return false;
    return user.role == UserRole.admin ||
        user.role == UserRole.manager ||
        user.role == UserRole.waiter ||
        user.permissions.canVerifyCustomerSession;
  }

  Future<void> _serveReadyForAlert(ReadyPickupAlert alert) async {
    if (!_canAccessWaiterPos(ref.read(currentUserProvider))) return;
    try {
      await ref
          .read(appDataProvider.notifier)
          .serveReadyItemsForKot(alert.kot.id);
      if (!mounted) return;
      PgToast.success(
        context,
        alert.cookingItems.isNotEmpty
            ? 'Served ready items for ${alert.tableLabel} (${alert.cookingItems.length} still cooking in kitchen).'
            : '${alert.kot.kotNumber}${alert.tableCode != null ? ' (Table ${alert.tableCode})' : ''} marked Served.',
        dedupeKey: 'kot_served_${alert.kot.id}',
        duration: const Duration(seconds: 2),
      );
    } on PosActionException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    }
  }

  Future<void> _openTableKotsSheet(
    TableModel table,
    TableSession session,
  ) async {
    final width = MediaQuery.sizeOf(context).width;
    final tokens = context.pgTokens;
    if (width >= 720) {
      await showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: tokens.surfaceHigh,
          insetPadding: const EdgeInsets.all(AppSpacing.xl),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.cardBorder,
            side: BorderSide(color: tokens.hairlineBorder),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 740),
            child: _TableKotsSheet(table: table, sessionId: session.sessionId),
          ),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: tokens.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.card),
        ),
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.88,
        child: _TableKotsSheet(table: table, sessionId: session.sessionId),
      ),
    );
  }

  Future<void> _openAddOrderSheet(
    TableModel table,
    TableSession? session,
  ) async {
    final created = await WaiterAddOrderSheet.show(
      context,
      table: table,
      existingSession: session,
    );
    if (created != null && mounted) {
      PgToast.success(
        context,
        'Fired ${created.kotNumber} for Table ${table.code} to Kitchen.',
        dedupeKey: 'kot_fired_${created.id}',
        duration: const Duration(seconds: 2),
      );
    }
  }

  TableSession? _activeSessionFor(
    TableModel table,
    List<TableSession> sessions,
  ) {
    if (table.currentSessionId != null) {
      final direct = sessions
          .where((s) => s.sessionId == table.currentSessionId && s.isOpen)
          .firstOrNull;
      if (direct != null) return direct;
    }
    return sessions
        .where(
          (s) =>
              s.tableId == table.id &&
              s.status != SessionStatus.closed &&
              s.status != SessionStatus.draftQr,
        )
        .firstOrNull;
  }

  List<KotOrder> _kotsForSession(
    TableModel table,
    TableSession? session,
    List<KotOrder> allKots,
  ) {
    if (session == null) return const [];
    final idSet = session.kotIds.toSet();
    return allKots
        .where((k) {
          if (k.status == KotStatus.voided) return false;
          if (idSet.contains(k.id)) return true;
          if (k.sessionId != null && k.sessionId == session.sessionId) {
            return true;
          }
          if (k.sessionId == null &&
              k.tableId == table.id &&
              !k.createdAt.isBefore(session.createdAt)) {
            return true;
          }
          return false;
        })
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<ReadyPickupAlert>>(
      readyPickupAlertsProvider,
      _handleReadyAlertsChanged,
    );
    final tokens = context.pgTokens;

    final currentUser = ref.watch(currentUserProvider);
    if (!_canAccessWaiterPos(currentUser)) {
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: const PgEmptyState(
          icon: LucideIcons.shieldAlert,
          title: 'Waiter POS Restricted',
          message:
              'Your role does not have permission to operate Waiter Floor Orders.',
        ),
      );
    }

    final canVerifyQr =
        currentUser!.role == UserRole.admin ||
        currentUser.permissions.canVerifyCustomerSession;
    final canCloseSession = currentUser.permissions.canCloseSession;
    final canVoidItem = currentUser.permissions.canVoidItem;

    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.compareTo(b.code));
    final sessions = ref.watch(sessionsProvider);
    final kots = ref.watch(kotsProvider);
    final chime = _chime;

    final readyAlerts = ref.watch(readyPickupAlertsProvider);
    final visibleReadyAlerts = readyAlerts
        .where((a) => !_dismissedReadySignatures.contains(a.signature))
        .toList();
    final hiddenReadyCount = readyAlerts.length - visibleReadyAlerts.length;

    final draftSessions =
        sessions.where((s) => s.status == SessionStatus.draftQr).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final activeTables = tables.where((t) {
      if (t.status == TableStatus.activeSession ||
          t.status == TableStatus.billPrinted) {
        return true;
      }
      final s = _activeSessionFor(t, sessions);
      return s != null && s.status != SessionStatus.draftQr;
    }).toList();

    final displayedTables = _showAllTables ? tables : activeTables;

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(
              activeCount: activeTables.length,
              draftCount: draftSessions.length,
              readyCount: readyAlerts.length,
              chime: chime,
              canVerifyQr: canVerifyQr,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, outerConstraints) {
                  final pad = PgScreenMetrics.pagePaddingFor(
                    outerConstraints.maxWidth,
                  );
                  return ListView(
                    padding: pad,
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1440),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (visibleReadyAlerts.isNotEmpty) ...[
                                _ReadyAlertsBanner(
                                  alerts: visibleReadyAlerts,
                                  now: _now,
                                  onServeReady: _serveReadyForAlert,
                                  onDismissAll: () => setState(() {
                                    _dismissedReadySignatures.addAll(
                                      visibleReadyAlerts.map((a) => a.signature),
                                    );
                                  }),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                              ] else if (hiddenReadyCount > 0) ...[
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Material(
                                    color: tokens.primaryTint,
                                    borderRadius: AppRadius.pillBorder,
                                    child: PgAsyncInkWell(
                                      borderRadius: AppRadius.pillBorder,
                                      showProgressBar: false,
                                      onTap: () => setState(
                                        () => _dismissedReadySignatures.clear(),
                                      ),
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          minHeight: AppSpacing.minTouchTarget,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: AppSpacing.md,
                                          vertical: AppSpacing.sm,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: AppRadius.pillBorder,
                                          border: Border.all(
                                            color: tokens.primary.withValues(
                                              alpha: 0.45,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              LucideIcons.bell,
                                              size: 14,
                                              color: tokens.primary,
                                            ),
                                            const SizedBox(
                                              width: AppSpacing.xs + 2,
                                            ),
                                            Text(
                                              'Show $hiddenReadyCount Ready Alert${hiddenReadyCount == 1 ? '' : 's'}',
                                              style: AppTextStyles.caption
                                                  .copyWith(
                                                    color: tokens.primary,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                              ],
                              if (draftSessions.isNotEmpty) ...[
                                _DraftCartsStrip(
                                  draftSessions: draftSessions,
                                  now: _now,
                                  pulseOn: _pulseOn,
                                  canVerifyQr:
                                      canVerifyQr &&
                                      widget.onOpenVerifyQr != null,
                                  onVerifySession: (sessionId) =>
                                      widget.onOpenVerifyQr?.call(sessionId),
                                ),
                                const SizedBox(height: AppSpacing.lg),
                              ],
                              _buildGridSectionHeader(
                                displayedCount: displayedTables.length,
                                totalCount: tables.length,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              if (displayedTables.isEmpty)
                                PgCard(
                                  child: PgEmptyState(
                                    icon: LucideIcons.utensils,
                                    title: 'No Active Tables Right Now',
                                    message:
                                        'Toggle "Show All Tables" to start a waiter-initiated order on any free table.',
                                    actionLabel: 'Show All Tables',
                                    onAction: () =>
                                        setState(() => _showAllTables = true),
                                  ),
                                )
                              else
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final w = constraints.maxWidth;
                                    final spacing = PgScreenMetrics.gridGapFor(
                                      w,
                                    );
                                    final cols = PgScreenMetrics.columnsFor(
                                      w,
                                      minTileWidth: 290,
                                      minCols: 1,
                                      maxCols: 4,
                                      spacing: spacing,
                                    );
                                    final cardWidth =
                                        (w - (spacing * (cols - 1))) / cols;
                                    return Wrap(
                                      spacing: spacing,
                                      runSpacing: spacing,
                                      children: [
                                        for (final table
                                            in displayedTables) ...[
                                          Builder(
                                            builder: (_) {
                                              final activeSession =
                                                  _activeSessionFor(
                                                    table,
                                                    sessions,
                                                  );
                                              final tableKots = _kotsForSession(
                                                table,
                                                activeSession,
                                                kots,
                                              );
                                              return SizedBox(
                                                width: cardWidth,
                                                child: _WaiterTableCard(
                                                  table: table,
                                                  session: activeSession,
                                                  draftSession: draftSessions
                                                      .where(
                                                        (s) =>
                                                            s.tableId ==
                                                            table.id,
                                                      )
                                                      .firstOrNull,
                                                  sessionKots: tableKots,
                                                  now: _now,
                                                  canVerifyQr:
                                                      canVerifyQr &&
                                                      widget.onOpenVerifyQr !=
                                                          null,
                                                  canCloseSession:
                                                      canCloseSession &&
                                                      widget.onOpenSettlement !=
                                                          null,
                                                  canVoidItem: canVoidItem,
                                                  onAddItems: (session) {
                                                    _openAddOrderSheet(
                                                      table,
                                                      session,
                                                    );
                                                  },
                                                  onVerifyQr: (sessionId) =>
                                                      widget.onOpenVerifyQr
                                                          ?.call(sessionId),
                                                  onOpenSettlement: () => widget
                                                      .onOpenSettlement
                                                      ?.call(table.id),
                                                  onInspectKots:
                                                      activeSession != null
                                                      ? () {
                                                          _openTableKotsSheet(
                                                            table,
                                                            activeSession,
                                                          );
                                                        }
                                                      : null,
                                                  onTogglePreBooked:
                                                      activeSession == null
                                                      ? () => unawaited(
                                                          runToggleTablePreBookedFlow(
                                                            context,
                                                            ref,
                                                            table: table,
                                                          ),
                                                        )
                                                      : null,
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader({
    required int activeCount,
    required int draftCount,
    required int readyCount,
    required KdsAudioChime chime,
    required bool canVerifyQr,
  }) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: tokens.primaryTint,
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.clipboardList,
                      size: 20,
                      color: tokens.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Waiter Floor Orders',
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.h1.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          '$activeCount active • $draftCount QR waiting • $readyCount ready',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ListenableBuilder(
                    listenable: chime,
                    builder: (context, _) => Tooltip(
                      message: chime.isMuted
                          ? 'Unmute Ready Alerts'
                          : 'Mute Ready Alerts',
                      child: Material(
                        color: tokens.surfaceDefault,
                        borderRadius: AppRadius.controlBorder,
                        child: PgAsyncInkWell(
                          onTap: chime.toggleMute,
                          borderRadius: AppRadius.controlBorder,
                          showProgressBar: false,
                          child: Container(
                            width: AppSpacing.minTouchTarget,
                            height: AppSpacing.minTouchTarget,
                            decoration: BoxDecoration(
                              borderRadius: AppRadius.controlBorder,
                              border: Border.all(color: tokens.hairlineBorder),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              chime.isMuted
                                  ? LucideIcons.volumeX
                                  : LucideIcons.volume2,
                              size: 18,
                              color: chime.isMuted
                                  ? tokens.secondary
                                  : tokens.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.onOpenFloorPlan != null)
                    PgButton(
                      label: 'Floor Plan',
                      icon: LucideIcons.grid,
                      variant: PgButtonVariant.outline,
                      compact: true,
                      onPressed: widget.onOpenFloorPlan,
                    ),
                  if (canVerifyQr && widget.onOpenVerifyQr != null)
                    PgButton(
                      label: 'Scan & Start Order',
                      icon: LucideIcons.qrCode,
                      variant: PgButtonVariant.secondary,
                      compact: true,
                      onPressed: () => widget.onOpenVerifyQr?.call(null),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGridSectionHeader({
    required int displayedCount,
    required int totalCount,
  }) {
    final tokens = context.pgTokens;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        Text(
          _showAllTables
              ? 'All Tables ($displayedCount / $totalCount)'
              : 'Active Tables ($displayedCount)',
          style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
        ),
        Material(
          color: _showAllTables
              ? tokens.primaryTint
              : tokens.surfaceDefault,
          borderRadius: AppRadius.pillBorder,
          child: PgAsyncInkWell(
            key: const ValueKey('waiter_toggle_all_tables'),
            onTap: () => setState(() => _showAllTables = !_showAllTables),
            borderRadius: AppRadius.pillBorder,
            showProgressBar: false,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTouchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: _showAllTables
                      ? tokens.primary
                      : tokens.hairlineBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _showAllTables ? LucideIcons.eye : LucideIcons.plusCircle,
                    size: 15,
                    color: _showAllTables
                        ? tokens.primary
                        : tokens.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Text(
                    'Show All Tables',
                    style: AppTextStyles.caption.copyWith(
                      color: _showAllTables
                          ? tokens.primary
                          : tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReadyAlertsBanner extends StatelessWidget {
  const _ReadyAlertsBanner({
    required this.alerts,
    required this.now,
    required this.onServeReady,
    required this.onDismissAll,
  });

  final List<ReadyPickupAlert> alerts;
  final DateTime now;
  final ValueChanged<ReadyPickupAlert> onServeReady;
  final VoidCallback onDismissAll;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return DecoratedBox(
      key: const ValueKey('waiter_ready_banner'),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.success, width: 1.5),
        boxShadow: tokens.cardShadow(
          elevated: true,
          reducedMotion: PgMotion.reduced(context),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: tokens.success,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.bell,
                    size: 18,
                    color: tokens.onPrimary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'READY TO SERVE (${alerts.length})',
                      style: AppTextStyles.label.copyWith(
                        color: tokens.onPrimary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  PgAsyncIconButton(
                    key: const ValueKey('waiter_dismiss_ready_banner'),
                    tooltip: 'Dismiss banner',
                    showSuccessFeedback: false,
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    onPressed: onDismissAll,
                    icon: Icon(
                      LucideIcons.x,
                      size: 16,
                      color: tokens.onPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final alert in alerts)
                    _ReadyKotChip(
                      alert: alert,
                      now: now,
                      onServeReady: () => onServeReady(alert),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadyKotChip extends StatelessWidget {
  const _ReadyKotChip({
    required this.alert,
    required this.now,
    required this.onServeReady,
  });

  final ReadyPickupAlert alert;
  final DateTime now;
  final VoidCallback onServeReady;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final kot = alert.kot;
    final hasCooking = alert.cookingItems.isNotEmpty;
    final sinceReady = now.difference(alert.readySince);
    final actionLabel = hasCooking
        ? 'Serve Ready (${alert.readyItems.length})'
        : 'Mark Served';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 380;
        final maxCardWidth = constraints.maxWidth < 420
            ? constraints.maxWidth
            : 380.0;
        final infoRow = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs + 2,
              ),
              decoration: BoxDecoration(
                color: tokens.primaryTint,
                borderRadius: AppRadius.controlBorder,
              ),
              child: Text(
                kot.tableCode ?? 'Direct',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        kot.kotNumber,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '• ${PgFormatters.elapsed(sinceReady.isNegative ? Duration.zero : sinceReady)}',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Ready: ${alert.readyItemsSummary}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hasCooking) ...[
                    const SizedBox(height: 2),
                    Text(
                      '⏳ ${alert.cookingItems.length} item${alert.cookingItems.length == 1 ? '' : 's'} still cooking',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: AppSpacing.sm),
              PgButton(
                key: ValueKey('waiter_mark_served_${kot.id}'),
                label: actionLabel,
                variant: PgButtonVariant.secondary,
                compact: true,
                onPressed: onServeReady,
              ),
            ],
          ],
        );

        return Container(
          key: ValueKey('waiter_ready_kot_${kot.id}'),
          constraints: BoxConstraints(
            minWidth: compact ? 0 : 240,
            maxWidth: maxCardWidth,
          ),
          padding: const EdgeInsets.all(AppSpacing.sm + 2),
          decoration: BoxDecoration(
            color: tokens.surfaceHigh,
            borderRadius: AppRadius.controlBorder,
            border: Border.all(
              color: tokens.primary.withValues(alpha: 0.45),
            ),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    infoRow,
                    const SizedBox(height: AppSpacing.sm),
                    PgButton(
                      key: ValueKey('waiter_mark_served_${kot.id}'),
                      label: actionLabel,
                      variant: PgButtonVariant.secondary,
                      compact: true,
                      expand: true,
                      onPressed: onServeReady,
                    ),
                  ],
                )
              : infoRow,
        );
      },
    );
  }
}

class _DraftCartsStrip extends StatelessWidget {
  const _DraftCartsStrip({
    required this.draftSessions,
    required this.now,
    required this.pulseOn,
    required this.canVerifyQr,
    required this.onVerifySession,
  });

  final List<TableSession> draftSessions;
  final DateTime now;
  final bool pulseOn;
  final bool canVerifyQr;
  final ValueChanged<String> onVerifySession;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const ValueKey('waiter_draft_strip'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.secondary, width: 1.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedOpacity(
                opacity: pulseOn ? 1.0 : 0.35,
                duration: const Duration(milliseconds: 450),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: tokens.secondary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Waiting Customer Draft Carts (${draftSessions.length})',
                  style: AppTextStyles.h3.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final session in draftSessions)
                _DraftCartCard(
                  session: session,
                  now: now,
                  canVerifyQr: canVerifyQr,
                  onVerify: () => onVerifySession(session.sessionId),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DraftCartCard extends StatelessWidget {
  const _DraftCartCard({
    required this.session,
    required this.now,
    required this.canVerifyQr,
    required this.onVerify,
  });

  final TableSession session;
  final DateTime now;
  final bool canVerifyQr;
  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final itemCount = session.draftItems.fold<int>(0, (s, i) => s + i.qty);
    final total = PgFormatters.roundMoney(
      session.draftItems.fold<double>(0, (s, i) => s + i.lineSubtotal),
    );
    final waiting = now.difference(session.createdAt);

    return Container(
      constraints: const BoxConstraints(minWidth: 230, maxWidth: 340),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surfaceHigh,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.secondary.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Table ${session.tableCode}',
                style: AppTextStyles.monoMedium.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                PgFormatters.elapsed(waiting),
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.secondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$itemCount item${itemCount == 1 ? '' : 's'} • ${PgFormatters.inr(total, trimZeroDecimals: true)}',
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textSecondary,
            ),
          ),
          if (session.customerNote.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              session.customerNote.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: tokens.primary,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (canVerifyQr)
            PgButton(
              label: 'Verify Cart QR',
              icon: LucideIcons.qrCode,
              variant: PgButtonVariant.primary,
              compact: true,
              expand: true,
              onPressed: onVerify,
            )
          else
            Text(
              'Awaiting authorized staff verification',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textMuted,
              ),
            ),
        ],
      ),
    );
  }
}

class _WaiterTableCard extends StatelessWidget {
  const _WaiterTableCard({
    required this.table,
    required this.session,
    required this.draftSession,
    required this.sessionKots,
    required this.now,
    required this.canVerifyQr,
    required this.canCloseSession,
    required this.canVoidItem,
    required this.onAddItems,
    required this.onVerifyQr,
    required this.onOpenSettlement,
    this.onInspectKots,
    this.onTogglePreBooked,
  });

  final TableModel table;
  final TableSession? session;
  final TableSession? draftSession;
  final List<KotOrder> sessionKots;
  final DateTime now;
  final bool canVerifyQr;
  final bool canCloseSession;
  final bool canVoidItem;
  final ValueChanged<TableSession?> onAddItems;
  final ValueChanged<String?> onVerifyQr;
  final VoidCallback onOpenSettlement;
  final VoidCallback? onInspectKots;
  final VoidCallback? onTogglePreBooked;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final hasActiveSession =
        session != null && session!.status != SessionStatus.draftQr;
    final hasDraftOnly = !hasActiveSession && draftSession != null;

    final topAccent = switch (table.status) {
      TableStatus.activeSession => tokens.tableDiningColor,
      TableStatus.billPrinted => tokens.tableBillingColor,
      TableStatus.draftCart => tokens.tableSeatedColor,
      TableStatus.preBooked => const Color(0xFFAF52DE),
      TableStatus.free =>
        hasActiveSession ? tokens.tableDiningColor : tokens.primary,
    };

    final Widget statusBadge = hasActiveSession
        ? (table.status == TableStatus.billPrinted
              ? const PgBadge(
                  label: 'Bill Printed',
                  tone: PgBadgeTone.info,
                  showDot: true,
                )
              : const PgBadge(
                  label: 'Active Session',
                  tone: PgBadgeTone.brand,
                  showDot: true,
                ))
        : (table.status == TableStatus.preBooked
              ? const PgBadge(
                  label: 'Pre-Booked',
                  tone: PgBadgeTone.warning,
                  icon: LucideIcons.calendarClock,
                )
              : (hasDraftOnly
                    ? const PgBadge(
                        label: 'Draft Cart Waiting',
                        tone: PgBadgeTone.warning,
                        showDot: true,
                      )
                    : const PgBadge(
                        label: 'Free',
                        tone: PgBadgeTone.success,
                        showDot: true,
                      )));

    final newCount =
        sessionKots.where((k) => k.status == KotStatus.newOrder).length;
    final prepCount =
        sessionKots.where((k) => k.status == KotStatus.preparing).length;
    final readyCount =
        sessionKots.where((k) => k.status == KotStatus.ready).length;
    final hasSelfOrder = sessionKots.any(
      (k) => k.source == KotSource.customerSelfOrder,
    );

    final subtotal = PgFormatters.roundMoney(
      sessionKots.fold<double>(
        0,
        (sum, k) =>
            sum +
            k.items.fold<double>(0, (itemSum, i) => itemSum + i.lineSubtotal),
      ),
    );

    final totalTrackedLines = sessionKots.fold<int>(
      0,
      (s, k) => s + k.activeItems.length,
    );
    final servedLines = sessionKots.fold<int>(
      0,
      (s, k) => s + k.servedItemLineCount,
    );
    final readyLines = sessionKots.fold<int>(
      0,
      (s, k) => s + k.readyItemLineCount,
    );
    final unservedLines = totalTrackedLines - servedLines;
    final allItemsServed =
        sessionKots.isNotEmpty && totalTrackedLines > 0 && unservedLines == 0;

    final elapsed = hasActiveSession
        ? now.difference(session!.verifiedAt ?? session!.createdAt)
        : Duration.zero;

    return DecoratedBox(
      key: ValueKey('waiter_table_card_${table.id}'),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(
          color: (readyCount > 0 || readyLines > 0)
              ? tokens.success
              : (hasDraftOnly
                    ? tokens.secondary
                    : (table.status == TableStatus.billPrinted
                          ? tokens.tableBillingColor
                          : tokens.hairlineBorder)),
          width: readyCount > 0 || readyLines > 0 || hasDraftOnly ||
                  table.status == TableStatus.billPrinted
              ? 1.5
              : 1,
        ),
        boxShadow: tokens.cardShadow(
          elevated: readyCount > 0 || readyLines > 0 ||
              table.status == TableStatus.billPrinted,
          reducedMotion: PgMotion.reduced(context),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(height: 3, color: topAccent),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              table.code,
                              style: AppTextStyles.monoLarge.copyWith(
                                color: tokens.textPrimary,
                                fontSize: 20,
                              ),
                            ),
                            Text(
                              '${table.zone} • ${table.capacity} seats',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      statusBadge,
                    ],
                  ),
                  if (hasActiveSession) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.xs + 2,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        PgBadge(
                          label: PgFormatters.elapsed(elapsed),
                          icon: LucideIcons.clock,
                          tone: PgBadgeTone.neutral,
                          monospace: true,
                        ),
                        PgBadge(
                          label:
                              '${sessionKots.length} KOT${sessionKots.length == 1 ? '' : 's'}',
                          tone: PgBadgeTone.neutral,
                          monospace: true,
                        ),
                        if (hasSelfOrder)
                          const PgBadge(
                            label: 'QR Self-Order',
                            icon: LucideIcons.qrCode,
                            tone: PgBadgeTone.warning,
                          ),
                      ],
                    ),
                    if (newCount > 0 || prepCount > 0 || readyCount > 0) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.xs + 2,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (newCount > 0)
                            PgBadge(
                              label: '$newCount NEW',
                              tone: PgBadgeTone.brand,
                              monospace: true,
                            ),
                          if (prepCount > 0)
                            PgBadge(
                              label: '$prepCount PREP',
                              tone: PgBadgeTone.warning,
                              monospace: true,
                            ),
                          if (readyCount > 0)
                            PgBadge(
                              label: '$readyCount READY',
                              tone: PgBadgeTone.success,
                              monospace: true,
                            ),
                        ],
                      ),
                    ],
                    if (totalTrackedLines > 0) ...[
                      const SizedBox(height: AppSpacing.sm),
                      PgBadge(
                        label: allItemsServed
                            ? 'All $totalTrackedLines Served ✓'
                            : '$servedLines/$totalTrackedLines Served • $unservedLines Processing',
                        tone: allItemsServed
                            ? PgBadgeTone.success
                            : PgBadgeTone.warning,
                        monospace: true,
                      ),
                    ],
                    if (readyLines > 0) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primary.withValues(alpha: 0.14),
                          borderRadius: AppRadius.controlBorder,
                          border: Border.all(
                            color: tokens.primary.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          '🔔 $readyLines item${readyLines == 1 ? '' : 's'} ready for pickup!',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Divider(height: 1, color: tokens.hairlineBorder),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Live Subtotal',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                        Text(
                          PgFormatters.inr(subtotal),
                          style: AppTextStyles.monoMedium.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (canCloseSession && allItemsServed)
                      Row(
                        children: [
                          Expanded(
                            child: PgButton(
                              key: ValueKey('waiter_add_items_${table.id}'),
                              label: 'Add Items',
                              icon: LucideIcons.plusCircle,
                              compact: true,
                              onPressed: () => onAddItems(session),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: PgButton(
                              key: ValueKey('waiter_settle_${table.id}'),
                              label: 'Settle / Bill',
                              icon: LucideIcons.receipt,
                              variant: PgButtonVariant.outline,
                              compact: true,
                              onPressed: onOpenSettlement,
                            ),
                          ),
                        ],
                      )
                    else ...[
                      PgButton(
                        key: ValueKey('waiter_add_items_${table.id}'),
                        label: 'Add Items',
                        icon: LucideIcons.plusCircle,
                        compact: true,
                        expand: true,
                        onPressed: () => onAddItems(session),
                      ),
                      if (canCloseSession && !allItemsServed) ...[
                        const SizedBox(height: AppSpacing.xs + 2),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs + 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.secondary.withValues(alpha: 0.14),
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(
                              color: tokens.secondary.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.clock,
                                size: 13,
                                color: tokens.secondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  sessionKots.isEmpty
                                      ? 'Fire & serve KOT items to unlock billing'
                                      : 'Waiting for $unservedLines item${unservedLines == 1 ? '' : 's'} to be served',
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.secondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    if (sessionKots.isNotEmpty && onInspectKots != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      PgButton(
                        key: ValueKey('waiter_view_kots_${table.id}'),
                        label: canVoidItem
                            ? 'Inspect / Void KOTs (${sessionKots.length})'
                            : 'View KOTs (${sessionKots.length})',
                        icon: canVoidItem
                            ? LucideIcons.slidersHorizontal
                            : LucideIcons.clipboardList,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        expand: true,
                        onPressed: onInspectKots,
                      ),
                    ],
                  ] else if (hasDraftOnly) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Customer scanned QR and submitted a draft cart awaiting waiter verification.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (canVerifyQr)
                      PgButton(
                        label: 'Verify Cart QR',
                        icon: LucideIcons.qrCode,
                        expand: true,
                        onPressed: () => onVerifyQr(draftSession!.sessionId),
                      )
                    else
                      Text(
                        'Your account does not have QR verification permission.',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                  ] else ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      table.isPreBooked
                          ? [
                              'Pre-Booked (Live on Web)',
                              if (table.preBookedGuestName.isNotEmpty)
                                table.preBookedGuestName,
                              if (table.preBookedTime.isNotEmpty)
                                table.preBookedTime,
                            ].join(' • ')
                          : 'Ready for walk-in guests or customer QR scan.',
                      style: AppTextStyles.caption.copyWith(
                        color: table.isPreBooked
                            ? const Color(0xFFAF52DE)
                            : tokens.textMuted,
                        fontWeight: table.isPreBooked
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    PgButton(
                      key: ValueKey('waiter_start_order_${table.id}'),
                      label: table.isPreBooked
                          ? 'Seat & Start Order'
                          : 'Start Table Order',
                      icon: LucideIcons.plusCircle,
                      variant: PgButtonVariant.secondary,
                      expand: true,
                      onPressed: () => onAddItems(null),
                    ),
                    if (onTogglePreBooked != null) ...[
                      const SizedBox(height: AppSpacing.xs + 2),
                      PgButton(
                        key: ValueKey('waiter_prebook_${table.id}'),
                        label: table.isPreBooked
                            ? 'Release Pre-Booking'
                            : 'Mark Pre-Booked',
                        icon: table.isPreBooked
                            ? LucideIcons.calendarX2
                            : LucideIcons.calendarClock,
                        variant: PgButtonVariant.outline,
                        compact: true,
                        expand: true,
                        onPressed: onTogglePreBooked,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Active table KOT inspector with `canVoidItem`-guarded item & KOT voiding.
class _TableKotsSheet extends ConsumerStatefulWidget {
  const _TableKotsSheet({
    required this.table,
    required this.sessionId,
  });

  final TableModel table;
  final String sessionId;

  @override
  ConsumerState<_TableKotsSheet> createState() => _TableKotsSheetState();
}

class _TableKotsSheetState extends ConsumerState<_TableKotsSheet> {
  Future<void> _voidLineItem(KotOrder kot, int itemIndex) async {
    final user = ref.read(currentUserProvider);
    if (user == null || !user.permissions.canVoidItem) {
      if (mounted) {
        PgToast.warning(
          context,
          'Voiding items requires "Void Item" permission.',
          dedupeKey: 'perm_void_item',
        );
      }
      return;
    }
    if (itemIndex < 0 || itemIndex >= kot.items.length) return;
    final target = kot.items[itemIndex];
    if (target.isVoided) return;

    final reason = await PgConfirmDialog.showWithReason(
      context,
      title: 'Void ${target.name}?',
      message:
          'This removes ${target.qty}× ${target.name} from ${kot.kotNumber} and records a critical audit log.',
      confirmLabel: 'Void Item',
      hintText: 'Mandatory void reason',
      isDestructive: true,
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    final latest = ref
        .read(kotsProvider)
        .where((k) => k.id == kot.id)
        .firstOrNull;
    if (latest == null || itemIndex >= latest.items.length) return;

    final trimmed = reason.trim();
    final updatedItems = List<OrderLineItem>.from(latest.items);
    updatedItems[itemIndex] = updatedItems[itemIndex].copyWith(
      isVoided: true,
      voidReason: trimmed,
    );
    final allVoided = updatedItems.every((i) => i.isVoided);

    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertKot(
        latest.copyWith(
          items: updatedItems,
          status: allVoided ? KotStatus.voided : latest.status,
        ),
      );
      try {
        await repo.logEvent(
          category: AuditCategory.ordersKot,
          severity: AuditSeverity.critical,
          action: 'ITEM_VOIDED',
          message:
              'Voided ${target.qty}× ${target.name} on ${latest.kotNumber} (Table ${widget.table.code}): $trimmed',
          metadata: {
            'kotId': latest.id,
            'kotNumber': latest.kotNumber,
            'tableId': widget.table.id,
            'tableCode': widget.table.code,
            'menuItemId': target.menuItemId,
            'itemName': target.name,
            'reason': trimmed,
          },
        );
      } on PosActionException {
        // Item already voided.
      }
    } on PosActionException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message);
      }
    }
  }

  Future<void> _voidWholeKot(KotOrder kot) async {
    final user = ref.read(currentUserProvider);
    if (user == null || !user.permissions.canVoidItem) {
      if (mounted) {
        PgToast.warning(
          context,
          'Voiding KOTs requires "Void Item" permission.',
          dedupeKey: 'perm_void_kot',
        );
      }
      return;
    }
    if (kot.status == KotStatus.voided) return;

    final reason = await PgConfirmDialog.showWithReason(
      context,
      title: 'Void ${kot.kotNumber}?',
      message:
          'All line items on ${kot.kotNumber} (Table ${widget.table.code}) will be voided and excluded from the final bill.',
      confirmLabel: 'Void KOT',
      hintText: 'Mandatory void reason',
      isDestructive: true,
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    final trimmed = reason.trim();
    final latest = ref
        .read(kotsProvider)
        .where((k) => k.id == kot.id)
        .firstOrNull;
    if (latest == null) return;

    final voidedItems = latest.items
        .map(
          (i) => i.isVoided
              ? i
              : i.copyWith(isVoided: true, voidReason: trimmed),
        )
        .toList();
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertKot(
        latest.copyWith(status: KotStatus.voided, items: voidedItems),
      );
      try {
        await repo.logEvent(
          category: AuditCategory.ordersKot,
          severity: AuditSeverity.critical,
          action: 'KOT_VOIDED',
          message:
              'Voided ${latest.kotNumber} on Table ${widget.table.code}: $trimmed',
          metadata: {
            'kotId': latest.id,
            'kotNumber': latest.kotNumber,
            'tableId': widget.table.id,
            'tableCode': widget.table.code,
            'reason': trimmed,
          },
        );
      } on PosActionException {
        // KOT already voided.
      }
    } on PosActionException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final currentUser = ref.watch(currentUserProvider);
    final canVoid = currentUser?.permissions.canVoidItem ?? false;
    final session = ref
        .watch(sessionsProvider)
        .where((s) => s.sessionId == widget.sessionId)
        .firstOrNull;
    final allKots = ref.watch(kotsProvider);
    final idSet = session?.kotIds.toSet() ?? const <String>{};
    final tableKots = allKots
        .where(
          (k) =>
              idSet.contains(k.id) ||
              k.sessionId == widget.sessionId ||
              (session != null &&
                  k.sessionId == null &&
                  k.tableId == widget.table.id &&
                  !k.createdAt.isBefore(session.createdAt)),
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    return Material(
      color: tokens.surfaceHigh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Table ${widget.table.code} Orders',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h2.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      Text(
                        canVoid
                            ? 'Tap Void to cancel a mistaken item or KOT (logged)'
                            : 'Live KOT breakdown • Void requires Manager/Admin permission',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                PgAsyncIconButton(
                  tooltip: 'Close',
                  showSuccessFeedback: false,
                  constraints: const BoxConstraints(
                    minWidth: AppSpacing.minTouchTarget,
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x, size: 20),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: tableKots.isEmpty
                ? const PgEmptyState(
                    icon: LucideIcons.clipboardList,
                    title: 'No KOTs Found',
                    message: 'Add items to this table to generate a KOT.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: tableKots.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.md),
                    itemBuilder: (context, idx) {
                      final kot = tableKots[idx];
                      final isVoided = kot.status == KotStatus.voided;
                      final isLocked = ref
                          .watch(appDataProvider)
                          .isKotLockedAfterSettlement(kot);
                      return Container(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: tokens.surfaceDefault,
                          borderRadius: AppRadius.cardBorder,
                          border: Border.all(
                            color: isVoided
                                ? tokens.danger.withValues(alpha: 0.45)
                                : tokens.hairlineBorder,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Wrap(
                                  spacing: AppSpacing.xs + 2,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      kot.kotNumber,
                                      style: AppTextStyles.monoSmall.copyWith(
                                        color: isVoided
                                            ? tokens.danger
                                            : tokens.textPrimary,
                                        fontWeight: FontWeight.w700,
                                        decoration: isVoided
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    PgBadge(
                                      label: kot.status.label,
                                      tone: switch (kot.status) {
                                        KotStatus.newOrder => PgBadgeTone.brand,
                                        KotStatus.preparing =>
                                          PgBadgeTone.warning,
                                        KotStatus.ready => PgBadgeTone.success,
                                        KotStatus.served => PgBadgeTone.neutral,
                                        KotStatus.voided => PgBadgeTone.danger,
                                      },
                                    ),
                                  ],
                                ),
                                if (canVoid && !isVoided && !isLocked)
                                  PgButton(
                                    key: ValueKey('waiter_void_kot_${kot.id}'),
                                    label: 'Void KOT',
                                    icon: LucideIcons.ban,
                                    variant: PgButtonVariant.danger,
                                    compact: true,
                                    onPressed: () {
                                      _voidWholeKot(kot);
                                    },
                                  ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: AppSpacing.sm,
                              ),
                              child: Divider(),
                            ),
                            for (var i = 0; i < kot.items.length; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    PgVegIndicator(
                                      dietaryType: kot.items[i].dietaryType,
                                      size: 12,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${kot.items[i].qty}× ${kot.items[i].name}',
                                            style: AppTextStyles.bodyMedium
                                                .copyWith(
                                                  color: kot.items[i].isVoided
                                                      ? tokens.textMuted
                                                      : tokens.textPrimary,
                                                  decoration:
                                                      kot.items[i].isVoided
                                                      ? TextDecoration
                                                            .lineThrough
                                                      : null,
                                                ),
                                          ),
                                          if (kot.items[i].isVoided &&
                                              kot.items[i].voidReason.isNotEmpty)
                                            Text(
                                              'Voided: ${kot.items[i].voidReason}',
                                              style: AppTextStyles.caption
                                                  .copyWith(
                                                    color: tokens.danger,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Text(
                                      kot.items[i].isVoided
                                          ? 'VOID'
                                          : PgFormatters.inr(
                                              kot.items[i].lineSubtotal,
                                            ),
                                      style: AppTextStyles.monoSmall.copyWith(
                                        color: kot.items[i].isVoided
                                            ? tokens.danger
                                            : tokens.textPrimary,
                                      ),
                                    ),
                                    if (!isVoided && !kot.items[i].isVoided) ...[
                                      const SizedBox(width: AppSpacing.xs),
                                      isLocked
                                          ? Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: tokens.primary
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    AppRadius.pillBorder,
                                                border: Border.all(
                                                  color: tokens.primary
                                                      .withValues(alpha: 0.45),
                                                ),
                                              ),
                                              child: Text(
                                                kot.isItemEffectivelyServed(
                                                  kot.items[i],
                                                )
                                                    ? 'Served ✓ · Locked'
                                                    : 'Locked',
                                                style: AppTextStyles.label
                                                    .copyWith(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: tokens.primary,
                                                    ),
                                              ),
                                            )
                                          : InkWell(
                                              key: ValueKey(
                                                'waiter_serve_item_${kot.id}_$i',
                                              ),
                                              borderRadius:
                                                  AppRadius.pillBorder,
                                              onTap: () => unawaited(() async {
                                                try {
                                                  await ref
                                                      .read(
                                                        appDataProvider
                                                            .notifier,
                                                      )
                                                      .toggleKotItemServed(
                                                        kot.id,
                                                        i,
                                                      );
                                                } on PosActionException catch (
                                                  e
                                                ) {
                                                  if (context.mounted) {
                                                    PgToast.error(
                                                      context,
                                                      e.message,
                                                    );
                                                  }
                                                }
                                              }()),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 5,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: (kot
                                                          .isItemEffectivelyServed(
                                                            kot.items[i],
                                                          )
                                                      ? tokens.primary
                                                      : tokens.primary)
                                                      .withValues(alpha: 0.16),
                                                  borderRadius:
                                                      AppRadius.pillBorder,
                                                  border: Border.all(
                                                    color: (kot
                                                            .isItemEffectivelyServed(
                                                              kot.items[i],
                                                            )
                                                        ? tokens.primary
                                                        : tokens.secondary)
                                                        .withValues(
                                                          alpha: 0.55,
                                                        ),
                                                  ),
                                                ),
                                                child: Text(
                                                  kot.isItemEffectivelyServed(
                                                    kot.items[i],
                                                  )
                                                      ? 'Served ✓'
                                                      : 'Serve',
                                                  style: AppTextStyles.label
                                                      .copyWith(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: kot
                                                                .isItemEffectivelyServed(
                                                                  kot.items[i],
                                                                )
                                                            ? tokens.primary
                                                            : tokens.secondary,
                                                      ),
                                                ),
                                              ),
                                            ),
                                    ],
                                    if (canVoid &&
                                        !isVoided &&
                                        !isLocked &&
                                        !kot.items[i].isVoided) ...[
                                      const SizedBox(width: AppSpacing.xs),
                                      PgAsyncIconButton(
                                        key: ValueKey(
                                          'waiter_void_item_${kot.id}_$i',
                                        ),
                                        tooltip: 'Void line item',
                                        constraints: const BoxConstraints(
                                          minWidth: AppSpacing.minTouchTarget,
                                          minHeight: AppSpacing.minTouchTarget,
                                        ),
                                        onPressed: () {
                                          _voidLineItem(kot, i);
                                        },
                                        icon: Icon(
                                          LucideIcons.ban,
                                          size: 16,
                                          color: tokens.danger,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
