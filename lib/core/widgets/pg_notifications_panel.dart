import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/plategrid_theme.dart';
import '../utils/formatters.dart';
import 'pg_async_action.dart';
import 'pg_button.dart';

/// Semantic classification for items inside the Apple Notification Center.
enum PgNotificationKind {
  readyPickup,
  guestQr,
  stockAlert,
  syncAlert,
  legalReminder,
  auditSecurity,
}

/// Immutable notification item displayed in the unified header Notification Center
/// across both PC (popover) and Mobile (bottom sheet).
class PgNotificationItem {
  const PgNotificationItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.timestamp,
    this.actionLabel,
    this.onTap,
    this.onAction,
    this.isUrgent = false,
  });

  final String id;
  final PgNotificationKind kind;
  final String title;
  final String subtitle;
  final DateTime timestamp;
  final String? actionLabel;
  final VoidCallback? onTap;
  final FutureOr<void> Function()? onAction;
  final bool isUrgent;
}

/// Unified monochrome Apple header Notification Bell button.
///
/// - On **Desktop (`useBottomSheet == false`)**, tapping opens an anchored
///   frosted Apple Notification Center popover directly beneath the bell.
/// - On **Mobile/Phone (`useBottomSheet == true`)**, tapping opens a sleek
///   rounded-26 Apple modal bottom sheet.
class PgHeaderNotificationButton extends StatefulWidget {
  const PgHeaderNotificationButton({
    super.key,
    required this.items,
    this.onClearAll,
    this.useBottomSheet = false,
    this.size = 32,
  });

  final List<PgNotificationItem> items;
  final VoidCallback? onClearAll;
  final bool useBottomSheet;
  final double size;

  @override
  State<PgHeaderNotificationButton> createState() =>
      _PgHeaderNotificationButtonState();
}

class _PgHeaderNotificationButtonState
    extends State<PgHeaderNotificationButton>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _portalCtrl = OverlayPortalController();
  final LayerLink _link = LayerLink();
  late final AnimationController _anim;
  late final Animation<double> _curved;
  bool _isOpen = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
      reverseDuration: const Duration(milliseconds: 130),
    );
    _curved = CurvedAnimation(
      parent: _anim,
      curve: PgMotion.emphasizedDecelerate,
      reverseCurve: PgMotion.emphasizedAccelerate,
    );
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _openDesktopPopover() {
    if (_isOpen) {
      _closeDesktopPopover();
      return;
    }
    setState(() => _isOpen = true);
    if (!_portalCtrl.isShowing) _portalCtrl.show();
    if (PgMotion.reduced(context) || PgMotion.isTestEnvironment) {
      _anim.value = 1.0;
    } else {
      _anim.forward();
    }
  }

  void _closeDesktopPopover() {
    if (!_isOpen) return;
    setState(() => _isOpen = false);
    if (PgMotion.reduced(context) || PgMotion.isTestEnvironment) {
      _anim.value = 0.0;
      if (_portalCtrl.isShowing) _portalCtrl.hide();
      return;
    }
    _anim.reverse().whenComplete(() {
      if (mounted && !_isOpen && _portalCtrl.isShowing) {
        _portalCtrl.hide();
      }
    });
  }

  Future<void> _openMobileSheet() async {
    HapticFeedback.selectionClick();
    final tokens = context.pgTokens;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Container(
        key: const Key('header_notifications_panel'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.78,
        ),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: tokens.hairlineBorder),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4.5,
                decoration: BoxDecoration(
                  color: tokens.borderStrong,
                  borderRadius: AppRadius.pillBorder,
                ),
              ),
              Flexible(
                child: _NotificationsPanelBody(
                  items: widget.items,
                  onClearAll: widget.onClearAll == null
                      ? null
                      : () {
                          widget.onClearAll!();
                          Navigator.of(sheetCtx).pop();
                        },
                  onClose: () => Navigator.of(sheetCtx).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final count = widget.items.length;
    final hasUrgent = widget.items.any((e) => e.isUrgent);

    final button = Tooltip(
      message: count == 0
          ? 'Notifications (All caught up)'
          : '$count active notification${count == 1 ? '' : 's'}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: PgAsyncInkWell(
          key: Key(
            widget.useBottomSheet
                ? 'mobile_header_notifications_btn'
                : 'header_notifications_btn',
          ),
          onTap: widget.useBottomSheet ? _openMobileSheet : _openDesktopPopover,
          borderRadius: AppRadius.pillBorder,
          showProgressBar: false,
          child: AnimatedContainer(
            duration: PgMotion.duration(context, PgMotion.fast),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: _isOpen || _hovered
                  ? tokens.surfaceElevated
                  : tokens.surfaceCard,
              shape: BoxShape.circle,
              border: Border.all(
                color: _isOpen
                    ? tokens.textSecondary.withValues(alpha: 0.45)
                    : tokens.hairlineBorder,
              ),
            ),
            alignment: Alignment.center,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  LucideIcons.bell,
                  size: widget.size >= 36 ? 16 : 14.5,
                  color: _isOpen ? tokens.textPrimary : tokens.textSecondary,
                ),
                if (count > 0)
                  Positioned(
                    right: -6,
                    top: -5,
                    child: Container(
                      key: const Key('header_notifications_badge'),
                      constraints: const BoxConstraints(
                        minWidth: 15,
                        minHeight: 15,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: hasUrgent ? tokens.danger : tokens.primary,
                        borderRadius: AppRadius.pillBorder,
                        border: Border.all(
                          color: tokens.surfaceCard,
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        count > 9 ? '9+' : '$count',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.0,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.useBottomSheet) {
      return button;
    }

    return OverlayPortal(
      controller: _portalCtrl,
      overlayChildBuilder: (overlayCtx) {
        final overlayTokens = overlayCtx.pgTokens;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _closeDesktopPopover,
              ),
            ),
            CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.bottomRight,
              followerAnchor: Alignment.topRight,
              offset: const Offset(0, 8),
              showWhenUnlinked: false,
              child: AnimatedBuilder(
                animation: _curved,
                builder: (context, child) {
                  final v = _curved.value.clamp(0.0, 1.0);
                  return Opacity(
                    opacity: v,
                    child: Transform.translate(
                      offset: Offset(0, -6 * (1.0 - v)),
                      child: Transform.scale(
                        scale: 0.96 + 0.04 * v,
                        alignment: Alignment.topRight,
                        child: child,
                      ),
                    ),
                  );
                },
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    key: const Key('header_notifications_panel'),
                    width: 364,
                    constraints: const BoxConstraints(maxHeight: 460),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: overlayTokens.isDark ? 0.52 : 0.14,
                          ),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: overlayTokens.isDark ? 0.25 : 0.05,
                          ),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: overlayTokens.isDark
                                ? overlayTokens.surfaceCard.withValues(
                                    alpha: 0.95,
                                  )
                                : Colors.white.withValues(alpha: 0.96),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: overlayTokens.hairlineBorder,
                            ),
                          ),
                          child: _NotificationsPanelBody(
                            items: widget.items,
                            onClearAll: widget.onClearAll == null
                                ? null
                                : () {
                                    widget.onClearAll!();
                                    _closeDesktopPopover();
                                  },
                            onClose: _closeDesktopPopover,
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
      },
      child: CompositedTransformTarget(link: _link, child: button),
    );
  }
}

