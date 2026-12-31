import '../models/models.dart';

/// Waiter-facing pickup alert representing one or more dishes ready on a KOT.
///
/// Works both for full-ticket `KotStatus.ready` tickets and split-timing orders
/// where fast dishes finish early while slower dishes keep cooking on the same KOT.
class ReadyPickupAlert {
  const ReadyPickupAlert({
    required this.kot,
    this.tableId,
    this.tableCode,
    required this.readyItems,
    required this.readyItemIndices,
    required this.cookingItems,
    required this.servedLineCount,
    required this.readySince,
    required this.signature,
  });

  final KotOrder kot;
  final String? tableId;
  final String? tableCode;
  final List<OrderLineItem> readyItems;
  final List<int> readyItemIndices;
  final List<OrderLineItem> cookingItems;
  final int servedLineCount;
  final DateTime readySince;
  final String signature;

  String get tableLabel {
    final code = tableCode?.trim();
    if (code != null && code.isNotEmpty) return 'Table $code';
    return kot.source == KotSource.takeawayDirectBill ? 'Takeaway' : 'Counter';
  }

  String get readyItemsSummary =>
      readyItems.map((i) => '${i.qty}× ${i.name}').join(', ');

  String get cookingItemsSummary =>
      cookingItems.map((i) => '${i.qty}× ${i.name}').join(', ');
}

/// Result returned by [KotWorkflow] transitions.
class KotWorkflowOutcome {
  const KotWorkflowOutcome.ok(this.kot)
    : statusCode = 200,
      errorMessage = null;

  const KotWorkflowOutcome.rejected(this.statusCode, this.errorMessage)
    : kot = null;

  final KotOrder? kot;
  final int statusCode;
  final String? errorMessage;

  bool get isOk => kot != null && errorMessage == null;
}

/// Pure, deterministic KOT validation, split-timing state machine, and
/// post-settlement immutability rules shared by [AppDataRepository] and Cloud Sync.
abstract final class KotWorkflow {
  static String _lockedMessage(KotOrder kot) =>
      'Cannot undo or modify ${kot.kotNumber} after the table bill is settled and closed.';

