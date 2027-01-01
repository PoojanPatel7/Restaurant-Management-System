import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/landing_theme.dart';
import '../widgets/landing_widgets.dart';

/// Slim frosted sticky navigation header for the Apple-style Dawatos landing page.
///
/// - Desktop/Tablet (`>= 860px`): Logo (`assets/images/dawatos_logo.png`),
///   `Features`, `How it works`, `Contact`, `"Login to your Resto"`, and small
///   `"Book a demo"` pill button.
/// - Phone (`< 860px`): Logo + menu button that opens a clean full-screen
///   light-mode Apple navigation sheet.
class LandingStickyHeader extends StatelessWidget {
  const LandingStickyHeader({
    super.key,
    required this.onLogoTap,
    required this.onFeaturesTap,
    required this.onHowItWorksTap,
    required this.onContactTap,
    required this.onBookDemoTap,
    required this.onLoginToRestoTap,
    this.scrolled = false,
  });

  final VoidCallback onLogoTap;
  final VoidCallback onFeaturesTap;
  final VoidCallback onHowItWorksTap;
  final VoidCallback onContactTap;
  final VoidCallback onBookDemoTap;
  final VoidCallback onLoginToRestoTap;
  final bool scrolled;

  Future<void> _openFullScreenMobileMenu(BuildContext context) async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close navigation menu',
      barrierColor: Colors.black.withValues(alpha: 0.14),
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      pageBuilder: (dialogCtx, _, _) {
        return _LandingMobileFullScreenMenu(
          onClose: () => Navigator.of(dialogCtx).pop(),
          onFeatures: () {
            Navigator.of(dialogCtx).pop();
            onFeaturesTap();
          },
          onHowItWorks: () {
            Navigator.of(dialogCtx).pop();
            onHowItWorksTap();
          },
          onContact: () {
            Navigator.of(dialogCtx).pop();
            onContactTap();
          },
          onBookDemo: () {
            Navigator.of(dialogCtx).pop();
            onBookDemoTap();
          },
          onLoginToResto: () {
            Navigator.of(dialogCtx).pop();
            onLoginToRestoTap();
          },
        );
      },
      transitionBuilder: (ctx, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(ctx)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.04),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final showDesktopNav = width >= 880.0;
    final padH = LandingMetrics.horizontalPadding(width);

    return RepaintBoundary(
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: AnimatedContainer(
            key: const Key('landing_sticky_header'),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: LandingColors.background.withValues(
                alpha: scrolled ? 0.88 : 0.78,
              ),
              border: Border(
                bottom: BorderSide(
                  color: scrolled ? LandingColors.hairline : Colors.transparent,
                  width: 1,
                ),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: LandingMetrics.maxWidth + 80,
                  ),
                  child: SizedBox(
                    height: LandingMetrics.headerHeight,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: padH),
                      child: Row(
                        children: [
                          LandingLogoLockup(
                            key: const Key('landing_header_logo'),
                            logoSize: 30,
                            fontSize: 19,
                            onTap: onLogoTap,
                          ),
                          const Spacer(),
                          if (showDesktopNav) ...[
                            _HeaderNavLink(
                              label: 'Features',
                              onTap: onFeaturesTap,
                            ),
                            const SizedBox(width: 28),
                            _HeaderNavLink(
                              label: 'How it works',
                              onTap: onHowItWorksTap,
                            ),
                            const SizedBox(width: 28),
                            _HeaderNavLink(
                              label: 'Contact',
                              onTap: onContactTap,
                            ),
                            const SizedBox(width: 28),
                            LandingPillButton(
                              key: const Key('landing_header_login_btn'),
                              label: 'Login to your Resto',
                              variant: LandingPillVariant.tonal,
                              compact: true,
                              onPressed: onLoginToRestoTap,
                            ),
                            const SizedBox(width: 10),
                            LandingPillButton(
                              key: const Key('landing_header_demo_btn'),
                              label: 'Book a demo',
                              variant: LandingPillVariant.primary,
                              compact: true,
                              onPressed: onBookDemoTap,
                            ),
                          ] else ...[
                            IconButton(
                              key: const Key('landing_mobile_menu_btn'),
                              onPressed: () =>
                                  _openFullScreenMobileMenu(context),
                              tooltip: 'Open menu',
                              constraints: const BoxConstraints(
                                minWidth: LandingMetrics.minTouchTarget,
                                minHeight: LandingMetrics.minTouchTarget,
                              ),
                              icon: const Icon(
                                LucideIcons.menu,
                                size: 22,
                                color: LandingColors.text,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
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

class _HeaderNavLink extends StatefulWidget {
  const _HeaderNavLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_HeaderNavLink> createState() => _HeaderNavLinkState();
}

class _HeaderNavLinkState extends State<_HeaderNavLink> {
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
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            widget.label,
            style: LandingTypography.body(
              size: 14.5,
              weight: FontWeight.w500,
              color: _hovered ? LandingColors.green : LandingColors.text,
            ),
          ),
        ),
      ),
    );
  }
}

class _LandingMobileFullScreenMenu extends StatelessWidget {
  const _LandingMobileFullScreenMenu({
    required this.onClose,
    required this.onFeatures,
    required this.onHowItWorks,
    required this.onContact,
    required this.onBookDemo,
    required this.onLoginToResto,
  });

  final VoidCallback onClose;
  final VoidCallback onFeatures;
  final VoidCallback onHowItWorks;
  final VoidCallback onContact;
  final VoidCallback onBookDemo;
  final VoidCallback onLoginToResto;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: LandingTheme.light(),
      child: Material(
        key: const Key('landing_mobile_fullscreen_menu'),
        color: LandingColors.background,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const LandingLogoLockup(logoSize: 30, fontSize: 19),
                    const Spacer(),
                    IconButton(
                      key: const Key('landing_mobile_menu_close'),
                      onPressed: onClose,
                      tooltip: 'Close menu',
                      constraints: const BoxConstraints(
                        minWidth: LandingMetrics.minTouchTarget,
                        minHeight: LandingMetrics.minTouchTarget,
                      ),
                      icon: const Icon(
                        LucideIcons.x,
                        size: 24,
                        color: LandingColors.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 36),
                _FullScreenMenuRow(label: 'Features', onTap: onFeatures),
                const SizedBox(height: 8),
                _FullScreenMenuRow(label: 'How it works', onTap: onHowItWorks),
                const SizedBox(height: 8),
                _FullScreenMenuRow(label: 'Contact', onTap: onContact),
                const Spacer(),
                LandingPillButton(
                  key: const Key('landing_mobile_login_btn'),
                  label: 'Login to your Resto',
                  variant: LandingPillVariant.primary,
                  onPressed: onLoginToResto,
                ),
                const SizedBox(height: 12),
                LandingPillButton(
                  key: const Key('landing_mobile_demo_btn'),
                  label: 'Book a demo',
                  variant: LandingPillVariant.tonal,
                  onPressed: onBookDemo,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FullScreenMenuRow extends StatelessWidget {
  const _FullScreenMenuRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          label,
          style: LandingTypography.display(
            size: 32,
            weight: FontWeight.w700,
            color: LandingColors.text,
          ),
        ),
      ),
    );
  }
}
