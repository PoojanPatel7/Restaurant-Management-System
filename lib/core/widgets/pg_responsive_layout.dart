import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// PlateGrid responsive breakpoints.
enum PgBreakpoint { phone, tablet, desktop }

/// Fine-grained screen size tiers spanning phones, tablets, laptops, and wide PCs.
enum PgScreenTier { phone, tablet, laptop, wideDesktop }

/// Resolves screen breakpoints:
/// - Phone `<600px`
/// - Tablet `600–1023px`
/// - Laptop `1024–1439px`
/// - Wide Desktop `>=1440px`
abstract final class PgBreakpoints {
  static const double compactPhoneMax = 380;
  static const double tabletMin = 600;
  static const double desktopMin = 1024;
  static const double wideDesktopMin = 1440;

  static PgBreakpoint ofWidth(double width) {
    if (width >= desktopMin) return PgBreakpoint.desktop;
    if (width >= tabletMin) return PgBreakpoint.tablet;
    return PgBreakpoint.phone;
  }

  static PgScreenTier tierOfWidth(double width) {
    if (width >= wideDesktopMin) return PgScreenTier.wideDesktop;
    if (width >= desktopMin) return PgScreenTier.laptop;
    if (width >= tabletMin) return PgScreenTier.tablet;
    return PgScreenTier.phone;
  }

  static PgBreakpoint of(BuildContext context) {
    return ofWidth(MediaQuery.sizeOf(context).width);
  }

  static PgScreenTier tierOf(BuildContext context) {
    return tierOfWidth(MediaQuery.sizeOf(context).width);
  }

  static bool isCompactPhoneWidth(double width) => width < compactPhoneMax;

  static bool isPhone(BuildContext context) =>
      of(context) == PgBreakpoint.phone;
  static bool isTablet(BuildContext context) =>
      of(context) == PgBreakpoint.tablet;
  static bool isDesktop(BuildContext context) =>
      of(context) == PgBreakpoint.desktop;
  static bool isWideDesktop(BuildContext context) =>
      tierOf(context) == PgScreenTier.wideDesktop;
}

/// Adaptive spacing and column calculations keyed off available layout width.
abstract final class PgScreenMetrics {
  static EdgeInsets pagePaddingFor(double width) {
    if (width < PgBreakpoints.compactPhoneMax) {
      return const EdgeInsets.all(12);
    }
    if (width < PgBreakpoints.tabletMin) {
      return const EdgeInsets.all(16);
    }
    if (width < PgBreakpoints.desktopMin) {
      return const EdgeInsets.all(20);
    }
    return const EdgeInsets.all(24);
  }

  static double gridGapFor(double width) {
    if (width < PgBreakpoints.compactPhoneMax) return 10;
    if (width < PgBreakpoints.tabletMin) return 12;
    return 14;
  }

  /// Computes responsive column count bounded by [minCols] and [maxCols] so
  /// cards stay legible on narrow phones and never over-stretch on 1920px+ PCs.
  static int columnsFor(
    double availableWidth, {
    required double minTileWidth,
    int minCols = 1,
    int maxCols = 6,
    double spacing = 12,
  }) {
    if (availableWidth <= 0) return minCols;
    final raw = ((availableWidth + spacing) / (minTileWidth + spacing)).floor();
    return math.max(minCols, math.min(maxCols, raw));
  }

  /// Computes responsive KPI summary column count:
  /// 1 on ultra-compact phones (`<350px`), 2 on phones, 3–4 on tablet/laptop/PC.
  static int kpiColumnsFor(double availableWidth, {int maxCols = 4}) {
    if (availableWidth < 340) return 1;
    if (availableWidth < 680) return math.min(2, maxCols);
    if (availableWidth < 980) return math.min(3, maxCols);
    return maxCols;
  }
}

/// Centers inner screen content on laptop/desktop monitors so cards and tables
/// stay comfortably proportioned instead of stretching edge-to-edge on 1920px+.
class PgContentContainer extends StatelessWidget {
  const PgContentContainer({
    super.key,
    required this.child,
    this.maxWidth = 1440,
    this.padding,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final effectivePadding =
            padding ?? PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
        return Align(
          alignment: alignment,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Padding(
              padding: effectivePadding,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Switches between phone, tablet, and desktop layouts using [LayoutBuilder].
class PgResponsiveLayout extends StatelessWidget {
  const PgResponsiveLayout({
    super.key,
    required this.phone,
    this.tablet,
    required this.desktop,
  });

  final WidgetBuilder phone;
  final WidgetBuilder? tablet;
  final WidgetBuilder desktop;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bp = PgBreakpoints.ofWidth(constraints.maxWidth);
        return switch (bp) {
          PgBreakpoint.desktop => desktop(context),
          PgBreakpoint.tablet => (tablet ?? desktop)(context),
          PgBreakpoint.phone => phone(context),
        };
      },
    );
  }
}
