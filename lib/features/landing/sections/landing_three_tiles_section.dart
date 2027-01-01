import 'package:flutter/material.dart';

import '../animations/landing_animations.dart';
import '../theme/landing_theme.dart';

/// Three tall borderless Apple showcase tiles (**Order**, **Cook**, **Bill**)
/// crowned by the 6-second looping `#8F5600` orange-dot progress track.
///
/// Responsive rules:
/// - PC (`1024px+`): 3 tall equal-height tiles in one row, max width `1200`.
/// - Tablet (`600-1023px`): 2 columns.
/// - Phone (`< 600px`): 1 column, zero overflow at `360px`.
class LandingThreeTilesSection extends StatelessWidget {
  const LandingThreeTilesSection({super.key, this.forceStill = false});

  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final padH = LandingMetrics.horizontalPadding(width);
    final cols = LandingMetrics.gridColumns(width);
    const gap = 20.0;

    final tiles = <Widget>[
      LandingRevealOnView(
        id: 'tall_order',
        delay: Duration.zero,
        forceStill: forceStill,
        child: _TallTileCard(
          tileKey: const Key('landing_tile_order'),
          eyebrow: 'Order',
          title: 'Scan at the table.',
          subtitle:
              'Guests scan a table QR and confirm dishes straight to your floor.',
          backgroundColor: LandingColors.tile,
          darkSurface: false,
          forceStill: forceStill,
          visual: AnimatedQrScanCard(forceStill: forceStill),
        ),
      ),
      LandingRevealOnView(
        id: 'tall_cook',
        delay: const Duration(milliseconds: 90),
        forceStill: forceStill,
        child: _TallTileCard(
          tileKey: const Key('landing_tile_cook'),
          eyebrow: 'Cook',
          title: 'Tickets land in the kitchen.',
          subtitle:
              'Every course appears on the kitchen display and ticks ready in real time.',
          backgroundColor: LandingColors.darkTile,
          darkSurface: true,
          forceStill: forceStill,
          visual: AnimatedKitchenTicketCard(forceStill: forceStill),
        ),
      ),
      LandingRevealOnView(
        id: 'tall_bill',
        delay: const Duration(milliseconds: 180),
        forceStill: forceStill,
        child: _TallTileCard(
          tileKey: const Key('landing_tile_bill'),
          eyebrow: 'Bill',
          title: 'Settle in one tap.',
          subtitle:
              'Totals calculate cleanly with tax and close the table without waiting.',
          backgroundColor: LandingColors.tile,
          darkSurface: false,
          forceStill: forceStill,
          visual: AnimatedBillSettleCard(forceStill: forceStill),
        ),
      ),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: LandingMetrics.maxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(padH, 8, padH, 88),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FlowOrangeDotIndicator(forceStill: forceStill),
              const SizedBox(height: 32),
              if (cols == 3)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: tiles[0]),
                      const SizedBox(width: gap),
                      Expanded(child: tiles[1]),
                      const SizedBox(width: gap),
                      Expanded(child: tiles[2]),
                    ],
                  ),
                )
              else if (cols == 2)
                Column(
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: tiles[0]),
                          const SizedBox(width: gap),
                          Expanded(child: tiles[1]),
                        ],
                      ),
                    ),
                    const SizedBox(height: gap),
                    tiles[2],
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    tiles[0],
                    const SizedBox(height: gap),
                    tiles[1],
                    const SizedBox(height: gap),
                    tiles[2],
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TallTileCard extends StatelessWidget {
  const _TallTileCard({
    required this.tileKey,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.backgroundColor,
    required this.darkSurface,
    required this.visual,
    required this.forceStill,
  });

  final Key tileKey;
  final String eyebrow;
  final String title;
  final String subtitle;
  final Color backgroundColor;
  final bool darkSurface;
  final Widget visual;
  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    final isPhone = LandingMetrics.isPhone(MediaQuery.sizeOf(context).width);

    return LandingHoverTile(
      key: tileKey,
      backgroundColor: backgroundColor,
      padding: EdgeInsets.all(isPhone ? 24 : 30),
      forceStill: forceStill,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: LandingTypography.eyebrow(
                  size: 14,
                  color: darkSurface
                      ? LandingColors.darkTileSecondary
                      : LandingColors.orange,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: LandingTypography.display(
                  size: isPhone ? 24 : 28,
                  weight: FontWeight.w700,
                  height: 1.12,
                  color: darkSurface
                      ? LandingColors.white
                      : LandingColors.text,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                subtitle,
                style: LandingTypography.body(
                  size: 15,
                  color: darkSurface
                      ? LandingColors.darkTileSecondary
                      : LandingColors.secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          visual,
        ],
      ),
    );
  }
}
