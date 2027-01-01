import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../animations/landing_animations.dart';
import '../theme/landing_theme.dart';

/// Displays the unmodified official Dawatos logo (`assets/images/dawatos_logo.png`)
/// paired with crisp SF Pro typography.
class LandingLogoLockup extends StatelessWidget {
  const LandingLogoLockup({
    super.key,
    this.logoSize = 30.0,
    this.fontSize = 20.0,
    this.onDark = false,
    this.onTap,
  });

  final double logoSize;
  final double fontSize;
  final bool onDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Semantics(
          image: true,
          label: 'Dawatos logo',
          child: Container(
            width: logoSize,
            height: logoSize,
            padding: onDark ? const EdgeInsets.all(3) : EdgeInsets.zero,
            decoration: onDark
                ? BoxDecoration(
                    color: LandingColors.white,
                    borderRadius: BorderRadius.circular(logoSize * 0.28),
                  )
                : null,
            child: Image.asset(
              kDawatosLandingLogoAsset,
              width: logoSize,
              height: logoSize,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'Dawatos',
          style: LandingTypography.display(
            size: fontSize,
            weight: FontWeight.w700,
            color: onDark ? LandingColors.white : LandingColors.text,
            letterSpacing: -0.6,
          ),
        ),
      ],
    );

    if (onTap == null) return row;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: row,
      ),
    );
  }
}

enum LandingPillVariant { primary, tonal, onDarkPrimary, onDarkGreen }

/// Apple-inspired pill CTA button with >= 44px touch height and crisp press
/// feedback (`Curves.easeOutCubic`).
class LandingPillButton extends StatefulWidget {
  const LandingPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = LandingPillVariant.primary,
    this.compact = false,
    this.icon,
    this.forceStill = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final LandingPillVariant variant;
  final bool compact;
  final IconData? icon;
  final bool forceStill;

  @override
  State<LandingPillButton> createState() => _LandingPillButtonState();
}

