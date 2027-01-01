import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../animations/landing_animations.dart';
import '../theme/landing_theme.dart';

/// Six-card Apple Bento grid (`#F5F5F7`, radius `28`, zero borders):
/// 1. Tables and floor plan
/// 2. Menu
/// 3. QR studio
/// 4. Reports
/// 5. Offline billing
/// 6. Cloud sync
///
/// Responsive: 3 columns on PC (`1024px+`, max width `1200`), 2 columns on
/// Tablet (`600-1023px`), 1 column on Phone (`< 600px`, zero overflow at `360px`).
class LandingBentoSection extends StatelessWidget {
  const LandingBentoSection({super.key, this.forceStill = false});

  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final padH = LandingMetrics.horizontalPadding(width);
    final cols = LandingMetrics.gridColumns(width);
    final isPhone = LandingMetrics.isPhone(width);
    const gap = 20.0;

    final cards = <Widget>[
      _BentoCard(
        id: 'bento_tables',
        delayMs: 0,
        forceStill: forceStill,
        icon: LucideIcons.layoutGrid,
        title: 'Tables and floor plan',
        description:
            'See every vacant, dining, and billing table across your dining rooms at a glance.',
        visual: const _FloorPlanMiniVisual(),
      ),
      _BentoCard(
        id: 'bento_menu',
        delayMs: 60,
        forceStill: forceStill,
        icon: LucideIcons.utensils,
        title: 'Menu',
        description:
            'Organise dishes, variants, add-ons, and instant stock toggles from one place.',
        visual: const _MenuMiniVisual(),
      ),
      _BentoCard(
        id: 'bento_qr',
        delayMs: 120,
        forceStill: forceStill,
        icon: LucideIcons.qrCode,
        title: 'QR studio',
        description:
            'Generate clean, printable table QR standees ready for guests to scan.',
        visual: const _QrStudioMiniVisual(),
      ),
      _BentoCard(
        id: 'bento_reports',
        delayMs: 180,
        forceStill: forceStill,
        icon: LucideIcons.trendingUp,
        title: 'Reports',
        description:
            'Track shift activity, payment mixes, and busy hours with calm daily summaries.',
        visual: const _ReportsMiniVisual(),
      ),
      _BentoCard(
        id: 'bento_offline',
        delayMs: 240,
        forceStill: forceStill,
        icon: LucideIcons.wifiOff,
        title: 'Offline billing',
        description:
            'Keep taking orders and printing thermal bills smoothly even when internet drops.',
        visual: const _OfflineBillingMiniVisual(),
      ),
      _BentoCard(
        id: 'bento_cloud',
        delayMs: 300,
        forceStill: forceStill,
        icon: LucideIcons.cloud,
        title: 'Cloud sync',
        description:
            'Counter, waiters, and kitchen displays stay connected and reconcile automatically.',
        visual: const _CloudSyncMiniVisual(),
      ),
    ];

    // Arrange cleanly into equal-height rows by breakpoint column count.
    final rows = <Widget>[];
    for (var i = 0; i < cards.length; i += cols) {
      final slice = cards.sublist(i, (i + cols).clamp(0, cards.length));
      if (cols == 1) {
        rows.add(slice.first);
      } else {
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < slice.length; j++) ...[
                  if (j > 0) const SizedBox(width: gap),
                  Expanded(child: slice[j]),
                ],
                for (var k = slice.length; k < cols; k++) ...[
                  const SizedBox(width: gap),
                  const Expanded(child: SizedBox.shrink()),
                ],
              ],
            ),
          ),
        );
      }
      if (i + cols < cards.length) {
        rows.add(const SizedBox(height: gap));
      }
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: LandingMetrics.maxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            padH,
            isPhone ? 24 : 40,
            padH,
            isPhone ? 72 : 112,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                'Features',
                style: LandingTypography.eyebrow(
                  size: 15,
                  color: LandingColors.orange,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Text(
                  'Everything your floor needs.\nNothing in the way.',
                  textAlign: TextAlign.center,
                  style: LandingTypography.sectionTitle(width),
                ),
              ),
              SizedBox(height: isPhone ? 32 : 52),
              ...rows,
            ],
          ),
        ),
      ),
    );
  }
}

class _BentoCard extends StatelessWidget {
  const _BentoCard({
    required this.id,
    required this.delayMs,
    required this.forceStill,
    required this.icon,
    required this.title,
    required this.description,
    required this.visual,
  });

  final String id;
  final int delayMs;
  final bool forceStill;
  final IconData icon;
  final String title;
  final String description;
  final Widget visual;

