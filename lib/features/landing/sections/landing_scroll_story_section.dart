import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../animations/landing_animations.dart';
import '../theme/landing_theme.dart';
import '../widgets/landing_widgets.dart';

/// Scroll Story ("How it works") section:
/// A pinned phone whose screen transitions cleanly from **Order** to
/// **Kitchen** to **Bill** as the user scrolls through the three chapters.
class LandingScrollStorySection extends StatefulWidget {
  const LandingScrollStorySection({
    super.key,
    required this.scrollController,
    this.forceStill = false,
  });

  final ScrollController scrollController;
  final bool forceStill;

  @override
  State<LandingScrollStorySection> createState() =>
      _LandingScrollStorySectionState();
}

class _LandingScrollStorySectionState extends State<LandingScrollStorySection> {
  final GlobalKey _desktopTrackKey = GlobalKey();
  int _activeStep = 0;
  double _stickyTop = 0.0;
  bool _manualSelection = false;

  static const _chapters = <({
    String number,
    String label,
    String title,
    String body,
  })>[
    (
      number: '01',
      label: 'Order',
      title: 'Guests scan, or waiters tap a table.',
      body:
          'Table QR codes open your menu directly without downloads, while floor staff can confirm guest carts or start a table order in seconds.',
    ),
    (
      number: '02',
      label: 'Kitchen',
      title: 'Courses route straight to the kitchen display.',
      body:
          'Tickets arrive clearly grouped by table and station. Chefs tick dishes ready one by one while the floor gets live pickup alerts.',
    ),
    (
      number: '03',
      label: 'Bill',
      title: 'Review, split, print, and settle calmly.',
      body:
          'Taxes calculate automatically, receipts print cleanly even offline, and the table returns to vacant the moment payment clears.',
    ),
  ];

