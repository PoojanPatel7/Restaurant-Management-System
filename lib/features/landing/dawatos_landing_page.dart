import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_router.dart';
import 'animations/dawatos_apple_intro.dart';
import 'sections/landing_bento_section.dart';
import 'sections/landing_cta_footer_section.dart';
import 'sections/landing_header.dart';
import 'sections/landing_hero_section.dart';
import 'sections/landing_scroll_story_section.dart';
import 'sections/landing_three_tiles_section.dart';
import 'theme/landing_theme.dart';
import 'widgets/landing_widgets.dart';

/// Apple-style Light-Mode-Only landing page for **Dawatos** (PC, Web, Tablet,
/// and Phone in one responsive codebase).
///
/// Shown right after the 5-second white-theme multi-scene intro animation when
/// a new user opens the app, with direct **"Login to your Resto"** actions that
/// open the Staff Sign-In page (`/login`).
class DawatosLandingPage extends StatefulWidget {
  const DawatosLandingPage({
    super.key,
    this.onLoginToResto,
    this.onReplayIntro,
    this.forceStill = false,
  });

  /// Called when the user clicks **"Login to your Resto"**.
  /// Defaults to navigating to [AppRoutes.login] via `GoRouter`.
  final VoidCallback? onLoginToResto;

  /// Optional callback to replay the 5-second white-theme multi-scene intro.
  /// If omitted, opens an in-place overlay playback of [DawatosAppleIntroScreen].
  final VoidCallback? onReplayIntro;

  /// Forces a completely still page (useful for deterministic tests or static previews).
  final bool forceStill;

  @override
  State<DawatosLandingPage> createState() => _DawatosLandingPageState();
}

class _DawatosLandingPageState extends State<DawatosLandingPage> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _featuresKey = GlobalKey();
  final GlobalKey _howItWorksKey = GlobalKey();
  final GlobalKey _contactKey = GlobalKey();

  bool _scrolled = false;
  bool _replayingIntro = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final nextScrolled = _scrollController.offset > 12.0;
    if (nextScrolled != _scrolled) {
      setState(() => _scrolled = nextScrolled);
    }
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    final still =
        widget.forceStill || MediaQuery.disableAnimationsOf(context);
    if (still) {
      _scrollController.jumpTo(0);
    } else {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _scrollToSection(GlobalKey key) {
    final targetCtx = key.currentContext;
    if (targetCtx == null) return;
    final still =
        widget.forceStill || MediaQuery.disableAnimationsOf(context);
    Scrollable.ensureVisible(
      targetCtx,
      duration: still ? Duration.zero : const Duration(milliseconds: 620),
      curve: Curves.easeOutCubic,
      alignment: 0.04,
    );
  }

  void _handleLoginToResto() {
    final custom = widget.onLoginToResto;
    if (custom != null) {
      custom();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(AppRoutes.login);
    }
  }

  void _handleBookDemo() {
    showLandingDemoModal(context);
  }

  void _handleReplayIntro() {
    final custom = widget.onReplayIntro;
    if (custom != null) {
      custom();
      return;
    }
    setState(() => _replayingIntro = true);
  }

  @override
  Widget build(BuildContext context) {
    final topSafe = MediaQuery.paddingOf(context).top;

    return Theme(
      data: LandingTheme.light(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarColor: LandingColors.background,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          key: const Key('dawatos_landing_page'),
          backgroundColor: LandingColors.background,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // Main scrollable Apple product showcase
              SingleChildScrollView(
                key: const Key('landing_scroll_view'),
                controller: _scrollController,
                physics: const ClampingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Reserve space beneath the slim frosted sticky header
                    SizedBox(height: topSafe + LandingMetrics.headerHeight),

                    // 2. Centered Hero
                    LandingHeroSection(
                      onLoginToRestoTap: _handleLoginToResto,
                      onBookDemoTap: _handleBookDemo,
                      onSeeHowItWorksTap: () => _scrollToSection(_howItWorksKey),
                      forceStill: widget.forceStill,
                    ),

                    // 3. Three Tall Tiles (Order, Cook, Bill + 6s orange dot)
                    LandingThreeTilesSection(forceStill: widget.forceStill),

                    // 4. Six-Card Bento Grid (Features anchor)
                    KeyedSubtree(
                      key: _featuresKey,
                      child: LandingBentoSection(forceStill: widget.forceStill),
                    ),

                    // 5. Scroll Story with Pinned Phone (How it works anchor)
                    KeyedSubtree(
                      key: _howItWorksKey,
                      child: LandingScrollStorySection(
                        scrollController: _scrollController,
                        forceStill: widget.forceStill,
                      ),
                    ),

                    // 6. Dark Green CTA + Simple Footer (Contact anchor)
                    KeyedSubtree(
                      key: _contactKey,
                      child: LandingCtaFooterSection(
                        onLoginToRestoTap: _handleLoginToResto,
                        onBookDemoTap: _handleBookDemo,
                        onFeaturesTap: () => _scrollToSection(_featuresKey),
                        onHowItWorksTap: () =>
                            _scrollToSection(_howItWorksKey),
                        onReplayIntroTap: _handleReplayIntro,
                        forceStill: widget.forceStill,
                      ),
                    ),
                  ],
                ),
              ),

              // 1. Slim Frosted Sticky Header pinned to top
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LandingStickyHeader(
                  scrolled: _scrolled,
                  onLogoTap: _scrollToTop,
                  onFeaturesTap: () => _scrollToSection(_featuresKey),
                  onHowItWorksTap: () => _scrollToSection(_howItWorksKey),
                  onContactTap: () => _scrollToSection(_contactKey),
                  onBookDemoTap: _handleBookDemo,
                  onLoginToRestoTap: _handleLoginToResto,
                ),
              ),

              // Optional in-place 5-second intro replay overlay
              if (_replayingIntro)
                Positioned.fill(
                  child: DawatosAppleIntroScreen(
                    onFinished: () {
                      if (mounted) setState(() => _replayingIntro = false);
                    },
                    onSkip: () {
                      if (mounted) setState(() => _replayingIntro = false);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
