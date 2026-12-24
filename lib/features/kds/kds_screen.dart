import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';
import 'kds_audio_chime.dart';
import 'kds_ticket_card.dart';

/// Source filter options on the Kitchen Display System top bar.
enum KdsSourceFilter {
  all('All'),
  table('Table'),
  customerSelfOrder('Customer Self-Order'),
  takeaway('Takeaway');

  const KdsSourceFilter(this.label);
  final String label;

  bool matches(KotOrder kot) {
    return switch (this) {
      KdsSourceFilter.all => true,
      KdsSourceFilter.table => kot.source == KotSource.table,
      KdsSourceFilter.customerSelfOrder =>
        kot.source == KotSource.customerSelfOrder,
      KdsSourceFilter.takeaway => kot.source == KotSource.takeawayDirectBill,
    };
  }
}

/// PlateGrid Theme 04 Kitchen Display System (KDS).
///
/// Renders 3 side-by-side workflow columns (`NEW`, `PREPARING`, `READY`) on
/// Tablet/Laptop/PC (`>= 600px`) capped at `1540px` max outer width so columns
/// never exceed ~500px, and a segmented 3-tab view on Phone (`< 600px`).
class KdsScreen extends ConsumerStatefulWidget {
  const KdsScreen({super.key, this.chime, this.clock});

  /// Optional injected chime controller (useful for tests or custom audio).
  final KdsAudioChime? chime;

  /// Optional clock override returning current [DateTime] for tests.
  final DateTime Function()? clock;

  @override
  ConsumerState<KdsScreen> createState() => _KdsScreenState();
}

