import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../lan_server/lan_utils.dart';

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

/// Resolves a hex string to one of [kQrBrandSwatches] (falling back to Obsidian).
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
    this.wifiNote,
    this.accentColorHex,
    this.logoBase64,
    this.showCafeName = true,
    this.maskUrlOnTent = true,
    this.displayUrlLabel,
  });

  final TableModel table;
  final String orderUrl;
  final String? headline;
  final String? wifiNote;
  final String? accentColorHex;
  final String? logoBase64;
  final bool showCafeName;
  final bool maskUrlOnTent;
  final String? displayUrlLabel;

  String get effectiveHeadline {
    final value = (headline ?? table.qrHeadline).trim();
    return value.isEmpty ? 'Scan to Browse & Order' : value;
  }

  String get effectiveWifiNote => (wifiNote ?? table.qrWifiNote).trim();

  String get effectiveColorHex =>
      resolveQrSwatch(accentColorHex ?? table.qrAccentColorHex).hex;

  String? get effectiveLogoBase64 {
    final raw = logoBase64 ?? table.customLogoBase64;
    if (raw == null || raw.trim().isEmpty) return null;
    return raw.trim();
  }

  /// Customer-facing footer caption printed beneath the QR code (masks raw LAN IP & signature by default).
  String get effectivePrintedCaption {
    final custom = displayUrlLabel?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    if (maskUrlOnTent) {
      return 'Scan with phone camera on Cafe Wi-Fi | Table ${table.code}';
    }
    final uri = Uri.tryParse(orderUrl);
    if (uri != null && uri.query.isNotEmpty) {
      // Never print HMAC signature query parameters on paper tents.
      return uri.replace(query: '').toString();
    }
    return orderUrl;
  }
}

/// Offline A4 PDF generator and print/share helper for custom PlateGrid QR Table Tents.
abstract final class QrPdfService {
  /// Maximum accepted decoded logo image size (2 MB).
  static const int maxLogoBytes = 2 * 1024 * 1024;

  static const PdfColor _pdfObsidian = PdfColor.fromInt(0xFF14171F);
  static const PdfColor _pdfSlate = PdfColor.fromInt(0xFF475569);
  static const PdfColor _pdfMuted = PdfColor.fromInt(0xFF64748B);
  static const PdfColor _pdfIvory = PdfColor.fromInt(0xFFF7F5F0);
  static const PdfColor _pdfBorder = PdfColor.fromInt(0xFFE5E7EB);
  static const PdfColor _pdfWhite = PdfColor.fromInt(0xFFFFFFFF);

  /// Returns `true` if [host] is a safe private RFC1918 IPv4, loopback, or `.local` hostname.
  static bool isAllowedQrHost(String host) => PgValidators.isAllowedLanHost(host);

  /// Builds the canonical HMAC-signed customer ordering URL via [LanNetworkUtils].
  static String buildSignedOrderUrl({
    required String host,
    required int port,
    required TableModel table,
    required RestaurantConfig config,
  }) {
    return LanNetworkUtils.buildSignedTableOrderUrl(
      host: host,
      port: port,
      table: table,
      config: config,
    );
  }

  /// Builds the safe customer-facing footer caption for printed tents & previews.
  ///
  /// Uses a configured `.local` alias (without `?sig=`) when available, masks raw
  /// internal LAN IPs behind a clean Wi-Fi prompt when [maskRawIp] is `true`,
  /// and never prints HMAC query signatures on paper.
  static String buildPrintedCaption({
    required TableModel table,
    required String orderUrl,
    required RestaurantConfig config,
    required bool maskRawIp,
  }) {
    final alias = config.hostAlias.trim();
    if (alias.isNotEmpty && PgValidators.isValidLocalHostname(alias)) {
      final uri = Uri.tryParse(orderUrl);
      final port = (uri != null && uri.hasPort) ? uri.port : config.lanPort;
      final seg = table.code.trim().isNotEmpty ? table.code.trim() : table.id;
      return 'http://$alias:$port/order/${Uri.encodeComponent(seg)}';
    }
    if (maskRawIp) {
      final ssid = config.wifiSsid.trim();
      if (ssid.isNotEmpty) {
        return 'Join Wi-Fi "$ssid" & scan QR | Table ${table.code}';
      }
      return 'Scan with phone camera on Cafe Wi-Fi | Table ${table.code}';
    }
    final uri = Uri.tryParse(orderUrl);
    if (uri != null && uri.query.isNotEmpty) {
      return uri.replace(query: '').toString();
    }
    return orderUrl;
  }

  /// Validates that [bytes] represent a genuine PNG or JPEG image within [maxLogoBytes].
  static bool isValidPngOrJpeg(Uint8List bytes) {
    if (bytes.length < 8 || bytes.length > maxLogoBytes) return false;
    // PNG magic: 89 50 4E 47 0D 0A 1A 0A
    final isPng = bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    if (isPng) return true;
    // JPEG SOI + marker: FF D8 FF
    final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    return isJpeg;
  }

