import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/plategrid_theme.dart';

/// Standard PlateGrid search input (`10px` radius, `48dp` height, clear action)
/// with animated focus highlight, clear-button transition, and desktop shortcut pill.
class PgSearchField extends StatefulWidget {
  const PgSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText = 'Search... (F4)',
    this.onChanged,
    this.onSubmitted,
    this.shortcutHint = 'F4',
    this.showShortcutBadge = true,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? shortcutHint;
  final bool showShortcutBadge;

  @override
  State<PgSearchField> createState() => _PgSearchFieldState();
}

class _PgSearchFieldState extends State<PgSearchField> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _ownsController = false;
  bool _ownsFocusNode = false;
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
    } else {
      _controller = TextEditingController();
      _ownsController = true;
    }
    if (widget.focusNode != null) {
      _focusNode = widget.focusNode!;
    } else {
      _focusNode = FocusNode();
      _ownsFocusNode = true;
    }
    _hasFocus = _focusNode.hasFocus;
    _controller.addListener(_onStateChanged);
    _focusNode.addListener(_onFocusChanged);
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _onFocusChanged() {
    if (mounted && _hasFocus != _focusNode.hasFocus) {
      setState(() => _hasFocus = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onStateChanged);
    _focusNode.removeListener(_onFocusChanged);
    if (_ownsController) _controller.dispose();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final hasText = _controller.text.isNotEmpty;
    final showBadge =
        widget.showShortcutBadge &&
        isWide &&
        !hasText &&
        !_hasFocus &&
        widget.shortcutHint != null &&
        widget.shortcutHint!.isNotEmpty;

    final animDuration = PgMotion.duration(context, PgMotion.fast);

    final Widget suffixWidget;
    if (hasText) {
      suffixWidget = IconButton(
        key: const ValueKey('pg_search_clear'),
        tooltip: 'Clear search',
        icon: const Icon(LucideIcons.x, size: 16),
        onPressed: () {
          _controller.clear();
          widget.onChanged?.call('');
        },
      );
    } else if (showBadge) {
      suffixWidget = Padding(
        key: const ValueKey('pg_search_shortcut'),
        padding: const EdgeInsets.only(right: AppSpacing.sm),
        child: UnconstrainedBox(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.subtleDarkFill
                  : AppColors.subtleLightFill,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isDark ? AppColors.borderDark : AppColors.borderLight,
              ),
            ),
            child: Text(
              widget.shortcutHint!,
              style: AppTextStyles.monoSmall.copyWith(
                fontSize: 10,
                color: isDark
                    ? AppColors.textDarkSecondary
                    : AppColors.textLightMuted,
              ),
            ),
          ),
        ),
      );
    } else {
      suffixWidget = const SizedBox.shrink(key: ValueKey('pg_search_empty'));
    }

    return AnimatedContainer(
      duration: animDuration,
      curve: PgMotion.standardEasing,
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
      decoration: BoxDecoration(
        borderRadius: AppRadius.controlBorder,
        boxShadow: _hasFocus
            ? [
                BoxShadow(
                  color: AppColors.burntSaffron.withValues(alpha: 0.14),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: AppTextStyles.body.copyWith(
          color: isDark
              ? AppColors.textDarkPrimary
              : AppColors.textLightPrimary,
        ),
        decoration: InputDecoration(
          hintText: widget.hintText,
          prefixIcon: Icon(
            LucideIcons.search,
            size: 18,
            color: _hasFocus
                ? AppColors.burntSaffron
                : (isDark
                      ? AppColors.textDarkSecondary
                      : AppColors.textLightMuted),
          ),
          suffixIcon: AnimatedSwitcher(
            duration: animDuration,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.85, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: suffixWidget,
          ),
        ),
      ),
    );
  }
}
