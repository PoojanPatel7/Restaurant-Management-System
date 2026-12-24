import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../reports_calculator.dart';
import 'dashboard_graph_range_selector.dart';

/// Payment Method & Order Channel breakdown card with independent
/// `Today | 7D | 30D | Custom` range selection and smooth ratio-bar morphing.
///
/// Deliberately avoids internal [LayoutBuilder] so it pairs cleanly inside
/// [IntrinsicHeight] rows on desktop.
class DashboardAnalyticsMixCard extends StatefulWidget {
  const DashboardAnalyticsMixCard({
    super.key,
    required this.snapshot,
    required this.currencySymbol,
    this.bills = const [],
    this.onOpenReports,
  });

  final DashboardSnapshot snapshot;
  final String currencySymbol;
  final List<BillModel> bills;
  final VoidCallback? onOpenReports;

  @override
  State<DashboardAnalyticsMixCard> createState() =>
      _DashboardAnalyticsMixCardState();
}

class _DashboardAnalyticsMixCardState extends State<DashboardAnalyticsMixCard>
    with SingleTickerProviderStateMixin {
  DashboardGraphRange _range = const DashboardGraphRange(
    preset: DashboardGraphPreset.today,
  );

  late final AnimationController _morphCtrl;
  late final CurvedAnimation _morphCurve;

  late DashboardMixDishesData _currentData;
  List<double> _fromPay = const [0, 0, 0];
  List<double> _fromCh = const [0, 0, 0];

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
      value: 1.0,
    );
    _morphCurve = CurvedAnimation(
      parent: _morphCtrl,
      curve: PgMotion.emphasizedDecelerate,
    );
    _currentData = _computeData(_range);
    _fromPay = _payShares(_currentData.paymentBreakdown);
    _fromCh = _chShares(_currentData.channelBreakdown);
  }

  @override
  void didUpdateWidget(covariant DashboardAnalyticsMixCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bills != widget.bills ||
        oldWidget.snapshot.asOf != widget.snapshot.asOf) {
      _transitionTo(_computeData(_range), animate: false);
    }
  }

  @override
  void dispose() {
    _morphCurve.dispose();
    _morphCtrl.dispose();
    super.dispose();
  }

  DashboardMixDishesData _computeData(DashboardGraphRange range) {
    return ReportsCalculator.calculateMixAndDishesForRange(
      bills: widget.bills,
      range: range.resolve(widget.snapshot.asOf),
      now: widget.snapshot.asOf,
    );
  }

  List<double> _payShares(PaymentBreakdown p) => [
    p.cashSharePercent,
    p.upiSharePercent,
    p.cardSharePercent,
  ];

  List<double> _chShares(ChannelBreakdown c) => [
    c.tableSharePercent,
    c.directCounterSharePercent,
    c.takeawaySharePercent,
  ];

  void _transitionTo(DashboardMixDishesData next, {required bool animate}) {
    final t = _morphCurve.value;
    final curPay = _payShares(_currentData.paymentBreakdown);
    final curCh = _chShares(_currentData.channelBreakdown);
    _fromPay = [
      for (var i = 0; i < 3; i++) lerpDouble(_fromPay[i], curPay[i], t) ?? 0,
    ];
    _fromCh = [
      for (var i = 0; i < 3; i++) lerpDouble(_fromCh[i], curCh[i], t) ?? 0,
    ];

    setState(() => _currentData = next);

    if (animate && !PgMotion.reduced(context)) {
      _morphCtrl.forward(from: 0.0);
    } else {
      _fromPay = _payShares(next.paymentBreakdown);
      _fromCh = _chShares(next.channelBreakdown);
      _morphCtrl.value = 1.0;
    }
  }

  void _onRangeChanged(DashboardGraphRange nextRange) {
    if (nextRange == _range) return;
    _range = nextRange;
    _transitionTo(_computeData(nextRange), animate: true);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final pay = _currentData.paymentBreakdown;
    final ch = _currentData.channelBreakdown;
    final toPay = _payShares(pay);
    final toCh = _chShares(ch);

    return PgFadeSlideIn(
      beginOffset: const Offset(0, 8),
      child: PgCard(
        padding: const EdgeInsets.all(AppSpacing.lg + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.pieChart,
                      size: 17,
                      color: tokens.info,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(
                      child: Text(
                        'Payment & Order Channel Mix',
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                DashboardGraphRangeSelector(
                  keyPrefix: 'mix_range',
                  value: _range,
                  referenceNow: widget.snapshot.asOf,
                  onChanged: _onRangeChanged,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md + 2),
            Text(
              'Payment Methods',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            AnimatedBuilder(
              animation: _morphCurve,
              builder: (context, _) {
                final t = _morphCurve.value;
                return _SegmentedRatioBar(
                  segments: [
                    (lerpDouble(_fromPay[0], toPay[0], t) ?? 0, tokens.success),
                    (lerpDouble(_fromPay[1], toPay[1], t) ?? 0, tokens.primary),
                    (lerpDouble(_fromPay[2], toPay[2], t) ?? 0, tokens.info),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm + 4),
            _MixRow(
              color: tokens.success,
              label: 'Cash',
              countLabel: '${pay.cashBillCount} bills',
              amount: pay.cash,
              percent: pay.cashSharePercent,
              currencySymbol: widget.currencySymbol,
            ),
            const SizedBox(height: 6),
            _MixRow(
              color: tokens.primary,
              label: 'UPI',
              countLabel: '${pay.upiBillCount} bills',
              amount: pay.upi,
              percent: pay.upiSharePercent,
              currencySymbol: widget.currencySymbol,
            ),
            const SizedBox(height: 6),
            _MixRow(
              color: tokens.info,
              label: 'Card',
              countLabel: '${pay.cardBillCount} bills',
              amount: pay.card,
              percent: pay.cardSharePercent,
              currencySymbol: widget.currencySymbol,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.md + 2),
              child: Divider(height: 1, color: tokens.border),
            ),
            Text(
              'Order Channels',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            AnimatedBuilder(
              animation: _morphCurve,
              builder: (context, _) {
                final t = _morphCurve.value;
                return _SegmentedRatioBar(
                  segments: [
                    (lerpDouble(_fromCh[0], toCh[0], t) ?? 0, tokens.primary),
                    (lerpDouble(_fromCh[1], toCh[1], t) ?? 0, tokens.secondary),
                    (lerpDouble(_fromCh[2], toCh[2], t) ?? 0, tokens.success),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm + 4),
            _MixRow(
              color: tokens.primary,
              label: 'Dine-In',
              countLabel: '${ch.tableCount} orders',
              amount: ch.tableTotal,
              percent: ch.tableSharePercent,
              currencySymbol: widget.currencySymbol,
            ),
            const SizedBox(height: 6),
            _MixRow(
              color: tokens.secondary,
              label: 'Counter',
              countLabel: '${ch.directCounterCount} orders',
              amount: ch.directCounterTotal,
              percent: ch.directCounterSharePercent,
              currencySymbol: widget.currencySymbol,
            ),
            const SizedBox(height: 6),
            _MixRow(
              color: tokens.success,
              label: 'Takeaway',
              countLabel: '${ch.takeawayCount} orders',
              amount: ch.takeawayTotal,
              percent: ch.takeawaySharePercent,
              currencySymbol: widget.currencySymbol,
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentedRatioBar extends StatelessWidget {
  const _SegmentedRatioBar({required this.segments});

  final List<(double value, Color color)> segments;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final total = segments.fold<double>(
      0.0,
      (sum, seg) => sum + (seg.$1 > 0 ? seg.$1 : 0.0),
    );
    final trackColor = tokens.isDark
        ? tokens.surfaceElevated
        : tokens.surfaceLowest;

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 8,
        child: total <= 0.05
            ? ColoredBox(color: trackColor)
            : Row(
                children: [
                  for (final seg in segments)
                    if (seg.$1 > 0.05)
                      Expanded(
                        flex: (seg.$1 * 100).round().clamp(1, 1000000),
                        child: ColoredBox(
                          color: seg.$2,
                          child: const SizedBox.expand(),
                        ),
                      ),
                ],
              ),
      ),
    );
  }
}

class _MixRow extends StatelessWidget {
  const _MixRow({
    required this.color,
    required this.label,
    required this.countLabel,
    required this.amount,
    required this.percent,
    required this.currencySymbol,
  });

  final Color color;
  final String label;
  final String countLabel;
  final double amount;
  final double percent;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.body.copyWith(
              color: tokens.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          countLabel,
          style: AppTextStyles.caption.copyWith(
            color: tokens.textMuted,
            fontSize: 11.5,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        SizedBox(
          width: 74,
          child: Align(
            alignment: Alignment.centerRight,
            child: PgAnimatedNumber(
              value: amount,
              formatter: (v) => PgFormatters.inr(
                v,
                symbol: currencySymbol,
                trimZeroDecimals: true,
              ),
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 36,
          child: Align(
            alignment: Alignment.centerRight,
            child: PgAnimatedNumber(
              value: percent,
              formatter: (v) => '${v.round()}%',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textSecondary,
                fontSize: 11.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
