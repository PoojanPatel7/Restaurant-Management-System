import 'package:flutter/material.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';

/// Semantic visual states for live floor-plan rendering & filtering.
enum FloorVisualState {
  vacant('Free', 'Free'),
  preBooked('Pre-Booked', 'Booked'),
  live('Seated', 'Seated'),
  dining('Dining', 'Dining'),
  billing('Billing', 'Billing'),
  rush('Rush', 'Rush');

  const FloorVisualState(this.label, this.badgeTag);

  final String label;
  final String badgeTag;

  Color accentColor(PgDesignTokens tokens) {
    return switch (this) {
      FloorVisualState.vacant => tokens.textMuted,
      FloorVisualState.preBooked => const Color(0xFFAF52DE),
      FloorVisualState.live => tokens.tableSeatedColor,
      FloorVisualState.dining => tokens.tableDiningColor,
      FloorVisualState.billing => tokens.tableBillingColor,
      FloorVisualState.rush => tokens.tableOverdueColor,
    };
  }
}

/// Per-item live tracking entry for a table's linked KOT items.
class TableTrackedOrderItem {
  const TableTrackedOrderItem({
    required this.kotId,
    required this.kotNumber,
    required this.kotStatus,
    required this.itemIndex,
    required this.item,
    required this.isServed,
    required this.isReady,
    required this.isProcessing,
    required this.stageLabel,
  });

  final String kotId;
  final String kotNumber;
  final KotStatus kotStatus;
  final int itemIndex;
  final OrderLineItem item;
  final bool isServed;
  final bool isReady;
  final bool isProcessing;
  final String stageLabel;
}

/// Computed live snapshot combining a [TableModel], its active [TableSession], and linked KOTs.
class TableLiveSnapshot {
  const TableLiveSnapshot({
    required this.table,
    required this.effectiveStatus,
    required this.session,
    required this.linkedKots,
    this.trackedItems = const [],
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.itemCount,
    required this.elapsed,
    this.startedAt,
    this.isRush = false,
  });

  final TableModel table;
  final TableStatus effectiveStatus;
  final TableSession? session;
  final List<KotOrder> linkedKots;
  final List<TableTrackedOrderItem> trackedItems;
  final double subtotal;
  final double tax;
  final double total;
  final int itemCount;
  final Duration elapsed;
  final DateTime? startedAt;
  final bool isRush;

  int get totalTrackedLines => trackedItems.length;
  int get servedLineCount => trackedItems.where((t) => t.isServed).length;
  int get readyLineCount => trackedItems.where((t) => t.isReady).length;
  int get processingLineCount =>
      trackedItems.where((t) => t.isProcessing).length;
  int get unservedLineCount => totalTrackedLines - servedLineCount;
  bool get hasDraftOnly =>
      linkedKots.isEmpty &&
      (session?.draftItems.where((i) => !i.isVoided).isNotEmpty ?? false);
  bool get allOrderedItemsServed =>
      linkedKots.isNotEmpty && totalTrackedLines > 0 && unservedLineCount == 0;
  bool get canSettleTable => allOrderedItemsServed && !hasDraftOnly;

  /// Resolves the live floor visual state:
  /// - Free (`vacant`)
  /// - Rush (`rush`, any active KOT >= 25m or session >= 45m)
  /// - Billing (`billing`, interim bill printed)
  /// - Dining (`dining`, active KOTs fired to kitchen / dining)
  /// - Seated (`live`, seated guests or QR draft cart awaiting fire)
  FloorVisualState get visualState {
    if (effectiveStatus == TableStatus.free) return FloorVisualState.vacant;
    if (effectiveStatus == TableStatus.preBooked) {
      return FloorVisualState.preBooked;
    }
    if (isRush) return FloorVisualState.rush;
    if (effectiveStatus == TableStatus.billPrinted) {
      return FloorVisualState.billing;
    }
    if (effectiveStatus == TableStatus.activeSession && linkedKots.isNotEmpty) {
      return FloorVisualState.dining;
    }
    return FloorVisualState.live;
  }

  /// Effective seated guest count for tableware & occupancy telemetry.
  int get activeGuestCount {
    if (effectiveStatus == TableStatus.free ||
        effectiveStatus == TableStatus.preBooked) {
      return 0;
    }
    final raw = session?.guestCount ?? table.capacity;
    return raw.clamp(1, table.capacity > 0 ? table.capacity : 20);
  }

