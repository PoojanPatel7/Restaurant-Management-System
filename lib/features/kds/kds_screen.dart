import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/widgets/widgets.dart';
import 'kds_audio_chime.dart';
import 'kds_ticket_card.dart';
import 'widgets/kds_header_bar.dart';
import 'widgets/kds_history_sheet.dart';
import 'widgets/kds_station_metrics_bar.dart';

/// PlateGrid Dual-Mode Kitchen Display System (KDS).
///
/// Orchestrates live KOT ticket streams, isolated 60/120 FPS elapsed timers,
/// dynamic station/channel tabs, status spotlights, audio chime alerts,
/// Recall/History workflows, Fullscreen Kitchen Focus Mode, and anti-double-bump
/// guarded ticket transitions.
class KdsScreen extends ConsumerStatefulWidget {
  const KdsScreen({
    super.key,
    this.chime,
    this.clock,
    this.overdueThreshold = kdsOverdueThreshold,
  });

  /// Optional injected chime controller (useful for tests or custom audio).
  final KdsAudioChime? chime;

  /// Optional clock override returning current [DateTime] for tests.
  final DateTime Function()? clock;

  /// Elapsed duration after which active KOTs escalate to Crimson Overdue.
  final Duration overdueThreshold;

  @override
  ConsumerState<KdsScreen> createState() => _KdsScreenState();
}

class _KdsScreenState extends ConsumerState<KdsScreen> {
  Timer? _tickTimer;
  late final ValueNotifier<DateTime> _nowNotifier;
  String _selectedStationTabId = 'all';
  KdsStatusSpotlight? _selectedSpotlight;
  final Set<String> _knownNewKotIds = <String>{};
  final Set<String> _newlyArrivedKotIds = <String>{};
  final Map<String, KotOrder> _exitingKots = <String, KotOrder>{};
  final List<({String kotId, KotStatus previousStatus})> _recallStack = [];