class _NotificationsPanelBody extends StatelessWidget {
  const _NotificationsPanelBody({
    required this.items,
    required this.onClose,
    this.onClearAll,
  });

  final List<PgNotificationItem> items;
  final VoidCallback onClose;
  final VoidCallback? onClearAll;

  IconData _iconFor(PgNotificationKind kind) {
    return switch (kind) {
      PgNotificationKind.readyPickup => LucideIcons.bellRing,
      PgNotificationKind.guestQr => LucideIcons.qrCode,
      PgNotificationKind.stockAlert => LucideIcons.packageX,
      PgNotificationKind.syncAlert => LucideIcons.cloudOff,
      PgNotificationKind.legalReminder => LucideIcons.fileCheck2,
      PgNotificationKind.auditSecurity => LucideIcons.shieldAlert,
    };
  }

  Color _accentFor(PgNotificationKind kind, PgDesignTokens tokens) {
    return switch (kind) {
      PgNotificationKind.readyPickup => tokens.success,
      PgNotificationKind.guestQr => tokens.primary,
      PgNotificationKind.stockAlert => const Color(0xFFD97706),
      PgNotificationKind.syncAlert => const Color(0xFFD97706),
      PgNotificationKind.legalReminder => const Color(0xFFD97706),
      PgNotificationKind.auditSecurity => tokens.danger,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
          child: Row(
            children: [
              Text(
                'Notifications',
                style: AppTextStyles.h3.copyWith(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              if (items.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceLowest,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(color: tokens.hairlineBorder),
                  ),
                  child: Text(
                    '${items.length}',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: tokens.textSecondary,
                      fontFeatures: AppTextStyles.tabular,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (items.isNotEmpty && onClearAll != null)
                TextButton(
                  key: const Key('notifications_clear_all_btn'),
                  onPressed: onClearAll,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                  ),
                  child: Text(
                    'Clear',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.primary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: tokens.hairlineBorder),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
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
                    LucideIcons.bellOff,
                    size: 19,
                    color: tokens.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'All Caught Up',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ready orders, guest QR requests, sync alerts, and policy reminders appear here.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: tokens.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 6),
              itemCount: items.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                indent: 58,
                endIndent: 16,
                color: tokens.hairlineBorder,
              ),
              itemBuilder: (context, index) {
                final item = items[index];
                final accent = _accentFor(item.kind, tokens);
                return InkWell(
                  key: Key('notification_item_${item.id}'),
                  onTap: () {
                    onClose();
                    item.onTap?.call();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: tokens.isDark ? 0.20 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            _iconFor(item.kind),
                            size: 16,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    PgFormatters.time(item.timestamp.toLocal()),
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 11,
                                      color: tokens.textMuted,
                                      fontFeatures: AppTextStyles.tabular,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 12,
                                  color: tokens.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                              if (item.actionLabel != null &&
                                  item.onAction != null) ...[
                                const SizedBox(height: 8),
                                PgButton(
                                  label: item.actionLabel!,
                                  compact: true,
                                  variant: PgButtonVariant.outline,
                                  onPressed: () {
                                    onClose();
                                    unawaited(Future.sync(item.onAction!));
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
