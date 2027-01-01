import 'package:flutter/material.dart';

import '../animations/landing_animations.dart';
import '../theme/landing_theme.dart';
import '../widgets/landing_widgets.dart';

/// Centered Apple-style Hero section:
/// - Eyebrow: `"Smart Restaurant. Seamless Orders."`
/// - Display headline (`84px` PC / `38px` phone):
///   `"From table to bill. Beautifully simple."`
/// - Subtitle: `"QR ordering, kitchen display, billing and reports in one app."`
/// - Primary `"Login to your Resto"` button, `"Book a demo"` button, and
///   `"See how it works ›"` link.
/// - Staggered hero motion: `24px` rise + fade, `100ms` stagger, `700ms`.
class LandingHeroSection extends StatelessWidget {
  const LandingHeroSection({
    super.key,
    required this.onLoginToRestoTap,
    required this.onBookDemoTap,
    required this.onSeeHowItWorksTap,
    this.forceStill = false,
  });

  final VoidCallback onLoginToRestoTap;
  final VoidCallback onBookDemoTap;
  final VoidCallback onSeeHowItWorksTap;
  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = LandingMetrics.isDesktop(width);
    final isPhone = LandingMetrics.isPhone(width);
    final padH = LandingMetrics.horizontalPadding(width);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: LandingMetrics.maxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            padH,
            isDesktop ? 104 : (isPhone ? 56 : 76),
            padH,
            isDesktop ? 84 : 56,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 0. Eyebrow
              LandingHeroStagger(
                index: 0,
                forceStill: forceStill,
                child: Text(
                  'Smart Restaurant. Seamless Orders.',
                  textAlign: TextAlign.center,
                  style: LandingTypography.eyebrow(
                    size: isDesktop ? 17.0 : 14.5,
                    color: LandingColors.orange,
                  ),
                ),
              ),
              SizedBox(height: isDesktop ? 20 : 14),

              // 1. Tight Apple Display Headline (84px PC, 38px phone)
              LandingHeroStagger(
                index: 1,
                forceStill: forceStill,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Text(
                    'From table to bill.\nBeautifully simple.',
                    key: const Key('landing_hero_headline'),
                    textAlign: TextAlign.center,
                    style: LandingTypography.heroHeadline(width),
                  ),
                ),
              ),
              SizedBox(height: isDesktop ? 26 : 18),

              // 2. Subtitle
              LandingHeroStagger(
                index: 2,
                forceStill: forceStill,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Text(
                    'QR ordering, kitchen display, billing and reports in one app.',
                    textAlign: TextAlign.center,
                    style: LandingTypography.body(
                      size: isDesktop ? 22.0 : (isPhone ? 17.0 : 19.0),
                      weight: FontWeight.w400,
                      color: LandingColors.secondary,
                      height: 1.42,
                    ),
                  ),
                ),
              ),
              SizedBox(height: isDesktop ? 40 : 28),

              // 3. CTAs: Login to your Resto + Book a demo + See how it works ›
              LandingHeroStagger(
                index: 3,
                forceStill: forceStill,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    LandingPillButton(
                      key: const Key('landing_hero_login_btn'),
                      label: 'Login to your Resto',
                      variant: LandingPillVariant.primary,
                      forceStill: forceStill,
                      onPressed: onLoginToRestoTap,
                    ),
                    LandingPillButton(
                      key: const Key('landing_hero_demo_btn'),
                      label: 'Book a demo',
                      variant: LandingPillVariant.tonal,
                      forceStill: forceStill,
                      onPressed: onBookDemoTap,
                    ),
                    _SeeHowLink(
                      key: const Key('landing_hero_how_btn'),
                      onTap: onSeeHowItWorksTap,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeeHowLink extends StatefulWidget {
  const _SeeHowLink({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<_SeeHowLink> createState() => _SeeHowLinkState();
}

class _SeeHowLinkState extends State<_SeeHowLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Text(
            'See how it works ›',
            style: LandingTypography.body(
              size: 16.0,
              weight: FontWeight.w600,
              color: LandingColors.green,
            ).copyWith(
              decoration: _hovered
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationColor: LandingColors.green,
            ),
          ),
        ),
      ),
    );
  }
}