  /// Assigned server / waiter display name when available.
  String? get waiterName {
    final verified = session?.verifiedByWaiterName?.trim();
    if (verified != null && verified.isNotEmpty) return verified;
    for (final k in linkedKots) {
      final creator = k.createdByName.trim();
      if (creator.isNotEmpty) return creator;
    }
    return null;
  }

  /// Compact KOT / kitchen status summary shown on medium/large tables.
  String get kotSummaryText {
    if (effectiveStatus == TableStatus.preBooked) {
      final parts = <String>[
        if (table.preBookedGuestName.trim().isNotEmpty)
          table.preBookedGuestName.trim(),
        if (table.preBookedTime.trim().isNotEmpty) table.preBookedTime.trim(),
      ];
      return parts.isEmpty ? 'Pre-Booked' : 'Booked · ${parts.join(' · ')}';
    }
    if (effectiveStatus == TableStatus.billPrinted) {
      return 'Receipt Printed';
    }
    if (effectiveStatus == TableStatus.draftCart) {
      return '$itemCount draft · Verify QR';
    }
    if (linkedKots.isEmpty) {
      return 'Seated · No KOT yet';
    }
    if (allOrderedItemsServed) {
      return '$servedLineCount/$totalTrackedLines Served · Ready to Bill';
    }
    if (servedLineCount > 0) {
      return '$servedLineCount/$totalTrackedLines Served · $unservedLineCount Processing';
    }
    if (readyLineCount > 0) {
      return '$readyLineCount Ready · $processingLineCount Cooking';
    }
    return '$unservedLineCount items · Processing';
  }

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

    final linkedKots =
        kots.where((k) {
          if (k.status == KotStatus.voided) return false;
          if (session != null && k.sessionId == session.sessionId) return true;
          if (session == null &&
              k.tableId == table.id &&
              table.status != TableStatus.free) {
            return true;
          }
          return false;
        }).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    double subtotal = 0;
    double tax = 0;
    int itemCount = 0;
    final trackedItems = <TableTrackedOrderItem>[];

    if (linkedKots.isNotEmpty) {
      for (final kot in linkedKots) {
        for (var idx = 0; idx < kot.items.length; idx++) {
          final line = kot.items[idx];
          if (line.isVoided) continue;
          subtotal += line.lineSubtotal;
          tax += line.lineTax;
          itemCount += line.qty;
          final isServed = kot.isItemEffectivelyServed(line);
          final isReady =
              !isServed && (kot.status == KotStatus.ready || line.isDone);
          final isProcessing = !isServed && !isReady;
          trackedItems.add(
            TableTrackedOrderItem(
              kotId: kot.id,
              kotNumber: kot.kotNumber,
              kotStatus: kot.status,
              itemIndex: idx,
              item: line,
              isServed: isServed,
              isReady: isReady,
              isProcessing: isProcessing,
              stageLabel: kot.itemStageLabel(line),
            ),
          );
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
    if (effectiveStatus == TableStatus.free &&
        session != null &&
        session.isOpen) {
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

    final rawElapsed =
        startedAt == null ? Duration.zero : now.difference(startedAt);
    final elapsed = rawElapsed.isNegative ? Duration.zero : rawElapsed;

    // Flag overdue kitchen tickets (>= 25m unserved) or long sessions (>= 45m).
    final hasOverdueKot = linkedKots.any(
      (k) =>
          k.isActiveOnKds &&
          now.difference(k.createdAt) >= const Duration(minutes: 25),
    );
    final isRush =
        effectiveStatus != TableStatus.free &&
        effectiveStatus != TableStatus.preBooked &&
        (hasOverdueKot || elapsed >= const Duration(minutes: 45));

    return TableLiveSnapshot(
      table: table,
      effectiveStatus: effectiveStatus,
      session: session,
      linkedKots: linkedKots,
      trackedItems: trackedItems,
      subtotal: PgFormatters.roundMoney(subtotal),
      tax: PgFormatters.roundMoney(tax),
      total: PgFormatters.roundMoney(subtotal + tax),
      itemCount: itemCount,
      elapsed: elapsed,
      startedAt: startedAt,
      isRush: isRush,
    );
  }
}
