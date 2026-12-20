import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/plategrid_theme.dart';

/// Standard PlateGrid search input (`10px` radius, `48dp` height, clear action).
class PgSearchField extends StatefulWidget {
  const PgSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText = 'Search... (F4)',
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PgSearchField> createState() => _PgSearchFieldState();
}

class _PgSearchFieldState extends State<PgSearchField> {
  late final TextEditingController _controller;
  bool _ownsController = false;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
    } else {
      _controller = TextEditingController();
      _ownsController = true;
    }
    _controller.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
      child: TextField(
        controller: _controller,
        focusNode: widget.focusNode,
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
            color: isDark
                ? AppColors.textDarkSecondary
                : AppColors.textLightMuted,
          ),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(LucideIcons.x, size: 16),
                  onPressed: () {
                    _controller.clear();
                    widget.onChanged?.call('');
                  },
                ),
        ),
      ),
    );
  }
}