class _LandingPillButtonState extends State<LandingPillButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final still = landingShouldBeStill(context, forceStill: widget.forceStill);
    final dur = still ? Duration.zero : const Duration(milliseconds: 170);

    final (Color bg, Color hoverBg, Color fg) = switch (widget.variant) {
      LandingPillVariant.primary => (
        LandingColors.green,
        LandingColors.greenPressed,
        LandingColors.white,
      ),
      LandingPillVariant.tonal => (
        LandingColors.tile,
        const Color(0xFFE9E9EE),
        LandingColors.text,
      ),
      LandingPillVariant.onDarkPrimary => (
        LandingColors.white,
        const Color(0xFFF2F5F3),
        LandingColors.text,
      ),
      LandingPillVariant.onDarkGreen => (
        LandingColors.green,
        const Color(0xFF137052),
        LandingColors.white,
      ),
    };

    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: widget.onPressed != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onPressed != null
              ? (_) => setState(() => _pressed = true)
              : null,
          onTapUp: widget.onPressed != null
              ? (_) => setState(() => _pressed = false)
              : null,
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: (_pressed && !still) ? 0.97 : 1.0,
            duration: dur,
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: dur,
              curve: Curves.easeOutCubic,
              constraints: BoxConstraints(
                minHeight: widget.compact ? 40.0 : 48.0,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 18.0 : 26.0,
                vertical: widget.compact ? 9.0 : 13.0,
              ),
              decoration: BoxDecoration(
                color: _hovered ? hoverBg : bg,
                borderRadius: BorderRadius.circular(LandingMetrics.pillRadius),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: widget.compact ? 15 : 17, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LandingTypography.body(
                        size: widget.compact ? 13.5 : 15.5,
                        weight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive iPhone-style hardware bezel used inside the Scroll Story section
/// whose screen transitions smoothly between **Order (0)**, **Kitchen (1)**,
/// and **Bill (2)**.
class LandingPhoneMockup extends StatelessWidget {
  const LandingPhoneMockup({
    super.key,
    required this.activeStep,
    this.width = 304.0,
    this.forceStill = false,
  });

  final int activeStep;
  final double width;
  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    final still = landingShouldBeStill(context, forceStill: forceStill);
    final step = activeStep.clamp(0, 2);
    final isDarkScreen = step == 1;
    final dur = still ? Duration.zero : const Duration(milliseconds: 360);

    return RepaintBoundary(
      child: Container(
        key: const Key('landing_pinned_phone'),
        width: width,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: LandingColors.darkTile,
          borderRadius: BorderRadius.circular(44),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1E04291D),
              blurRadius: 42,
              spreadRadius: -8,
              offset: Offset(0, 24),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: AnimatedContainer(
            duration: dur,
            curve: Curves.easeOutCubic,
            color: isDarkScreen ? LandingColors.darkTile : LandingColors.white,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Minimal Apple Dynamic Island pill
                Center(
                  child: Container(
                    width: 82,
                    height: 22,
                    decoration: BoxDecoration(
                      color: isDarkScreen
                          ? const Color(0xFF021610)
                          : LandingColors.text,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Top status strip inside the phone
                Row(
                  children: [
                    Image.asset(
                      kDawatosLandingLogoAsset,
                      width: 20,
                      height: 20,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      step == 0
                          ? 'Order'
                          : step == 1
                          ? 'Kitchen'
                          : 'Bill',
                      style: LandingTypography.body(
                        size: 13.5,
                        weight: FontWeight.w700,
                        color: isDarkScreen
                            ? LandingColors.white
                            : LandingColors.text,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDarkScreen
                            ? LandingColors.white.withValues(alpha: 0.12)
                            : LandingColors.tile,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Table 04',
                        style: LandingTypography.body(
                          size: 11,
                          weight: FontWeight.w600,
                          color: isDarkScreen
                              ? LandingColors.darkTileSecondary
                              : LandingColors.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Animated screen stage (Order -> Kitchen -> Bill)
                SizedBox(
                  height: 360,
                  child: AnimatedSwitcher(
                    duration: dur,
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, animation) {
                      if (still) return child;
                      final slide = Tween<Offset>(
                        begin: const Offset(0, 0.06),
                        end: Offset.zero,
                      ).animate(animation);
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(position: slide, child: child),
                      );
                    },
                    child: switch (step) {
                      0 => _PhoneOrderScreen(
                        key: const ValueKey('phone_screen_order'),
                        forceStill: forceStill,
                      ),
                      1 => _PhoneKitchenScreen(
                        key: const ValueKey('phone_screen_kitchen'),
                        forceStill: forceStill,
                      ),
                      _ => _PhoneBillScreen(
                        key: const ValueKey('phone_screen_bill'),
                        forceStill: forceStill,
                      ),
                    },
                  ),
                ),

                const SizedBox(height: 14),
                // Home indicator pill
                Center(
                  child: Container(
                    width: 108,
                    height: 4,
                    decoration: BoxDecoration(
                      color: (isDarkScreen
                              ? LandingColors.white
                              : LandingColors.text)
                          .withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                    ),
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

class _PhoneOrderScreen extends StatelessWidget {
  const _PhoneOrderScreen({super.key, required this.forceStill});

  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: LandingColors.tile,
            borderRadius: BorderRadius.circular(20),
          ),
          child: AnimatedQrScanCard(
            tableLabel: 'Table 04',
            forceStill: forceStill,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: LandingColors.tile,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              const Icon(
                LucideIcons.utensils,
                size: 16,
                color: LandingColors.green,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Paneer Tikka · Garlic Naan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LandingTypography.body(
                    size: 13,
                    weight: FontWeight.w600,
                    color: LandingColors.text,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '3 items',
                style: LandingTypography.body(
                  size: 12,
                  weight: FontWeight.w600,
                  color: LandingColors.orange,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhoneKitchenScreen extends StatelessWidget {
  const _PhoneKitchenScreen({super.key, required this.forceStill});

  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedKitchenTicketCard(forceStill: forceStill),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: LandingColors.darkTileSurface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: LandingColors.green,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Live KDS synced to counter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LandingTypography.body(
                    size: 12.5,
                    weight: FontWeight.w500,
                    color: LandingColors.darkTileSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhoneBillScreen extends StatelessWidget {
  const _PhoneBillScreen({super.key, required this.forceStill});

  final bool forceStill;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: LandingColors.tile,
            borderRadius: BorderRadius.circular(20),
          ),
          child: AnimatedBillSettleCard(forceStill: forceStill),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: LandingColors.tile,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              const Icon(
                LucideIcons.printer,
                size: 16,
                color: LandingColors.green,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Receipt printed · Table freed',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LandingTypography.body(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: LandingColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Clean Apple-style modal for the `"Book a demo"` call to action.
Future<void> showLandingDemoModal(BuildContext context) async {
  final isPhone = MediaQuery.sizeOf(context).width < 600;
  if (isPhone) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _LandingDemoFormCard(isSheet: true),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => const Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: _LandingDemoFormCard(isSheet: false),
    ),
  );
}

class _LandingDemoFormCard extends StatefulWidget {
  const _LandingDemoFormCard({required this.isSheet});

  final bool isSheet;

  @override
  State<_LandingDemoFormCard> createState() => _LandingDemoFormCardState();
}

class _LandingDemoFormCardState extends State<_LandingDemoFormCard> {
  final _formKey = GlobalKey<FormState>();
  final _restoCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  bool _submitted = false;

  @override
  void dispose() {
    _restoCtrl.dispose();
    _contactCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration(String label, String hint) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: LandingColors.tile,
      labelStyle: LandingTypography.body(
        size: 14,
        color: LandingColors.secondary,
      ),
      hintStyle: LandingTypography.body(
        size: 15,
        color: LandingColors.secondary.withValues(alpha: 0.7),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: LandingColors.green, width: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final content = Theme(
      data: LandingTheme.light(),
      child: Container(
        key: const Key('landing_demo_modal'),
        constraints: const BoxConstraints(maxWidth: 460),
        padding: EdgeInsets.fromLTRB(
          28,
          widget.isSheet ? 20 : 28,
          28,
          28 + (widget.isSheet ? bottomInset : 0),
        ),
        decoration: BoxDecoration(
          color: LandingColors.background,
          borderRadius: widget.isSheet
              ? const BorderRadius.vertical(
                  top: Radius.circular(LandingMetrics.tileRadius),
                )
              : BorderRadius.circular(LandingMetrics.tileRadius),
        ),
        child: SingleChildScrollView(
          child: _submitted
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: const BoxDecoration(
                        color: LandingColors.greenSoft,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.check,
                        color: LandingColors.green,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Demo request received',
                      textAlign: TextAlign.center,
                      style: LandingTypography.display(size: 26),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Our team will reach out to schedule a walkthrough for ${_restoCtrl.text.trim().isEmpty ? 'your restaurant' : _restoCtrl.text.trim()}.',
                      textAlign: TextAlign.center,
                      style: LandingTypography.body(size: 15.5),
                    ),
                    const SizedBox(height: 24),
                    LandingPillButton(
                      label: 'Done',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                )
              : Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Book a demo',
                              style: LandingTypography.display(size: 26),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            tooltip: 'Close',
                            icon: const Icon(
                              LucideIcons.x,
                              color: LandingColors.text,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'See how Dawatos connects QR ordering, kitchen display, and billing for your floor.',
                        style: LandingTypography.body(size: 15),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _restoCtrl,
                        decoration: _fieldDecoration(
                          'Restaurant name',
                          'e.g. Gulmohar Bistro',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty)
                            ? 'Enter your restaurant name'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _contactCtrl,
                        decoration: _fieldDecoration(
                          'Phone or email',
                          'Where should we reach you?',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty)
                            ? 'Enter a phone number or email'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _cityCtrl,
                        decoration: _fieldDecoration(
                          'City',
                          'e.g. Ahmedabad',
                        ),
                      ),
                      const SizedBox(height: 22),
                      LandingPillButton(
                        label: 'Request walkthrough',
                        onPressed: () {
                          if (_formKey.currentState?.validate() ?? false) {
                            setState(() => _submitted = true);
                          }
                        },
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );

    if (widget.isSheet) {
      return SafeArea(top: false, child: content);
    }
    return content;
  }
}
