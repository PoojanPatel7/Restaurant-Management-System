import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import 'table_live_snapshot.dart';

enum _InspectorMenuAction {
  printInterim,
  viewKots,
  transferTable,
  viewQr,
  editTable,
  freeTable,
  deleteTable,
}

/// Uncluttered right-side order inspector (Desktop) or spring bottom sheet (Tablet/Mobile).
///
/// Supports:
/// - **State A (Active Running Table):** Header + glowing status pill + `•••` admin menu,
///   clean 2-column `RUNNING ORDER` list, `PgAnimatedNumber` total row, and pinned bottom
///   action dock (`+ Add Items`, `Print KOT`, and full-width `PAY & SETTLE • ₹{total}`).
/// - **State B (Free / Vacant Table):** Clean header + compact guest-count selector +
///   full-width Electric Apricot `Seat Guests & Start Order` CTA.
class TableOrderInspector extends StatefulWidget {
  const TableOrderInspector({
    super.key,
    required this.snapshot,
    required this.visibleSnapshots,
    required this.currencySymbol,
    required this.canManageTables,
    required this.canCloseSession,
    required this.canVerifyCustomerSession,
    required this.hasTransferTargets,
    required this.isModalSheet,
    required this.onSelectTable,
    required this.onVerifyDraft,
    required this.onAddOrder,
    required this.onSeatOnly,
    required this.onPrintKot,
    required this.onPrintInterim,
    required this.onViewKots,
    required this.onTransferTable,
    required this.onSettleBill,
    required this.onViewQr,
    required this.onFreeTable,
    required this.onEditTable,
    required this.onDeleteTable,
    this.onRotateTablePin,
    this.onToggleItemServed,
    this.onServeAllReady,
    this.onTogglePreBooked,
  });

  final TableLiveSnapshot? snapshot;
  final List<TableLiveSnapshot> visibleSnapshots;
  final String currencySymbol;
  final bool canManageTables;
  final bool canCloseSession;
  final bool canVerifyCustomerSession;
  final bool hasTransferTargets;
  final bool isModalSheet;
  final ValueChanged<TableLiveSnapshot> onSelectTable;
  final VoidCallback onVerifyDraft;
  final void Function(int guestCount) onAddOrder;
  final void Function(int guestCount) onSeatOnly;
  final VoidCallback onPrintKot;
  final VoidCallback onPrintInterim;
  final VoidCallback onViewKots;
  final VoidCallback onTransferTable;
  final VoidCallback onSettleBill;
  final VoidCallback onViewQr;
  final VoidCallback onFreeTable;
  final VoidCallback onEditTable;
  final VoidCallback onDeleteTable;
  final VoidCallback? onRotateTablePin;
  final void Function(String kotId, int itemIndex)? onToggleItemServed;
  final VoidCallback? onServeAllReady;
  final VoidCallback? onTogglePreBooked;

  @override
  State<TableOrderInspector> createState() => _TableOrderInspectorState();
}

class _TableOrderInspectorState extends State<TableOrderInspector> {
  int _vacantGuestCount = 2;
  String? _lastTableId;

  @override
  void initState() {
    super.initState();
    _syncGuestCount();
  }

  @override
  void didUpdateWidget(covariant TableOrderInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextId = widget.snapshot?.table.id;
    if (nextId != _lastTableId) {
      _syncGuestCount();
    }
  }

