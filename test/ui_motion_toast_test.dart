import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';

Widget _buildToastHarness({
  required Widget home,
  Size viewportSize = const Size(1280, 800),
  bool disableAnimations = false,
}) {
  return MediaQuery(
    data: MediaQueryData(
      size: viewportSize,
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      theme: PlateGridTheme.light(),
      builder: (_, child) => PgToastScope(
        child: child ?? const SizedBox.shrink(),
      ),
      home: home,
    ),
  );
}

void main() {
  group('PgToast overlay notification engine', () {
    testWidgets(
      'renders above modal dialogs and responds to actions while dialog is open',
      (tester) async {
        late BuildContext hostContext;
        var actionTapped = false;

        await tester.pumpWidget(
          _buildToastHarness(
            home: Builder(
              builder: (context) {
                hostContext = context;
                return const Scaffold(body: Center(child: Text('Base Screen')));
              },
            ),
          ),
        );

        showPgModalDialog<void>(
          context: hostContext,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Blocking Dialog'),
            actions: [
              TextButton(
                onPressed: () => PgToast.success(
                  dialogContext,
                  'Above Modal',
                  subtitle: 'Rendered in PgToastScope overlay',
                  actionLabel: 'Retry',
                  onAction: () => actionTapped = true,
                ),
                child: const Text('Trigger Toast'),
              ),
            ],
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Blocking Dialog'), findsOneWidget);

        await tester.tap(find.text('Trigger Toast'));
        await tester.pumpAndSettle();

        expect(find.text('Above Modal'), findsOneWidget);
        expect(find.text('Rendered in PgToastScope overlay'), findsOneWidget);
        expect(find.byType(PgAnimatedCheckmark), findsOneWidget);

        // Toast stays interactive above the modal barrier.
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(actionTapped, isTrue);
        expect(find.text('Above Modal'), findsNothing);
        expect(find.text('Blocking Dialog'), findsOneWidget);
      },
    );

    testWidgets(
      'enforces maxVisible = 3 queue and promotes queued toast on dismiss',
      (tester) async {
        late BuildContext hostContext;

        await tester.pumpWidget(
          _buildToastHarness(
            home: Builder(
              builder: (context) {
                hostContext = context;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );

        PgToast.info(hostContext, 'Notice 1');
        PgToast.info(hostContext, 'Notice 2');
        PgToast.info(hostContext, 'Notice 3');
        PgToast.info(hostContext, 'Notice 4');
        await tester.pumpAndSettle();

        expect(find.text('Notice 1'), findsOneWidget);
        expect(find.text('Notice 2'), findsOneWidget);
        expect(find.text('Notice 3'), findsOneWidget);
        expect(find.text('Notice 4'), findsNothing);

        await tester.tap(find.byTooltip('Dismiss notification').first);
        await tester.pumpAndSettle();

        expect(find.text('Notice 4'), findsOneWidget);

        // Drain pending auto-dismiss timers before teardown.
        await tester.pump(const Duration(seconds: 6));
      },
    );

    testWidgets(
      'dedupeKey updates message and increments repeat counter in-place',
      (tester) async {
        late BuildContext hostContext;

        await tester.pumpWidget(
          _buildToastHarness(
            home: Builder(
              builder: (context) {
                hostContext = context;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );

        PgToast.success(hostContext, 'Added Espresso', dedupeKey: 'cart-add');
        await tester.pump();
        PgToast.success(hostContext, 'Added Croissant', dedupeKey: 'cart-add');
        await tester.pumpAndSettle();

        expect(find.text('Added Espresso'), findsNothing);
        expect(find.text('Added Croissant'), findsOneWidget);
        expect(find.text('×2'), findsOneWidget);
        expect(find.byTooltip('Dismiss notification'), findsOneWidget);

        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets(
      'PgToast.loading handle morphs cleanly to success and error variants',
      (tester) async {
        late BuildContext hostContext;

        await tester.pumpWidget(
          _buildToastHarness(
            home: Builder(
              builder: (context) {
                hostContext = context;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );

        final successHandle = PgToast.loading(
          hostContext,
          'Saving table bill...',
        );
        await tester.pump();
        expect(find.text('Saving table bill...'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        successHandle.resolveSuccess('Bill settled');
        await tester.pumpAndSettle();
        expect(find.text('Bill settled'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(PgAnimatedCheckmark), findsOneWidget);

        successHandle.dismiss();
        await tester.pumpAndSettle();

        final errorHandle = PgToast.loading(hostContext, 'Printing KOT...');
        await tester.pump();
        errorHandle.update('Retrying printer...');
        await tester.pump();
        expect(find.text('Retrying printer...'), findsOneWidget);

        errorHandle.resolveError('Printer offline');
        await tester.pumpAndSettle();
        expect(find.text('Printer offline'), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
      },
    );

    testWidgets(
      'supports manual dismiss, Escape key dismissal, and auto-dismiss timer',
      (tester) async {
        late BuildContext hostContext;

        await tester.pumpWidget(
          _buildToastHarness(
            home: Builder(
              builder: (context) {
                hostContext = context;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );

        PgToast.warning(
          hostContext,
          'Connection unstable',
          duration: const Duration(milliseconds: 900),
        );
        await tester.pumpAndSettle();
        expect(find.text('Connection unstable'), findsOneWidget);

        // Move keyboard focus onto the toast dismiss IconButton, then press Escape.
        final dismissBtn = find.byTooltip('Dismiss notification');
        Focus.of(tester.element(dismissBtn)).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Connection unstable'), findsNothing);

        // Verify timed auto-dismiss fires cleanly when unpaused.
        PgToast.info(
          hostContext,
          'Ephemeral ping',
          duration: const Duration(milliseconds: 800),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ephemeral ping'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 900));
        await tester.pumpAndSettle();
        expect(find.text('Ephemeral ping'), findsNothing);
      },
    );

    testWidgets(
      'respects reduced-motion setting across toast and motion primitives',
      (tester) async {
        late BuildContext hostContext;

        await tester.pumpWidget(
          _buildToastHarness(
            disableAnimations: true,
            home: Builder(
              builder: (context) {
                hostContext = context;
                return Scaffold(
                  body: Column(
                    children: [
                      const PgFadeSlideIn(
                        beginOffset: Offset(0, 24),
                        child: Text('Instant Entrance'),
                      ),
                      PgAnimatedNumber(
                        value: 1250,
                        formatter: (v) => 'INR ${v.round()}',
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        expect(PgMotion.reduced(hostContext), isTrue);
        expect(PgMotion.duration(hostContext, PgMotion.medium), Duration.zero);
        expect(find.text('Instant Entrance'), findsOneWidget);
        expect(find.text('INR 1250'), findsOneWidget);

        PgToast.error(hostContext, 'Reduced motion error');
        await tester.pump();
        expect(find.text('Reduced motion error'), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
      },
    );
  });

  group('PgAnimatedNumber and PgPressable primitives', () {
    testWidgets(
      'PgAnimatedNumber interpolates smoothly and uses tabular formatting',
      (tester) async {
        var amount = 100.0;
        late StateSetter setLocalState;

        await tester.pumpWidget(
          _buildToastHarness(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setLocalState = setState;
                  return PgAnimatedNumber(
                    value: amount,
                    duration: const Duration(milliseconds: 200),
                    formatter: (v) => 'Total ${v.round()}',
                  );
                },
              ),
            ),
          ),
        );

        expect(find.text('Total 100'), findsOneWidget);

        setLocalState(() => amount = 500.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Mid-animation text should no longer equal the starting value.
        expect(find.text('Total 100'), findsNothing);

        await tester.pumpAndSettle();
        expect(find.text('Total 500'), findsOneWidget);
      },
    );

    testWidgets(
      'PgPressable handles enabled taps and blocks disabled taps',
      (tester) async {
        var taps = 0;
        var enabled = true;
        late StateSetter setLocalState;

        await tester.pumpWidget(
          _buildToastHarness(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setLocalState = setState;
                  return Center(
                    child: PgPressable(
                      enabled: enabled,
                      onTap: () => taps += 1,
                      child: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Spring Tap Target'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        await tester.tap(find.text('Spring Tap Target'));
        await tester.pumpAndSettle();
        expect(taps, 1);

        setLocalState(() => enabled = false);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Spring Tap Target'));
        await tester.pumpAndSettle();
        expect(taps, 1);
      },
    );
  });

  group('Apple HIG Dual-Mode Theme & Responsive Metrics', () {
    testWidgets('PlateGridTheme.dark resolves PgDesignTokens and M3 colors', (
      tester,
    ) async {
      late PgDesignTokens tokens;
      late ColorScheme scheme;

      await tester.pumpWidget(
        MaterialApp(
          theme: PlateGridTheme.dark(),
          home: Builder(
            builder: (context) {
              tokens = context.pgTokens;
              scheme = context.pgColors;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(tokens.isDark, isTrue);
      expect(tokens.canvas, const Color(0xFF000000));
      expect(tokens.surfaceCard, const Color(0xFF1C1C1E));
      expect(tokens.primary, const Color(0xFF0A84FF));
      expect(tokens.onPrimary, const Color(0xFFFFFFFF));
      expect(tokens.success, const Color(0xFF30D158));
      expect(tokens.switchActive, const Color(0xFF30D158));
      expect(tokens.secondary, const Color(0xFFFF9F0A));
      expect(tokens.info, const Color(0xFF64D2FF));
      expect(tokens.danger, const Color(0xFFFF453A));
      expect(tokens.toastSurface, const Color(0xFF2C2C2E));
      expect(scheme.surface, const Color(0xFF000000));
      expect(scheme.primary, const Color(0xFF0A84FF));
      expect(scheme.secondary, const Color(0xFFFF9F0A));
      expect(scheme.tertiary, const Color(0xFF64D2FF));
      expect(scheme.error, const Color(0xFFFF453A));
      expect(
        tokens.subtleGlow(tokens.primary, reducedMotion: true),
        isEmpty,
      );
      expect(tokens.subtleGlow(tokens.primary), hasLength(1));
    });

    testWidgets('PlateGridTheme.light resolves Apple HIG Light tokens', (
      tester,
    ) async {
      late PgDesignTokens tokens;
      late ColorScheme scheme;

      await tester.pumpWidget(
        MaterialApp(
          theme: PlateGridTheme.light(),
          home: Builder(
            builder: (context) {
              tokens = context.pgTokens;
              scheme = context.pgColors;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(tokens.isDark, isFalse);
      expect(tokens.canvas, const Color(0xFFF2F2F7));
      expect(tokens.surfaceLowest, const Color(0xFFE9E9EF));
      expect(tokens.surfaceCard, const Color(0xFFFFFFFF));
      expect(tokens.primary, const Color(0xFF0071E3));
      expect(tokens.onPrimary, const Color(0xFFFFFFFF));
      expect(tokens.success, const Color(0xFF248A3D));
      expect(tokens.switchActive, const Color(0xFF34C759));
      expect(tokens.secondary, const Color(0xFFC96A00));
      expect(tokens.info, const Color(0xFF5856D6));
      expect(tokens.danger, const Color(0xFFD70015));
      expect(scheme.surface, const Color(0xFFF2F2F7));
      expect(scheme.primary, const Color(0xFF0071E3));
      expect(scheme.secondary, const Color(0xFFC96A00));
      expect(tokens.subtleGlow(tokens.primary), hasLength(2));
    });

    test('PgBreakpoints and PgScreenMetrics scale from phone to wide PC', () {
      expect(PgBreakpoints.tierOfWidth(360), PgScreenTier.phone);
      expect(PgBreakpoints.tierOfWidth(768), PgScreenTier.tablet);
      expect(PgBreakpoints.tierOfWidth(1280), PgScreenTier.laptop);
      expect(PgBreakpoints.tierOfWidth(1920), PgScreenTier.wideDesktop);

      expect(PgScreenMetrics.kpiColumnsFor(320), 1);
      expect(PgScreenMetrics.kpiColumnsFor(390), 2);
      expect(PgScreenMetrics.kpiColumnsFor(820), 3);
      expect(PgScreenMetrics.kpiColumnsFor(1440), 4);

      expect(
        PgScreenMetrics.columnsFor(340, minTileWidth: 260, maxCols: 5),
        1,
      );
      expect(
        PgScreenMetrics.columnsFor(1400, minTileWidth: 260, maxCols: 5),
        5,
      );
    });
  });
}