  /// Builds the canonical customer ordering URL encoded in table QR codes.
  ///
  /// Restricts [hostIp] to private LAN IPv4, loopback, or `.local` aliases and
  /// optionally appends an HMAC table [signature] (`?sig=...`).
  static String buildOrderUrl({
    required String hostIp,
    required int port,
    required String tableSegment,
    String? signature,
  }) {
    var cleanHost = hostIp.trim();
    cleanHost = cleanHost.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    cleanHost = cleanHost.replaceAll(RegExp(r'/+$'), '');
    if (!isAllowedQrHost(cleanHost)) {
      cleanHost = '127.0.0.1';
    }
    final safePort = (port > 0 && port <= 65535) ? port : 8080;
    final cleanTable = Uri.encodeComponent(tableSegment.trim());
    final cleanSig = signature?.trim();
    final base = 'http://$cleanHost:$safePort/order/$cleanTable';
    if (cleanSig != null && cleanSig.isNotEmpty) {
      return '$base?sig=${Uri.encodeQueryComponent(cleanSig)}';
    }
    return base;
  }

  /// Auto-formats the default Wi-Fi helper string from [RestaurantConfig].
  static String defaultWifiNote(RestaurantConfig config) {
    final ssid = config.wifiSsid.trim();
    final pass = config.wifiPassword.trim();
    if (ssid.isEmpty) return '';
    if (pass.isEmpty) return 'Wi-Fi: $ssid';
    return 'Wi-Fi: $ssid | Pass: $pass';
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
      // Reject oversized base64 strings before decoding (~4/3 expansion + padding).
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

  /// Generates an A4 foldable table tent PDF for a single table with cut & fold guides.
  static Future<Uint8List> buildSingleTablePdf({
    required QrTentPrintItem item,
    required RestaurantConfig config,
  }) async {
    final doc = pw.Document(
      title: 'PlateGrid QR Tent - ${item.table.code}',
      author: sanitizePdfText(config.name),
      creator: 'PlateGrid Local',
    );

    final cafeName = sanitizePdfText(config.name);
    final accentPdf = _toPdfColor(item.effectiveColorHex);
    final logoBytes = decodeLogoBytes(item.effectiveLogoBase64);
    final logoImage = _safeMemoryImage(logoBytes);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                'CUT ALONG OUTER DASHED LINE  |  FOLD AT CENTER LINE',
                style: pw.TextStyle(
                  font: pw.Font.courierBold(),
                  fontSize: 8.5,
                  color: _pdfSlate,
                ),
              ),
              pw.SizedBox(height: 14),
              pw.Expanded(
                child: pw.Container(
                  width: 390,
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(
                      color: _pdfMuted,
                      width: 1,
                      style: pw.BorderStyle.dashed,
                    ),
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.Column(
                    children: [
                      // Inverted back face so both sides sit upright when folded
                      pw.Expanded(
                        child: pw.Transform.rotate(
                          angle: math.pi,
                          child: _buildTentFace(
                            item: item,
                            cafeName: cafeName,
                            accent: accentPdf,
                            logoImage: logoImage,
                            qrSize: 165,
                            compact: false,
                          ),
                        ),
                      ),
                      // Center fold line
                      pw.Container(
                        width: double.infinity,
                        padding: const pw.EdgeInsets.symmetric(vertical: 4),
                        decoration: const pw.BoxDecoration(
                          border: pw.Border.symmetric(
                            horizontal: pw.BorderSide(
                              color: _pdfBorder,
                              width: 0.8,
                              style: pw.BorderStyle.dashed,
                            ),
                          ),
                        ),
                        child: pw.Center(
                          child: pw.Text(
                            '--- FOLD HERE ---',
                            style: pw.TextStyle(
                              font: pw.Font.courier(),
                              fontSize: 7.5,
                              color: _pdfMuted,
                            ),
                          ),
                        ),
                      ),
                      // Upright front face
                      pw.Expanded(
                        child: _buildTentFace(
                          item: item,
                          cafeName: cafeName,
                          accent: accentPdf,
                          logoImage: logoImage,
                          qrSize: 165,
                          compact: false,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                'Generated offline by PlateGrid Local  |  ${sanitizePdfText(item.table.code)} (${sanitizePdfText(item.table.zone)})',
                style: pw.TextStyle(
                  font: pw.Font.helvetica(),
                  fontSize: 8,
                  color: _pdfMuted,
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// Generates a multi-table A4 PDF sheet (`tentsPerPage` = `2` or `4`).
  static Future<Uint8List> buildAllTablesPdf({
    required List<QrTentPrintItem> items,
    required RestaurantConfig config,
    int tentsPerPage = 4,
  }) async {
    final safePerPage = tentsPerPage == 2 ? 2 : 4;
    final doc = pw.Document(
      title: 'PlateGrid Table QR Sheet (${items.length} tables)',
      author: sanitizePdfText(config.name),
      creator: 'PlateGrid Local',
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
                      '$cafeName - TABLE QR SHEET',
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
    final wifi = sanitizePdfText(item.effectiveWifiNote);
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
                  // Header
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

                  // QR Code with white quiet zone and optional centered logo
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

                  // Caption + Wi-Fi footer (never leaks raw internal LAN IP when masked)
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
                      if (wifi.isNotEmpty) ...[
                        pw.SizedBox(height: compact ? 5 : 7),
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
                            wifi,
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

  /// Opens the native print preview dialog for [pdfBytes].
  static Future<bool> printPdf(
    Uint8List pdfBytes, {
    required String jobName,
  }) {
    return Printing.layoutPdf(
      name: jobName,
      onLayout: (_) async => pdfBytes,
    );
  }

  /// Saves [pdfBytes] via the platform file dialog.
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

  /// Shares [pdfBytes] using the native OS share sheet.
  static Future<bool> sharePdf(
    Uint8List pdfBytes, {
    required String fileName,
  }) {
    return Printing.sharePdf(bytes: pdfBytes, filename: fileName);
  }
}