class _KdsScreenState extends ConsumerState<KdsScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  Timer? _tickTimer;
  late final ValueNotifier<DateTime> _nowNotifier;
  KdsSourceFilter _sourceFilter = KdsSourceFilter.all;
  KotStatus _mobileTab = KotStatus.newOrder;
  Set<String> _knownNewKotIds = <String>{};

  KdsAudioChime get _chime => widget.chime ?? ref.read(kdsAudioChimeProvider);
  DateTime _readClock() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _nowNotifier = ValueNotifier<DateTime>(_readClock());
    _knownNewKotIds = ref
        .read(kotsProvider)
        .where((k) => k.status == KotStatus.newOrder)
        .map((k) => k.id)
        .toSet();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _nowNotifier.value = _readClock();
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _nowNotifier.dispose();
    super.dispose();
  }

  void _handleKotsChanged(List<KotOrder>? previous, List<KotOrder> next) {
    final nextNewIds = next
        .where((k) => k.status == KotStatus.newOrder)
        .map((k) => k.id)
        .toSet();
    final newlyArrived = nextNewIds.difference(_knownNewKotIds);
    _knownNewKotIds = nextNewIds;
    if (newlyArrived.isNotEmpty) {
      unawaited(_chime.playNewKotAlert());
    }
  }

  bool _canAccessKds(UserAccount? user) {
    if (user == null) return false;
    return user.role == UserRole.admin ||
        user.role == UserRole.manager ||
        user.role == UserRole.kitchen;
  }

  Future<void> _toggleItemDone(KotOrder kot, int itemIndex) async {
    if (!_canAccessKds(ref.read(currentUserProvider))) return;
    final latest = ref
        .read(kotsProvider)
        .where((k) => k.id == kot.id)
        .firstOrNull;
    if (latest == null || itemIndex < 0 || itemIndex >= latest.items.length) {
      return;
    }
    final targetItem = latest.items[itemIndex];
    if (targetItem.isVoided) return;
    final wasReady = latest.isItemEffectivelyReadyForPickup(targetItem);
    try {
      await ref
          .read(appDataProvider.notifier)
          .toggleKotItemReady(latest.id, itemIndex);
      if (mounted && !wasReady) {
        PgToast.info(
          context,
          '🔔 ${targetItem.name} marked Ready${latest.tableCode != null ? ' for Table ${latest.tableCode}' : ''} (Waiter notified)',
          dedupeKey: 'kds_ready_${latest.id}_$itemIndex',
        );
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  Future<void> _runSafeUndo(KotOrder kot, Future<void> Function() action) async {
    final current = ref
        .read(kotsProvider)
        .where((k) => k.id == kot.id)
        .firstOrNull;
    if (current != null &&
        ref.read(appDataProvider).isKotLockedAfterSettlement(current)) {
      if (mounted) {
        PgToast.warning(
          context,
          'Cannot undo — bill is settled and table is free.',
          dedupeKey: 'kds_undo_locked',
        );
      }
      return;
    }
    try {
      await action();
    } on LanMutationException catch (e) {
      if (mounted) {
        PgToast.warning(
          context,
          e.message,
          dedupeKey: 'kds_undo_locked',
        );
      }
    }
  }

  Future<void> _toggleItemServed(KotOrder kot, int itemIndex) async {
    if (!_canAccessKds(ref.read(currentUserProvider))) return;
    final latest = ref
        .read(kotsProvider)
        .where((k) => k.id == kot.id)
        .firstOrNull;
    if (latest == null || itemIndex < 0 || itemIndex >= latest.items.length) {
      return;
    }
    final targetItem = latest.items[itemIndex];
    if (targetItem.isVoided) return;
    final wasServed = latest.isItemEffectivelyServed(targetItem);
    try {
      await ref
          .read(appDataProvider.notifier)
          .toggleKotItemServed(latest.id, itemIndex);
      if (!mounted) return;
      final refreshed = ref
          .read(kotsProvider)
          .where((k) => k.id == latest.id)
          .firstOrNull;
      final kotBecameServed =
          !wasServed && refreshed?.status == KotStatus.served;
      final isLockedNow =
          refreshed != null &&
          ref.read(appDataProvider).isKotLockedAfterSettlement(refreshed);
      PgToast.info(
        context,
        wasServed
            ? '${targetItem.name} returned to Processing'
            : (kotBecameServed
                  ? 'All items on ${latest.kotNumber} marked Served'
                  : 'Marked ${targetItem.name} as Served (others still processing)'),
        dedupeKey: 'kds_serve_${latest.id}_$itemIndex',
        actionLabel: isLockedNow ? null : 'Undo',
        onAction: isLockedNow
            ? null
            : () {
                unawaited(
                  _runSafeUndo(
                    latest,
                    () => ref
                        .read(appDataProvider.notifier)
                        .toggleKotItemServed(latest.id, itemIndex),
                  ),
                );
              },
      );
    } on LanMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  Future<void> _changeStatus(KotOrder kot, KotStatus nextStatus) async {
    if (!_canAccessKds(ref.read(currentUserProvider))) return;
    final previousStatus = kot.status;
    try {
      await ref
          .read(appDataProvider.notifier)
          .updateKotStatus(kot.id, nextStatus);
      if (mounted &&
          (nextStatus == KotStatus.ready || nextStatus == KotStatus.served)) {
        final refreshed = ref
            .read(kotsProvider)
            .where((k) => k.id == kot.id)
            .firstOrNull;
        final isLockedNow =
            refreshed != null &&
            ref.read(appDataProvider).isKotLockedAfterSettlement(refreshed);
        PgToast.info(
          context,
          '${kot.kotNumber} marked ${nextStatus.label}',
          dedupeKey: 'kds_bump_${kot.id}',
          actionLabel: isLockedNow ? null : 'Undo',
          onAction: isLockedNow
              ? null
              : () {
                  unawaited(
                    _runSafeUndo(
                      kot,
                      () => ref
                          .read(appDataProvider.notifier)
                          .updateKotStatus(kot.id, previousStatus),
                    ),
                  );
                },
        );
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  Future<void> _voidKot(BuildContext dialogContext, KotOrder kot) async {
    final user = ref.read(currentUserProvider);
    if (user == null || !user.permissions.canVoidItem) return;

    final reason = await PgConfirmDialog.showWithReason(
      dialogContext,
      title: 'Void ${kot.kotNumber}?',
      message:
          'All items on this ticket will be marked voided and logged in the audit trail.',
      confirmLabel: 'Void KOT',
      isDestructive: true,
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    final now = DateTime.now().toUtc();
    final voidedItems = kot.items
        .map(
          (i) => i.isVoided
              ? i
              : i.copyWith(isVoided: true, voidReason: reason.trim()),
        )
        .toList();
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertKot(
        kot.copyWith(
          status: KotStatus.voided,
          items: voidedItems,
          updatedAt: now,
        ),
      );
      try {
        await repo.logEvent(
          category: AuditCategory.ordersKot,
          severity: AuditSeverity.critical,
          action: 'KOT_VOIDED',
          message: 'Voided ${kot.kotNumber}: ${reason.trim()}',
          metadata: {
            'kotId': kot.id,
            'kotNumber': kot.kotNumber,
            'tableCode': kot.tableCode,
            'reason': reason.trim(),
          },
        );
      } on LanMutationException {
        // KOT already voided on Host.
      }
    } on LanMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  List<KotOrder> _sortQueue(List<KotOrder> items) {
    final sorted = List<KotOrder>.from(items);
    sorted.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return sorted;
  }

  List<KotOrder> _sortHistory(List<KotOrder> items) {
    final sorted = List<KotOrder>.from(items);
    sorted.sort((a, b) {
      final aTime = a.servedAt ?? a.updatedAt;
      final bTime = b.servedAt ?? b.updatedAt;
      return bTime.compareTo(aTime);
    });
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<KotOrder>>(kotsProvider, _handleKotsChanged);

    final appState = ref.watch(appDataProvider);
    final allKots = appState.kots;
    final lanStatus = appState.lanStatus;
    final currentUser = appState.currentUser;
    if (!_canAccessKds(currentUser)) {
      final tokens = context.pgTokens;
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: const PgEmptyState(
          icon: LucideIcons.shieldAlert,
          title: 'Kitchen Display Restricted',
          message:
              'Only Kitchen Staff, Managers, and Admins can operate the Kitchen Display System.',
        ),
      );
    }

    final canVoid = currentUser!.permissions.canVoidItem;
    final chime = _chime;

    final filtered = allKots.where(_sourceFilter.matches).toList();
    final newKots = _sortQueue(
      filtered.where((k) => k.status == KotStatus.newOrder).toList(),
    );
    final preparingKots = _sortQueue(
      filtered.where((k) => k.status == KotStatus.preparing).toList(),
    );
    final readyKots = _sortQueue(
      filtered.where((k) => k.status == KotStatus.ready).toList(),
    );
    final historyKots = _sortHistory(
      allKots
          .where(
            (k) => k.status == KotStatus.served || k.status == KotStatus.voided,
          )
          .toList(),
    );

    final tokens = context.pgTokens;
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: tokens.canvas,
      endDrawer: _KdsHistoryDrawer(
        historyKots: historyKots,
        now: _nowNotifier.value,
        isSettledLocked: appState.isKotLockedAfterSettlement,
        onToggleItemServed: _toggleItemServed,
        onRecallToReady: (kot) => _changeStatus(kot, KotStatus.ready),
      ),
      body: SafeArea(
        child: Column(
          children: [
            _KdsTopBar(
              newCount: newKots.length,
              preparingCount: preparingKots.length,
              readyCount: readyKots.length,
              historyCount: historyKots.length,
              sourceFilter: _sourceFilter,
              onSourceFilterChanged: (filter) =>
                  setState(() => _sourceFilter = filter),
              chime: chime,
              lanStatus: lanStatus,
              nowListenable: _nowNotifier,
              onOpenHistory: () => _scaffoldKey.currentState?.openEndDrawer(),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (layoutContext, constraints) {
                  final isCompact =
                      constraints.maxWidth < PgBreakpoints.tabletMin;
                  if (isCompact) {
                    return _buildPhoneBody(
                      layoutContext,
                      tokens: tokens,
                      newKots: newKots,
                      preparingKots: preparingKots,
                      readyKots: readyKots,
                      canVoid: canVoid,
                      isSettledLocked: appState.isKotLockedAfterSettlement,
                    );
                  }
                  return _buildColumnsBody(
                    layoutContext,
                    availableWidth: constraints.maxWidth,
                    newKots: newKots,
                    preparingKots: preparingKots,
                    readyKots: readyKots,
                    canVoid: canVoid,
                    isSettledLocked: appState.isKotLockedAfterSettlement,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildColumnsBody(
    BuildContext dialogContext, {
    required double availableWidth,
    required List<KotOrder> newKots,
    required List<KotOrder> preparingKots,
    required List<KotOrder> readyKots,
    required bool canVoid,
    required bool Function(KotOrder) isSettledLocked,
  }) {
    final outerPad = availableWidth < 760 ? AppSpacing.sm : AppSpacing.md;
    final colGap = availableWidth < 760 ? AppSpacing.sm : AppSpacing.md;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1540),
        child: Padding(
          padding: EdgeInsets.all(outerPad),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _KdsColumn(
                  title: 'NEW',
                  status: KotStatus.newOrder,
                  kots: newKots,
                  nowListenable: _nowNotifier,
                  canVoid: canVoid,
                  isSettledLocked: isSettledLocked,
                  emptyMessage: 'No new tickets waiting.',
                  onToggleItemDone: _toggleItemDone,
                  onToggleItemServed: _toggleItemServed,
                  onChangeStatus: _changeStatus,
                  onVoidKot: (kot) => _voidKot(dialogContext, kot),
                ),
              ),
              SizedBox(width: colGap),
              Expanded(
                child: _KdsColumn(
                  title: 'PREPARING',
                  status: KotStatus.preparing,
                  kots: preparingKots,
                  nowListenable: _nowNotifier,
                  canVoid: canVoid,
                  isSettledLocked: isSettledLocked,
                  emptyMessage: 'Nothing currently on the flame.',
                  onToggleItemDone: _toggleItemDone,
                  onToggleItemServed: _toggleItemServed,
                  onChangeStatus: _changeStatus,
                  onVoidKot: (kot) => _voidKot(dialogContext, kot),
                ),
              ),
              SizedBox(width: colGap),
              Expanded(
                child: _KdsColumn(
                  title: 'READY',
                  status: KotStatus.ready,
                  kots: readyKots,
                  nowListenable: _nowNotifier,
                  canVoid: canVoid,
                  isSettledLocked: isSettledLocked,
                  emptyMessage: 'No tickets waiting for pickup.',
                  onToggleItemDone: _toggleItemDone,
                  onToggleItemServed: _toggleItemServed,
                  onChangeStatus: _changeStatus,
                  onVoidKot: (kot) => _voidKot(dialogContext, kot),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneBody(
    BuildContext dialogContext, {
    required PgDesignTokens tokens,
    required List<KotOrder> newKots,
    required List<KotOrder> preparingKots,
    required List<KotOrder> readyKots,
    required bool canVoid,
    required bool Function(KotOrder) isSettledLocked,
  }) {
    final activeList = switch (_mobileTab) {
      KotStatus.newOrder => newKots,
      KotStatus.preparing => preparingKots,
      KotStatus.ready => readyKots,
      _ => newKots,
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              color: tokens.surfaceDefault,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Row(
              children: [
                _MobileSegmentTab(
                  key: const ValueKey('kds_tab_new'),
                  label: 'NEW',
                  count: newKots.length,
                  accent: kdsStatusAccentFor(KotStatus.newOrder, tokens: tokens),
                  selected: _mobileTab == KotStatus.newOrder,
                  onTap: () => setState(() => _mobileTab = KotStatus.newOrder),
                ),
                const SizedBox(width: AppSpacing.xs),
                _MobileSegmentTab(
                  key: const ValueKey('kds_tab_preparing'),
                  label: 'PREP',
                  count: preparingKots.length,
                  accent: kdsStatusAccentFor(
                    KotStatus.preparing,
                    tokens: tokens,
                  ),
                  selected: _mobileTab == KotStatus.preparing,
                  onTap: () => setState(() => _mobileTab = KotStatus.preparing),
                ),
                const SizedBox(width: AppSpacing.xs),
                _MobileSegmentTab(
                  key: const ValueKey('kds_tab_ready'),
                  label: 'READY',
                  count: readyKots.length,
                  accent: kdsStatusAccentFor(KotStatus.ready, tokens: tokens),
                  selected: _mobileTab == KotStatus.ready,
                  onTap: () => setState(() => _mobileTab = KotStatus.ready),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: activeList.isEmpty
              ? PgEmptyState(
                  icon: LucideIcons.chefHat,
                  title: 'No ${_mobileTab.label} Tickets',
                  message: 'Tickets matching the active filter appear here.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.xs,
                    AppSpacing.md,
                    AppSpacing.xl,
                  ),
                  itemCount: activeList.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (context, index) {
                    final kot = activeList[index];
                    return PgFadeSlideIn(
                      key: ValueKey('kds_phone_fade_${kot.id}'),
                      index: index,
                      beginOffset: const Offset(0, 10),
                      child: KdsTicketCard(
                        kot: kot,
                        now: _nowNotifier.value,
                        nowListenable: _nowNotifier,
                        canVoid: canVoid,
                        isSettledLocked: isSettledLocked(kot),
                        onToggleItemDone: (itemIdx) =>
                            _toggleItemDone(kot, itemIdx),
                        onToggleItemServed: (itemIdx) =>
                            _toggleItemServed(kot, itemIdx),
                        onChangeStatus: (status) => _changeStatus(kot, status),
                        onVoidKot: () => _voidKot(dialogContext, kot),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _KdsTopBar extends StatelessWidget {
  const _KdsTopBar({
    required this.newCount,
    required this.preparingCount,
    required this.readyCount,
    required this.historyCount,
    required this.sourceFilter,
    required this.onSourceFilterChanged,
    required this.chime,
    required this.lanStatus,
    required this.nowListenable,
    required this.onOpenHistory,
  });

  final int newCount;
  final int preparingCount;
  final int readyCount;
  final int historyCount;
  final KdsSourceFilter sourceFilter;
  final ValueChanged<KdsSourceFilter> onSourceFilterChanged;
  final KdsAudioChime chime;
  final LanStatus lanStatus;
  final ValueListenable<DateTime> nowListenable;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);
    final lanDotColor = lanStatus.isOnline
        ? tokens.lanSyncColor
        : (lanStatus.mode == AppMode.offline
              ? tokens.amberWarn
              : tokens.dangerRed);
    final lanLabel = lanStatus.isOnline
        ? 'LAN Online'
        : (lanStatus.mode == AppMode.offline ? 'Standalone' : 'LAN Offline');

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1540),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm + 2,
              AppSpacing.md,
              AppSpacing.sm + 2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: tokens.electricApricot.withValues(
                              alpha: 0.16,
                            ),
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(
                              color: tokens.electricApricot.withValues(
                                alpha: 0.48,
                              ),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            LucideIcons.chefHat,
                            size: 18,
                            color: tokens.electricApricot,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm + 2),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Kitchen Display',
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.h2.copyWith(
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: lanDotColor,
                                      shape: BoxShape.circle,
                                      boxShadow: lanStatus.isOnline
                                          ? tokens.glowShadow(
                                              lanDotColor,
                                              intensity: 0.65,
                                              reducedMotion: reducedMotion,
                                            )
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs + 2),
                                  Text(
                                    lanLabel,
                                    style: AppTextStyles.caption.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.xs + 2,
                      runSpacing: AppSpacing.xs,
                      children: [
                        _CountPill(
                          label: 'NEW',
                          count: newCount,
                          color: kdsStatusAccentFor(
                            KotStatus.newOrder,
                            tokens: tokens,
                          ),
                        ),
                        _CountPill(
                          label: 'PREP',
                          count: preparingCount,
                          color: kdsStatusAccentFor(
                            KotStatus.preparing,
                            tokens: tokens,
                          ),
                        ),
                        _CountPill(
                          label: 'READY',
                          count: readyCount,
                          color: kdsStatusAccentFor(
                            KotStatus.ready,
                            tokens: tokens,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm + 2,
                            vertical: AppSpacing.xs + 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceLowest,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: RepaintBoundary(
                            child: ValueListenableBuilder<DateTime>(
                              valueListenable: nowListenable,
                              builder: (context, currentNow, _) {
                                return Text(
                                  PgFormatters.time24(currentNow),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        ListenableBuilder(
                          listenable: chime,
                          builder: (context, _) => Tooltip(
                            message: chime.isMuted
                                ? 'Unmute chime'
                                : 'Mute chime',
                            child: _TopBarIconButton(
                              key: const ValueKey('kds_mute_toggle'),
                              icon: chime.isMuted
                                  ? LucideIcons.volumeX
                                  : LucideIcons.volume2,
                              color: chime.isMuted
                                  ? tokens.amberWarn
                                  : tokens.neonCyan,
                              onPressed: chime.toggleMute,
                            ),
                          ),
                        ),
                        Tooltip(
                          message: 'Served & voided history ($historyCount)',
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              _TopBarIconButton(
                                key: const ValueKey('kds_history_toggle'),
                                icon: LucideIcons.history,
                                color: tokens.textPrimary,
                                onPressed: onOpenHistory,
                              ),
                              if (historyCount > 0)
                                Positioned(
                                  right: 4,
                                  top: 4,
                                  child: IgnorePointer(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.electricApricot,
                                        borderRadius: AppRadius.pillBorder,
                                      ),
                                      child: Text(
                                        historyCount > 99
                                            ? '99+'
                                            : '$historyCount',
                                        style: AppTextStyles.monoSmall.copyWith(
                                          fontSize: 9,
                                          color: AppColors.carbonInk,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final filter in KdsSourceFilter.values) ...[
                        _SourceFilterChip(
                          key: ValueKey('kds_filter_${filter.name}'),
                          label: filter.label,
                          selected: sourceFilter == filter,
                          highlightAccent:
                              filter == KdsSourceFilter.customerSelfOrder,
                          onTap: () => onSourceFilterChanged(filter),
                        ),
                        const SizedBox(width: AppSpacing.sm),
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

class _TopBarIconButton extends StatelessWidget {
  const _TopBarIconButton({
    super.key,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: tokens.surfaceDefault,
      borderRadius: AppRadius.controlBorder,
      child: InkWell(
        onTap: onPressed,
        borderRadius: AppRadius.controlBorder,
        child: Container(
          width: AppSpacing.minTouchTarget,
          height: AppSpacing.minTouchTarget,
          decoration: BoxDecoration(
            borderRadius: AppRadius.controlBorder,
            border: Border.all(color: tokens.hairlineBorder),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            '$label ',
            style: AppTextStyles.label.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '$count',
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceFilterChip extends StatelessWidget {
  const _SourceFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.highlightAccent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool highlightAccent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final activeColor = highlightAccent
        ? tokens.electricApricot
        : tokens.neonCyan;
    return Material(
      color: selected
          ? activeColor.withValues(alpha: 0.18)
          : tokens.surfaceDefault,
      borderRadius: AppRadius.pillBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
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
              color: selected ? activeColor : tokens.hairlineBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: selected ? activeColor : tokens.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _KdsColumn extends StatelessWidget {
  const _KdsColumn({
    required this.title,
    required this.status,
    required this.kots,
    required this.nowListenable,
    required this.canVoid,
    required this.isSettledLocked,
    required this.emptyMessage,
    required this.onToggleItemDone,
    required this.onToggleItemServed,
    required this.onChangeStatus,
    required this.onVoidKot,
  });

  final String title;
  final KotStatus status;
  final List<KotOrder> kots;
  final ValueListenable<DateTime> nowListenable;
  final bool canVoid;
  final bool Function(KotOrder) isSettledLocked;
  final String emptyMessage;
  final void Function(KotOrder kot, int itemIndex) onToggleItemDone;
  final void Function(KotOrder kot, int itemIndex) onToggleItemServed;
  final void Function(KotOrder kot, KotStatus nextStatus) onChangeStatus;
  final void Function(KotOrder kot) onVoidKot;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final accent = kdsStatusAccentFor(status, tokens: tokens);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(height: 3, color: accent),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + 2,
              ),
              decoration: BoxDecoration(
                color: tokens.surfaceDefault,
                border: Border(
                  bottom: BorderSide(color: tokens.hairlineBorder),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Text(
                      '${kots.length}',
                      style: AppTextStyles.monoSmall.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: kots.isEmpty
                  ? PgEmptyState(
                      icon: LucideIcons.checkCheck,
                      title: 'All Clear',
                      message: emptyMessage,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: kots.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, index) {
                        final kot = kots[index];
                        return PgFadeSlideIn(
                          key: ValueKey('kds_col_fade_${kot.id}'),
                          index: index,
                          beginOffset: const Offset(0, 10),
                          child: AnimatedSize(
                            duration: PgMotion.duration(context, PgMotion.medium),
                            curve: PgMotion.emphasizedDecelerate,
                            child: KdsTicketCard(
                              kot: kot,
                              now: nowListenable.value,
                              nowListenable: nowListenable,
                              canVoid: canVoid,
                              isSettledLocked: isSettledLocked(kot),
                              onToggleItemDone: (itemIdx) =>
                                  onToggleItemDone(kot, itemIdx),
                              onToggleItemServed: (itemIdx) =>
                                  onToggleItemServed(kot, itemIdx),
                              onChangeStatus: (next) =>
                                  onChangeStatus(kot, next),
                              onVoidKot: () => onVoidKot(kot),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileSegmentTab extends StatelessWidget {
  const _MobileSegmentTab({
    super.key,
    required this.label,
    required this.count,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Expanded(
      child: Material(
        color: selected
            ? accent.withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: AppRadius.controlBorder,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.controlBorder,
          child: Container(
            height: AppSpacing.minTouchTarget,
            decoration: BoxDecoration(
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: selected ? accent : Colors.transparent,
                width: 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.label.copyWith(
                      color: selected ? accent : tokens.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? accent : tokens.surfaceHigh,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    '$count',
                    style: AppTextStyles.monoSmall.copyWith(
                      fontSize: 10,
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
      ),
    );
  }
}

class _KdsHistoryDrawer extends StatelessWidget {
  const _KdsHistoryDrawer({
    required this.historyKots,
    required this.now,
    required this.isSettledLocked,
    required this.onToggleItemServed,
    required this.onRecallToReady,
  });

  final List<KotOrder> historyKots;
  final DateTime now;
  final bool Function(KotOrder) isSettledLocked;
  final void Function(KotOrder kot, int itemIndex) onToggleItemServed;
  final ValueChanged<KotOrder> onRecallToReady;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final drawerWidth = math.min(
      340.0,
      MediaQuery.sizeOf(context).width * 0.88,
    );
    return Drawer(
      backgroundColor: tokens.canvas,
      width: drawerWidth,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: BoxDecoration(
                color: tokens.surfaceLow,
                border: Border(
                  bottom: BorderSide(color: tokens.hairlineBorder),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.history,
                    size: 18,
                    color: tokens.electricApricot,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Served & Voided History',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close history',
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      LucideIcons.x,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: historyKots.isEmpty
                  ? const PgEmptyState(
                      icon: LucideIcons.clock,
                      title: 'No Completed Tickets',
                      message: 'Served and voided KOTs will appear here.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: historyKots.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, index) {
                        final kot = historyKots[index];
                        return KdsTicketCard(
                          kot: kot,
                          now: now,
                          isSettledLocked: isSettledLocked(kot),
                          onToggleItemDone: (_) {},
                          onToggleItemServed: (itemIdx) =>
                              onToggleItemServed(kot, itemIdx),
                          onChangeStatus: (status) {
                            if (status == KotStatus.ready) {
                              onRecallToReady(kot);
                              Navigator.of(context).pop();
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
