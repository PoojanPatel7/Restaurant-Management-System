import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../search/search.dart';
import '../theme/plategrid_theme.dart';
import 'pg_theme_reveal.dart';

Color _categoryAccent(PgSearchCategory category, PgDesignTokens tokens) {
  return switch (category) {
    PgSearchCategory.page => PgThemeRevealPalette.agaveFor(isDark: tokens.isDark),
    PgSearchCategory.menuItem => tokens.success,
    PgSearchCategory.category => PgThemeRevealPalette.brassFor(isDark: tokens.isDark),
    PgSearchCategory.table => tokens.primary,
    PgSearchCategory.kot => tokens.secondary,
    PgSearchCategory.bill => tokens.info,
    PgSearchCategory.staff => PgThemeRevealPalette.agaveFor(isDark: tokens.isDark),
    PgSearchCategory.expense => tokens.danger,
    PgSearchCategory.log => tokens.textSecondary,
  };
}

String _shortcutCapLabel() {
  if (defaultTargetPlatform == TargetPlatform.macOS) return '⌘K';
  return 'Ctrl K';
}

/// Renders [text] with matched query character ranges highlighted cleanly.
class _HighlightedMatchText extends StatelessWidget {
  const _HighlightedMatchText({
    required this.text,
    required this.ranges,
    required this.baseStyle,
    required this.highlightColor,
  });

  final String text;
  final List<PgTextSpanRange> ranges;
  final TextStyle baseStyle;
  final Color highlightColor;

  @override
  Widget build(BuildContext context) {
    if (ranges.isEmpty) {
      return Text(
        text,
        style: baseStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final r in ranges) {
      final start = r.start.clamp(0, text.length);
      final end = r.end.clamp(start, text.length);
      if (start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, start)));
      }
      if (end > start) {
        spans.add(
          TextSpan(
            text: text.substring(start, end),
            style: baseStyle.copyWith(
              color: highlightColor,
              fontWeight: FontWeight.w700,
              backgroundColor: highlightColor.withValues(alpha: 0.13),
            ),
          ),
        );
      }
      cursor = end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Premium Apple Spotlight-style global system search bar with smooth width &
/// Agave Teal focus-ring animation, inline ghost completion, typo-tolerant live
/// suggestions on every keystroke, keyboard navigation, and frosted glass overlay.
class PgGlobalSearchBar extends StatefulWidget {
  const PgGlobalSearchBar({
    super.key,
    required this.index,
    required this.onSelect,
    this.recentQueries = const <String>[],
    this.onRecordRecent,
    this.onClearRecent,
    this.focusNode,
    this.isFloating = false,
    this.idleWidth = 248,
    this.focusedWidth = 356,
  });

  final PgGlobalSearchIndex index;
  final ValueChanged<PgSearchHit> onSelect;
  final List<String> recentQueries;
  final ValueChanged<String>? onRecordRecent;
  final VoidCallback? onClearRecent;
  final FocusNode? focusNode;
  final bool isFloating;
  final double idleWidth;
  final double focusedWidth;

  @override
  State<PgGlobalSearchBar> createState() => _PgGlobalSearchBarState();
}

class _PgGlobalSearchBarState extends State<PgGlobalSearchBar>
    with SingleTickerProviderStateMixin {
  static const List<String> _rotatingHints = <String>[
    'Search menu, tables, bills, KOTs...',
    'Try "paner", "T1", or "Direct Bill"...',
    'Jump to Kitchen KDS, Reports, Staff...',
    'Find invoices, expenses, or settings...',
  ];

  final TextEditingController _controller = TextEditingController();
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  FocusNode? _ownedFocusNode;
  late final AnimationController _dropdownAnim;
  late final Animation<double> _dropdownCurved;

  Timer? _hintTimer;
  int _hintIndex = 0;
  bool _isFocused = false;
  bool _isHovered = false;
  final ValueNotifier<Offset?> _hoverPosNotifier = ValueNotifier<Offset?>(null);
  int _selectedIndex = 0;
  PgSearchCategory? _activeCategory;
  late PgSearchResponse _response;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_ownedFocusNode ??= FocusNode(debugLabel: 'global_spotlight_search'));