  static const double _desktopTrackHeight = 1140.0;
  static const double _phoneOuterHeight = 520.0;

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onParentScroll);
  }

  @override
  void didUpdateWidget(covariant LandingScrollStorySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onParentScroll);
      widget.scrollController.addListener(_onParentScroll);
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onParentScroll);
    super.dispose();
  }

  void _onParentScroll() {
    if (!mounted) return;
    final ctx = _desktopTrackKey.currentContext;
    if (ctx == null) return;
    final renderObj = ctx.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return;

    final viewportHeight = MediaQuery.sizeOf(context).height;
    final sectionTopY = renderObj.localToGlobal(Offset.zero).dy;
    final sectionHeight = renderObj.size.height;
    final maxTravel = math.max(0.0, sectionHeight - _phoneOuterHeight);
    if (maxTravel <= 0) return;

    final desiredTop =
        (viewportHeight * 0.5 - _phoneOuterHeight * 0.5) - sectionTopY;
    final clampedTop = desiredTop.clamp(0.0, maxTravel);
    final progress = (clampedTop / maxTravel).clamp(0.0, 1.0);
    final computedStep = progress < 0.34
        ? 0
        : progress < 0.68
        ? 1
        : 2;

    if ((clampedTop - _stickyTop).abs() > 0.5 ||
        (!_manualSelection && computedStep != _activeStep)) {
      setState(() {
        _stickyTop = clampedTop;
        if (!_manualSelection) {
          _activeStep = computedStep;
        }
      });
    }
  }

  void _selectStep(int index) {
    final target = index.clamp(0, _chapters.length - 1);
    setState(() {
      _activeStep = target;
      _manualSelection = true;
    });
    // Release manual pin shortly after so natural scrolling resumes control.
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted) _manualSelection = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final padH = LandingMetrics.horizontalPadding(width);
    final isWide = width >= 860.0;
    final isPhone = LandingMetrics.isPhone(width);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: LandingMetrics.maxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            padH,
            isPhone ? 24 : 36,
            padH,
            isPhone ? 76 : 120,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                'How it works',
                style: LandingTypography.eyebrow(
                  size: 15,
                  color: LandingColors.orange,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Text(
                  'One calm flow from first scan to final receipt.',
                  textAlign: TextAlign.center,
                  style: LandingTypography.sectionTitle(width),
                ),
              ),
              SizedBox(height: isPhone ? 28 : 56),
              if (isWide)
                _buildDesktopPinnedStory(context)
              else
                _buildCompactStory(context, width),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopPinnedStory(BuildContext context) {
    final maxTravel = math.max(0.0, _desktopTrackHeight - _phoneOuterHeight);
    final stickyOffset = _stickyTop.clamp(0.0, maxTravel);

    return SizedBox(
      key: _desktopTrackKey,
      height: _desktopTrackHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left: Three vertical scroll narrative chapters
          Expanded(
            flex: 52,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _chapters.length; i++)
                  _StoryChapterCard(
                    key: Key('landing_story_step_$i'),
                    number: _chapters[i].number,
                    label: _chapters[i].label,
                    title: _chapters[i].title,
                    body: _chapters[i].body,
                    active: _activeStep == i,
                    forceStill: widget.forceStill,
                    onTap: () => _selectStep(i),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 48),

          // Right: Physically pinned phone smoothly changing screens on scroll
          Expanded(
            flex: 48,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: stickyOffset,
                  left: 0,
                  right: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LandingPhoneMockup(
                        activeStep: _activeStep,
                        width: 312,
                        forceStill: widget.forceStill,
                      ),
                      const SizedBox(height: 18),
                      FlowOrangeDotIndicator(
                        activeStepOverride: _activeStep,
                        forceStill: widget.forceStill,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactStory(BuildContext context, double viewportWidth) {
    final phoneWidth = (viewportWidth - 40.0).clamp(220.0, 304.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Stage pills for crisp phone navigation
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: LandingColors.tile,
              borderRadius: BorderRadius.circular(LandingMetrics.pillRadius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _chapters.length; i++)
                  GestureDetector(
                    key: Key('landing_story_pill_$i'),
                    onTap: () => _selectStep(i),
                    child: AnimatedContainer(
                      duration:
                          landingShouldBeStill(
                            context,
                            forceStill: widget.forceStill,
                          )
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: _activeStep == i
                            ? LandingColors.white
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          LandingMetrics.pillRadius,
                        ),
                      ),
                      child: Text(
                        _chapters[i].label,
                        style: LandingTypography.body(
                          size: 13.5,
                          weight: _activeStep == i
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: _activeStep == i
                              ? LandingColors.text
                              : LandingColors.secondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        LandingPhoneMockup(
          activeStep: _activeStep,
          width: phoneWidth,
          forceStill: widget.forceStill,
        ),
        const SizedBox(height: 24),
        for (var i = 0; i < _chapters.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          _StoryChapterCard(
            key: Key('landing_story_step_$i'),
            number: _chapters[i].number,
            label: _chapters[i].label,
            title: _chapters[i].title,
            body: _chapters[i].body,
            active: _activeStep == i,
            compact: true,
            forceStill: widget.forceStill,
            onTap: () => _selectStep(i),
          ),
        ],
      ],
    );
  }
}

class _StoryChapterCard extends StatelessWidget {
  const _StoryChapterCard({
    super.key,
    required this.number,
    required this.label,
    required this.title,
    required this.body,
    required this.active,
    required this.onTap,
    required this.forceStill,
    this.compact = false,
  });

  final String number;
  final String label;
  final String title;
  final String body;
  final bool active;
  final VoidCallback onTap;
  final bool forceStill;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final still = landingShouldBeStill(context, forceStill: forceStill);
    final dur = still ? Duration.zero : const Duration(milliseconds: 260);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: dur,
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.all(compact ? 22 : 34),
          decoration: BoxDecoration(
            color: active
                ? LandingColors.tile
                : LandingColors.tile.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(LandingMetrics.tileRadius),
          ),
          child: AnimatedOpacity(
            opacity: active ? 1.0 : 0.62,
            duration: dur,
            curve: Curves.easeOutCubic,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      number,
                      style: LandingTypography.body(
                        size: 13.5,
                        weight: FontWeight.w700,
                        color: LandingColors.orange,
                        tabular: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      label,
                      style: LandingTypography.eyebrow(
                        size: 14,
                        color: LandingColors.orange,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: LandingTypography.display(
                    size: compact ? 22 : 28,
                    weight: FontWeight.w700,
                    height: 1.14,
                    letterSpacing: -0.7,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  body,
                  style: LandingTypography.body(
                    size: compact ? 14.5 : 16,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
