import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/storage/json_database.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';

export '../../../core/models/bill_models.dart'
    show DirectBillOrderChannel, HeldDirectBill;

/// SQLite-backed controller persisting parked Direct Bill drafts across restarts.
class HeldDirectBillsNotifier extends StateNotifier<List<HeldDirectBill>> {
  HeldDirectBillsNotifier({JsonDatabase? database})
    : _database = database,
      super(const []) {
    unawaited(_hydrate());
  }

  final JsonDatabase? _database;

  Future<void> _hydrate() async {
    final db = _database;
    if (db == null || !db.isInitialized) return;
    try {
      final loaded = await db.loadHeldBills();
      if (!mounted || loaded.isEmpty) return;
      final existingIds = state.map((b) => b.id).toSet();
      state = [
        ...state,
        ...loaded.where((b) => !existingIds.contains(b.id)),
      ];
    } catch (_) {}
  }

  Future<void> reload() async {
    final db = _database;
    if (db == null || !db.isInitialized) return;
    final loaded = await db.loadHeldBills();
    if (mounted) {
      state = loaded;
    }
  }

  Future<void> holdBill(HeldDirectBill bill) async {
    state = [bill, ...state.where((b) => b.id != bill.id)];
    final db = _database;
    if (db != null && db.isInitialized) {
      await db.upsertHeldBill(bill);
    }
  }

  Future<void> removeHeldBill(String id) async {
    state = state.where((b) => b.id != id).toList(growable: false);
    final db = _database;
    if (db != null && db.isInitialized) {
      await db.deleteHeldBill(id);
    }
  }

  Future<void> clearAll() async {
    state = const [];
    final db = _database;
    if (db != null && db.isInitialized) {
      await db.clearHeldBills();
    }
  }
}

/// Persistent SQLite-backed parked Direct Bill drafts provider.
final heldDirectBillsProvider =
    StateNotifierProvider<HeldDirectBillsNotifier, List<HeldDirectBill>>((ref) {
      JsonDatabase? db;
      try {
        db = ref.watch(jsonDatabaseProvider);
      } catch (_) {}
      return HeldDirectBillsNotifier(database: db);
    });

/// Opens the Held Bills picker sheet/dialog so cashiers can resume or discard
/// parked counter/takeaway carts.
Future<void> showHeldBillsSheet(
  BuildContext context, {
  required String currencySymbol,
  required ValueChanged<HeldDirectBill> onResume,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 720) {
    return showPgModalDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: dialogCtx.pgColors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: dialogCtx.pgColors.outlineVariant),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
          child: _HeldBillsContent(
            currencySymbol: currencySymbol,
            onResume: (bill) {
              Navigator.of(dialogCtx).pop();
              onResume(bill);
            },
          ),
        ),
      ),
    );
  }

  return showPgBottomSheet<void>(
    context: context,
    backgroundColor: context.pgColors.surfaceContainer,
    builder: (sheetCtx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (_, scrollController) => _HeldBillsContent(
        currencySymbol: currencySymbol,
        scrollController: scrollController,
        onResume: (bill) {
          Navigator.of(sheetCtx).pop();
          onResume(bill);
        },
      ),
    ),
  );
}

class _HeldBillsContent extends ConsumerWidget {
  const _HeldBillsContent({
    required this.currencySymbol,
    required this.onResume,
    this.scrollController,
  });

  final String currencySymbol;
  final ValueChanged<HeldDirectBill> onResume;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.pgColors;
    final held = ref.watch(heldDirectBillsProvider);

    return Column(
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
              Icon(
                LucideIcons.pauseCircle,
                size: 20,
                color: colors.secondary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Held Bills (${held.length})',
                      style: AppTextStyles.h3.copyWith(
                        color: colors.onSurface,
                        fontFeatures: AppTextStyles.tabular,
                      ),
                    ),
                    Text(
                      'Tap Resume to restore items into the active bill',
                      style: AppTextStyles.caption.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              PgAsyncIconButton(
                tooltip: 'Close',
                showSuccessFeedback: false,
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(LucideIcons.x, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.outlineVariant),
        Expanded(
          child: held.isEmpty
              ? const PgEmptyState(
                  icon: LucideIcons.receipt,
                  title: 'No Held Bills',
                  message:
                      'Use "Hold Bill" while serving a walk-in guest to park their cart and serve the next customer.',
                )
              : ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  itemCount: held.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (context, index) {
                    final bill = held[index];
                    final elapsed = DateTime.now().toUtc().difference(
                      bill.createdAt,
                    );
                    return Container(
                      key: ValueKey('held_bill_card_${bill.id}'),
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: AppRadius.cardBorder,
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm + 2,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.secondaryContainer,
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: colors.secondary.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  bill.channel.label,
                                  style: AppTextStyles.label.copyWith(
                                    color: colors.secondary,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  bill.customerName.trim().isNotEmpty
                                      ? bill.customerName.trim()
                                      : '${bill.itemCount} ${bill.itemCount == 1 ? 'item' : 'items'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: colors.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${PgFormatters.elapsed(elapsed)} ago',
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs + 2),
                          Text(
                            bill.items
                                .map((e) => '${e.qty}x ${e.name}')
                                .join(' • '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Row(
                            children: [
                              Text(
                                PgFormatters.inr(
                                  bill.subtotal,
                                  symbol: currencySymbol,
                                ),
                                style: AppTextStyles.monoMedium.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: AppTextStyles.tabular,
                                ),
                              ),
                              const Spacer(),
                              PgAsyncIconButton(
                                tooltip: 'Discard held bill',
                                actionKey: 'discard_held_${bill.id}',
                                showSuccessFeedback: false,
                                onPressedAsync: () {
                                  ref
                                      .read(heldDirectBillsProvider.notifier)
                                      .removeHeldBill(bill.id);
                                },
                                icon: Icon(
                                  LucideIcons.trash2,
                                  size: 18,
                                  color: colors.error,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              PgButton(
                                label: 'Resume',
                                icon: LucideIcons.play,
                                compact: true,
                                actionKey: 'resume_held_${bill.id}',
                                showSuccessFeedback: false,
                                onPressedAsync: () {
                                  ref
                                      .read(heldDirectBillsProvider.notifier)
                                      .removeHeldBill(bill.id);
                                  onResume(bill);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