  /// Returns `true` when [kot] belongs to a closed table session or a session
  /// with an active (non-voided) settled bill.
  static bool isKotLockedAfterSettlement(
    KotOrder kot, {
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    final sid = kot.sessionId?.trim();
    for (final s in sessions) {
      final matchesBySessionId =
          sid != null && sid.isNotEmpty && s.sessionId == sid;
      final matchesByKotList = s.kotIds.contains(kot.id);
      if (!matchesBySessionId && !matchesByKotList) continue;
      if (s.status == SessionStatus.closed) return true;
      if (bills.any((b) => !b.isVoided && b.sessionId == s.sessionId)) {
        return true;
      }
    }
    if (sid != null &&
        sid.isNotEmpty &&
        bills.any((b) => !b.isVoided && b.sessionId == sid)) {
      return true;
    }
    return false;
  }

  static ({int statusCode, String message})? _validateItems(
    List<OrderLineItem> items, {
    required bool requireActiveItem,
  }) {
    if (items.isEmpty) {
      return (
        statusCode: 400,
        message: 'Cannot create or save a KOT without any items.',
      );
    }
    for (final item in items) {
      if (item.name.trim().isEmpty) {
        return (
          statusCode: 400,
          message: 'Every KOT line item must have a valid name.',
        );
      }
      if (item.qty <= 0 || item.qty > 999) {
        return (
          statusCode: 400,
          message: 'Item "${item.name}" quantity must be between 1 and 999.',
        );
      }
      if (!item.unitPrice.isFinite ||
          item.unitPrice < 0 ||
          item.unitPrice > 1000000) {
        return (
          statusCode: 400,
          message: 'Item "${item.name}" has an invalid unit price.',
        );
      }
      if (!item.gstPercent.isFinite ||
          item.gstPercent < 0 ||
          item.gstPercent > 100) {
        return (
          statusCode: 400,
          message: 'Item "${item.name}" has an invalid GST percentage.',
        );
      }
    }
    if (requireActiveItem && items.where((i) => !i.isVoided && i.qty > 0).isEmpty) {
      return (
        statusCode: 400,
        message: 'Cannot create a KOT without at least one active item.',
      );
    }
    return null;
  }

  /// Validates a brand-new KOT before allocating a KOT number or saving.
  static ({int statusCode, String message})? validateNewKot(
    KotOrder kot, {
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    final itemErr = _validateItems(kot.items, requireActiveItem: true);
    if (itemErr != null) return itemErr;

    final sid = kot.sessionId?.trim();
    if (sid != null && sid.isNotEmpty) {
      final session = sessions.where((s) => s.sessionId == sid).firstOrNull;
      final hasSettledBill = bills.any((b) => !b.isVoided && b.sessionId == sid);
      if ((session != null && session.status == SessionStatus.closed) ||
          hasSettledBill) {
        return (
          statusCode: 409,
          message: 'Cannot add a new KOT to a settled or closed table session.',
        );
      }
    }
    return null;
  }

  /// Toggles an individual item between cooking and ready for waiter pickup.
  ///
  /// When in `KotStatus.preparing`, marking the last unserved cooking item
  /// ready auto-promotes the KOT to `KotStatus.ready`. Items in `newOrder`
  /// keep ticket status `newOrder` until kitchen starts preparing.
  static KotWorkflowOutcome applyToggleItemReady(
    KotOrder existing,
    int itemIndex,
    DateTime now, {
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    if (isKotLockedAfterSettlement(existing, sessions: sessions, bills: bills)) {
      return KotWorkflowOutcome.rejected(409, _lockedMessage(existing));
    }
    if (existing.status == KotStatus.voided) {
      return KotWorkflowOutcome.rejected(
        409,
        'Voided KOT ${existing.kotNumber} cannot be modified.',
      );
    }
    if (itemIndex < 0 || itemIndex >= existing.items.length) {
      return const KotWorkflowOutcome.rejected(400, 'Invalid KOT item index.');
    }
    final target = existing.items[itemIndex];
    if (target.isVoided || existing.isItemEffectivelyServed(target)) {
      return const KotWorkflowOutcome.rejected(
        409,
        'Served or voided items cannot be toggled back to cooking.',
      );
    }

    final wasReady = existing.isItemEffectivelyReadyForPickup(target);
    final nextReady = !wasReady;
    final nextItems = List<OrderLineItem>.from(existing.items);

    if (existing.status == KotStatus.ready && !nextReady) {
      for (var i = 0; i < nextItems.length; i++) {
        final item = nextItems[i];
        if (item.isVoided || existing.isItemEffectivelyServed(item)) continue;
        if (i == itemIndex) {
          nextItems[i] = item.copyWith(isDone: false, clearReadyAt: true);
        } else if (!item.isDone) {
          nextItems[i] = item.copyWith(
            isDone: true,
            readyAt: item.readyAt ?? existing.readyAt ?? now,
          );
        }
      }
    } else {
      nextItems[itemIndex] = nextReady
          ? target.copyWith(isDone: true, readyAt: now)
          : target.copyWith(isDone: false, clearReadyAt: true);
    }

    final unservedActive = nextItems
        .where((i) => !i.isVoided && !i.isServed)
        .toList();
    final KotStatus nextStatus;
    if (existing.status == KotStatus.preparing &&
        unservedActive.isNotEmpty &&
        unservedActive.every((i) => i.isDone)) {
      nextStatus = KotStatus.ready;
    } else if (existing.status == KotStatus.ready &&
        unservedActive.any((i) => !i.isDone)) {
      nextStatus = KotStatus.preparing;
    } else {
      nextStatus = existing.status;
    }

    return KotWorkflowOutcome.ok(
      _copyWithTransitionTimestamps(
        existing,
        nextStatus: nextStatus,
        items: nextItems,
        now: now,
      ),
    );
  }

  /// Toggles an individual item between unserved and served.
  static KotWorkflowOutcome applyToggleItemServed(
    KotOrder existing,
    int itemIndex,
    DateTime now, {
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    if (isKotLockedAfterSettlement(existing, sessions: sessions, bills: bills)) {
      return KotWorkflowOutcome.rejected(409, _lockedMessage(existing));
    }
    if (existing.status == KotStatus.voided) {
      return KotWorkflowOutcome.rejected(
        409,
        'Voided KOT ${existing.kotNumber} cannot be modified.',
      );
    }
    if (itemIndex < 0 || itemIndex >= existing.items.length) {
      return const KotWorkflowOutcome.rejected(400, 'Invalid KOT item index.');
    }
    final target = existing.items[itemIndex];
    if (target.isVoided) {
      return const KotWorkflowOutcome.rejected(
        409,
        'Voided items cannot be marked served.',
      );
    }

    final nextIsServed = !existing.isItemEffectivelyServed(target);
    final nextItems = List<OrderLineItem>.from(existing.items);

    if (existing.status == KotStatus.served && !nextIsServed) {
      for (var i = 0; i < nextItems.length; i++) {
        final item = nextItems[i];
        if (item.isVoided) continue;
        if (i == itemIndex) {
          nextItems[i] = item.copyWith(
            isServed: false,
            clearServedAt: true,
            isDone: true,
            readyAt: item.readyAt ?? existing.readyAt ?? now,
          );
        } else if (!item.isServed) {
          nextItems[i] = item.copyWith(
            isServed: true,
            isDone: true,
            readyAt: item.readyAt ?? existing.readyAt ?? now,
            servedAt: item.servedAt ?? existing.servedAt ?? now,
          );
        }
      }
    } else {
      nextItems[itemIndex] = nextIsServed
          ? target.copyWith(
              isServed: true,
              isDone: true,
              readyAt: target.readyAt ?? now,
              servedAt: now,
            )
          : target.copyWith(
              isServed: false,
              clearServedAt: true,
            );
    }

    final activeNext = nextItems.where((i) => !i.isVoided).toList();
    final allServed =
        activeNext.isNotEmpty && activeNext.every((i) => i.isServed);
    final unservedActive = activeNext.where((i) => !i.isServed).toList();
    final nextStatus = allServed
        ? KotStatus.served
        : (existing.status == KotStatus.served
              ? KotStatus.ready
              : (existing.status == KotStatus.preparing &&
                        unservedActive.isNotEmpty &&
                        unservedActive.every((i) => i.isDone)
                    ? KotStatus.ready
                    : existing.status));

    return KotWorkflowOutcome.ok(
      _copyWithTransitionTimestamps(
        existing,
        nextStatus: nextStatus,
        items: nextItems,
        now: now,
      ),
    );
  }

  /// Marks all currently ready-for-pickup items on [existing] as served,
  /// leaving still-cooking items untouched.
  static KotWorkflowOutcome applyServeReadyItems(
    KotOrder existing,
    DateTime now, {
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    if (isKotLockedAfterSettlement(existing, sessions: sessions, bills: bills)) {
      return KotWorkflowOutcome.rejected(409, _lockedMessage(existing));
    }
    if (existing.status == KotStatus.voided) {
      return KotWorkflowOutcome.rejected(
        409,
        'Voided KOT ${existing.kotNumber} cannot be modified.',
      );
    }
    if (!existing.hasItemsReadyForPickup) {
      return KotWorkflowOutcome.rejected(
        409,
        'No ready items waiting for pickup on ${existing.kotNumber}.',
      );
    }

    final nextItems = existing.items.map((item) {
      if (existing.isItemEffectivelyReadyForPickup(item)) {
        return item.copyWith(
          isServed: true,
          isDone: true,
          readyAt: item.readyAt ?? now,
          servedAt: now,
        );
      }
      return item;
    }).toList();

    final activeNext = nextItems.where((i) => !i.isVoided).toList();
    final allServed =
        activeNext.isNotEmpty && activeNext.every((i) => i.isServed);
    final nextStatus = allServed ? KotStatus.served : existing.status;

    return KotWorkflowOutcome.ok(
      _copyWithTransitionTimestamps(
        existing,
        nextStatus: nextStatus,
        items: nextItems,
        now: now,
      ),
    );
  }

  /// Voids a single line item on [existing] and recalculates ticket status.
  static KotWorkflowOutcome applyVoidItem(
    KotOrder existing,
    int itemIndex,
    String reason,
    DateTime now, {
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    if (isKotLockedAfterSettlement(existing, sessions: sessions, bills: bills)) {
      return KotWorkflowOutcome.rejected(409, _lockedMessage(existing));
    }
    if (existing.status == KotStatus.voided) {
      return KotWorkflowOutcome.rejected(
        409,
        'Voided KOT ${existing.kotNumber} cannot be modified.',
      );
    }
    if (itemIndex < 0 || itemIndex >= existing.items.length) {
      return const KotWorkflowOutcome.rejected(400, 'Invalid KOT item index.');
    }
    final cleanReason = reason.trim();
    if (cleanReason.length < 2) {
      return const KotWorkflowOutcome.rejected(
        400,
        'Void reason must be at least 2 characters.',
      );
    }
    final target = existing.items[itemIndex];
    if (target.isVoided) {
      return const KotWorkflowOutcome.rejected(
        409,
        'Item is already voided.',
      );
    }

    final nextItems = List<OrderLineItem>.from(existing.items);
    nextItems[itemIndex] = target.copyWith(
      isVoided: true,
      voidReason: cleanReason,
    );
    final activeNext = nextItems.where((i) => !i.isVoided).toList();
    final KotStatus nextStatus;
    if (activeNext.isEmpty) {
      nextStatus = KotStatus.voided;
    } else if (activeNext.every((i) => i.isServed)) {
      nextStatus = KotStatus.served;
    } else {
      final unservedActive = activeNext.where((i) => !i.isServed).toList();
      if (existing.status != KotStatus.newOrder &&
          unservedActive.isNotEmpty &&
          unservedActive.every((i) => i.isDone)) {
        nextStatus = KotStatus.ready;
      } else {
        nextStatus = existing.status;
      }
    }

    return KotWorkflowOutcome.ok(
      _copyWithTransitionTimestamps(
        existing,
        nextStatus: nextStatus,
        items: nextItems,
        now: now,
      ),
    );
  }

  /// Applies status transition timestamps and clears downstream timestamps on rollback.
  static KotOrder _copyWithTransitionTimestamps(
    KotOrder existing, {
    required KotStatus nextStatus,
    required List<OrderLineItem> items,
    required DateTime now,
  }) {
    final clearPrepared = nextStatus == KotStatus.newOrder;
    final clearReady =
        nextStatus == KotStatus.newOrder || nextStatus == KotStatus.preparing;
    final clearServed =
        nextStatus == KotStatus.newOrder ||
        nextStatus == KotStatus.preparing ||
        nextStatus == KotStatus.ready;
    return existing.copyWith(
      status: nextStatus,
      items: items,
      updatedAt: now,
      preparedAt: nextStatus == KotStatus.preparing
          ? (existing.preparedAt ?? now)
          : existing.preparedAt,
      clearPreparedAt: clearPrepared,
      readyAt: nextStatus == KotStatus.ready
          ? (existing.readyAt ?? now)
          : existing.readyAt,
      clearReadyAt: clearReady,
      servedAt: nextStatus == KotStatus.served
          ? (existing.servedAt ?? now)
          : existing.servedAt,
      clearServedAt: clearServed,
    );
  }

  /// Applies a full-ticket status change while preserving item-level served state
  /// where appropriate and blocking any changes to settled/closed table KOTs.
  static KotWorkflowOutcome applyStatusChange(
    KotOrder existing,
    KotStatus nextStatus,
    DateTime now, {
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    if (isKotLockedAfterSettlement(existing, sessions: sessions, bills: bills)) {
      return KotWorkflowOutcome.rejected(409, _lockedMessage(existing));
    }
    if (existing.status == KotStatus.voided && nextStatus != KotStatus.voided) {
      return KotWorkflowOutcome.rejected(
        409,
        'Voided KOT ${existing.kotNumber} cannot be reopened.',
      );
    }

    final List<OrderLineItem> nextItems;
    switch (nextStatus) {
      case KotStatus.served:
        nextItems = existing.items
            .map(
              (i) => i.isVoided
                  ? i
                  : i.copyWith(
                      isDone: true,
                      isServed: true,
                      readyAt: i.readyAt ?? now,
                      servedAt: i.servedAt ?? now,
                    ),
            )
            .toList();
      case KotStatus.ready:
        if (existing.status == KotStatus.served) {
          nextItems = existing.items
              .map(
                (i) => i.isVoided
                    ? i
                    : i.copyWith(
                        isServed: false,
                        clearServedAt: true,
                        isDone: true,
                        readyAt: i.readyAt ?? now,
                      ),
              )
              .toList();
        } else {
          nextItems = existing.items
              .map(
                (i) => (i.isVoided || i.isServed)
                    ? i
                    : i.copyWith(
                        isDone: true,
                        readyAt: i.readyAt ?? now,
                      ),
              )
              .toList();
        }
      case KotStatus.preparing:
        if (existing.status == KotStatus.served) {
          nextItems = existing.items
              .map(
                (i) => i.isVoided
                    ? i
                    : i.copyWith(
                        isServed: false,
                        clearServedAt: true,
                        isDone: false,
                        clearReadyAt: true,
                      ),
              )
              .toList();
        } else if (existing.status == KotStatus.ready) {
          nextItems = existing.items
              .map(
                (i) => (i.isVoided || i.isServed)
                    ? i
                    : i.copyWith(isDone: false, clearReadyAt: true),
              )
              .toList();
        } else {
          // Preserve pre-checked items when moving newOrder -> preparing.
          nextItems = existing.items;
        }
      case KotStatus.newOrder:
        if (existing.status == KotStatus.served ||
            existing.status == KotStatus.ready) {
          nextItems = existing.items
              .map(
                (i) => i.isVoided
                    ? i
                    : i.copyWith(
                        isServed: false,
                        clearServedAt: true,
                        isDone: false,
                        clearReadyAt: true,
                      ),
              )
              .toList();
        } else {
          nextItems = existing.items;
        }
      case KotStatus.voided:
        nextItems = existing.items;
    }

    return KotWorkflowOutcome.ok(
      _copyWithTransitionTimestamps(
        existing,
        nextStatus: nextStatus,
        items: nextItems,
        now: now,
      ),
    );
  }

  /// Validates and normalizes arbitrary KOT upserts (including partial voids).
  static KotWorkflowOutcome validateAndNormalizeUpsert({
    required KotOrder? existing,
    required KotOrder incoming,
    required DateTime now,
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    if (existing != null &&
        isKotLockedAfterSettlement(existing, sessions: sessions, bills: bills)) {
      return KotWorkflowOutcome.rejected(409, _lockedMessage(existing));
    }
    if (existing != null &&
        existing.status == KotStatus.voided &&
        incoming.status != KotStatus.voided) {
      return KotWorkflowOutcome.rejected(
        409,
        'Voided KOT ${existing.kotNumber} cannot be reopened.',
      );
    }

    final itemErr = _validateItems(incoming.items, requireActiveItem: false);
    if (itemErr != null) {
      return KotWorkflowOutcome.rejected(itemErr.statusCode, itemErr.message);
    }

    var normalized = incoming.copyWith(updatedAt: now);
    if (existing != null) {
      if (normalized.items.every((i) => i.isVoided)) {
        normalized = normalized.copyWith(status: KotStatus.voided);
      } else if (normalized.status != KotStatus.voided &&
          existing.status != KotStatus.served) {
        final active = normalized.items.where((i) => !i.isVoided).toList();
        if (active.isNotEmpty && active.every((i) => i.isServed)) {
          normalized = normalized.copyWith(
            status: KotStatus.served,
            servedAt: normalized.servedAt ?? now,
          );
        }
      }
    }
    return KotWorkflowOutcome.ok(normalized);
  }

  /// Computes table-specific ready-for-pickup alerts ordered oldest-first.
  static List<ReadyPickupAlert> computeReadyPickupAlerts({
    required List<KotOrder> kots,
    required List<TableSession> sessions,
    required List<BillModel> bills,
  }) {
    final alerts = <ReadyPickupAlert>[];
    for (final kot in kots) {
      if (isKotLockedAfterSettlement(kot, sessions: sessions, bills: bills)) {
        continue;
      }
      if (!kot.hasItemsReadyForPickup) continue;

      final readyItems = <OrderLineItem>[];
      final readyIndices = <int>[];
      final cookingItems = <OrderLineItem>[];
      DateTime? earliestReady;

      for (var i = 0; i < kot.items.length; i++) {
        final item = kot.items[i];
        if (item.isVoided || kot.isItemEffectivelyServed(item)) continue;
        if (kot.isItemEffectivelyReadyForPickup(item)) {
          readyItems.add(item);
          readyIndices.add(i);
          final candidate = item.readyAt;
          if (candidate != null &&
              (earliestReady == null || candidate.isBefore(earliestReady))) {
            earliestReady = candidate;
          }
        } else {
          cookingItems.add(item);
        }
      }
      if (readyItems.isEmpty) continue;

      alerts.add(
        ReadyPickupAlert(
          kot: kot,
          tableId: kot.tableId,
          tableCode: kot.tableCode,
          readyItems: readyItems,
          readyItemIndices: readyIndices,
          cookingItems: cookingItems,
          servedLineCount: kot.servedItemLineCount,
          readySince: earliestReady ?? kot.readyAt ?? kot.updatedAt,
          signature: '${kot.id}:${readyIndices.join(',')}',
        ),
      );
    }

    alerts.sort((a, b) => a.readySince.compareTo(b.readySince));
    return alerts;
  }
}
