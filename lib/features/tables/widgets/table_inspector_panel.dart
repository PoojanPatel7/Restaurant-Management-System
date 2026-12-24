import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import 'table_live_snapshot.dart';

/// Docked right-hand live inspector panel (Desktop) or modal sheet content (Mobile/Tablet)
/// showing real-time KOT/draft items, server metadata, and POS action triggers.
class TableInspectorPanel extends StatefulWidget {
  const TableInspectorPanel({
    super.key,
    required this.snapshot,
    required this.visibleSnapshots,
    required this.currencySymbol,
    required this.canManageTables,
    required this.canCloseSession,
    required this.canVerifyCustomerSession,
    required this.isModalSheet,
    required this.onSelectTable,
    required this.onClearSelection,
    required this.onVerifyDraft,
    required this.onAddOrder,
    required this.onPrintInterim,
    required this.onViewKots,
    required this.onSettleBill,
    required this.onViewQr,
    required this.onFreeTable,
    required this.onEditTable,
    required this.onDeleteTable,
  });

  final TableLiveSnapshot? snapshot;
  final List<TableLiveSnapshot> visibleSnapshots;
  final String currencySymbol;
  final bool canManageTables;
  final bool canCloseSession;
  final bool canVerifyCustomerSession;
  final bool isModalSheet;
  final ValueChanged<TableLiveSnapshot> onSelectTable;
  final VoidCallback onClearSelection;
  final VoidCallback onVerifyDraft;
  final void Function(int guestCount) onAddOrder;
  final VoidCallback onPrintInterim;
  final VoidCallback onViewKots;
  final VoidCallback onSettleBill;
  final VoidCallback onViewQr;
  final VoidCallback onFreeTable;
  final VoidCallback onEditTable;
  final VoidCallback onDeleteTable;

  @override
  State<TableInspectorPanel> createState() => _TableInspectorPanelState();
}

class _TableInspectorPanelState extends State<TableInspectorPanel> {
  int _vacantGuestCount = 2;
  String? _lastTableId;

  @override
  void didUpdateWidget(covariant TableInspectorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextId = widget.snapshot?.table.id;
    if (nextId != _lastTableId) {
      _lastTableId = nextId;
      final cap = widget.snapshot?.table.capacity ?? 4;
      _vacantGuestCount = cap.clamp(1, 16);
    }
  }