  void _syncGuestCount() {
    _lastTableId = widget.snapshot?.table.id;
    final cap = (widget.snapshot?.table.capacity ?? 4).clamp(1, 24);
    _vacantGuestCount = cap;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final snap = widget.snapshot;
    final surfaceBg = tokens.surfaceDefault;

    final Widget body;
    if (snap == null) {
      body = _buildCalmEmptyPrompt(tokens);
    } else if ((snap.effectiveStatus == TableStatus.free ||
            snap.effectiveStatus == TableStatus.preBooked) &&
        snap.linkedKots.isEmpty) {
      body = _buildVacantState(tokens, snap);
    } else {
      body = _buildActiveState(tokens, snap);
    }

    return Container(
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: widget.isModalSheet
            ? const BorderRadius.vertical(top: Radius.circular(20))
            : BorderRadius.circular(16),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }

  Widget _buildCalmEmptyPrompt(PgDesignTokens tokens) {
    final freeTables = widget.visibleSnapshots
        .where((s) => s.effectiveStatus == TableStatus.free)
        .toList();
    final activeCount = widget.visibleSnapshots
        .where((s) => s.effectiveStatus != TableStatus.free)
        .length;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: tokens.primaryTint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.primary.withValues(alpha: 0.32),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                LucideIcons.armchair,
                size: 22,
                color: tokens.primary,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Select a Table',
            textAlign: TextAlign.center,
            style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Tap any table on the floor plan to seat guests, add items, or settle bills.',
            textAlign: TextAlign.center,
            style: AppTextStyles.body.copyWith(
              color: tokens.textSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.surfaceLow,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _MiniStat(
                  label: 'Active',
                  value: '$activeCount',
                  color: tokens.secondary,
                ),
                Container(
                  width: 1,
                  height: 28,
                  color: tokens.hairlineBorder,
                ),
                _MiniStat(
                  label: 'Free',
                  value: '${freeTables.length}',
                  color: tokens.primary,
                ),
              ],
            ),
          ),
          if (freeTables.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            PgButton(
              label: 'Seat ${freeTables.first.table.code}',
              icon: LucideIcons.arrowRight,
              variant: PgButtonVariant.outline,
              expand: true,
              onPressed: () => widget.onSelectTable(freeTables.first),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHeaderRow({
    required PgDesignTokens tokens,
    required TableLiveSnapshot snap,
    required bool isActive,
  }) {
    final table = snap.table;
    final visual = snap.visualState;
    final statusColor = visual.accentColor(tokens);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Table ${table.code}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h2.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${table.capacity} Seats • ${table.zone}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: tokens.textSecondary,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isActive)
            _InspectorStatusPill(
              label: visual.badgeTag,
              color: statusColor,
              startedAt: snap.startedAt,
              fallbackElapsed: snap.elapsed,
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.14),
                borderRadius: AppRadius.pillBorder,
                border: Border.all(
                  color: statusColor.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                'Free',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.textSecondary,
                ),
              ),
            ),
          const SizedBox(width: 4),
          _buildOverflowMenu(tokens, snap, isActive: isActive),
        ],
      ),
    );
  }

  Widget _buildOverflowMenu(
    PgDesignTokens tokens,
    TableLiveSnapshot snap, {
    required bool isActive,
  }) {
    return PopupMenuButton<_InspectorMenuAction>(
      tooltip: 'More table actions',
      icon: Icon(
        LucideIcons.ellipsis,
        size: 18,
        color: tokens.textSecondary,
      ),
      color: tokens.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      onSelected: (action) {
        switch (action) {
          case _InspectorMenuAction.printInterim:
            widget.onPrintInterim();
          case _InspectorMenuAction.viewKots:
            widget.onViewKots();
          case _InspectorMenuAction.transferTable:
            widget.onTransferTable();
          case _InspectorMenuAction.viewQr:
            widget.onViewQr();
          case _InspectorMenuAction.editTable:
            widget.onEditTable();
          case _InspectorMenuAction.freeTable:
            widget.onFreeTable();
          case _InspectorMenuAction.deleteTable:
            widget.onDeleteTable();
        }
      },
      itemBuilder: (context) => [
        if (isActive && snap.itemCount > 0)
          PopupMenuItem(
            value: _InspectorMenuAction.printInterim,
            child: _MenuEntry(
              icon: LucideIcons.receiptText,
              label: 'Print Interim Bill',
              color: tokens.textPrimary,
            ),
          ),
        if (isActive && snap.linkedKots.isNotEmpty)
          PopupMenuItem(
            value: _InspectorMenuAction.viewKots,
            child: _MenuEntry(
              icon: LucideIcons.chefHat,
              label: 'View KOTs (${snap.linkedKots.length})',
              color: tokens.textPrimary,
            ),
          ),
        if (isActive && widget.hasTransferTargets)
          PopupMenuItem(
            value: _InspectorMenuAction.transferTable,
            child: _MenuEntry(
              icon: LucideIcons.arrowLeftRight,
              label: 'Transfer Table',
              color: tokens.textPrimary,
            ),
          ),
        PopupMenuItem(
          value: _InspectorMenuAction.viewQr,
          child: _MenuEntry(
            icon: LucideIcons.qrCode,
            label: 'Table QR Code',
            color: tokens.textPrimary,
          ),
        ),
        if (widget.canManageTables)
          PopupMenuItem(
            value: _InspectorMenuAction.editTable,
            child: _MenuEntry(
              icon: LucideIcons.pencil,
              label: 'Edit Table',
              color: tokens.textPrimary,
            ),
          ),
        if (isActive && (widget.canCloseSession || widget.canManageTables))
          PopupMenuItem(
            value: _InspectorMenuAction.freeTable,
            child: _MenuEntry(
              icon: LucideIcons.rotateCcw,
              label: 'Clear / Free Table',
              color: tokens.secondary,
            ),
          ),
        if (!isActive && widget.canManageTables)
          PopupMenuItem(
            value: _InspectorMenuAction.deleteTable,
            child: _MenuEntry(
              icon: LucideIcons.trash2,
              label: 'Delete Table',
              color: tokens.danger,
            ),
          ),
      ],
    );
  }

  Widget _buildVacantState(PgDesignTokens tokens, TableLiveSnapshot snap) {
    final maxSeats = snap.table.capacity.clamp(1, 24);
    final selectedGuests = _vacantGuestCount.clamp(1, maxSeats);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderRow(tokens: tokens, snap: snap, isActive: false),
        Divider(height: 1, color: tokens.hairlineBorder),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: tokens.surfaceLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (snap.table.isPreBooked) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFAF52DE).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFFAF52DE).withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  LucideIcons.calendarClock,
                                  size: 15,
                                  color: Color(0xFFAF52DE),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Table Pre-Booked (Live on Web)',
                                  style: AppTextStyles.label.copyWith(
                                    color: const Color(0xFFAF52DE),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            if (snap.table.preBookedGuestName.isNotEmpty ||
                                snap.table.preBookedTime.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (snap.table.preBookedGuestName.isNotEmpty)
                                    snap.table.preBookedGuestName,
                                  if (snap.table.preBookedTime.isNotEmpty)
                                    snap.table.preBookedTime,
                                ].join(' • '),
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            if (snap.table.preBookedNote.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                snap.table.preBookedNote,
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    Text(
                      snap.table.isPreBooked
                          ? 'Seat Reserved Guests'
                          : 'Ready to Seat',
                      style: AppTextStyles.h3.copyWith(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Choose guest count to open this table.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceDefault,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Guests',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _StepperButton(
                                icon: LucideIcons.minus,
                                onPressed: selectedGuests > 1
                                    ? () => setState(
                                        () => _vacantGuestCount =
                                            selectedGuests - 1,
                                      )
                                    : null,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                child: Text(
                                  '$selectedGuests',
                                  style: AppTextStyles.monoMedium.copyWith(
                                    color: tokens.primary,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: AppTextStyles.tabular,
                                  ),
                                ),
                              ),
                              _StepperButton(
                                icon: LucideIcons.plus,
                                onPressed: selectedGuests < maxSeats
                                    ? () => setState(
                                        () => _vacantGuestCount =
                                            selectedGuests + 1,
                                      )
                                    : null,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    _PrimaryApricotCta(
                      label: 'Seat Guests & Start Order',
                      icon: LucideIcons.utensilsCrossed,
                      onPressed: () => widget.onAddOrder(selectedGuests),
                    ),
                    if (widget.onTogglePreBooked != null) ...[
                      const SizedBox(height: 10),
                      PgButton(
                        key: ValueKey('floor_prebook_btn_${snap.table.code}'),
                        label: snap.table.isPreBooked
                            ? 'Release Pre-Booking'
                            : 'Mark Table Pre-Booked',
                        icon: snap.table.isPreBooked
                            ? LucideIcons.calendarX2
                            : LucideIcons.calendarClock,
                        variant: PgButtonVariant.outline,
                        expand: true,
                        onPressed: widget.onTogglePreBooked,
                      ),
                    ],
                    const SizedBox(height: 8),
                    PgAsyncInkWell(
                      key: const ValueKey('inspector_open_table_btn'),
                      borderRadius: AppRadius.controlBorder,
                      showProgressBar: false,
                      onTap: () => widget.onSeatOnly(selectedGuests),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Text(
                          'Open Table & Generate Guest PIN',
                          textAlign: TextAlign.center,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveState(PgDesignTokens tokens, TableLiveSnapshot snap) {
    final session = snap.session;
    final hasDraftCart =
        snap.effectiveStatus == TableStatus.draftCart ||
        (session != null &&
            session.status == SessionStatus.draftQr &&
            session.draftItems.isNotEmpty);

    final hasTracked = snap.trackedItems.isNotEmpty;
    final draftItems = !hasTracked
        ? (session?.draftItems.where((i) => !i.isVoided).toList() ??
              const <OrderLineItem>[])
        : const <OrderLineItem>[];

    final unservedTracked = snap.trackedItems
        .where((t) => !t.isServed)
        .toList();
    final servedTracked = snap.trackedItems.where((t) => t.isServed).toList();
    final orderedDisplay = [...unservedTracked, ...servedTracked];
    final serveProgress = snap.totalTrackedLines == 0
        ? 0.0
        : snap.servedLineCount / snap.totalTrackedLines;

    final totalDisplay = PgFormatters.inr(
      snap.total,
      symbol: widget.currencySymbol,
      trimZeroDecimals: true,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeaderRow(tokens: tokens, snap: snap, isActive: true),
        Divider(height: 1, color: tokens.hairlineBorder),
        if (session != null && session.isOpen)
          Container(
            key: const ValueKey('inspector_table_pin_badge'),
            margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.primary.withValues(alpha: 0.12),
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: tokens.primary.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.keyRound, size: 16, color: tokens.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'GUEST TABLE PIN (v${session.pinVersion})',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          letterSpacing: 0.8,
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        (session.tablePin ?? '').isNotEmpty
                            ? session.tablePin!
                            : '----',
                        style: AppTextStyles.monoLarge.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3,
                          color: tokens.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onRotateTablePin != null)
                  PgButton(
                    key: const ValueKey('inspector_rotate_pin_btn'),
                    label: 'Rotate PIN',
                    icon: LucideIcons.refreshCw,
                    compact: true,
                    variant: PgButtonVariant.outline,
                    onPressed: widget.onRotateTablePin,
                  ),
              ],
            ),
          ),
        if (hasDraftCart && widget.canVerifyCustomerSession)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: PgButton(
              label: 'Verify Draft Cart',
              icon: LucideIcons.clipboardCheck,
              variant: PgButtonVariant.secondary,
              expand: true,
              compact: true,
              onPressed: widget.onVerifyDraft,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'RUNNING ORDER',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.9,
                      color: tokens.textMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${snap.activeGuestCount}p • ${snap.itemCount} items',
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        color: tokens.textSecondary,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ),
                ],
              ),
              if (hasTracked) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: AppRadius.pillBorder,
                  child: LinearProgressIndicator(
                    value: serveProgress,
                    minHeight: 4,
                    backgroundColor: tokens.surfaceHigh,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      snap.allOrderedItemsServed
                          ? tokens.primary
                          : tokens.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _StageCountChip(
                      label: 'Served',
                      count: snap.servedLineCount,
                      color: tokens.primary,
                    ),
                    if (snap.readyLineCount > 0)
                      _StageCountChip(
                        label: 'Ready',
                        count: snap.readyLineCount,
                        color: tokens.primary,
                      ),
                    if (snap.processingLineCount > 0)
                      _StageCountChip(
                        label: 'Processing',
                        count: snap.processingLineCount,
                        color: tokens.secondary,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: !hasTracked && draftItems.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      'Guests seated. Tap + Add Items to fire the first KOT.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                        fontSize: 13,
                      ),
                    ),
                  ),
                )
              : hasTracked
              ? Column(
                  children: [
                    if (snap.readyLineCount > 0 &&
                        widget.onServeAllReady != null)
                      Container(
                        key: ValueKey('inspector_serve_ready_${snap.table.id}'),
                        margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primary.withValues(alpha: 0.14),
                          borderRadius: AppRadius.controlBorder,
                          border: Border.all(
                            color: tokens.primary.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.bellRing,
                              size: 14,
                              color: tokens.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${snap.readyLineCount} Ready at Kitchen',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            PgButton(
                              label: 'Serve Ready',
                              variant: PgButtonVariant.secondary,
                              compact: true,
                              onPressed: widget.onServeAllReady,
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                        itemCount: orderedDisplay.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final tracked = orderedDisplay[index];
                          return _OrderLineRow(
                            item: tracked.item,
                            currencySymbol: widget.currencySymbol,
                            kotNumber: tracked.kotNumber,
                            stageLabel: tracked.stageLabel,
                            isServed: tracked.isServed,
                            isReady: tracked.isReady,
                            onToggleServed: widget.onToggleItemServed == null
                                ? null
                                : () => widget.onToggleItemServed!(
                                    tracked.kotId,
                                    tracked.itemIndex,
                                  ),
                          );
                        },
                      ),
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  itemCount: draftItems.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) => _OrderLineRow(
                    item: draftItems[index],
                    currencySymbol: widget.currencySymbol,
                    stageLabel: 'Draft QR',
                  ),
                ),
        ),
        Divider(height: 1, color: tokens.hairlineBorder),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    'Total',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 15,
                      color: tokens.textSecondary,
                    ),
                  ),
                  PgAnimatedNumber(
                    value: snap.total,
                    formatter: (v) => PgFormatters.inr(
                      v,
                      symbol: widget.currencySymbol,
                    ),
                    style: AppTextStyles.h2.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ],
              ),
              if (snap.tax > 0) ...[
                const SizedBox(height: 3),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Subtotal ${PgFormatters.inr(snap.subtotal, symbol: widget.currencySymbol)} • GST ${PgFormatters.inr(snap.tax, symbol: widget.currencySymbol)}',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11,
                      color: tokens.textMuted,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _SecondaryDockButton(
                      label: '+ Add Items',
                      onPressed: () => widget.onAddOrder(snap.activeGuestCount),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SecondaryDockButton(
                      label: 'Print KOT',
                      onPressed: widget.onPrintKot,
                    ),
                  ),
                ],
              ),
              if (widget.canCloseSession) ...[
                const SizedBox(height: 10),
                if (snap.canSettleTable)
                  _PrimaryApricotCta(
                    label: 'PAY & SETTLE • $totalDisplay',
                    onPressed: widget.onSettleBill,
                  )
                else
                  Container(
                    key: ValueKey('table_settle_locked_${snap.table.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.secondary.withValues(
                        alpha: tokens.isDark ? 0.14 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tokens.secondary.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.lock,
                          size: 15,
                          color: tokens.secondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            snap.linkedKots.isEmpty
                                ? 'Verify draft cart & serve KOT items to unlock Settlement.'
                                : '${snap.unservedLineCount} of ${snap.totalTrackedLines} item${snap.totalTrackedLines == 1 ? '' : 's'} not served yet. Mark all KOT items Served to settle.',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.secondary,
                              fontWeight: FontWeight.w600,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _StageCountChip extends StatelessWidget {
  const _StageCountChip({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Text(
        '$label: $count',
        style: AppTextStyles.monoSmall.copyWith(
          fontSize: 10.5,
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _OrderLineRow extends StatelessWidget {
  const _OrderLineRow({
    required this.item,
    required this.currencySymbol,
    this.kotNumber,
    this.stageLabel,
    this.isServed = false,
    this.isReady = false,
    this.onToggleServed,
  });

  final OrderLineItem item;
  final String currencySymbol;
  final String? kotNumber;
  final String? stageLabel;
  final bool isServed;
  final bool isReady;
  final VoidCallback? onToggleServed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final primaryTextColor = tokens.textPrimary;

    final modifierParts = <String>[
      if (item.variantName != null && item.variantName!.trim().isNotEmpty)
        item.variantName!.trim(),
      if (item.addOns.isNotEmpty)
        item.addOns.map((a) => '+${a.name}').join(', '),
      if (item.notes.trim().isNotEmpty) item.notes.trim(),
    ];
    final modifierLine = modifierParts.join(' • ');

    final badgeColor = isServed
        ? tokens.primary
        : (isReady ? tokens.primary : tokens.secondary);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: '${item.qty}x ${item.name}',
                child: Text(
                  '${item.qty}x ${item.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontSize: 14,
                    color: primaryTextColor,
                  ),
                ),
              ),
              if (modifierLine.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  modifierLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11.5,
                    color: tokens.textMuted,
                  ),
                ),
              ],
              if (stageLabel != null) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (onToggleServed != null)
                      InkWell(
                        borderRadius: AppRadius.pillBorder,
                        onTap: onToggleServed,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(
                              alpha: isServed ? 0.2 : 0.14,
                            ),
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(
                              color: badgeColor.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            isServed
                                ? 'Served ✓'
                                : '$stageLabel · Tap to Serve',
                            style: AppTextStyles.label.copyWith(
                              fontSize: 10,
                              color: badgeColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(
                            color: badgeColor.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          isServed ? 'Served ✓' : stageLabel!,
                          style: AppTextStyles.label.copyWith(
                            fontSize: 10,
                            color: badgeColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (kotNumber != null && kotNumber!.isNotEmpty)
                      Text(
                        kotNumber!,
                        style: AppTextStyles.monoSmall.copyWith(
                          fontSize: 10,
                          color: tokens.textMuted,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          PgFormatters.inr(
            item.lineSubtotal,
            symbol: currencySymbol,
            trimZeroDecimals: true,
          ),
          style: AppTextStyles.bodyMedium.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: primaryTextColor,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }
}

class _InspectorStatusPill extends StatefulWidget {
  const _InspectorStatusPill({
    required this.label,
    required this.color,
    required this.startedAt,
    required this.fallbackElapsed,
  });

  final String label;
  final Color color;
  final DateTime? startedAt;
  final Duration fallbackElapsed;

  @override
  State<_InspectorStatusPill> createState() => _InspectorStatusPillState();
}

class _InspectorStatusPillState extends State<_InspectorStatusPill> {
  Timer? _timer;
  late Duration _elapsed;

  @override
  void initState() {
    super.initState();
    _elapsed = _computeElapsed();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _InspectorStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startedAt != widget.startedAt ||
        oldWidget.fallbackElapsed != widget.fallbackElapsed) {
      _elapsed = _computeElapsed();
      _syncTimer();
    }
  }

  Duration _computeElapsed() {
    final start = widget.startedAt;
    if (start == null) return widget.fallbackElapsed;
    final diff = DateTime.now().difference(start);
    return diff.isNegative ? Duration.zero : diff;
  }

  void _syncTimer() {
    if (PgMotion.isTestEnvironment || widget.startedAt == null) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final next = _computeElapsed();
      if (next.inMinutes != _elapsed.inMinutes) {
        setState(() => _elapsed = next);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatShort(Duration d) {
    if (d.inHours >= 1) {
      return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    }
    return '${d.inMinutes}m';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: widget.color.withValues(alpha: 0.14),
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: widget.color.withValues(alpha: 0.55)),
          boxShadow: tokens.isDark && !reduced
              ? [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.22),
                    blurRadius: 10,
                    spreadRadius: 0,
                  ),
                ]
              : const [],
        ),
        child: Text(
          '${widget.label} • ${_formatShort(_elapsed)}',
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: widget.color,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ),
    );
  }
}

class _SecondaryDockButton extends StatelessWidget {
  const _SecondaryDockButton({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final FutureOr<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bg = tokens.surfaceHigh;

    return PgPressable(
      passThroughPointers: true,
      pressedScale: 0.97,
      borderRadius: BorderRadius.circular(12),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: PgAsyncInkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: tokens.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryApricotCta extends StatefulWidget {
  const _PrimaryApricotCta({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final FutureOr<void> Function() onPressed;
  final IconData? icon;

  @override
  State<_PrimaryApricotCta> createState() => _PrimaryApricotCtaState();
}

class _PrimaryApricotCtaState extends State<_PrimaryApricotCta> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bg = tokens.primary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        passThroughPointers: true,
        pressedScale: 0.97,
        enableHoverTint: false,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          height: 48,
          decoration: BoxDecoration(
            color: _hovered ? tokens.primaryPressed : bg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: PgAsyncInkWell(
              onTap: widget.onPressed,
              borderRadius: BorderRadius.circular(12),
              progressColor: tokens.onPrimary,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.icon != null) ...[
                        Icon(
                          widget.icon,
                          size: 16,
                          color: tokens.onPrimary,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: tokens.onPrimary,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: tokens.surfaceHigh,
      borderRadius: BorderRadius.circular(8),
      child: PgAsyncInkWell(
        borderRadius: BorderRadius.circular(8),
        showProgressBar: false,
        onTap: onPressed,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Icon(
            icon,
            size: 15,
            color: onPressed == null ? tokens.textMuted : tokens.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _MenuEntry extends StatelessWidget {
  const _MenuEntry({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTextStyles.h2.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
            fontSize: 11.5,
          ),
        ),
      ],
    );
  }
}
