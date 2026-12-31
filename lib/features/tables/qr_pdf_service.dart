import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import 'widgets/qr_studio_models.dart';

/// Brand-safe QR foreground swatch option for PlateGrid Table Tent Studio.
class QrBrandSwatch {
  const QrBrandSwatch({
    required this.name,
    required this.hex,
    required this.color,
  });

  final String name;
  final String hex;
  final Color color;
}

/// Exact PlateGrid-approved QR foreground colors (Apple HIG + retained brand teal).
const List<QrBrandSwatch> kQrBrandSwatches = <QrBrandSwatch>[
  QrBrandSwatch(
    name: 'Apple Blue',
    hex: '#0071E3',
    color: AppColors.lightPrimary,
  ),
  QrBrandSwatch(
    name: 'Graphite',
    hex: '#1D1D1F',
    color: AppColors.lightTextPrimary,
  ),
  QrBrandSwatch(
    name: 'Forest Green',
    hex: '#248A3D',
    color: AppColors.lightSuccess,
  ),
  QrBrandSwatch(
    name: 'Warm Orange',
    hex: '#C96A00',
    color: AppColors.lightSecondary,
  ),
  QrBrandSwatch(
    name: 'Indigo',
    hex: '#5856D6',
    color: AppColors.lightInfo,
  ),
  QrBrandSwatch(
    name: 'Classic Teal',
    hex: '#008771',
    color: Color(0xFF008771),
  ),
];

/// Resolves a hex string to one of [kQrBrandSwatches] (falling back to Apple Blue).
QrBrandSwatch resolveQrSwatch(String hex) {
  final normalized = hex.trim().toUpperCase();
  return kQrBrandSwatches.firstWhere(
    (s) => s.hex.toUpperCase() == normalized,
    orElse: () => kQrBrandSwatches.first,
  );
}

/// Per-table printable tent configuration passed into [QrPdfService].
class QrTentPrintItem {
  const QrTentPrintItem({
    required this.table,
    required this.orderUrl,
    this.headline,
    this.footerNote,
    this.accentColorHex,
    this.logoBase64,
    this.showCafeName = true,
    this.showUrlOnTent = true,
    this.displayUrlLabel,
  });

  final TableModel table;
  final String orderUrl;
  final String? headline;
  final String? footerNote;
  final String? accentColorHex;
  final String? logoBase64;
  final bool showCafeName;
  final bool showUrlOnTent;
  final String? displayUrlLabel;

  String get effectiveHeadline {
    final value = (headline ?? table.qrHeadline).trim();
    return value.isEmpty ? 'Scan to Browse Menu' : value;
  }

  String get effectiveFooterNote => (footerNote ?? table.qrWifiNote).trim();
  String get effectiveColorHex =>
      resolveQrSwatch(accentColorHex ?? table.qrAccentColorHex).hex;

  String? get effectiveLogoBase64 {
    final raw = logoBase64 ?? table.customLogoBase64;
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.trim();
  }

  /// Customer-facing footer caption printed beneath the QR code (strips `?sig=`).
  String get effectivePrintedCaption {
    final custom = displayUrlLabel?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    if (!showUrlOnTent) {
      return 'Scan with phone camera | Table ${table.code}';
    }
    final uri = Uri.tryParse(orderUrl);
    if (uri != null && uri.query.isNotEmpty && !uri.queryParameters.containsKey('table')) {
      return uri.replace(query: '').toString();
    }
    if (uri != null && uri.host.isNotEmpty) {
      return '${uri.host}/?table=${table.code}';
    }
    return orderUrl;
  }
}

/// Offline A4 PDF generator and print/share helper for Live Web Menu QR Table Tents.
abstract final class QrPdfService {
  /// Maximum accepted decoded logo image size (2 MB).
  static const int maxLogoBytes = 2 * 1024 * 1024;

  static const PdfColor _pdfObsidian = PdfColor.fromInt(0xFF14171F);
  static const PdfColor _pdfSlate = PdfColor.fromInt(0xFF475569);
  static const PdfColor _pdfMuted = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _pdfIvory = PdfColor.fromInt(0xFFF7F5F0);
  static const PdfColor _pdfBorder = PdfColor.fromInt(0xFFE5E7EB);
  static const PdfColor _pdfWhite = PdfColor.fromInt(0xFFFFFFFF);

  /// Returns `true` if [rawUrl] is a valid HTTPS public order URL.
  static bool isAllowedQrUrl(String rawUrl) =>
      PgValidators.isValidCloudBaseUrl(rawUrl);