  @override
  void initState() {
    super.initState();
    _lastTableId = widget.snapshot?.table.id;
    _vacantGuestCount = (widget.snapshot?.table.capacity ?? 4).clamp(1, 16);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final snap = widget.snapshot;

    final panelBody = snap == null
        ? _buildEmptyOverview(tokens)
        : (snap.effectiveStatus == TableStatus.free && snap.linkedKots.isEmpty
              ? _buildVacantInspector(tokens, snap)
              : _buildRunningInspector(tokens, snap));

    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        borderRadius: widget.isModalSheet
            ? const BorderRadius.vertical(top: Radius.circular(20))
            : BorderRadius.circular(16),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: panelBody,
    );
  }

  Widget _buildEmptyOverview(PgDesignTokens tokens) {
    final freeTables = widget.visibleSnapshots
        .where((s) => s.effectiveStatus == TableStatus.free)
        .toList();
    final activeTables = widget.visibleSnapshots
        .where((s) => s.effectiveStatus != TableStatus.free)
        .toList();
    final runningSales = activeTables.fold<double>(
      0,
      (sum, s) => sum + s.total,
    );

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: tokens.primaryTint,
              borderRadius: AppRadius.cardBorder,
              border: Border.all(
                color: tokens.primary.withValues(alpha: 0.35),
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              LucideIcons.armchair,
              size: 24,
              color: tokens.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Floor Command Inspector',
            style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Select any table on the floor plan to manage orders or settle bills',
            style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.surfaceDefault,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Column(
              children: [
                _MetricLine(
                  label: 'Active Tables',
                  value: '${activeTables.length} / ${widget.visibleSnapshots.length}',
                ),
                const SizedBox(height: AppSpacing.sm),
                _MetricLine(
                  label: 'Available Tables',
                  value: '${freeTables.length}',
                  valueColor: tokens.primary,
                ),
                const SizedBox(height: AppSpacing.sm),
                _MetricLine(
                  label: 'Open Floor Balance',
                  value: PgFormatters.inr(
                    runningSales,
                    symbol: widget.currencySymbol,
                  ),
                  valueColor: tokens.secondary,
                ),
              ],
            ),
          ),
          if (freeTables.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              'QUICK SEAT SUGGESTION',
              style: AppTextStyles.label.copyWith(color: tokens.textMuted),
            ),
            const SizedBox(height: AppSpacing.sm),
            PgButton(
              label:
                  'Select ${freeTables.first.table.code} (${freeTables.first.table.capacity}p ${freeTables.first.table.effectiveShape.label})',
              icon: LucideIcons.sparkles,
              variant: PgButtonVariant.outline,
              expand: true,
              onPressed: () => widget.onSelectTable(freeTables.first),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVacantInspector(PgDesignTokens tokens, TableLiveSnapshot snap) {
    final table = snap.table;
    final maxSeats = (table.capacity > 4 ? table.capacity : 16).clamp(2, 24);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(tokens, table, snap.visualState),
        Divider(height: 1, color: tokens.hairlineBorder),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                        children: [
                          Icon(
                            LucideIcons.checkCircle2,
                            size: 16,
                            color: tokens.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Vacant & Ready to Seat',
                              style: AppTextStyles.h3.copyWith(
                                color: tokens.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        '${table.name} seats up to ${table.capacity} guests. Adjust party size below or let guests scan the table QR tent.',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Party Size',
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Row(
                            children: [
                              _StepIconButton(
                                icon: LucideIcons.minus,
                                onPressed: _vacantGuestCount > 1
                                    ? () => setState(() => _vacantGuestCount--)
                                    : null,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                ),
                                child: Text(
                                  '$_vacantGuestCount',
                                  style: AppTextStyles.monoMedium.copyWith(
                                    color: tokens.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              _StepIconButton(
                                icon: LucideIcons.plus,
                                onPressed: _vacantGuestCount < maxSeats
                                    ? () => setState(() => _vacantGuestCount++)
                                    : null,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                PgButton(
                  label: 'Seat Guests / Start Order',
                  icon: LucideIcons.utensilsCrossed,
                  variant: PgButtonVariant.primary,
                  expand: true,
                  onPressed: () => widget.onAddOrder(_vacantGuestCount),
                ),
                if (widget.canManageTables) ...[
                  const SizedBox(height: AppSpacing.sm),
                  PgButton(
                    label: 'View QR Tent',
                    icon: LucideIcons.qrCode,
                    variant: PgButtonVariant.outline,
                    expand: true,
                    onPressed: widget.onViewQr,
                  ),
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
                          onPressed: widget.onEditTable,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: PgButton(
                          label: 'Delete',
                          icon: LucideIcons.trash2,
                          variant: PgButtonVariant.danger,
                          onPressed: widget.onDeleteTable,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRunningInspector(PgDesignTokens tokens, TableLiveSnapshot snap) {
    final table = snap.table;
    final status = snap.effectiveStatus;
    final session = snap.session;
    final visual = snap.visualState;
    final accent = visual.accentColor(tokens);
    final hasDraftCart =
        status == TableStatus.draftCart ||
        (session != null &&
            session.status == SessionStatus.draftQr &&
            session.draftItems.isNotEmpty);

    final totalTrackedLines = snap.totalTrackedLines;
    final servedLineCount = snap.servedLineCount;
    final unservedLineCount = snap.unservedLineCount;
    final activeItems = snap.linkedKots.isNotEmpty
        ? snap.linkedKots
              .expand((k) => k.items.where((i) => !i.isVoided))
              .toList()
        : (session?.draftItems.where((i) => !i.isVoided).toList() ??
              const <OrderLineItem>[]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(tokens, table, visual),
        Divider(height: 1, color: tokens.hairlineBorder),

        // Status Banner + Meta
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            visual == FloorVisualState.rush
                                ? LucideIcons.flame
                                : LucideIcons.activity,
                            size: 15,
                            color: accent,
                          ),
                          const SizedBox(width: AppSpacing.xs + 2),
                          Flexible(
                            child: Text(
                              status.label,
                              style: AppTextStyles.caption.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w800,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    RepaintBoundary(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.clock, size: 13, color: accent),
                          const SizedBox(width: 4),
                          Text(
                            PgFormatters.elapsed(snap.elapsed),
                            style: AppTextStyles.monoSmall.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '${snap.activeGuestCount} Guests • Server: ${snap.waiterName ?? "Unassigned"} • ${snap.linkedKots.length} KOT',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (snap.linkedKots.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: snap.linkedKots.map((k) {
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
            ],
          ),
        ),

        // Scrollable Running Order Items
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.surfaceDefault,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  hasDraftCart && snap.linkedKots.isEmpty
                      ? 'Customer Draft Cart (${snap.itemCount} items)'
                      : 'Running Order (${snap.itemCount} items)',
                  style: AppTextStyles.label.copyWith(
                    color: tokens.textMuted,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Expanded(
                  child: activeItems.isEmpty
                      ? Center(
                          child: Text(
                            'No items fired yet. Tap Add / Manage Order below.',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textMuted,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.separated(
                          itemCount: snap.trackedItems.isNotEmpty
                              ? snap.trackedItems.length
                              : activeItems.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 12,
                            color: tokens.hairlineBorder.withValues(alpha: 0.6),
                          ),
                          itemBuilder: (context, index) {
                            final tracked = snap.trackedItems.isNotEmpty
                                ? snap.trackedItems[index]
                                : null;
                            final line = tracked?.item ?? activeItems[index];
                            final badgeColor = tracked == null
                                ? tokens.secondary
                                : (tracked.isServed
                                      ? tokens.primary
                                      : (tracked.isReady
                                            ? tokens.primary
                                            : tokens.secondary));
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${line.qty}×',
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        line.name,
                                        style: AppTextStyles.caption.copyWith(
                                          color: tokens.textPrimary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (line.variantName != null &&
                                          line.variantName!.isNotEmpty)
                                        Text(
                                          line.variantName!,
                                          style: AppTextStyles.caption.copyWith(
                                            color: tokens.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      if (tracked != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          tracked.isServed
                                              ? 'Served ✓'
                                              : tracked.stageLabel,
                                          style: AppTextStyles.label.copyWith(
                                            color: badgeColor,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  PgFormatters.inr(
                                    line.lineSubtotal,
                                    symbol: widget.currencySymbol,
                                  ),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Divider(color: tokens.hairlineBorder),
                const SizedBox(height: AppSpacing.xs),
                _MetricLine(
                  label: 'Subtotal',
                  value: PgFormatters.inr(
                    snap.subtotal,
                    symbol: widget.currencySymbol,
                  ),
                ),
                const SizedBox(height: 2),
                _MetricLine(
                  label: 'Est. GST',
                  value: PgFormatters.inr(
                    snap.tax,
                    symbol: widget.currencySymbol,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Total Balance',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    PgAnimatedNumber(
                      value: snap.total,
                      formatter: (v) => PgFormatters.inr(
                        v,
                        symbol: widget.currencySymbol,
                      ),
                      style: AppTextStyles.monoMedium.copyWith(
                        color: tokens.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Action Dock
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasDraftCart && widget.canVerifyCustomerSession) ...[
                PgButton(
                  label: 'Verify Draft Cart',
                  icon: LucideIcons.clipboardCheck,
                  variant: PgButtonVariant.secondary,
                  expand: true,
                  onPressed: widget.onVerifyDraft,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              PgButton(
                label: 'Add / Manage Order',
                icon: LucideIcons.plus,
                variant: PgButtonVariant.outline,
                expand: true,
                onPressed: () => widget.onAddOrder(snap.activeGuestCount),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: PgButton(
                      label: 'Print Interim',
                      icon: LucideIcons.printer,
                      variant: PgButtonVariant.outline,
                      compact: true,
                      onPressed:
                          snap.itemCount > 0 ? widget.onPrintInterim : null,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: PgButton(
                      label: snap.linkedKots.isNotEmpty
                          ? 'View KOTs'
                          : 'View QR Tent',
                      icon: snap.linkedKots.isNotEmpty
                          ? LucideIcons.chefHat
                          : LucideIcons.qrCode,
                      variant: PgButtonVariant.outline,
                      compact: true,
                      onPressed: snap.linkedKots.isNotEmpty
                          ? widget.onViewKots
                          : widget.onViewQr,
                    ),
                  ),
                ],
              ),
              if (widget.canCloseSession) ...[
                const SizedBox(height: AppSpacing.sm),
                if (snap.canSettleTable)
                  PgButton(
                    label:
                        'Pay & Settle • ${PgFormatters.inr(snap.total, symbol: widget.currencySymbol, trimZeroDecimals: true)}',
                    icon: LucideIcons.receiptText,
                    variant: PgButtonVariant.primary,
                    expand: true,
                    onPressed: widget.onSettleBill,
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: tokens.secondary.withValues(alpha: 0.14),
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(
                        color: tokens.secondary.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      totalTrackedLines == 0
                          ? 'Verify & serve KOT items to unlock billing.'
                          : '$servedLineCount/$totalTrackedLines Served · $unservedLineCount item(s) still processing.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: 2,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  if (widget.canManageTables)
                    PgAsyncInkWell(
                      borderRadius: AppRadius.controlBorder,
                      showProgressBar: false,
                      onTap: widget.onViewQr,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.qrCode,
                              size: 14,
                              color: tokens.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'View QR Tent',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (widget.canCloseSession || widget.canManageTables)
                    PgAsyncInkWell(
                      borderRadius: AppRadius.controlBorder,
                      showProgressBar: false,
                      onTap: widget.onFreeTable,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.rotateCcw,
                              size: 14,
                              color: tokens.secondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Reset Free',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.secondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (widget.canManageTables)
                    PgAsyncInkWell(
                      borderRadius: AppRadius.controlBorder,
                      showProgressBar: false,
                      onTap: widget.onEditTable,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.pencil,
                              size: 14,
                              color: tokens.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Edit',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(
    PgDesignTokens tokens,
    TableModel table,
    FloorVisualState visual,
  ) {
    return Padding(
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
                  'Selected: Table ${table.code}',
                  style: AppTextStyles.h3.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${table.capacity}p ${table.effectiveShape.label} • Zone: ${table.zone}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          PgAsyncIconButton(
            tooltip: 'Close Inspector',
            showSuccessFeedback: false,
            onPressed: widget.onClearSelection,
            icon: Icon(LucideIcons.x, size: 18, color: tokens.textSecondary),
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricLine extends StatelessWidget {
  const _MetricLine({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: AppTextStyles.monoSmall.copyWith(
            color: valueColor ?? tokens.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _StepIconButton extends StatelessWidget {
  const _StepIconButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      borderRadius: AppRadius.controlBorder,
      showProgressBar: false,
      onTap: onPressed,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: tokens.surfaceHigh,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 15,
          color: onPressed != null ? tokens.textPrimary : tokens.textMuted,
        ),
      ),
    );
  }
}
