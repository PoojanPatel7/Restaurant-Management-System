import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';

const List<String> kWaiterQuickNotePresets = <String>[
  'Less Spicy',
  'No Onion',
  'Extra Crispy',
];

/// Docked or modal-sheet Waiter KOT cart panel featuring [PgQtyStepper] rows,
/// quick preset kitchen notes (`Less Spicy`, `No Onion`, `Extra Crispy`),
/// custom notes, guest counter for fresh tables, and anti-double-click
/// Quick 1-tap dietary / kitchen prep tags tailored for Indian kitchens.
const List<String> kDietaryPrepTags = <String>[
  'Jain',
  'Swaminarayan',
  'No Onion/Garlic',
];

/// Split-pane Waiter KOT cart panel displaying the active table header, guest
/// `SEND TO KITCHEN` action.
class WaiterKotCartPanel extends StatelessWidget {
  const WaiterKotCartPanel({
    super.key,
    required this.table,
    required this.hasActiveSession,
    required this.guestCount,
    required this.cart,
    required this.cartTotal,
    required this.itemCount,
    required this.currencySymbol,
    required this.ticketNoteController,
    required this.actionGuard,
    required this.onUpdateQty,
    required this.onEditItemNote,
    this.onTogglePrepTag,
    required this.onChangeGuestCount,
    required this.onClearCart,
    required this.onSendKot,
    this.errorMessage,
    this.scrollController,
    this.onCloseSheet,
  });

  final TableModel table;
  final bool hasActiveSession;
  final int guestCount;
  final List<OrderLineItem> cart;
  final double cartTotal;
  final int itemCount;
  final String currencySymbol;
  final TextEditingController ticketNoteController;
  final PgActionGuard actionGuard;
  final void Function(int index, int delta) onUpdateQty;
  final Future<void> Function(int index) onEditItemNote;
  final void Function(int index, String tag)? onTogglePrepTag;
  final ValueChanged<int> onChangeGuestCount;
  final Future<void> Function() onClearCart;
  final Future<void> Function() onSendKot;
  final String? errorMessage;
  final ScrollController? scrollController;
  final VoidCallback? onCloseSheet;

  String get _kotActionKey => 'waiter_kot_${table.id}';
  String get _clearActionKey => 'waiter_clear_${table.id}';

  void _toggleTicketPreset(String preset) {
    final current = ticketNoteController.text.trim();
    final parts = current
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.any((p) => p.toLowerCase() == preset.toLowerCase())) {
      parts.removeWhere((p) => p.toLowerCase() == preset.toLowerCase());
    } else {
      parts.add(preset);
    }
    ticketNoteController.text = parts.join(', ');
    ticketNoteController.selection = TextSelection.collapsed(
      offset: ticketNoteController.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);

    final tableSubtitle = table.name.trim().isNotEmpty
        ? '${table.name.trim()} • $guestCount ${guestCount == 1 ? 'Guest' : 'Guests'}'
        : '${table.zone} • $guestCount ${guestCount == 1 ? 'Guest' : 'Guests'}';

    final formattedTotal = PgFormatters.inr(
      cartTotal,
      symbol: currencySymbol,
      trimZeroDecimals: true,
    );
    final sendLabel =
        'SEND TO KITCHEN • $itemCount ${itemCount == 1 ? 'Item' : 'Items'} • $formattedTotal';

