import 'package:flutter/widgets.dart';

/// PlateGrid responsive breakpoints.
enum PgBreakpoint { phone, tablet, desktop }

/// Resolves screen breakpoints: Phone `<600px`, Tablet `600–1023px`, Desktop `>=1024px`.
abstract final class PgBreakpoints {
  static const double tabletMin = 600;
  static const double desktopMin = 1024;

  static PgBreakpoint ofWidth(double width) {
    if (width >= desktopMin) return PgBreakpoint.desktop;
    if (width >= tabletMin) return PgBreakpoint.tablet;
    return PgBreakpoint.phone;
  }

  static PgBreakpoint of(BuildContext context) {
    return ofWidth(MediaQuery.sizeOf(context).width);
  }

  static bool isPhone(BuildContext context) =>
      of(context) == PgBreakpoint.phone;
  static bool isTablet(BuildContext context) =>
      of(context) == PgBreakpoint.tablet;
  static bool isDesktop(BuildContext context) =>
      of(context) == PgBreakpoint.desktop;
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