  KdsAudioChime get _chime => widget.chime ?? ref.read(kdsAudioChimeProvider);
  DateTime _readClock() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _nowNotifier = ValueNotifier<DateTime>(_readClock());
    _knownNewKotIds
      ..clear()
      ..addAll(
        ref
            .read(kotsProvider)
            .where((k) => k.status == KotStatus.newOrder)
            .map((k) => k.id),
      );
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
    _knownNewKotIds
      ..clear()
      ..addAll(nextNewIds);
    if (newlyArrived.isNotEmpty) {
      if (mounted) {
        setState(() {
          _newlyArrivedKotIds.addAll(newlyArrived);
        });
      }
      unawaited(_chime.playNewKotAlert());
    }
  }

  bool _canAccessKds(UserAccount? user) {
    if (user == null) return false;
    return user.role == UserRole.admin ||
        user.role == UserRole.manager ||
        user.role == UserRole.kitchen;
  }

  bool _isTextInputFocused() {
    final primary = FocusManager.instance.primaryFocus;
    final ctx = primary?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _isScreenActiveRoute() {
    return ModalRoute.of(context)?.isCurrent ?? true;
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
    } on SyncMutationException catch (e) {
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
    } on SyncMutationException catch (e) {
      if (mounted) {
        PgToast.warning(context, e.message, dedupeKey: 'kds_undo_locked');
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
    } on SyncMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  Future<void> _changeStatus(
    KotOrder kot,
    KotStatus nextStatus, {
    bool isRecall = false,
  }) async {
    if (!_canAccessKds(ref.read(currentUserProvider))) return;
    final previousStatus = kot.status;
    final tablesById = {for (final t in ref.read(tablesProvider)) t.id: t};
    final ticketLabel = kdsTicketTitle(
      kot,
      table: kot.tableId != null ? tablesById[kot.tableId] : null,
    );

    try {
      await ref
          .read(appDataProvider.notifier)
          .updateKotStatus(kot.id, nextStatus);
      if (!mounted) return;

      _newlyArrivedKotIds.remove(kot.id);

      if (nextStatus == KotStatus.served) {
        final shouldAnimateExit =
            !PgMotion.isTestEnvironment && !PgMotion.reduced(context);
        if (shouldAnimateExit) {
          setState(() {
            _exitingKots[kot.id] = kot.copyWith(status: KotStatus.served);
          });
          unawaited(
            Future<void>.delayed(const Duration(milliseconds: 260), () {
              if (!mounted) return;
              setState(() {
                _exitingKots.remove(kot.id);
              });
            }),
          );
        }

        setState(() {
          _recallStack.removeWhere((e) => e.kotId == kot.id);
          _recallStack.add((kotId: kot.id, previousStatus: previousStatus));
        });
        final refreshed = ref
            .read(kotsProvider)
            .where((k) => k.id == kot.id)
            .firstOrNull;
        final isLockedNow =
            refreshed != null &&
            ref.read(appDataProvider).isKotLockedAfterSettlement(refreshed);
        PgToast.info(
          context,
          '$ticketLabel bumped & dispatched',
          dedupeKey: 'kds_bump_${kot.id}',
          actionLabel: isLockedNow ? null : 'Undo',
          onAction: isLockedNow
              ? null
              : () => unawaited(
                  _runSafeUndo(
                    kot,
                    () => _recallKot(kot.id, restoreStatus: previousStatus),
                  ),
                ),
        );
      } else if (nextStatus == KotStatus.ready && !isRecall) {
        PgToast.info(
          context,
          '$ticketLabel marked Ready',
          dedupeKey: 'kds_ready_${kot.id}',
          actionLabel: 'Undo',
          onAction: () {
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
    } on SyncMutationException catch (e) {
      if (mounted) {
        setState(() {
          _exitingKots.remove(kot.id);
        });
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  Future<void> _recallKot(
    String kotId, {
    KotStatus restoreStatus = KotStatus.ready,
  }) async {
    if (!_canAccessKds(ref.read(currentUserProvider))) return;
    final kot = ref
        .read(kotsProvider)
        .where((k) => k.id == kotId)
        .firstOrNull;
    if (kot == null) return;
    if (ref.read(appDataProvider).isKotLockedAfterSettlement(kot)) {
      if (mounted) {
        PgToast.warning(
          context,
          'Cannot recall — bill is settled and table is free.',
          dedupeKey: 'kds_undo_locked',
        );
      }
      return;
    }
    final tablesById = {for (final t in ref.read(tablesProvider)) t.id: t};
    final ticketLabel = kdsTicketTitle(
      kot,
      table: kot.tableId != null ? tablesById[kot.tableId] : null,
    );
    try {
      await ref
          .read(appDataProvider.notifier)
          .updateKotStatus(kotId, restoreStatus);
      if (!mounted) return;
      setState(() {
        _recallStack.removeWhere((e) => e.kotId == kotId);
        _exitingKots.remove(kotId);
      });
      PgToast.info(
        context,
        'Recalled $ticketLabel',
        dedupeKey: 'kds_recall_$kotId',
      );
    } on SyncMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  Future<void> _recallLast(List<KotOrder> historyKots) async {
    final appState = ref.read(appDataProvider);
    final allKotsById = {for (final k in appState.kots) k.id: k};
    while (_recallStack.isNotEmpty) {
      final entry = _recallStack.last;
      final candidate = allKotsById[entry.kotId];
      if (candidate != null &&
          candidate.status == KotStatus.served &&
          !appState.isKotLockedAfterSettlement(candidate)) {
        await _recallKot(entry.kotId, restoreStatus: entry.previousStatus);
        return;
      }
      _recallStack.removeLast();
    }

    final latestServed = historyKots
        .where(
          (k) =>
              k.status == KotStatus.served &&
              !appState.isKotLockedAfterSettlement(k),
        )
        .firstOrNull;
    if (latestServed != null) {
      await _recallKot(latestServed.id, restoreStatus: KotStatus.ready);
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
      } on SyncMutationException {
        // KOT already voided on Host.
      }
    } on SyncMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message, dedupeKey: 'kds_lan_error');
      }
    }
  }

  void _toggleFullscreen([bool? target]) {
    final current = ref.read(kdsFullscreenProvider);
    final next = target ?? !current;
    if (current != next) {
      ref.read(kdsFullscreenProvider.notifier).state = next;
    }
  }

  List<KdsStationTab> _buildStationTabs(
    List<KotOrder> activeKots,
    Map<String, String> itemCategoryById,
    List<MenuCategory> categories,
  ) {
    final tabs = <KdsStationTab>[
      KdsStationTab(
        id: 'all',
        label: 'All Stations',
        count: activeKots.length,
      ),
    ];

    final dineInCount = activeKots
        .where((k) => k.source == KotSource.table)
        .length;
    if (dineInCount > 0) {
      tabs.add(
        KdsStationTab(id: 'channel_table', label: 'Dine-In', count: dineInCount),
      );
    }

    final qrCount = activeKots
        .where((k) => k.source == KotSource.customerSelfOrder)
        .length;
    if (qrCount > 0) {
      tabs.add(
        KdsStationTab(id: 'channel_qr', label: 'Table QR', count: qrCount),
      );
    }

    final takeawayCount = activeKots
        .where((k) => k.source == KotSource.takeawayDirectBill)
        .length;
    if (takeawayCount > 0) {
      tabs.add(
        KdsStationTab(
          id: 'channel_takeaway',
          label: 'Takeaway / Direct',
          count: takeawayCount,
        ),
      );
    }

    final categoryCounts = <String, int>{};
    for (final kot in activeKots) {
      final catsInKot = <String>{};
      for (final item in kot.items) {
        if (item.isVoided) continue;
        final catId = itemCategoryById[item.menuItemId];
        if (catId != null && catId.isNotEmpty) {
          catsInKot.add(catId);
        }
      }
      for (final catId in catsInKot) {
        categoryCounts[catId] = (categoryCounts[catId] ?? 0) + 1;
      }
    }

    final sortedCats = List<MenuCategory>.from(categories)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final cat in sortedCats) {
      final count = categoryCounts[cat.id] ?? 0;
      if (count > 0) {
        tabs.add(
          KdsStationTab(
            id: 'cat_${cat.id}',
            label: cat.name,
            count: count,
          ),
        );
      }
    }

    return tabs;
  }

  bool _matchesStationTab(
    KotOrder kot,
    String tabId,
    Map<String, String> itemCategoryById,
  ) {
    if (tabId == 'all') return true;
    if (tabId == 'channel_table') return kot.source == KotSource.table;
    if (tabId == 'channel_qr') {
      return kot.source == KotSource.customerSelfOrder;
    }
    if (tabId == 'channel_takeaway') {
      return kot.source == KotSource.takeawayDirectBill;
    }
    if (tabId.startsWith('cat_')) {
      final catId = tabId.substring(4);
      return kot.items.any(
        (i) => !i.isVoided && itemCategoryById[i.menuItemId] == catId,
      );
    }
    return true;
  }

  bool _isOverdue(KotOrder kot, DateTime now) {
    if (!kot.isActiveOnKds) return false;
    return kdsTimerSeverityFor(
          kdsElapsedForKot(kot, now),
          overdueThreshold: widget.overdueThreshold,
        ) ==
        KdsTimerSeverity.overdue;
  }

  int? _computeAvgPrepMinutes(List<KotOrder> allKots, DateTime now) {
    final localNow = now.toLocal();
    var totalMinutes = 0;
    var count = 0;
    for (final kot in allKots) {
      if (kot.status != KotStatus.served) continue;
      final completed = (kot.servedAt ?? kot.updatedAt).toLocal();
      final isToday =
          completed.year == localNow.year &&
          completed.month == localNow.month &&
          completed.day == localNow.day;
      if (!isToday) continue;
      final end = kot.readyAt ?? kot.servedAt ?? kot.updatedAt;
      final diff = end.difference(kot.createdAt);
      totalMinutes += diff.isNegative ? 0 : diff.inMinutes;
      count += 1;
    }
    if (count == 0) return null;
    return (totalMinutes / count).round();
  }

  int _columnsForWidth(double width, {required bool isFullscreen}) {
    if (width < 660) return 1;
    if (width < 1024) return 2;
    if (isFullscreen && width >= 1200) return 4;
    if (width >= 1360) return 4;
    return 3;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<KotOrder>>(kotsProvider, _handleKotsChanged);

    final allKots = ref.watch(kotsProvider);
    final tables = ref.watch(tablesProvider);
    final sessions = ref.watch(sessionsProvider);
    final menuItems = ref.watch(menuItemsProvider);
    final menuCategories = ref.watch(menuCategoriesProvider);
    final cloudStatus = ref.watch(cloudStatusProvider);
    final currentUser = ref.watch(currentUserProvider);
    final isFullscreen = ref.watch(kdsFullscreenProvider);

    final colors = context.pgColors;
    if (!_canAccessKds(currentUser)) {
      return Scaffold(
        backgroundColor: colors.surface,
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
    final now = _nowNotifier.value;

    final tablesById = {for (final t in tables) t.id: t};
    final sessionsById = {for (final s in sessions) s.sessionId: s};
    final itemCategoryById = {for (final m in menuItems) m.id: m.categoryId};

    final activeKots = [
      for (final k in allKots)
        if (k.isActiveOnKds)
          k
        else if (_exitingKots.containsKey(k.id))
          _exitingKots[k.id]!,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final historyKots =
        allKots
            .where(
              (k) =>
                  k.status == KotStatus.served || k.status == KotStatus.voided,
            )
            .toList()
          ..sort((a, b) {
            final aTime = a.servedAt ?? a.updatedAt;
            final bTime = b.servedAt ?? b.updatedAt;
            return bTime.compareTo(aTime);
          });

    final stationTabs = _buildStationTabs(
      activeKots,
      itemCategoryById,
      menuCategories,
    );
    final effectiveStationTabId =
        stationTabs.any((t) => t.id == _selectedStationTabId)
        ? _selectedStationTabId
        : 'all';
    final activeStationTab = stationTabs.firstWhere(
      (t) => t.id == effectiveStationTabId,
      orElse: () => stationTabs.first,
    );

    final stationFiltered = activeKots
        .where((k) => _matchesStationTab(k, effectiveStationTabId, itemCategoryById))
        .toList();

    final queuedCount = stationFiltered
        .where((k) => k.status == KotStatus.newOrder)
        .length;
    final preparingCount = stationFiltered
        .where((k) => k.status == KotStatus.preparing)
        .length;
    final readyCount = stationFiltered
        .where((k) => k.status == KotStatus.ready)
        .length;
    final overdueCount = stationFiltered
        .where((k) => _isOverdue(k, now))
        .length;

    final effectiveSpotlight =
        (_selectedSpotlight == KdsStatusSpotlight.overdue && overdueCount == 0)
        ? null
        : _selectedSpotlight;

    final displayedKots = stationFiltered.where((kot) {
      return switch (effectiveSpotlight) {
        null => true,
        KdsStatusSpotlight.queued => kot.status == KotStatus.newOrder,
        KdsStatusSpotlight.preparing => kot.status == KotStatus.preparing,
        KdsStatusSpotlight.ready => kot.status == KotStatus.ready,
        KdsStatusSpotlight.overdue => _isOverdue(kot, now),
      };
    }).toList();

    final avgPrepMinutes = _computeAvgPrepMinutes(allKots, now);
    final capacity = math.max(8, tables.length);
    final loadPercent = ((activeKots.length / capacity) * 100).round().clamp(
      0,
      100,
    );
    final appState = ref.read(appDataProvider);
    final canRecall =
        _recallStack.any(
          (e) => allKots.any(
            (k) =>
                k.id == e.kotId &&
                k.status == KotStatus.served &&
                !appState.isKotLockedAfterSettlement(k),
          ),
        ) ||
        historyKots.any(
          (k) =>
              k.status == KotStatus.served &&
              !appState.isKotLockedAfterSettlement(k),
        );

    void openHistory() {
      unawaited(
        showKdsHistorySheet(
          context,
          historyKots: historyKots,
          tablesById: tablesById,
          isSettledLocked: (kot) =>
              ref.read(appDataProvider).isKotLockedAfterSettlement(kot),
          onRecallTicket: (kot) =>
              _recallKot(kot.id, restoreStatus: KotStatus.ready),
        ),
      );
    }

    final shortcutMap = <ShortcutActivator, Intent>{
      const SingleActivator(LogicalKeyboardKey.f11):
          const _ToggleFullscreenIntent(),
      const SingleActivator(LogicalKeyboardKey.keyF):
          const _ToggleFullscreenIntent(),
      const SingleActivator(LogicalKeyboardKey.escape):
          const _ExitFullscreenIntent(),
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
          const _RecallLastIntent(),
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true):
          const _RecallLastIntent(),
    };

    final actionMap = <Type, Action<Intent>>{
      _ToggleFullscreenIntent: CallbackAction<_ToggleFullscreenIntent>(
        onInvoke: (_) {
          if (!_isScreenActiveRoute() || _isTextInputFocused()) return null;
          _toggleFullscreen();
          return null;
        },
      ),
      _ExitFullscreenIntent: CallbackAction<_ExitFullscreenIntent>(
        onInvoke: (_) {
          if (!_isScreenActiveRoute() || !isFullscreen) return null;
          _toggleFullscreen(false);
          return null;
        },
      ),
      _RecallLastIntent: CallbackAction<_RecallLastIntent>(
        onInvoke: (_) {
          if (!_isScreenActiveRoute() || _isTextInputFocused() || !canRecall) {
            return null;
          }
          unawaited(_recallLast(historyKots));
          return null;
        },
      ),
    };

    return Shortcuts(
      shortcuts: shortcutMap,
      child: Actions(
        actions: actionMap,
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: colors.surface,
          body: SafeArea(
            top: !isFullscreen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KdsHeaderBar(
                  activeStationLabel: activeStationTab.label,
                  cloudStatus: cloudStatus,
                  nowListenable: _nowNotifier,
                  chime: chime,
                  historyCount: historyKots.length,
                  canRecall: canRecall,
                  isFullscreen: isFullscreen,
                  onRecallLast: () => _recallLast(historyKots),
                  onOpenHistory: openHistory,
                  onToggleFullscreen: () => _toggleFullscreen(),
                ),
                KdsStationMetricsBar(
                  tabs: stationTabs,
                  selectedTabId: effectiveStationTabId,
                  onSelectTab: (tabId) => setState(() {
                    _selectedStationTabId = tabId;
                  }),
                  queuedCount: queuedCount,
                  preparingCount: preparingCount,
                  readyCount: readyCount,
                  overdueCount: overdueCount,
                  selectedSpotlight: effectiveSpotlight,
                  onSelectSpotlight: (spotlight) => setState(() {
                    _selectedSpotlight = spotlight;
                  }),
                  avgPrepMinutes: avgPrepMinutes,
                  loadPercent: loadPercent,
                  isFullscreen: isFullscreen,
                ),
                Expanded(
                  child: displayedKots.isEmpty
                      ? LayoutBuilder(
                          builder: (emptyContext, emptyConstraints) =>
                              SingleChildScrollView(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: emptyConstraints.maxHeight,
                                  ),
                                  child: PgEmptyState(
                                    icon: LucideIcons.chefHat,
                                    title: 'Kitchen Queue Clear',
                                    message:
                                        'New KOTs from Waiter POS, Table QR, and Direct Bill will appear here automatically.',
                                    actionLabel: historyKots.isNotEmpty
                                        ? 'View Completed History'
                                        : null,
                                    onAction: historyKots.isNotEmpty
                                        ? openHistory
                                        : null,
                                  ),
                                ),
                              ),
                        )
                      : LayoutBuilder(
                          builder: (gridContext, constraints) {
                            final cols = _columnsForWidth(
                              constraints.maxWidth,
                              isFullscreen: isFullscreen,
                            );
                            final outerPad = constraints.maxWidth < 660
                                ? AppSpacing.md
                                : AppSpacing.lg;
                            const gap = AppSpacing.lg;
                            final rowCount =
                                (displayedKots.length / cols).ceil();

                            return Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: isFullscreen
                                      ? double.infinity
                                      : 1640,
                                ),
                                child: ListView.separated(
                                  padding: EdgeInsets.all(outerPad),
                                  itemCount: rowCount,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: gap),
                                  itemBuilder: (context, rowIndex) {
                                    final start = rowIndex * cols;
                                    final rowItems = <KotOrder>[];
                                    for (var c = 0; c < cols; c++) {
                                      final idx = start + c;
                                      if (idx < displayedKots.length) {
                                        rowItems.add(displayedKots[idx]);
                                      }
                                    }

                                    if (cols == 1) {
                                      final kot = rowItems.first;
                                      return _buildAnimatedTicket(
                                        gridContext,
                                        kot: kot,
                                        index: start,
                                        tablesById: tablesById,
                                        sessionsById: sessionsById,
                                        canVoid: canVoid,
                                      );
                                    }

                                    return Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        for (var c = 0; c < cols; c++) ...[
                                          if (c > 0)
                                            const SizedBox(width: gap),
                                          Expanded(
                                            child: c < rowItems.length
                                                ? _buildAnimatedTicket(
                                                    gridContext,
                                                    kot: rowItems[c],
                                                    index: start + c,
                                                    tablesById: tablesById,
                                                    sessionsById: sessionsById,
                                                    canVoid: canVoid,
                                                  )
                                                : const SizedBox.shrink(),
                                          ),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildAnimatedTicket(
    BuildContext dialogContext, {
    required KotOrder kot,
    required int index,
    required Map<String, TableModel> tablesById,
    required Map<String, TableSession> sessionsById,
    required bool canVoid,
  }) {
    final isNew = _newlyArrivedKotIds.contains(kot.id);
    final isExiting = _exitingKots.containsKey(kot.id);
    final table = kot.tableId != null ? tablesById[kot.tableId] : null;
    final session = kot.sessionId != null ? sessionsById[kot.sessionId] : null;

    return PgFadeSlideIn(
      key: ValueKey('kds_grid_fade_${kot.id}'),
      index: index,
      beginOffset: const Offset(0, 10),
      child: KdsTicketCard(
        kot: kot,
        now: _nowNotifier.value,
        nowListenable: _nowNotifier,
        table: table,
        session: session,
        canVoid: canVoid,
        isSettledLocked: ref
            .read(appDataProvider)
            .isKotLockedAfterSettlement(kot),
        isNewlyArrived: isNew,
        isExiting: isExiting,
        overdueThreshold: widget.overdueThreshold,
        onToggleItemDone: (itemIdx) => _toggleItemDone(kot, itemIdx),
        onToggleItemServed: (itemIdx) => _toggleItemServed(kot, itemIdx),
        onChangeStatus: (next) => _changeStatus(kot, next),
        onVoidKot: () => _voidKot(dialogContext, kot),
      ),
    );
  }
}

class _ToggleFullscreenIntent extends Intent {
  const _ToggleFullscreenIntent();
}

class _ExitFullscreenIntent extends Intent {
  const _ExitFullscreenIntent();
}

class _RecallLastIntent extends Intent {
  const _RecallLastIntent();
}
