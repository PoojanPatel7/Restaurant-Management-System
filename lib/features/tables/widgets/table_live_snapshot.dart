import 'package:flutter/material.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';

/// Semantic visual states for live floor-plan rendering & filtering.
enum FloorVisualState {
  vacant('Free', 'Free'),
  live('Seated', 'Seated'),
  dining('Dining', 'Dining'),
  billing('Billing', 'Billing'),
  rush('Rush', 'Rush');

  const FloorVisualState(this.label, this.badgeTag);

  final String label;
  final String badgeTag;

  Color accentColor(PgDesignTokens tokens) {
    return switch (this) {
      FloorVisualState.vacant =>
        tokens.isDark ? const Color(0xFF64748B) : tokens.textMuted,
      FloorVisualState.live => tokens.electricApricot,
      FloorVisualState.dining => tokens.neonCyan,
      FloorVisualState.billing => tokens.amberWarn,
      FloorVisualState.rush => tokens.cyberViolet,
    };
  }
}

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
    this.startedAt,
    this.isRush = false,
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
  final DateTime? startedAt;
  final bool isRush;

  /// Resolves the live floor visual state:
  /// - Free (`vacant`)
  /// - Rush (`rush`, any active KOT >= 25m or session >= 45m)
  /// - Billing (`billing`, interim bill printed)
  /// - Dining (`dining`, active KOTs fired to kitchen / dining)
  /// - Seated (`live`, seated guests or QR draft cart awaiting fire)
  FloorVisualState get visualState {
    if (effectiveStatus == TableStatus.free) return FloorVisualState.vacant;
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
    if (effectiveStatus == TableStatus.free) return 0;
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
    if (effectiveStatus == TableStatus.billPrinted) {
      return 'Receipt Printed';
    }
    if (effectiveStatus == TableStatus.draftCart) {
      return '$itemCount draft · Verify QR';
    }
    if (linkedKots.isEmpty) {
      return 'Seated · No KOT yet';
    }
    final readyCount =
        linkedKots.where((k) => k.status == KotStatus.ready).length;
    if (readyCount > 0) {
      return '$itemCount items · $readyCount Ready';
    }
    final prepCount = linkedKots
        .where(
          (k) =>
              k.status == KotStatus.newOrder ||
              k.status == KotStatus.preparing,
        )
        .length;
    if (prepCount > 0) {
      return '$itemCount items · Kitchen';
    }
    return '$itemCount items · Served';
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
        (hasOverdueKot || elapsed >= const Duration(minutes: 45));

    return TableLiveSnapshot(
      table: table,
      effectiveStatus: effectiveStatus,
      session: session,
      linkedKots: linkedKots,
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