    return ListenableBuilder(
      listenable: Listenable.merge([actionGuard, ticketNoteController]),
      builder: (context, _) {
        final isLocked = actionGuard.isLocked;
        final activeKey = actionGuard.activeKey;
        bool siblingLocked(Object key) => isLocked && activeKey != key;
        final activeNoteLower = ticketNoteController.text.toLowerCase();

        return Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: onCloseSheet != null
                ? const BorderRadius.vertical(top: Radius.circular(20))
                : BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Header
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
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'New KOT • ${table.code}',
                                style: AppTextStyles.h3.copyWith(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurface,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: hasActiveSession
                                      ? colors.primaryContainer
                                      : colors.secondaryContainer,
                                  borderRadius: AppRadius.pillBorder,
                                ),
                                child: Text(
                                  hasActiveSession ? 'Add-On' : 'New Table',
                                  style: AppTextStyles.label.copyWith(
                                    fontSize: 10,
                                    color: hasActiveSession
                                        ? colors.primary
                                        : colors.secondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tableSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!hasActiveSession) ...[
                      PgQtyStepper(
                        value: guestCount,
                        compact: true,
                        decrementTooltip: 'Decrease guests',
                        incrementTooltip: 'Increase guests',
                        onDecrement: !isLocked && guestCount > 1
                            ? () => onChangeGuestCount(guestCount - 1)
                            : null,
                        onIncrement: !isLocked &&
                                guestCount <
                                    (table.capacity * 2).clamp(2, 24)
                            ? () => onChangeGuestCount(guestCount + 1)
                            : null,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                    PgAsyncIconButton(
                      key: ValueKey('waiter_clear_cart_${table.id}'),
                      tooltip: 'Clear Cart',
                      guard: actionGuard,
                      actionKey: _clearActionKey,
                      showSuccessFeedback: false,
                      color: colors.error,
                      onPressedAsync:
                          (cart.isEmpty || siblingLocked(_clearActionKey))
                          ? null
                          : onClearCart,
                      icon: Icon(
                        LucideIcons.trash2,
                        size: 18,
                        color: cart.isEmpty
                            ? colors.onSurfaceVariant.withValues(alpha: 0.4)
                            : colors.error,
                      ),
                    ),
                    if (onCloseSheet != null)
                      PgAsyncIconButton(
                        tooltip: 'Close',
                        showSuccessFeedback: false,
                        onPressed: isLocked ? null : onCloseSheet,
                        icon: Icon(
                          LucideIcons.x,
                          size: 20,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),

              // 2. Queued Items + Notes
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    if (cart.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.xl,
                          horizontal: AppSpacing.lg,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: AppRadius.cardBorder,
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              LucideIcons.utensils,
                              size: 26,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Tap any dish on the menu to queue items for ${table.code}',
                              textAlign: TextAlign.center,
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Column(
                        children: [
                          for (var i = 0; i < cart.length; i++) ...[
                            _WaiterCartRow(
                              item: cart[i],
                              currencySymbol: currencySymbol,
                              locked: isLocked,
                              onDecrement: () => onUpdateQty(i, -1),
                              onIncrement: () => onUpdateQty(i, 1),
                              onTapNote: () => unawaited(onEditItemNote(i)),
                              onTogglePrepTag: onTogglePrepTag == null
                                  ? null
                                  : (tag) => onTogglePrepTag!(i, tag),
                            ),
                            if (i < cart.length - 1)
                              const SizedBox(height: AppSpacing.sm),
                          ],
                        ],
                      ),
                    const SizedBox(height: AppSpacing.md),

                    // Order-level Quick Kitchen Notes
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                LucideIcons.messageSquarePlus,
                                size: 14,
                                color: colors.primary,
                              ),
                              const SizedBox(width: AppSpacing.xs + 2),
                              Text(
                                'Kitchen Note',
                                style: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurface,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final preset in kWaiterQuickNotePresets)
                                _PresetNoteChip(
                                  label: preset,
                                  selected: activeNoteLower.contains(
                                    preset.toLowerCase(),
                                  ),
                                  enabled: !isLocked,
                                  onTap: () => _toggleTicketPreset(preset),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextField(
                            key: const ValueKey('waiter_ticket_note_input'),
                            controller: ticketNoteController,
                            enabled: !isLocked,
                            maxLines: 2,
                            minLines: 1,
                            maxLength: 200,
                            buildCounter: (
                              _, {
                              required currentLength,
                              required isFocused,
                              maxLength,
                            }) => null,
                            style: AppTextStyles.caption.copyWith(
                              color: colors.onSurface,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Custom note (e.g., Serve starters first)',
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (errorMessage != null) ...[
                      const SizedBox(height: AppSpacing.sm + 2),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm + 2),
                        decoration: BoxDecoration(
                          color: colors.errorContainer,
                          borderRadius: AppRadius.controlBorder,
                          border: Border.all(
                            color: colors.error.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.alertCircle,
                              size: 16,
                              color: colors.error,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                errorMessage!,
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.error,
                                  fontWeight: FontWeight.w600,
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

              // 3. Pinned Bottom SEND TO KITCHEN CTA
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border(
                    top: BorderSide(color: colors.outlineVariant),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: AppRadius.controlBorder,
                      boxShadow: cart.isNotEmpty && !isLocked
                          ? tokens.subtleGlow(
                              colors.primary,
                              intensity: 0.45,
                              reducedMotion: reducedMotion,
                            )
                          : const [],
                    ),
                    child: PgButton(
                      key: onCloseSheet != null
                          ? const ValueKey('waiter_sheet_fire_kot_button')
                          : const ValueKey('waiter_fire_kot_button'),
                      label: sendLabel,
                      loadingLabel: 'Sending KOT...',
                      icon: LucideIcons.send,
                      expand: true,
                      guard: actionGuard,
                      actionKey: _kotActionKey,
                      showSuccessFeedback: true,
                      onPressedAsync:
                          (cart.isEmpty || siblingLocked(_kotActionKey))
                          ? null
                          : onSendKot,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WaiterCartRow extends StatelessWidget {
  const _WaiterCartRow({
    required this.item,
    required this.currencySymbol,
    required this.locked,
    required this.onDecrement,
    required this.onIncrement,
    required this.onTapNote,
    this.onTogglePrepTag,
  });

  final OrderLineItem item;
  final String currencySymbol;
  final bool locked;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onTapNote;
  final ValueChanged<String>? onTogglePrepTag;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final hasNote = item.notes.trim().isNotEmpty;
    final mods = <String>[
      if (item.variantName != null && item.variantName!.trim().isNotEmpty)
        item.variantName!.trim(),
      ...item.addOns.map((a) => '+${a.name}'),
    ];

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PgVegIndicator(dietaryType: item.dietaryType, size: 13),
              const SizedBox(width: AppSpacing.xs + 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    if (mods.isNotEmpty)
                      Text(
                        mods.join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              PgQtyStepper(
                value: item.qty,
                compact: true,
                onDecrement: locked ? null : onDecrement,
                onIncrement: locked ? null : onIncrement,
              ),
              const SizedBox(width: AppSpacing.sm),
              SizedBox(
                width: 68,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      PgFormatters.inr(
                        item.lineSubtotal,
                        symbol: currencySymbol,
                        trimZeroDecimals: true,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                    Text(
                      '${item.qty}x ${PgFormatters.inr(item.effectiveUnitPrice, symbol: currencySymbol, trimZeroDecimals: true)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 10.5,
                        color: colors.onSurfaceVariant,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PgPressable(
                enabled: !locked,
                pressedScale: 0.97,
                borderRadius: AppRadius.pillBorder,
                onTap: locked ? null : onTapNote,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 32),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 2,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: hasNote
                        ? colors.secondaryContainer
                        : colors.surfaceContainer,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(
                      color: hasNote
                          ? colors.secondary.withValues(alpha: 0.55)
                          : colors.outlineVariant,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.pencil,
                        size: 11,
                        color: hasNote
                            ? colors.secondary
                            : colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          hasNote ? item.notes : '+ Note',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: hasNote
                                ? colors.secondary
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (onTogglePrepTag != null || item.prepTags.isNotEmpty)
                for (final tag in <String>{
                  ...kDietaryPrepTags,
                  ...item.prepTags,
                })
                  PgPressable(
                    enabled: !locked && onTogglePrepTag != null,
                    pressedScale: 0.97,
                    borderRadius: AppRadius.pillBorder,
                    onTap: (!locked && onTogglePrepTag != null)
                        ? () => onTogglePrepTag!(tag)
                        : null,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 30),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: item.prepTags.contains(tag)
                            ? colors.secondaryContainer
                            : colors.surfaceContainer,
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: item.prepTags.contains(tag)
                              ? colors.secondary.withValues(alpha: 0.6)
                              : colors.outlineVariant,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (item.prepTags.contains(tag)) ...[
                            Icon(
                              LucideIcons.check,
                              size: 11,
                              color: colors.secondary,
                            ),
                            const SizedBox(width: 3),
                          ],
                          Text(
                            tag,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: item.prepTags.contains(tag)
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: item.prepTags.contains(tag)
                                  ? colors.secondary
                                  : colors.onSurfaceVariant,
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
    );
  }
}

class _PresetNoteChip extends StatelessWidget {
  const _PresetNoteChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return PgPressable(
      enabled: enabled,
      pressedScale: 0.96,
      borderRadius: AppRadius.pillBorder,
      onTap: enabled ? onTap : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm + 4,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: selected ? colors.primaryContainer : colors.surfaceContainer,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? colors.primary : colors.onSurface,
          ),
        ),
      ),
    );
  }
}
