import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';

/// Latest settled bills feed card for the Dashboard.
///
/// Deliberately avoids internal [LayoutBuilder] so it pairs cleanly inside
/// [IntrinsicHeight] rows on desktop.
class DashboardRecentBillsCard extends StatelessWidget {
  const DashboardRecentBillsCard({
    super.key,
    required this.bills,
    required this.currencySymbol,
    this.onOpenBills,
  });

  final List<BillModel> bills;
  final String currencySymbol;
  final VoidCallback? onOpenBills;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final recent = bills.where((b) => !b.isVoided).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final preview = recent.take(5).toList(growable: false);

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 8),
      child: PgCard(
        padding: const EdgeInsets.all(AppSpacing.lg + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.receipt,
                  size: 17,
                  color: tokens.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Recent Settled Bills',
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                      fontSize: 15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onOpenBills != null)
                  PgAsyncInkWell(
                    onTap: onOpenBills,
                    borderRadius: AppRadius.pillBorder,
                    showProgressBar: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'All Bills',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 14,
                            color: tokens.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (preview.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      LucideIcons.receiptText,
                      size: 26,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'No settled bills yet',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: tokens.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Completed counter and table bills appear here live.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < preview.length; i++) ...[
                _RecentBillRow(
                  bill: preview[i],
                  currencySymbol: currencySymbol,
                  onTap: onOpenBills,
                ),
                if (i < preview.length - 1)
                  Divider(height: 1, color: tokens.border),
              ],
          ],
        ),
      ),
    );
  }
}

class _RecentBillRow extends StatelessWidget {
  const _RecentBillRow({
    required this.bill,
    required this.currencySymbol,
    this.onTap,
  });

  final BillModel bill;
  final String currencySymbol;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    final channelLabel = switch (bill.orderType) {
      OrderType.table =>
        bill.tableCode != null && bill.tableCode!.trim().isNotEmpty
            ? 'Table ${bill.tableCode!.trim()}'
            : 'Dine-In',
      OrderType.directCounter => 'Counter',
      OrderType.takeaway => 'Takeaway',
    };

    final payColor = switch (bill.paymentMode) {
      PaymentMode.cash => tokens.success,
      PaymentMode.upi => tokens.primary,
      PaymentMode.card => tokens.info,
      PaymentMode.split => tokens.secondary,
    };

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: payColor.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Icon(
              bill.orderType == OrderType.table
                  ? LucideIcons.utensils
                  : (bill.orderType == OrderType.takeaway
                        ? LucideIcons.shoppingBag
                        : LucideIcons.store),
              size: 14,
              color: payColor,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bill.billNumber,
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  '$channelLabel · ${PgFormatters.time(bill.createdAt)}',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textMuted,
                    fontSize: 11.5,
                    fontFeatures: AppTextStyles.tabular,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: payColor.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
              borderRadius: AppRadius.pillBorder,
            ),
            child: Text(
              bill.paymentMode.label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: payColor,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            PgFormatters.inr(
              bill.grandTotal,
              symbol: currencySymbol,
              trimZeroDecimals: true,
            ),
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return row;
    return PgAsyncInkWell(
      onTap: onTap,
      showProgressBar: false,
      borderRadius: BorderRadius.circular(8),
      child: row,
    );
  }
}
