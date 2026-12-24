import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';
import 'qr_studio_models.dart';

/// Center recessed architectural dot-grid preview stage with format switcher,
/// WYSIWYG [QrPrintableCardWidget] wrapped in a [RepaintBoundary], and LAN URL bar.
class QrLivePreviewStage extends StatelessWidget {
  const QrLivePreviewStage({
    super.key,
    required this.table,
    required this.restaurantName,
    required this.orderUrl,
    required this.displayHostPort,
    required this.isLanOnline,
    required this.designConfig,
    required this.repaintBoundaryKey,
    required this.onFormatChanged,
    required this.onCopyLink,
  });

  final TableModel table;
  final String restaurantName;
  final String orderUrl;
  final String displayHostPort;
  final bool isLanOnline;
  final QrCardDesignConfig designConfig;
  final GlobalKey repaintBoundaryKey;
  final ValueChanged<QrPrintFormat> onFormatChanged;
  final FutureOr<void> Function() onCopyLink;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DotGridPainter(
                    dotColor: colors.outlineVariant.withValues(alpha: 0.45),
                    pitch: 24,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Format switcher pill
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(color: tokens.border),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final fmt in QrPrintFormat.values)
                          _FormatSegment(
                            label: fmt.label,
                            isSelected: designConfig.format == fmt,
                            reducedMotion: reducedMotion,
                            onTap: () => onFormatChanged(fmt),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Live WYSIWYG Printable Card
                Flexible(
                  child: Center(
                    child: SingleChildScrollView(
                      child: RepaintBoundary(
                        key: repaintBoundaryKey,
                        child: QrPrintableCardWidget(
                          restaurantName: restaurantName,
                          table: table,
                          orderUrl: orderUrl,
                          config: designConfig,
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: AppSpacing.md),

                // Bottom live LAN URL bar
                Container(
                  constraints: const BoxConstraints(maxWidth: 420),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(color: tokens.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: isLanOnline ? colors.primary : colors.secondary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Tooltip(
                          message: orderUrl,
                          child: Text(
                            'LAN $displayHostPort • Table ${table.code}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: colors.onSurface,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      PgAsyncIconButton(
                        icon: const Icon(LucideIcons.copy, size: 16),
                        tooltip: 'Copy QR Link',
                        actionKey: 'qr_copy_${table.id}',
                        onPressed: onCopyLink,
                        iconSize: 16,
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
}

class _FormatSegment extends StatelessWidget {
  const _FormatSegment({
    required this.label,
    required this.isSelected,
    required this.reducedMotion,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool reducedMotion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? colors.primary : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? colors.onPrimary : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Intentional print-safe WYSIWYG card preview (identical pigments in Light & Dark POS modes).
class QrPrintableCardWidget extends StatelessWidget {
  const QrPrintableCardWidget({
    super.key,
    required this.restaurantName,
    required this.table,
    required this.orderUrl,
    required this.config,
  });

  final String restaurantName;
  final TableModel table;
  final String orderUrl;
  final QrCardDesignConfig config;

  @override
  Widget build(BuildContext context) {
    final reducedMotion = PgMotion.reduced(context);
    final isSticker = config.format == QrPrintFormat.sticker;
    final isStandee = config.format == QrPrintFormat.a4Standee;

    final double cardWidth = isSticker
        ? 250
        : (isStandee ? 290 : 280);
    final double qrSize = isSticker ? 132 : (isStandee ? 156 : 152);
    final accentColor = config.accent.color;
    final isDarkCard = config.surface == QrCardSurface.darkSlate;

    return AnimatedSize(
      duration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: Container(
        width: cardWidth,
        decoration: BoxDecoration(
          color: config.cardBackgroundColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDarkCard
                ? const Color(0xFF23352C)
                : const Color(0xFFD8E2DC),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0A120E).withValues(alpha: 0.18),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Crisp 6px top accent bar
            Container(height: 6, color: accentColor),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isSticker ? 16 : 22,
                vertical: isSticker ? 16 : 22,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    restaurantName,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.h3.copyWith(
                      fontSize: isSticker ? 14 : 17,
                      fontWeight: FontWeight.w800,
                      color: config.cardInkColor,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (isStandee) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Digital Menu & Table Ordering',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11,
                        color: config.cardMutedInkColor,
                      ),
                    ),
                  ],
                  SizedBox(height: isSticker ? 12 : 16),

                  // 100% scannable QR inside guaranteed pure white quiet zone
                  CustomPaint(
                    painter: _CornerBracketsPainter(
                      color: accentColor,
                      strokeWidth: 2.5,
                      bracketLength: 16,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFFFF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: QrImageView(
                          data: orderUrl.isEmpty ? 'https://plategrid.local' : orderUrl,
                          version: QrVersions.auto,
                          size: qrSize,
                          backgroundColor: const Color(0xFFFFFFFF),
                          errorCorrectionLevel: QrErrorCorrectLevel.M,
                          eyeStyle: const QrEyeStyle(
                            eyeShape: QrEyeShape.square,
                            color: Color(0xFF000000),
                          ),
                          dataModuleStyle: const QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.square,
                            color: Color(0xFF000000),
                          ),
                        ),
                      ),
                    ),
                  ),

                  if (config.showTableBadge) ...[
                    SizedBox(height: isSticker ? 12 : 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: AppRadius.pillBorder,
                      ),
                      child: Text(
                        'TABLE ${table.code}',
                        style: AppTextStyles.label.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                          color: config.badgeTextColor,
                          fontFeatures: AppTextStyles.tabular,
                        ),
                      ),
                    ),
                  ],

                  SizedBox(height: isSticker ? 8 : 12),
                  Text(
                    'Scan to View Menu & Order',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: isSticker ? 11.5 : 13,
                      fontWeight: FontWeight.w600,
                      color: config.cardInkColor,
                    ),
                  ),

                  if (isStandee) ...[
                    const SizedBox(height: 10),
                    Text(
                      '1. Open Camera  •  2. Scan QR  •  3. Place Order',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 10,
                        color: config.cardMutedInkColor,
                      ),
                    ),
                  ],

                  if (config.showGuestWifi &&
                      config.guestWifiSsid.trim().isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Divider(height: 1, color: config.cardBorderColor),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.wifi,
                          size: 13,
                          color: config.cardMutedInkColor,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Wi-Fi: ${config.guestWifiSsid.trim()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              color: config.cardMutedInkColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({
    required this.dotColor,
    required this.pitch,
  });

  final Color dotColor;
  final double pitch;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dotColor;
    for (double x = pitch / 2; x < size.width; x += pitch) {
      for (double y = pitch / 2; y < size.height; y += pitch) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor || oldDelegate.pitch != pitch;
}

class _CornerBracketsPainter extends CustomPainter {
  const _CornerBracketsPainter({
    required this.color,
    required this.strokeWidth,
    required this.bracketLength,
  });

  final Color color;
  final double strokeWidth;
  final double bracketLength;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;

    final l = bracketLength;
    final w = size.width;
    final h = size.height;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(0, l)
        ..lineTo(0, 0)
        ..lineTo(l, 0),
      paint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(w - l, 0)
        ..lineTo(w, 0)
        ..lineTo(w, l),
      paint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(0, h - l)
        ..lineTo(0, h)
        ..lineTo(l, h),
      paint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(w - l, h)
        ..lineTo(w, h)
        ..lineTo(w, h - l),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CornerBracketsPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.bracketLength != bracketLength;
}
