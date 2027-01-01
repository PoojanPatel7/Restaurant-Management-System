import 'package:flutter/material.dart';

import '../animations/landing_animations.dart';
import '../theme/landing_theme.dart';
import '../widgets/landing_widgets.dart';

/// Dark green (`#04291D`) Call to Action section followed by a simple,
/// uncluttered Apple-style footer. Zero invented prices, statistics, or reviews.
class LandingCtaFooterSection extends StatelessWidget {
  const LandingCtaFooterSection({
    super.key,
    required this.onLoginToRestoTap,
    required this.onBookDemoTap,
    required this.onFeaturesTap,
    required this.onHowItWorksTap,
    this.onReplayIntroTap,
    this.forceStill = false,
  });

  final VoidCallback onLoginToRestoTap;
  final VoidCallback onBookDemoTap;
  final VoidCallback onFeaturesTap;
  final VoidCallback onHowItWorksTap;
  final VoidCallback? onReplayIntroTap;
  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final padH = LandingMetrics.horizontalPadding(width);
    final isDesktop = LandingMetrics.isDesktop(width);
    final isPhone = LandingMetrics.isPhone(width);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Dark green CTA panel
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: LandingMetrics.maxWidth),
            child: Padding(
              padding: EdgeInsets.fromLTRB(padH, 0, padH, isPhone ? 56 : 80),
              child: LandingRevealOnView(
                id: 'cta_panel',
                forceStill: forceStill,
                child: Container(
                  key: const Key('landing_dark_cta'),
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                    horizontal: isPhone ? 24 : 56,
                    vertical: isPhone ? 48 : 76,
                  ),
                  decoration: BoxDecoration(
                    color: LandingColors.darkTile,
                    borderRadius: BorderRadius.circular(
                      LandingMetrics.tileRadius,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Dawatos POS',
                        style: LandingTypography.eyebrow(
                          size: 14.5,
                          color: LandingColors.darkTileSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Text(
                          'Ready to bring calm to every service?',
                          textAlign: TextAlign.center,
                          style: LandingTypography.display(
                            size: isDesktop ? 56 : (isPhone ? 32 : 44),
                            weight: FontWeight.w700,
                            color: LandingColors.white,
                            height: 1.06,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Text(
                          'Sign in to your restaurant terminal or book a live walkthrough with our team.',
                          textAlign: TextAlign.center,
                          style: LandingTypography.body(
                            size: isPhone ? 15.5 : 18,
                            color: LandingColors.darkTileSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 14,
                        runSpacing: 12,
                        children: [
                          LandingPillButton(
                            key: const Key('landing_cta_login_btn'),
                            label: 'Login to your Resto',
                            variant: LandingPillVariant.onDarkPrimary,
                            forceStill: forceStill,
                            onPressed: onLoginToRestoTap,
                          ),
                          LandingPillButton(
                            key: const Key('landing_cta_demo_btn'),
                            label: 'Book a demo',
                            variant: LandingPillVariant.onDarkGreen,
                            forceStill: forceStill,
                            onPressed: onBookDemoTap,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // Simple Apple-style footer
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: LandingColors.background,
            border: Border(
              top: BorderSide(color: LandingColors.hairline, width: 1),
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: LandingMetrics.maxWidth,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  padH,
                  32,
                  padH,
                  36 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 24,
                      runSpacing: 18,
                      children: [
                        const LandingLogoLockup(logoSize: 26, fontSize: 17),
                        Wrap(
                          spacing: 22,
                          runSpacing: 10,
                          children: [
                            _FooterLink(
                              label: 'Features',
                              onTap: onFeaturesTap,
                            ),
                            _FooterLink(
                              label: 'How it works',
                              onTap: onHowItWorksTap,
                            ),
                            _FooterLink(
                              label: 'Login to your Resto',
                              onTap: onLoginToRestoTap,
                            ),
                            _FooterLink(
                              label: 'Book a demo',
                              onTap: onBookDemoTap,
                            ),
                            if (onReplayIntroTap != null)
                              _FooterLink(
                                label: 'Replay intro',
                                onTap: onReplayIntroTap!,
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      '© Dawatos. Smart Restaurant. Seamless Orders.',
                      style: LandingTypography.body(
                        size: 13,
                        color: LandingColors.secondary,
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
}

class _FooterLink extends StatelessWidget {
  const _FooterLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            label,
            style: LandingTypography.body(
              size: 13.5,
              weight: FontWeight.w500,
              color: LandingColors.secondary,
            ),
          ),
        ),
      ),
    );
  }
}