  @override
  void initState() {
    super.initState();
    _dropdownAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 210),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _dropdownCurved = CurvedAnimation(
      parent: _dropdownAnim,
      curve: PgMotion.emphasizedDecelerate,
      reverseCurve: PgMotion.emphasizedAccelerate,
    );
    _response = widget.index.search('');
    _effectiveFocusNode.addListener(_handleFocusChanged);
    _controller.addListener(_handleTextChanged);
    _startHintCycleIfAllowed();
  }

  @override
  void didUpdateWidget(covariant PgGlobalSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedFocusNode)?.removeListener(_handleFocusChanged);
      _effectiveFocusNode.addListener(_handleFocusChanged);
    }
    if (!identical(oldWidget.index, widget.index)) {
      _runSearch(_controller.text, keepCategory: true);
    }
  }

  void _startHintCycleIfAllowed() {
    if (PgMotion.isTestEnvironment) return;
    _hintTimer?.cancel();
    _hintTimer = Timer.periodic(const Duration(milliseconds: 4200), (_) {
      if (!mounted || _isFocused || _controller.text.isNotEmpty) return;
      if (PgMotion.reduced(context)) return;
      setState(() {
        _hintIndex = (_hintIndex + 1) % _rotatingHints.length;
      });
    });
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _effectiveFocusNode.removeListener(_handleFocusChanged);
    _ownedFocusNode?.dispose();
    _controller.removeListener(_handleTextChanged);
    _controller.dispose();
    _hoverPosNotifier.dispose();
    _dropdownAnim.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    final hasFocus = _effectiveFocusNode.hasFocus;
    if (hasFocus == _isFocused) return;
    setState(() {
      _isFocused = hasFocus;
      if (hasFocus) {
        _selectedIndex = 0;
        _runSearch(_controller.text, keepCategory: true, notify: false);
      }
    });
    if (hasFocus) {
      _showOverlay();
    } else {
      // Allow tap handlers inside overlay to fire before hiding.
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (!mounted || _effectiveFocusNode.hasFocus) return;
        _hideOverlay();
      });
    }
  }

  void _handleTextChanged() {
    _runSearch(_controller.text, keepCategory: false);
  }

  void _runSearch(
    String query, {
    bool keepCategory = false,
    bool notify = true,
  }) {
    final nextCategory = keepCategory ? _activeCategory : null;
    final nextResp = widget.index.search(
      query,
      categoryFilter: nextCategory,
      maxResults: 18,
      maxPerCategory: 4,
    );
    _activeCategory = nextCategory;
    _response = nextResp;
    _selectedIndex = 0;
    if (notify && mounted) {
      setState(() {});
    }
  }

  void _selectCategory(PgSearchCategory? cat) {
    final nextResp = widget.index.search(
      _controller.text,
      categoryFilter: cat,
      maxResults: 18,
      maxPerCategory: 6,
    );
    setState(() {
      _activeCategory = cat;
      _response = nextResp;
      _selectedIndex = 0;
    });
    if (!_effectiveFocusNode.hasFocus) {
      _effectiveFocusNode.requestFocus();
    }
  }

  void _showOverlay() {
    if (!_overlayController.isShowing) {
      _overlayController.show();
    }
    if (PgMotion.reduced(context)) {
      _dropdownAnim.value = 1.0;
    } else {
      _dropdownAnim.forward();
    }
  }

  void _hideOverlay() {
    if (!_overlayController.isShowing) return;
    if (PgMotion.reduced(context) || PgMotion.isTestEnvironment) {
      _dropdownAnim.value = 0.0;
      if (_overlayController.isShowing) _overlayController.hide();
      return;
    }
    _dropdownAnim.reverse().whenComplete(() {
      if (mounted && !_effectiveFocusNode.hasFocus && _overlayController.isShowing) {
        _overlayController.hide();
      }
    });
  }

  void _activateHit(PgSearchHit hit) {
    final q = _controller.text.trim();
    if (q.length >= 2) {
      widget.onRecordRecent?.call(q);
    } else {
      widget.onRecordRecent?.call(hit.document.title);
    }
    HapticFeedback.selectionClick();
    _controller.clear();
    _activeCategory = null;
    _effectiveFocusNode.unfocus();
    _hideOverlay();
    widget.onSelect(hit);
  }

  void _acceptInlineCompletion() {
    final suffix = _response.inlineCompletion;
    if (suffix == null || suffix.isEmpty) return;
    final nextText = _controller.text + suffix;
    _controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final hits = _response.hits;

    if (key == LogicalKeyboardKey.arrowDown) {
      if (hits.isNotEmpty) {
        setState(() {
          _selectedIndex = (_selectedIndex + 1) % hits.length;
        });
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (hits.isNotEmpty) {
        setState(() {
          _selectedIndex = (_selectedIndex - 1 + hits.length) % hits.length;
        });
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (hits.isNotEmpty) {
        final idx = _selectedIndex.clamp(0, hits.length - 1);
        _activateHit(hits[idx]);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.tab) {
      if (_response.inlineCompletion != null) {
        _acceptInlineCompletion();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_controller.text.isNotEmpty) {
        _controller.clear();
      } else {
        _effectiveFocusNode.unfocus();
        _hideOverlay();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final animDur = PgMotion.duration(context, PgMotion.medium);
    final fastDur = PgMotion.duration(context, PgMotion.fast);
    final hasText = _controller.text.isNotEmpty;
    final pillHeight = widget.isFloating ? 36.0 : 38.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxAvail = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : widget.focusedWidth;
        final targetWidth = (_isFocused || hasText
                ? widget.focusedWidth
                : widget.idleWidth)
            .clamp(160.0, math.max(160.0, maxAvail))
            .toDouble();

        return OverlayPortal(
          controller: _overlayController,
          overlayChildBuilder: (overlayCtx) => _buildOverlayDropdown(
            overlayCtx,
            anchorWidth: targetWidth,
            pillHeight: pillHeight,
          ),
          child: CompositedTransformTarget(
            link: _layerLink,
            child: RepaintBoundary(
              child: MouseRegion(
                cursor: SystemMouseCursors.text,
                onEnter: (e) {
                  _hoverPosNotifier.value = e.localPosition;
                  if (!_isHovered) setState(() => _isHovered = true);
                },
                onHover: (e) {
                  if (!PgMotion.reduced(context)) {
                    _hoverPosNotifier.value = e.localPosition;
                  }
                },
                onExit: (_) {
                  _hoverPosNotifier.value = null;
                  if (_isHovered) setState(() => _isHovered = false);
                },
              child: Focus(
                onKeyEvent: _handleKeyEvent,
                child: AnimatedScale(
                  scale: _isHovered && !_isFocused ? 1.015 : 1.0,
                  duration: fastDur,
                  curve: PgMotion.emphasizedDecelerate,
                  child: AnimatedContainer(
                    key: const Key('global_search_bar_container'),
                    duration: animDur,
                    curve: PgMotion.emphasizedDecelerate,
                    width: targetWidth,
                    height: pillHeight,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: _isFocused
                          ? tokens.surfaceCard
                          : (tokens.isDark
                                ? tokens.surfaceCard.withValues(
                                    alpha: _isHovered ? 0.96 : 0.78,
                                  )
                                : tokens.surfaceCard.withValues(
                                    alpha: _isHovered ? 0.99 : 0.90,
                                  )),
                      borderRadius: AppRadius.pillBorder,
                      border: Border.all(
                        color: _isFocused
                            ? agave.withValues(
                                alpha: tokens.isDark ? 0.84 : 0.72,
                              )
                            : (_isHovered
                                  ? agave.withValues(
                                      alpha: tokens.isDark ? 0.46 : 0.36,
                                    )
                                  : tokens.border),
                        width: _isFocused ? 1.6 : (_isHovered ? 1.2 : 1.0),
                      ),
                      boxShadow: _isFocused
                          ? [
                              BoxShadow(
                                color: agave.withValues(
                                  alpha: tokens.isDark ? 0.24 : 0.16,
                                ),
                                blurRadius: 16,
                                spreadRadius: 1,
                              ),
                              BoxShadow(
                                color: PgThemeRevealPalette.brassFor(
                                  isDark: tokens.isDark,
                                ).withValues(
                                  alpha: tokens.isDark ? 0.10 : 0.06,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : (_isHovered
                                ? [
                                    BoxShadow(
                                      color: agave.withValues(
                                        alpha: tokens.isDark ? 0.14 : 0.09,
                                      ),
                                      blurRadius: 12,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: tokens.isDark ? 0.18 : 0.04,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(0, 1),
                                    ),
                                  ]),
                    ),
                    child: CustomPaint(
                      foregroundPainter: !PgMotion.reduced(context)
                          ? _SearchHoverSheenPainter(
                              cursorNotifier: _hoverPosNotifier,
                              agave: agave,
                              brass: PgThemeRevealPalette.brassFor(
                                isDark: tokens.isDark,
                              ),
                              isDark: tokens.isDark,
                            )
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        child: Row(
                          children: [
                            AnimatedRotation(
                              turns: _isFocused
                                  ? -0.04
                                  : (_isHovered ? 0.03 : 0.0),
                              duration: fastDur,
                              curve: PgMotion.emphasizedDecelerate,
                              child: AnimatedScale(
                                scale: _isFocused
                                    ? 1.12
                                    : (_isHovered ? 1.07 : 1.0),
                                duration: fastDur,
                                curve: PgMotion.standardEasing,
                                child: Icon(
                                  LucideIcons.search,
                                  size: 15,
                                  color: (_isFocused || _isHovered)
                                      ? agave
                                      : tokens.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  // Rotating subtle hint when empty & idle.
                                  if (!hasText)
                                    IgnorePointer(
                                      child: AnimatedSwitcher(
                                        duration: fastDur,
                                        switchInCurve:
                                            PgMotion.emphasizedDecelerate,
                                        switchOutCurve:
                                            PgMotion.emphasizedAccelerate,
                                        transitionBuilder: (child, anim) {
                                          return FadeTransition(
                                            opacity: anim,
                                            child: SlideTransition(
                                              position: Tween<Offset>(
                                                begin: const Offset(0, 0.25),
                                                end: Offset.zero,
                                              ).animate(anim),
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: Align(
                                          key: ValueKey<int>(_hintIndex),
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            _rotatingHints[_hintIndex],
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.caption.copyWith(
                                              fontSize: 12.5,
                                              color: _isHovered
                                                  ? tokens.textSecondary
                                                  : tokens.textMuted,
                                              fontWeight: FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  // Inline ghost completion preview (Tab to accept).
                                  if (hasText &&
                                      _response.inlineCompletion != null)
                                    IgnorePointer(
                                      child: Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: _controller.text,
                                              style: AppTextStyles.body.copyWith(
                                                fontSize: 13,
                                                color: Colors.transparent,
                                              ),
                                            ),
                                            TextSpan(
                                              text: _response.inlineCompletion!,
                                              style: AppTextStyles.body.copyWith(
                                                fontSize: 13,
                                                color: tokens.textMuted
                                                    .withValues(alpha: 0.55),
                                              ),
                                            ),
                                          ],
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.clip,
                                      ),
                                    ),
                                  TextField(
                                    key: const Key('global_search_input'),
                                    controller: _controller,
                                    focusNode: _effectiveFocusNode,
                                    style: AppTextStyles.body.copyWith(
                                      fontSize: 13,
                                      color: tokens.textPrimary,
                                    ),
                                    cursorColor: agave,
                                    cursorWidth: 1.6,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      filled: false,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    textInputAction: TextInputAction.search,
                                    onTap: () {
                                      if (!_overlayController.isShowing) {
                                        _showOverlay();
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            AnimatedSwitcher(
                              duration: fastDur,
                              transitionBuilder: (child, anim) => ScaleTransition(
                                scale: anim,
                                child: FadeTransition(
                                  opacity: anim,
                                  child: child,
                                ),
                              ),
                              child: hasText
                                  ? Row(
                                      key: const ValueKey(
                                        'search_clear_cluster',
                                      ),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_response.totalMatchedCount > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: agave.withValues(
                                                alpha: 0.14,
                                              ),
                                              borderRadius: AppRadius.pillBorder,
                                            ),
                                            child: Text(
                                              '${_response.totalMatchedCount}',
                                              style: AppTextStyles.monoSmall
                                                  .copyWith(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: agave,
                                                  ),
                                            ),
                                          ),
                                        const SizedBox(width: 4),
                                        InkWell(
                                          key: const Key(
                                            'global_search_clear_btn',
                                          ),
                                          onTap: () {
                                            _controller.clear();
                                            _effectiveFocusNode.requestFocus();
                                          },
                                          borderRadius: AppRadius.pillBorder,
                                          child: Padding(
                                            padding: const EdgeInsets.all(3),
                                            child: Icon(
                                              LucideIcons.x,
                                              size: 14,
                                              color: tokens.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                  : AnimatedContainer(
                                      key: const ValueKey('search_shortcut_cap'),
                                      duration: fastDur,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6.5,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _isHovered
                                            ? agave.withValues(
                                                alpha: tokens.isDark
                                                    ? 0.18
                                                    : 0.11,
                                              )
                                            : tokens.surfaceLowest,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: _isHovered
                                              ? agave.withValues(alpha: 0.48)
                                              : tokens.border.withValues(
                                                  alpha: 0.8,
                                                ),
                                        ),
                                      ),
                                      child: Text(
                                        _shortcutCapLabel(),
                                        style: AppTextStyles.monoSmall.copyWith(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: _isHovered
                                              ? agave
                                              : tokens.textMuted,
                                        ),
                                      ),
                                    ),
                            ),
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
      },
    );
  }

  Widget _buildOverlayDropdown(
    BuildContext context, {
    required double anchorWidth,
    required double pillHeight,
  }) {
    final tokens = context.pgTokens;
    final media = MediaQuery.sizeOf(context);
    final panelWidth = math.min(
      math.max(anchorWidth, 440.0),
      media.width - 32.0,
    );
    final maxPanelHeight = math.min(480.0, media.height * 0.64);
    final offsetX = (anchorWidth - panelWidth) * 0.5;

    return Stack(
      children: [
        // Transparent tap-away scrim.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              _effectiveFocusNode.unfocus();
              _hideOverlay();
            },
          ),
        ),
        CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: Offset(offsetX.clamp(-140.0, 0.0), pillHeight + 8),
          child: AnimatedBuilder(
            animation: _dropdownCurved,
            builder: (context, child) {
              final t = _dropdownCurved.value.clamp(0.0, 1.0);
              return Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, -8.0 * (1.0 - t)),
                  child: Transform.scale(
                    scale: 0.97 + (0.03 * t),
                    alignment: Alignment.topCenter,
                    child: child,
                  ),
                ),
              );
            },
            child: Material(
              color: Colors.transparent,
              child: Container(
                key: const Key('global_search_dropdown'),
                width: panelWidth,
                constraints: BoxConstraints(maxHeight: maxPanelHeight),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: tokens.isDark ? 0.56 : 0.14,
                      ),
                      blurRadius: 34,
                      offset: const Offset(0, 16),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: tokens.isDark ? 0.30 : 0.06,
                      ),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.isDark
                            ? tokens.surfaceCard.withValues(alpha: 0.92)
                            : Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: tokens.isDark
                              ? Colors.white.withValues(alpha: 0.10)
                              : Colors.black.withValues(alpha: 0.08),
                        ),
                      ),
                      child: _SpotlightResultsBody(
                        response: _response,
                        activeCategory: _activeCategory,
                        selectedIndex: _selectedIndex,
                        recentQueries: widget.recentQueries,
                        onSelectCategory: _selectCategory,
                        onSelectHit: _activateHit,
                        onHoverIndex: (idx) {
                          if (_selectedIndex != idx) {
                            setState(() => _selectedIndex = idx);
                          }
                        },
                        onTapRecent: (q) {
                          _controller.value = TextEditingValue(
                            text: q,
                            selection: TextSelection.collapsed(offset: q.length),
                          );
                          _effectiveFocusNode.requestFocus();
                        },
                        onClearRecent: widget.onClearRecent,
                        showKeyboardFooter: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared Spotlight results panel rendered in both the Desktop floating glass
/// overlay and the Phone/Tablet full-height Spotlight sheet.
class _SpotlightResultsBody extends StatelessWidget {
  const _SpotlightResultsBody({
    required this.response,
    required this.activeCategory,
    required this.selectedIndex,
    required this.recentQueries,
    required this.onSelectCategory,
    required this.onSelectHit,
    required this.onTapRecent,
    this.onHoverIndex,
    this.onClearRecent,
    this.showKeyboardFooter = false,
  });

  final PgSearchResponse response;
  final PgSearchCategory? activeCategory;
  final int selectedIndex;
  final List<String> recentQueries;
  final ValueChanged<PgSearchCategory?> onSelectCategory;
  final ValueChanged<PgSearchHit> onSelectHit;
  final ValueChanged<String> onTapRecent;
  final ValueChanged<int>? onHoverIndex;
  final VoidCallback? onClearRecent;
  final bool showKeyboardFooter;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    final availableCategories = PgSearchCategory.values
        .where((c) => (response.categoryCounts[c] ?? 0) > 0)
        .toList(growable: false);
    final isZeroState = response.query.isEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Interactive category filter pills.
        if (availableCategories.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                _CategoryChip(
                  label: 'All',
                  count: response.totalMatchedCount,
                  selected: activeCategory == null,
                  accent: agave,
                  onTap: () => onSelectCategory(null),
                ),
                for (final cat in availableCategories) ...[
                  const SizedBox(width: 6),
                  _CategoryChip(
                    label: cat.shortLabel,
                    count: response.categoryCounts[cat] ?? 0,
                    selected: activeCategory == cat,
                    accent: _categoryAccent(cat, tokens),
                    onTap: () => onSelectCategory(cat),
                  ),
                ],
              ],
            ),
          ),

        // Typo correction banner when fuzzy matching rescued misspelled input.
        if (response.didYouMean != null && response.didYouMean!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: brass.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: brass.withValues(alpha: tokens.isDark ? 0.34 : 0.26),
                ),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.sparkles, size: 13, color: brass),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Smart match for "${response.didYouMean}" (typo-tolerant)',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),

        // Recent searches chips in zero-state.
        if (isZeroState && recentQueries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'RECENT SEARCHES',
                      style: AppTextStyles.label.copyWith(
                        fontSize: 10,
                        color: tokens.textMuted,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const Spacer(),
                    if (onClearRecent != null)
                      InkWell(
                        onTap: onClearRecent,
                        borderRadius: AppRadius.pillBorder,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            'Clear',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final q in recentQueries)
                      InkWell(
                        onTap: () => onTapRecent(q),
                        borderRadius: AppRadius.pillBorder,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceLowest,
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(color: tokens.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.history,
                                size: 11.5,
                                color: tokens.textMuted,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                q,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 11.5,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

        // Main ranked live suggestions list.
        Flexible(
          child: response.hits.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 28,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: tokens.surfaceLowest,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          LucideIcons.searchX,
                          size: 20,
                          color: tokens.textMuted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No matches for "${response.query}"',
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Try a dish name, table code (T1), bill number, KOT, staff name, or module.',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  itemCount: response.hits.length,
                  itemBuilder: (context, index) {
                    final hit = response.hits[index];
                    final prevCat = index > 0
                        ? response.hits[index - 1].document.category
                        : null;
                    final showHeader =
                        index == 0 || hit.document.category != prevCat;
                    final isSelected = index == selectedIndex;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showHeader)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              10,
                              index == 0 ? 4 : 10,
                              10,
                              4,
                            ),
                            child: Text(
                              isZeroState && index == 0
                                  ? 'QUICK JUMP & LIVE SUGGESTIONS'
                                  : hit.document.category.label.toUpperCase(),
                              style: AppTextStyles.label.copyWith(
                                fontSize: 10,
                                color: tokens.textMuted,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        _SpotlightResultTile(
                          hit: hit,
                          isSelected: isSelected,
                          onTap: () => onSelectHit(hit),
                          onHover: onHoverIndex == null
                              ? null
                              : () => onHoverIndex!(index),
                        ),
                      ],
                    );
                  },
                ),
        ),

        // Subtle Apple command palette footer.
        if (showKeyboardFooter)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.surfaceLowest.withValues(
                alpha: tokens.isDark ? 0.55 : 0.72,
              ),
              border: Border(top: BorderSide(color: tokens.hairlineBorder)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '↑↓ Navigate · ↵ Open · Tab Complete · Esc Close',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.label.copyWith(
                      fontSize: 10,
                      color: tokens.textMuted,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  response.elapsedMicros < 1000
                      ? '<1ms local'
                      : '${(response.elapsedMicros / 1000).toStringAsFixed(1)}ms local',
                  style: AppTextStyles.monoSmall.copyWith(
                    fontSize: 10,
                    color: agave,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: tokens.isDark ? 0.22 : 0.14)
              : tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.55)
                : tokens.border.withValues(alpha: 0.7),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : tokens.textSecondary,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              '$count',
              style: AppTextStyles.monoSmall.copyWith(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: selected ? accent : tokens.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightResultTile extends StatelessWidget {
  const _SpotlightResultTile({
    required this.hit,
    required this.isSelected,
    required this.onTap,
    this.onHover,
  });

  final PgSearchHit hit;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onHover;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final doc = hit.document;
    final accent = _categoryAccent(doc.category, tokens);
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover?.call(),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.emphasizedDecelerate,
          padding: EdgeInsets.fromLTRB(isSelected ? 13 : 10, 8, 10, 8),
          decoration: BoxDecoration(
            color: isSelected
                ? agave.withValues(alpha: tokens.isDark ? 0.16 : 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? agave.withValues(alpha: tokens.isDark ? 0.42 : 0.30)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: PgMotion.duration(context, PgMotion.fast),
                width: isSelected ? 3.0 : 0.0,
                height: isSelected ? 20.0 : 0.0,
                margin: EdgeInsets.only(right: isSelected ? 8.0 : 0.0),
                decoration: BoxDecoration(
                  color: agave,
                  borderRadius: AppRadius.pillBorder,
                ),
              ),
              AnimatedScale(
                scale: isSelected ? 1.06 : 1.0,
                duration: PgMotion.duration(context, PgMotion.fast),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: accent.withValues(
                      alpha: isSelected
                          ? (tokens.isDark ? 0.26 : 0.18)
                          : (tokens.isDark ? 0.16 : 0.11),
                    ),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Icon(doc.icon, size: 15, color: accent),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _HighlightedMatchText(
                      text: doc.title,
                      ranges: hit.titleHighlights,
                      baseStyle: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 13.5,
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      highlightColor: agave,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      doc.subtitle,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        color: tokens.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (doc.badge.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: doc.isLiveHighlighted
                        ? accent.withValues(alpha: tokens.isDark ? 0.20 : 0.13)
                        : tokens.surfaceLowest,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    doc.badge,
                    style: AppTextStyles.monoSmall.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: doc.isLiveHighlighted
                          ? accent
                          : tokens.textSecondary,
                    ),
                  ),
                ),
              ],
              if (isSelected) ...[
                const SizedBox(width: 6),
                Icon(LucideIcons.cornerDownLeft, size: 13, color: agave),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchHoverSheenPainter extends CustomPainter {
  _SearchHoverSheenPainter({
    required this.cursorNotifier,
    required this.agave,
    required this.brass,
    required this.isDark,
  }) : super(repaint: cursorNotifier);

  final ValueNotifier<Offset?> cursorNotifier;
  final Color agave;
  final Color brass;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final cursor = cursorNotifier.value;
    if (cursor == null || size.isEmpty) return;
    final rect = Offset.zero & size;
    final shader = RadialGradient(
      center: Alignment(
        ((cursor.dx / size.width) * 2.0 - 1.0).clamp(-1.0, 1.0),
        ((cursor.dy / size.height) * 2.0 - 1.0).clamp(-1.0, 1.0),
      ),
      radius: 1.6,
      colors: [
        agave.withValues(alpha: isDark ? 0.14 : 0.09),
        brass.withValues(alpha: isDark ? 0.05 : 0.03),
        Colors.transparent,
      ],
      stops: const [0.0, 0.45, 1.0],
    ).createShader(rect);
    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _SearchHoverSheenPainter oldDelegate) {
    return !identical(oldDelegate.cursorNotifier, cursorNotifier) ||
        oldDelegate.agave != agave ||
        oldDelegate.isDark != isDark;
  }
}

/// Compact tap-to-open Spotlight search pill used inside the Phone & Tablet
/// scroll-morphing floating header.
class PgMobileSpotlightTrigger extends StatelessWidget {
  const PgMobileSpotlightTrigger({
    super.key,
    required this.onTap,
    this.isFloating = false,
    this.placeholder = 'Search anything...',
  });

  final VoidCallback onTap;
  final bool isFloating;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('mobile_global_search_trigger'),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: AppRadius.pillBorder,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          height: isFloating ? 36 : 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: tokens.isDark
                ? tokens.surfaceElevated.withValues(alpha: isFloating ? 0.75 : 0.90)
                : tokens.surfaceLowest.withValues(alpha: isFloating ? 0.80 : 0.92),
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: isFloating
                  ? agave.withValues(alpha: tokens.isDark ? 0.28 : 0.22)
                  : tokens.border,
            ),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.search, size: 15, color: agave),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 13,
                    color: tokens.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a full-height iOS Spotlight-style search sheet on Phone & Tablet
/// viewports with instant live fuzzy suggestions on every keystroke.
Future<void> showPgGlobalSearchSheet(
  BuildContext context, {
  required PgGlobalSearchIndex index,
  required ValueChanged<PgSearchHit> onSelect,
  List<String> recentQueries = const <String>[],
  ValueChanged<String>? onRecordRecent,
  VoidCallback? onClearRecent,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (sheetCtx) => _PgMobileSpotlightSheet(
      index: index,
      recentQueries: recentQueries,
      onRecordRecent: onRecordRecent,
      onClearRecent: onClearRecent,
      onSelect: (hit) {
        Navigator.of(sheetCtx).pop();
        onSelect(hit);
      },
    ),
  );
}

class _PgMobileSpotlightSheet extends StatefulWidget {
  const _PgMobileSpotlightSheet({
    required this.index,
    required this.recentQueries,
    required this.onSelect,
    this.onRecordRecent,
    this.onClearRecent,
  });

  final PgGlobalSearchIndex index;
  final List<String> recentQueries;
  final ValueChanged<PgSearchHit> onSelect;
  final ValueChanged<String>? onRecordRecent;
  final VoidCallback? onClearRecent;

  @override
  State<_PgMobileSpotlightSheet> createState() =>
      _PgMobileSpotlightSheetState();
}

class _PgMobileSpotlightSheetState extends State<_PgMobileSpotlightSheet> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  PgSearchCategory? _activeCategory;
  late PgSearchResponse _response;
  late List<String> _recent;

  @override
  void initState() {
    super.initState();
    _recent = List<String>.from(widget.recentQueries);
    _response = widget.index.search('');
    _controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged() {
    setState(() {
      _activeCategory = null;
      _response = widget.index.search(
        _controller.text,
        maxResults: 24,
        maxPerCategory: 6,
      );
    });
  }

  void _selectCategory(PgSearchCategory? cat) {
    setState(() {
      _activeCategory = cat;
      _response = widget.index.search(
        _controller.text,
        categoryFilter: cat,
        maxResults: 24,
        maxPerCategory: 8,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.88;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        key: const Key('mobile_global_search_sheet'),
        constraints: BoxConstraints(maxHeight: maxH),
        decoration: BoxDecoration(
          color: tokens.canvas,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(
              color: tokens.isDark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: tokens.borderStrong,
                borderRadius: AppRadius.pillBorder,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: tokens.surfaceCard,
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: agave.withValues(
                            alpha: tokens.isDark ? 0.65 : 0.55,
                          ),
                          width: 1.4,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(LucideIcons.search, size: 17, color: agave),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              key: const Key('mobile_global_search_input'),
                              controller: _controller,
                              focusNode: _focusNode,
                              style: AppTextStyles.body.copyWith(
                                color: tokens.textPrimary,
                              ),
                              cursorColor: agave,
                              decoration: InputDecoration(
                                hintText: 'Search menu, tables, bills, KOTs...',
                                hintStyle: AppTextStyles.body.copyWith(
                                  color: tokens.textMuted,
                                ),
                                isDense: true,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: EdgeInsets.zero,
                              ),
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) {
                                if (_response.hits.isNotEmpty) {
                                  final q = _controller.text.trim();
                                  if (q.length >= 2) {
                                    widget.onRecordRecent?.call(q);
                                  }
                                  widget.onSelect(_response.hits.first);
                                }
                              },
                            ),
                          ),
                          if (_controller.text.isNotEmpty)
                            InkWell(
                              onTap: () => _controller.clear(),
                              borderRadius: AppRadius.pillBorder,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  LucideIcons.x,
                                  size: 16,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Cancel',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: agave,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _SpotlightResultsBody(
                response: _response,
                activeCategory: _activeCategory,
                selectedIndex: -1,
                recentQueries: _recent,
                onSelectCategory: _selectCategory,
                onSelectHit: (hit) {
                  final q = _controller.text.trim();
                  if (q.length >= 2) {
                    widget.onRecordRecent?.call(q);
                  } else {
                    widget.onRecordRecent?.call(hit.document.title);
                  }
                  widget.onSelect(hit);
                },
                onTapRecent: (q) {
                  _controller.value = TextEditingValue(
                    text: q,
                    selection: TextSelection.collapsed(offset: q.length),
                  );
                },
                onClearRecent: () {
                  setState(() => _recent = const []);
                  widget.onClearRecent?.call();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