  @override
  Widget build(BuildContext context) {
    final isPhone = LandingMetrics.isPhone(MediaQuery.sizeOf(context).width);

    return LandingRevealOnView(
      id: id,
      delay: Duration(milliseconds: delayMs),
      forceStill: forceStill,
      child: LandingHoverTile(
        key: Key('landing_$id'),
        backgroundColor: LandingColors.tile,
        padding: EdgeInsets.all(isPhone ? 24 : 28),
        forceStill: forceStill,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: LandingColors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 20, color: LandingColors.green),
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  style: LandingTypography.display(
                    size: isPhone ? 21 : 23,
                    weight: FontWeight.w700,
                    height: 1.16,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  style: LandingTypography.body(size: 14.5, height: 1.46),
                ),
              ],
            ),
            const SizedBox(height: 22),
            visual,
          ],
        ),
      ),
    );
  }
}

class _FloorPlanMiniVisual extends StatelessWidget {
  const _FloorPlanMiniVisual();

  @override
  Widget build(BuildContext context) {
    Widget chip(String code, String state, Color dot) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: LandingColors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    code,
                    style: LandingTypography.body(
                      size: 12.5,
                      weight: FontWeight.w700,
                      color: LandingColors.text,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                state,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LandingTypography.body(size: 11),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        chip('T01', 'Free', LandingColors.green),
        const SizedBox(width: 8),
        chip('T02', 'Dining', LandingColors.orange),
        const SizedBox(width: 8),
        chip('T03', 'Billing', LandingColors.text),
      ],
    );
  }
}

class _MenuMiniVisual extends StatelessWidget {
  const _MenuMiniVisual();

  @override
  Widget build(BuildContext context) {
    Widget row(String name, bool live) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: LandingColors.white,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LandingTypography.body(
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: LandingColors.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 30,
              height: 17,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: live
                    ? LandingColors.green
                    : LandingColors.secondary.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(999),
              ),
              alignment: live ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 13,
                height: 13,
                decoration: const BoxDecoration(
                  color: LandingColors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        row('Paneer Tikka', true),
        const SizedBox(height: 8),
        row('Truffle Kulcha', true),
      ],
    );
  }
}

class _QrStudioMiniVisual extends StatelessWidget {
  const _QrStudioMiniVisual();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: LandingColors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: LandingColors.tile,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: const Icon(
              LucideIcons.qrCode,
              size: 24,
              color: LandingColors.text,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Table 04 Standee',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LandingTypography.body(
                    size: 13,
                    weight: FontWeight.w700,
                    color: LandingColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ready to print · PDF',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LandingTypography.body(size: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportsMiniVisual extends StatelessWidget {
  const _ReportsMiniVisual();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: LandingColors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: CustomPaint(
        size: const Size(double.infinity, 44),
        painter: _MinimalCurvePainter(),
      ),
    );
  }
}

class _MinimalCurvePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Offset>[
      Offset(0, size.height * 0.80),
      Offset(size.width * 0.22, size.height * 0.65),
      Offset(size.width * 0.45, size.height * 0.42),
      Offset(size.width * 0.68, size.height * 0.48),
      Offset(size.width * 0.86, size.height * 0.18),
      Offset(size.width, size.height * 0.24),
    ];

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) * 0.5;
      path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            LandingColors.green.withValues(alpha: 0.18),
            LandingColors.green.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = LandingColors.green
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    final peak = pts[4];
    canvas.drawCircle(peak, 4.2, Paint()..color = LandingColors.orange);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _OfflineBillingMiniVisual extends StatelessWidget {
  const _OfflineBillingMiniVisual();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: LandingColors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: LandingColors.orangeSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'Offline ready',
              style: LandingTypography.body(
                size: 11.5,
                weight: FontWeight.w700,
                color: LandingColors.orange,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Queues & syncs safely',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LandingTypography.body(
                size: 12.5,
                weight: FontWeight.w500,
                color: LandingColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CloudSyncMiniVisual extends StatelessWidget {
  const _CloudSyncMiniVisual();

  @override
  Widget build(BuildContext context) {
    Widget node(String label) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: LandingColors.white,
            borderRadius: BorderRadius.circular(13),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LandingTypography.body(
              size: 12,
              weight: FontWeight.w600,
              color: LandingColors.text,
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        node('Counter'),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Icon(
            LucideIcons.arrowLeftRight,
            size: 13,
            color: LandingColors.green,
          ),
        ),
        node('Kitchen'),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Icon(
            LucideIcons.arrowLeftRight,
            size: 13,
            color: LandingColors.green,
          ),
        ),
        node('Waiter'),
      ],
    );
  }
}