  /// Builds the live hosted web menu URL for [table].
  static String buildHostedTableMenuUrl({
    required String baseUrl,
    required TableModel table,
  }) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final base = trimmed.isEmpty ? 'https://order.plategrid.in' : trimmed;
    final code = table.code.trim().isNotEmpty ? table.code.trim() : table.id;
    final encoded = Uri.encodeQueryComponent(code);
    return '$base/?table=$encoded';
  }

  /// Builds the canonical HMAC-signed HTTPS guest ordering URL:
  /// - Custom Cloudflare menu (`menuUrlMode == 'custom_cloudflare'`):
  ///   `https://<custom-domain>/?r=<slug>&t=<tableCode>&sig=<hmac>`
  /// - Platform default:
  ///   `https://order.<domain>/r/<slug>/t/<tableCode>?sig=<hmac>`.
  static String buildSignedOrderUrl({
    required TableModel table,
    required RestaurantConfig config,
  }) {
    final rawCustomUrl = config.customMenuUrl?.trim() ?? '';
    final normalizedCustom = rawCustomUrl.replaceAll(RegExp(r'/+$'), '');
    final useCustomCloudflare =
        config.menuUrlMode == 'custom_cloudflare' &&
        normalizedCustom.isNotEmpty &&
        PgValidators.isValidCloudBaseUrl(normalizedCustom);

    final serverUrl = table.qrUrl?.trim() ?? '';
    if (serverUrl.isNotEmpty && PgValidators.isValidCloudBaseUrl(serverUrl)) {
      if (!useCustomCloudflare || serverUrl.startsWith(normalizedCustom)) {
        return serverUrl;
      }
    }

    final slug = config.slug.trim().isNotEmpty ? config.slug.trim() : 'menu';
    final seg = table.code.trim().isNotEmpty ? table.code.trim() : table.id;
    final cleanSig = (table.qrSig?.trim().isNotEmpty ?? false)
        ? table.qrSig!.trim()
        : (config.qrSigningSecret.trim().isNotEmpty
              ? SecurityUtils.signTableQr(
                  secret: config.qrSigningSecret,
                  tableId: table.id,
                  keyVersion: config.qrKeyVersion,
                )
              : '');

    if (useCustomCloudflare) {
      final parsed = Uri.parse(normalizedCustom);
      final normalizedUri = parsed.path.isEmpty
          ? parsed.replace(path: '/')
          : parsed;
      return normalizedUri
          .replace(
            queryParameters: <String, String>{
              'r': slug,
              't': seg,
              if (config.requireSignedQrUrls && cleanSig.isNotEmpty)
                'sig': cleanSig,
            },
          )
          .toString();
    }

    final rawBase = config.publicOrderBaseUrl.trim().isNotEmpty
        ? config.publicOrderBaseUrl.trim()
        : 'https://order.plategrid.in';
    final safeBase = PgValidators.isValidCloudBaseUrl(rawBase)
        ? rawBase.replaceAll(RegExp(r'/+$'), '')
        : 'https://order.plategrid.in';
    final base =
        '$safeBase/r/${Uri.encodeComponent(slug)}/t/${Uri.encodeComponent(seg)}';
    if (config.requireSignedQrUrls && cleanSig.isNotEmpty) {
      return '$base?sig=${Uri.encodeQueryComponent(cleanSig)}';
    }
    return base;
  }

  /// Builds the safe customer-facing footer caption for printed tents & previews,
  /// stripping the HMAC `?sig=` token from human-readable paper text.
  static String buildPrintedCaption({
    required TableModel table,
    required String orderUrl,
    bool? showUrlOnTent,
  }) {
    if (showUrlOnTent == false) {
      return 'Scan with phone camera | Table ${table.code}';
    }
    final uri = Uri.tryParse(orderUrl);
    if (showUrlOnTent == true && uri != null && uri.host.isNotEmpty) {
      return '${uri.host}/?table=${table.code}';
    }
    if (uri != null && uri.query.isNotEmpty) {
      return '${uri.replace(query: '')} • Works on 4G/5G';
    }
    return '$orderUrl • Works on 4G/5G';
  }

  /// Validates that [bytes] represent a genuine PNG or JPEG image within [maxLogoBytes].
  static bool isValidPngOrJpeg(Uint8List bytes) {
    if (bytes.length < 8 || bytes.length > maxLogoBytes) return false;
    final isPng =
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    if (isPng) return true;
    final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    return isJpeg;
  }

  static String buildOrderUrl({
    required String publicOrderBaseUrl,
    required String slug,
    required String tableSegment,
    String? signature,
  }) {
    final rawBase = publicOrderBaseUrl.trim();
    final safeBase = PgValidators.isValidCloudBaseUrl(rawBase)
        ? rawBase.replaceAll(RegExp(r'/+$'), '')
        : 'https://order.plategrid.in';
    final cleanSlug = Uri.encodeComponent(
      slug.trim().isEmpty ? 'menu' : slug.trim(),
    );
    final cleanTable = Uri.encodeComponent(tableSegment.trim());
    final cleanSig = signature?.trim();
    final base = '$safeBase/r/$cleanSlug/t/$cleanTable';
    if (cleanSig != null && cleanSig.isNotEmpty) {
      return '$base?sig=${Uri.encodeQueryComponent(cleanSig)}';
    }
    return base;
  }
  /// Decodes a base64 logo image safely and verifies PNG/JPEG magic bytes & size cap.
  static Uint8List? decodeLogoBytes(String? rawBase64) {
    if (rawBase64 == null || rawBase64.trim().isEmpty) return null;
    try {
      var payload = rawBase64.trim();
      final commaIdx = payload.indexOf(',');
      if (payload.startsWith('data:') && commaIdx >= 0) {
        payload = payload.substring(commaIdx + 1);
      }
      if (payload.length > ((maxLogoBytes * 4) ~/ 3) + 16) return null;
      final bytes = base64Decode(payload);
      if (!isValidPngOrJpeg(bytes)) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static pw.MemoryImage? _safeMemoryImage(Uint8List? bytes) {
    if (bytes == null || !isValidPngOrJpeg(bytes)) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  /// Sanitizes text for built-in PDF Helvetica/Courier (Latin-1 safe, zero network font fetch).
  static String sanitizePdfText(String input) {
    return input
        .replaceAll('\u00B7', ' | ')
        .replaceAll('\u2022', ' - ')
        .replaceAll('\u2014', '-')
        .replaceAll('\u2013', '-')
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201C', '"')
        .replaceAll('\u201D', '"')
        .replaceAll('\u20B9', 'Rs. ')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Generates an A4 printable PDF for a single table matching [designConfig].
  static Future<Uint8List> buildSingleTablePdf({
    required QrTentPrintItem item,
    required RestaurantConfig config,
    QrCardDesignConfig designConfig = const QrCardDesignConfig(),
  }) async {
    return buildAllTablesPdf(
      items: [item],
      config: config,
      designConfig: designConfig,
      tentsPerPage: designConfig.format == QrPrintFormat.a4Standee ? 1 : 2,
    );
  }

  /// Generates a multi-table A4 PDF sheet (`tentsPerPage` = `1`, `2`, `4`, or `6`).
  ///
  /// When [designConfig] specifies [QrPrintFormat.a4Standee], outputs 1 full-page
  /// standee per table; [QrPrintFormat.tableTent] outputs 2 per page; and
  /// [QrPrintFormat.sticker] outputs 6 square stickers per page.
  static Future<Uint8List> buildAllTablesPdf({
    required List<QrTentPrintItem> items,
    required RestaurantConfig config,
    int tentsPerPage = 4,
    QrCardDesignConfig? designConfig,
  }) async {
    final int safePerPage;
    if (designConfig != null) {
      switch (designConfig.format) {
        case QrPrintFormat.a4Standee:
          safePerPage = 1;
        case QrPrintFormat.tableTent:
          safePerPage = 2;
        case QrPrintFormat.sticker:
          safePerPage = 6;
      }
    } else {
      safePerPage = tentsPerPage == 2 ? 2 : 4;
    }
    final doc = pw.Document(
      title: 'Dawatos Table QR Sheet (${items.length} tables)',
      author: sanitizePdfText(config.name),
      creator: 'Dawatos',
    );

    final cafeName = sanitizePdfText(config.name);

    if (items.isEmpty) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Center(
            child: pw.Text('No tables selected for QR export.'),
          ),
        ),
      );
      return doc.save();
    }

    for (var start = 0; start < items.length; start += safePerPage) {
      final chunk = items.sublist(
        start,
        (start + safePerPage) > items.length ? items.length : start + safePerPage,
      );

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(20),
          build: (_) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      '$cafeName - LIVE WEB MENU QR SHEET',
                      style: pw.TextStyle(
                        font: pw.Font.helveticaBold(),
                        fontSize: 9,
                        color: _pdfObsidian,
                      ),
                    ),
                    pw.Text(
                      'CUT ALONG DASHED LINES  |  PAGE ${(start ~/ safePerPage) + 1}',
                      style: pw.TextStyle(
                        font: pw.Font.courier(),
                        fontSize: 7.5,
                        color: _pdfMuted,
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 10),
                if (safePerPage == 2)
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        for (var i = 0; i < 2; i++) ...[
                          pw.Expanded(
                            child: i < chunk.length
                                ? _buildCutCard(
                                    item: chunk[i],
                                    cafeName: cafeName,
                                    qrSize: 168,
                                    compact: false,
                                  )
                                : pw.SizedBox(),
                          ),
                          if (i == 0) pw.SizedBox(height: 14),
                        ],
                      ],
                    ),
                  )
                else
                  pw.Expanded(
                    child: pw.Column(
                      children: [
                        pw.Expanded(
                          child: pw.Row(
                            children: [
                              pw.Expanded(
                                child: chunk.isNotEmpty
                                    ? _buildCutCard(
                                        item: chunk[0],
                                        cafeName: cafeName,
                                        qrSize: 132,
                                        compact: true,
                                      )
                                    : pw.SizedBox(),
                              ),
                              pw.SizedBox(width: 12),
                              pw.Expanded(
                                child: chunk.length > 1
                                    ? _buildCutCard(
                                        item: chunk[1],
                                        cafeName: cafeName,
                                        qrSize: 132,
                                        compact: true,
                                      )
                                    : pw.SizedBox(),
                              ),
                            ],
                          ),
                        ),
                        pw.SizedBox(height: 12),
                        pw.Expanded(
                          child: pw.Row(
                            children: [
                              pw.Expanded(
                                child: chunk.length > 2
                                    ? _buildCutCard(
                                        item: chunk[2],
                                        cafeName: cafeName,
                                        qrSize: 132,
                                        compact: true,
                                      )
                                    : pw.SizedBox(),
                              ),
                              pw.SizedBox(width: 12),
                              pw.Expanded(
                                child: chunk.length > 3
                                    ? _buildCutCard(
                                        item: chunk[3],
                                        cafeName: cafeName,
                                        qrSize: 132,
                                        compact: true,
                                      )
                                    : pw.SizedBox(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      );
    }

    return doc.save();
  }

  static pw.Widget _buildCutCard({
    required QrTentPrintItem item,
    required String cafeName,
    required double qrSize,
    required bool compact,
  }) {
    final accent = _toPdfColor(item.effectiveColorHex);
    final logoBytes = decodeLogoBytes(item.effectiveLogoBase64);
    final logoImage = _safeMemoryImage(logoBytes);

    return pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(
          color: _pdfMuted,
          width: 0.9,
          style: pw.BorderStyle.dashed,
        ),
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: _buildTentFace(
        item: item,
        cafeName: cafeName,
        accent: accent,
        logoImage: logoImage,
        qrSize: qrSize,
        compact: compact,
      ),
    );
  }

  static pw.Widget _buildTentFace({
    required QrTentPrintItem item,
    required String cafeName,
    required PdfColor accent,
    required pw.MemoryImage? logoImage,
    required double qrSize,
    required bool compact,
  }) {
    final tableCode = sanitizePdfText(item.table.code);
    final tableZone = sanitizePdfText(item.table.zone);
    final headline = sanitizePdfText(item.effectiveHeadline);
    final footerNote = sanitizePdfText(item.effectiveFooterNote);
    final footerCaption = sanitizePdfText(item.effectivePrintedCaption);

    final logoBoxSize = qrSize * 0.24;

    return pw.Container(
      color: _pdfWhite,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(height: compact ? 6 : 8, color: accent),
          pw.Expanded(
            child: pw.Padding(
              padding: pw.EdgeInsets.symmetric(
                horizontal: compact ? 14 : 22,
                vertical: compact ? 10 : 14,
              ),
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Column(
                    children: [
                      if (item.showCafeName && cafeName.isNotEmpty) ...[
                        pw.Text(
                          cafeName.toUpperCase(),
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(
                            font: pw.Font.helveticaBold(),
                            fontSize: compact ? 9 : 11,
                            letterSpacing: 1.2,
                            color: accent,
                          ),
                        ),
                        pw.SizedBox(height: compact ? 4 : 6),
                      ],
                      pw.Container(
                        padding: pw.EdgeInsets.symmetric(
                          horizontal: compact ? 10 : 14,
                          vertical: compact ? 3 : 5,
                        ),
                        decoration: pw.BoxDecoration(
                          color: _pdfObsidian,
                          borderRadius: pw.BorderRadius.circular(99),
                        ),
                        child: pw.Text(
                          '$tableCode  |  $tableZone',
                          style: pw.TextStyle(
                            font: pw.Font.courierBold(),
                            fontSize: compact ? 8.5 : 10,
                            color: _pdfWhite,
                          ),
                        ),
                      ),
                      pw.SizedBox(height: compact ? 6 : 8),
                      pw.Text(
                        headline,
                        textAlign: pw.TextAlign.center,
                        maxLines: 2,
                        style: pw.TextStyle(
                          font: pw.Font.helveticaBold(),
                          fontSize: compact ? 12 : 16,
                          color: _pdfObsidian,
                        ),
                      ),
                    ],
                  ),
                  pw.Container(
                    padding: pw.EdgeInsets.all(compact ? 8 : 10),
                    decoration: pw.BoxDecoration(
                      color: _pdfWhite,
                      borderRadius: pw.BorderRadius.circular(10),
                      border: pw.Border.all(color: _pdfBorder, width: 1),
                    ),
                    child: pw.Stack(
                      alignment: pw.Alignment.center,
                      children: [
                        pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(
                            errorCorrectLevel: pw.BarcodeQRCorrectionLevel.high,
                          ),
                          data: item.orderUrl,
                          width: qrSize,
                          height: qrSize,
                          color: accent,
                          backgroundColor: _pdfWhite,
                          drawText: false,
                        ),
                        if (logoImage != null)
                          pw.Container(
                            width: logoBoxSize,
                            height: logoBoxSize,
                            padding: const pw.EdgeInsets.all(3),
                            decoration: pw.BoxDecoration(
                              color: _pdfWhite,
                              borderRadius: pw.BorderRadius.circular(6),
                              border: pw.Border.all(color: _pdfBorder, width: 0.7),
                            ),
                            child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                          ),
                      ],
                    ),
                  ),
                  // Cloud scan caption (no Wi-Fi required; works over mobile 4G/5G)
                  pw.Column(
                    children: [
                      pw.Text(
                        footerCaption,
                        textAlign: pw.TextAlign.center,
                        maxLines: 2,
                        style: pw.TextStyle(
                          font: pw.Font.courier(),
                          fontSize: compact ? 6.5 : 8,
                          color: _pdfSlate,
                        ),
                      ),
                      pw.SizedBox(height: compact ? 4 : 6),
                      pw.Container(
                        width: double.infinity,
                        padding: pw.EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: compact ? 4 : 5,
                        ),
                        decoration: pw.BoxDecoration(
                          color: _pdfIvory,
                          borderRadius: pw.BorderRadius.circular(6),
                          border: pw.Border.all(color: _pdfBorder, width: 0.8),
                        ),
                        child: pw.Text(
                          footerNote.isNotEmpty
                              ? footerNote
                              : 'Instant Cloud Menu · Works on 4G/5G · Ask Waiter for Table PIN',
                          textAlign: pw.TextAlign.center,
                          maxLines: 1,
                          style: pw.TextStyle(
                            font: pw.Font.courierBold(),
                            fontSize: compact ? 6.5 : 7.5,
                            color: _pdfObsidian,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static PdfColor _toPdfColor(String hex) {
    final cleaned = hex.replaceAll('#', '').trim();
    final value = int.tryParse(cleaned, radix: 16);
    if (value == null) return _pdfObsidian;
    final argb = cleaned.length == 6 ? (0xFF000000 | value) : value;
    return PdfColor.fromInt(argb);
  }

  static Future<bool> printPdf(
    Uint8List pdfBytes, {
    required String jobName,
  }) {
    return Printing.layoutPdf(
      name: jobName,
      onLayout: (_) async => pdfBytes,
    );
  }

  static Future<Uri?> savePdf(
    Uint8List pdfBytes, {
    required String fileName,
  }) {
    return FilePicker.saveFile(
      fileName: fileName,
      bytes: pdfBytes,
      mimeType: 'application/pdf',
      dialogTitle: 'Save Table QR PDF',
    );
  }

  static Future<bool> sharePdf(
    Uint8List pdfBytes, {
    required String fileName,
  }) {
    return Printing.sharePdf(bytes: pdfBytes, filename: fileName);
  }
}
