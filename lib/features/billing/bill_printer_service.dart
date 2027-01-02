import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/models/models.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/widgets.dart';

/// Offline PDF generator & thermal/A4 print service for PlateGrid Local.
///
/// Uses built-in PDF Helvetica & Courier fonts (zero network fetches) and
/// formats currency with `Rs. ` so no missing `₹` tofu glyphs can ever print.
abstract final class BillPrinterService {
  static bool _isInteractiveDialogOpen = false;
  static Future<void> _silentPrintQueue = Future<void>.value();

  /// Whether an interactive OS print dialog (`Printing.layoutPdf`) is currently open.
  static bool get isPrintDialogOpen => _isInteractiveDialogOpen;

  /// Formats a numeric amount safely for built-in PDF Type 1 fonts.
  static String pdfMoney(double amount) =>
      PgFormatters.inr(amount, symbol: 'Rs. ');

  /// Replaces or strips glyphs absent from built-in PDF Type 1 ASCII/WinAnsi
  /// fonts (such as `₹`, smart quotes, emojis, or non-Latin scripts) so offline
  /// thermal & A4 PDFs never fail or emit missing-glyph boxes.
  static String sanitizePdfText(String input) {
    final mapped = input
        .replaceAll('₹', 'Rs. ')
        .replaceAll('•', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('…', '...')
        .replaceAll('×', 'x')
        .replaceAll('™', 'TM')
        .replaceAll('©', '(c)')
        .replaceAll('®', '(R)')
        .replaceAll('\r', '')
        .replaceAll('\t', ' ');

    final buffer = StringBuffer();
    for (final rune in mapped.runes) {
      if (rune == 0x0A || (rune >= 0x20 && rune <= 0x7E)) {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  /// Sanitizes a bill number into a safe filename token (no path separators).
  static String sanitizePdfFilename(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
        .replaceAll(RegExp(r'^[\._-]+'), '');
    return cleaned.isEmpty ? 'plategrid_bill' : cleaned;
  }

  /// Generates offline PDF bytes for `58mm`, `80mm`, or `A4` invoices.
  static Future<Uint8List> buildReceiptPdf(
    BillModel bill,
    RestaurantConfig config, {
    PrinterPaperSize? paperSize,
    bool isInterim = false,
  }) async {
    final size = paperSize ?? config.printerPaperSize;
    final safeBillNo = sanitizePdfText(bill.billNumber);
    final doc = pw.Document(
      title: isInterim ? 'Interim Bill $safeBillNo' : 'Bill $safeBillNo',
      author: sanitizePdfText(config.name),
      creator: 'Dawat OS',
    );

    final baseTheme = pw.ThemeData.withFont(
      base: pw.Font.helvetica(),
      bold: pw.Font.helveticaBold(),
      italic: pw.Font.helveticaOblique(),
      boldItalic: pw.Font.helveticaBoldOblique(),
    );

    switch (size) {
      case PrinterPaperSize.mm58:
        doc.addPage(
          pw.Page(
            theme: baseTheme,
            pageFormat: PdfPageFormat(
              58 * PdfPageFormat.mm,
              _estimateThermalHeight(
                bill,
                config,
                is58mm: true,
                isInterim: isInterim,
              ),
              marginAll: 3 * PdfPageFormat.mm,
            ),
            build: (_) => _buildThermalReceipt(
              bill,
              config,
              is58mm: true,
              isInterim: isInterim,
            ),
          ),
        );
      case PrinterPaperSize.mm80:
        doc.addPage(
          pw.Page(
            theme: baseTheme,
            pageFormat: PdfPageFormat(
              80 * PdfPageFormat.mm,
              _estimateThermalHeight(
                bill,
                config,
                is58mm: false,
                isInterim: isInterim,
              ),
              marginAll: 4 * PdfPageFormat.mm,
            ),
            build: (_) => _buildThermalReceipt(
              bill,
              config,
              is58mm: false,
              isInterim: isInterim,
            ),
          ),
        );
      case PrinterPaperSize.a4:
        doc.addPage(
          pw.MultiPage(
            theme: baseTheme,
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(14 * PdfPageFormat.mm),
            build: (_) => _buildA4Invoice(bill, config, isInterim: isInterim),
          ),
        );
    }

    return doc.save();
  }

  /// Decodes a safe PDF image from `config.logoBase64` when logo printing is enabled.
  static pw.MemoryImage? _tryDecodeLogo(RestaurantConfig config) {
    if (!config.printLogoOnReceipt) return null;
    final raw = config.logoBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final clean = raw.contains(',') ? raw.split(',').last : raw;
      final bytes = base64Decode(clean);
      if (bytes.isEmpty) return null;
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  /// Resolves an OS-connected printer by exact or case-insensitive name.
  static Future<Printer?> findConnectedPrinter(String preferredName) async {
    final target = preferredName.trim().toLowerCase();
    if (target.isEmpty) return null;
    try {
      final printers = await Printing.listPrinters();
      for (final p in printers) {
        if (p.name.trim().toLowerCase() == target) return p;
      }
      for (final p in printers) {
        if (p.name.trim().toLowerCase().contains(target)) return p;
      }
    } catch (_) {
      // Platform does not expose direct printer enumeration.
    }
    return null;
  }

  /// Sends the formatted invoice PDF to the assigned Counter/Bill printer
  /// (silently when [RestaurantConfig.directSilentPrint] is enabled & matched)
  /// or opens the native OS print dialog.
  ///
  /// When [isAutoPrint] is `true` (background WebSocket auto-print), this NEVER
  /// opens modal OS print dialog popups if no silent thermal printer is
  /// configured/connected — preventing Windows print popup storms and crashes.
  static Future<bool> printBill(
    BillModel bill,
    RestaurantConfig config, {
    PrinterPaperSize? paperSize,
    bool isInterim = false,
    String? overridePrinterName,
    bool isAutoPrint = false,
  }) async {
    final effectiveSize = paperSize ?? config.printerPaperSize;
    final safeName = sanitizePdfFilename(bill.billNumber);
    final copies = config.billPrintCopies.clamp(1, 5);
    final targetName =
        (overridePrinterName ?? config.preferredPrinterName).trim();

    if (config.directSilentPrint && targetName.isNotEmpty) {
      final matched = await findConnectedPrinter(targetName);
      if (matched != null) {
        return _enqueueSilentPrint(() async {
          var allOk = true;
          for (var i = 0; i < copies; i++) {
            final ok = await Printing.directPrintPdf(
              printer: matched,
              name: '${safeName}_${effectiveSize.wireValue}.pdf',
              onLayout: (_) => buildReceiptPdf(
                bill,
                config,
                paperSize: effectiveSize,
                isInterim: isInterim,
              ),
            );
            if (!ok) allOk = false;
          }
          return allOk;
        });
      }
    }

    // Never pop up blocking OS print dialogs from unattended background auto-print.
    if (isAutoPrint) {
      return false;
    }

    return _runInteractivePrintDialog(
      () => Printing.layoutPdf(
        name: '${safeName}_${effectiveSize.wireValue}.pdf',
        onLayout: (_) => buildReceiptPdf(
          bill,
          config,
          paperSize: effectiveSize,
          isInterim: isInterim,
        ),
      ),
    );
  }

  static Future<bool> _enqueueSilentPrint(Future<bool> Function() job) {
    final prev = _silentPrintQueue;
    var result = false;
    final next = prev.then((_) async {
      try {
        result = await job();
      } catch (_) {
        result = false;
      }
    });
    _silentPrintQueue = next;
    return next.then((_) => result);
  }

  static Future<bool> _runInteractivePrintDialog(
    Future<bool> Function() showDialog,
  ) async {
    if (_isInteractiveDialogOpen) {
      return false;
    }
    _isInteractiveDialogOpen = true;
    try {
      return await showDialog();
    } catch (_) {
      return false;
    } finally {
      _isInteractiveDialogOpen = false;
    }
  }

  /// Shares or saves the generated invoice PDF through the platform sheet.
  static Future<bool> shareBillPdf(
    BillModel bill,
    RestaurantConfig config, {
    PrinterPaperSize? paperSize,
    bool isInterim = false,
  }) async {
    final effectiveSize = paperSize ?? config.printerPaperSize;
    final safeName = sanitizePdfFilename(bill.billNumber);
    final bytes = await buildReceiptPdf(
      bill,
      config,
      paperSize: effectiveSize,
      isInterim: isInterim,
    );
    return Printing.sharePdf(
      bytes: bytes,
      filename: '${safeName}_${effectiveSize.wireValue}.pdf',
    );
  }

  /// Generates offline thermal PDF bytes for one or more Kitchen Order Tickets.
  static Future<Uint8List> buildKotPdf({
    required List<KotOrder> kots,
    required TableModel table,
    required RestaurantConfig config,
    String stationLabel = 'KITCHEN',
  }) async {
    final doc = pw.Document(
      title: 'KOT ${table.code}',
      author: sanitizePdfText(config.name),
      creator: 'Dawat OS',
    );
    final mono = pw.Font.courier();
    final monoBold = pw.Font.courierBold();
    final is58 = config.printerPaperSize == PrinterPaperSize.mm58;
    final widthMm = is58 ? 58.0 : 80.0;
    final scaleDelta = switch (config.receiptFontSize) {
      ReceiptFontSize.small => -0.6,
      ReceiptFontSize.medium => 0.0,
      ReceiptFontSize.large => 0.9,
    };
    final bodyStyle = pw.TextStyle(
      font: mono,
      fontSize: (is58 ? 7.4 : 8.6) + scaleDelta,
    );
    final boldStyle = pw.TextStyle(
      font: monoBold,
      fontSize: (is58 ? 7.8 : 9.0) + scaleDelta,
    );
    final smallStyle = pw.TextStyle(
      font: mono,
      fontSize: (is58 ? 6.4 : 7.4) + scaleDelta * 0.6,
    );

    var estMm = 74.0 + (kots.length * 16.0);
    for (final k in kots) {
      estMm += k.items.where((i) => !i.isVoided).length * 9.5;
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(
          widthMm * PdfPageFormat.mm,
          (estMm < 90 ? 90 : estMm) * PdfPageFormat.mm,
          marginAll: 3.5 * PdfPageFormat.mm,
        ),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.Text(
              '${sanitizePdfText(stationLabel.toUpperCase())} ORDER TICKET',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: monoBold, fontSize: is58 ? 9.5 : 11.5),
            ),
            if (config.name.trim().isNotEmpty)
              pw.Text(
                sanitizePdfText(config.name),
                textAlign: pw.TextAlign.center,
                style: smallStyle,
              ),
            pw.SizedBox(height: 2),
            pw.Text(
              'TABLE ${sanitizePdfText(table.code)} (${sanitizePdfText(table.zone)})',
              textAlign: pw.TextAlign.center,
              style: boldStyle,
            ),
            pw.SizedBox(height: 4),
            _styleRule(config.receiptDividerStyle),
            for (final kot in kots) ...[
              pw.SizedBox(height: 4),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(sanitizePdfText(kot.kotNumber), style: boldStyle),
                  pw.Text(
                    sanitizePdfText(PgFormatters.time(kot.createdAt)),
                    style: smallStyle,
                  ),
                ],
              ),
              pw.Text(
                'Staff: ${sanitizePdfText(kot.createdByName)}',
                style: smallStyle,
              ),
              pw.SizedBox(height: 3),
              for (final item in kot.items.where((i) => !i.isVoided)) ...[
                pw.Text(
                  '${item.qty}x ${sanitizePdfText(item.name)}',
                  style: boldStyle,
                ),
                if (item.variantName != null && item.variantName!.isNotEmpty)
                  pw.Text(
                    '   Variant: ${sanitizePdfText(item.variantName!)}',
                    style: smallStyle,
                  ),
                if (item.notes.trim().isNotEmpty)
                  pw.Text(
                    '   Note: ${sanitizePdfText(item.notes)}',
                    style: bodyStyle,
                  ),
              ],
              if (kot.notes.trim().isNotEmpty)
                pw.Text(
                  'Ticket Note: ${sanitizePdfText(kot.notes)}',
                  style: smallStyle,
                ),
              pw.SizedBox(height: 4),
              _styleRule(config.receiptDividerStyle),
            ],
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// Sends a thermal KOT ticket PDF directly to the assigned Kitchen / Station
  /// printer when configured & connected, otherwise opens the OS print dialog.
  ///
  /// When [isAutoPrint] is `true` (background WebSocket auto-print), this NEVER
  /// opens modal OS print dialogs when no silent thermal printer is available.
  static Future<bool> printKotTickets({
    required List<KotOrder> kots,
    required TableModel table,
    required RestaurantConfig config,
    String stationKey = 'kitchen',
    String? overridePrinterName,
    bool isAutoPrint = false,
  }) async {
    final safeName = sanitizePdfFilename('KOT_${table.code}');
    final stationLabel = switch (stationKey.trim().toLowerCase()) {
      'bar' => 'BAR',
      'dessert' => 'DESSERT / BAKERY',
      'counter' => 'COUNTER',
      _ => 'KITCHEN',
    };
    final targetName =
        (overridePrinterName ?? config.resolvedPrinterForStation(stationKey))
            .trim();
    final copies = config.kotPrintCopies.clamp(1, 5);

    if ((config.autoRouteKotToKitchen || config.directSilentPrint) &&
        targetName.isNotEmpty) {
      final matched = await findConnectedPrinter(targetName);
      if (matched != null) {
        return _enqueueSilentPrint(() async {
          var allOk = true;
          for (var i = 0; i < copies; i++) {
            final ok = await Printing.directPrintPdf(
              printer: matched,
              name: '$safeName.pdf',
              onLayout: (_) => buildKotPdf(
                kots: kots,
                table: table,
                config: config,
                stationLabel: stationLabel,
              ),
            );
            if (!ok) allOk = false;
          }
          return allOk;
        });
      }
    }

    if (isAutoPrint) {
      return false;
    }

    return _runInteractivePrintDialog(
      () => Printing.layoutPdf(
        name: '$safeName.pdf',
        onLayout: (_) => buildKotPdf(
          kots: kots,
          table: table,
          config: config,
          stationLabel: stationLabel,
        ),
      ),
    );
  }

  static int _wrappedLineCount(String text, int charsPerLine) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    var lines = 0;
    for (final part in trimmed.split('\n')) {
      lines += (part.length / charsPerLine).ceil().clamp(1, 20);
    }
    return lines;
  }

  static double _estimateThermalHeight(
    BillModel bill,
    RestaurantConfig config, {
    required bool is58mm,
    required bool isInterim,
  }) {
    final lineHeight = is58mm ? 4.4 : 4.2;
    final charsPerLine = is58mm ? 24 : 34;
    var estimatedMm = 114.0;
    if (config.printLogoOnReceipt && config.hasLogo) estimatedMm += 18.0;
    estimatedMm += _wrappedLineCount(config.name, is58mm ? 16 : 22) * 5.0;
    estimatedMm +=
        _wrappedLineCount(config.receiptHeaderText, charsPerLine) * lineHeight;
    estimatedMm += _wrappedLineCount(config.address, charsPerLine) * lineHeight;
    if (config.fssaiNumber.trim().isNotEmpty) estimatedMm += 5.0;
    estimatedMm +=
        _wrappedLineCount(config.receiptPromoText, charsPerLine) * lineHeight;
    estimatedMm +=
        _wrappedLineCount(config.billFooterNote, charsPerLine) * lineHeight;
    if (config.printQrOnReceipt) estimatedMm += 36.0;
    if (isInterim) estimatedMm += 12.0;
    if (bill.isVoided) {
      estimatedMm += 18.0 +
          _wrappedLineCount(bill.voidReason, charsPerLine) * lineHeight;
    }
    if (bill.customerName.trim().isNotEmpty) estimatedMm += 6.0;
    if (bill.customerPhone.trim().isNotEmpty) estimatedMm += 6.0;
    if (bill.notes.trim().isNotEmpty) {
      estimatedMm +=
          6.0 + _wrappedLineCount(bill.notes, charsPerLine) * lineHeight;
    }
    if (bill.discountAmount > 0) estimatedMm += 8.0;
    if (bill.gstEnabled) {
      estimatedMm += 18.0;
      if (bill.discountAmount > 0) estimatedMm += 6.0;
    }
    if (bill.paymentMode == PaymentMode.split) estimatedMm += 18.0;
    if (bill.paymentMode == PaymentMode.cash) estimatedMm += 12.0;

    for (final item in bill.items) {
      if (item.isVoided) continue;
      // Item name + always-rendered `@ unitPrice (GST %)` sub-line + spacing.
      estimatedMm += (is58mm ? 11.5 : 9.5) +
          (_wrappedLineCount(item.name, is58mm ? 15 : 23) - 1) * lineHeight;
      if (item.variantName != null && item.variantName!.isNotEmpty) {
        estimatedMm +=
            _wrappedLineCount(item.variantName!, charsPerLine) * lineHeight;
      }
      if (item.addOns.isNotEmpty) {
        estimatedMm += item.addOns.length * (lineHeight * 1.15);
      }
      if (item.notes.trim().isNotEmpty) {
        estimatedMm +=
            _wrappedLineCount(item.notes, charsPerLine) * lineHeight;
      }
    }

    return (estimatedMm < 120 ? 120 : estimatedMm) * PdfPageFormat.mm;
  }

  static pw.Widget _buildThermalReceipt(
    BillModel bill,
    RestaurantConfig config, {
    required bool is58mm,
    required bool isInterim,
  }) {
    final isModern = config.receiptStyle == ReceiptPrintStyle.modern;
    final isCompact = config.receiptStyle == ReceiptPrintStyle.compact;
    final isDetailedGst = config.receiptStyle == ReceiptPrintStyle.detailedGst;
    final primaryFont = isModern ? pw.Font.helvetica() : pw.Font.courier();
    final primaryBold =
        isModern ? pw.Font.helveticaBold() : pw.Font.courierBold();
    final monoBold = pw.Font.courierBold();

    final sizeOffset = switch (config.receiptFontSize) {
      ReceiptFontSize.small => -0.6,
      ReceiptFontSize.medium => 0.0,
      ReceiptFontSize.large => 0.85,
    };
    final bodySize = (is58mm ? 6.6 : 7.8) + sizeOffset + (isCompact ? -0.3 : 0);
    final smallSize =
        (is58mm ? 5.8 : 6.8) + sizeOffset * 0.7 + (isCompact ? -0.25 : 0);
    final titleSize =
        (is58mm ? 9.5 : 11.5) + sizeOffset + (isModern ? 0.8 : 0.0);

    final bodyStyle = pw.TextStyle(font: primaryFont, fontSize: bodySize);
    final boldStyle = pw.TextStyle(font: primaryBold, fontSize: bodySize);
    final smallStyle = pw.TextStyle(font: primaryFont, fontSize: smallSize);

    final activeItems = bill.items.where((i) => !i.isVoided).toList();
    final docTitle = isInterim
        ? 'INTERIM BILL (UNSETTLED)'
        : (bill.gstEnabled
              ? (isDetailedGst ? 'GST TAX INVOICE' : 'TAX INVOICE')
              : 'BILL OF SUPPLY');
    final logoImage = _tryDecodeLogo(config);
    final rule = _styleRule(config.receiptDividerStyle);
    final gap = isCompact ? 1.5 : 3.0;
    final qrPayload = config.printQrOnReceipt
        ? config.resolvedReceiptQrPayload(
            billAmount: bill.grandTotal,
            billNumber: bill.billNumber,
          )
        : '';

    return pw.Stack(
      children: [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            if (logoImage != null) ...[
              pw.Center(
                child: pw.Image(
                  logoImage,
                  width: is58mm ? 26 : 34,
                  height: is58mm ? 26 : 34,
                  fit: pw.BoxFit.contain,
                ),
              ),
              pw.SizedBox(height: 3),
            ],
            pw.Text(
              sanitizePdfText(config.name.toUpperCase()),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: primaryBold, fontSize: titleSize),
            ),
            if (config.receiptHeaderText.trim().isNotEmpty) ...[
              pw.SizedBox(height: 1.5),
              pw.Text(
                sanitizePdfText(config.receiptHeaderText.trim()),
                textAlign: pw.TextAlign.center,
                style: smallStyle,
              ),
            ],
            if (config.address.trim().isNotEmpty) ...[
              pw.SizedBox(height: 1.5),
              pw.Text(
                sanitizePdfText(config.address),
                textAlign: pw.TextAlign.center,
                style: smallStyle,
              ),
            ],
            if (config.phone.trim().isNotEmpty) ...[
              pw.SizedBox(height: 1),
              pw.Text(
                'Ph: ${sanitizePdfText(config.phone)}',
                textAlign: pw.TextAlign.center,
                style: smallStyle,
              ),
            ],
            if (bill.gstEnabled && config.gstin.trim().isNotEmpty) ...[
              pw.SizedBox(height: 1),
              pw.Text(
                'GSTIN: ${sanitizePdfText(config.gstin.toUpperCase())}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: primaryBold, fontSize: smallSize),
              ),
            ],
            if (config.fssaiNumber.trim().isNotEmpty) ...[
              pw.SizedBox(height: 1),
              pw.Text(
                'FSSAI: ${sanitizePdfText(config.fssaiNumber)}',
                textAlign: pw.TextAlign.center,
                style: smallStyle,
              ),
            ],
            pw.SizedBox(height: gap),
            rule,
            pw.SizedBox(height: gap * 0.8),
            pw.Text(
              docTitle,
              textAlign: pw.TextAlign.center,
              style: boldStyle,
            ),
            if (bill.isVoided) ...[
              pw.SizedBox(height: 3),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  vertical: 2,
                  horizontal: 4,
                ),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      '*** VOIDED BILL ***',
                      textAlign: pw.TextAlign.center,
                      style: boldStyle,
                    ),
                    if (bill.voidReason.trim().isNotEmpty)
                      pw.Text(
                        'Reason: ${sanitizePdfText(bill.voidReason)}',
                        textAlign: pw.TextAlign.center,
                        style: smallStyle,
                      ),
                  ],
                ),
              ),
            ],
            pw.SizedBox(height: gap * 0.8),
            _metaRow(
              'Bill #',
              sanitizePdfText(bill.billNumber),
              smallStyle,
              boldStyle,
            ),
            if (config.showOrderTimeOnBill)
              _metaRow(
                'Date',
                sanitizePdfText(PgFormatters.dateTime(bill.createdAt)),
                smallStyle,
                smallStyle,
              ),
            if (config.showTableAndStaffOnBill) ...[
              _metaRow(
                'Type',
                sanitizePdfText(
                  bill.tableCode != null && bill.tableCode!.isNotEmpty
                      ? '${bill.orderType.label} (${bill.tableCode})'
                      : bill.orderType.label,
                ),
                smallStyle,
                smallStyle,
              ),
              _metaRow(
                'Cashier',
                sanitizePdfText(bill.createdByName),
                smallStyle,
                smallStyle,
              ),
            ],
            if (bill.customerName.trim().isNotEmpty)
              _metaRow(
                'Customer',
                sanitizePdfText(bill.customerName),
                smallStyle,
                smallStyle,
              ),
            if (bill.customerPhone.trim().isNotEmpty)
              _metaRow(
                'Phone',
                sanitizePdfText(bill.customerPhone),
                smallStyle,
                smallStyle,
              ),
            pw.SizedBox(height: gap),
            rule,
            pw.SizedBox(height: 2),
            pw.Row(
              children: [
                pw.Expanded(
                  flex: is58mm ? 5 : 6,
                  child: pw.Text('ITEM', style: boldStyle),
                ),
                pw.SizedBox(
                  width: is58mm ? 16 : 20,
                  child: pw.Text(
                    'QTY',
                    textAlign: pw.TextAlign.right,
                    style: boldStyle,
                  ),
                ),
                pw.SizedBox(
                  width: is58mm ? 36 : 44,
                  child: pw.Text(
                    'AMT',
                    textAlign: pw.TextAlign.right,
                    style: boldStyle,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 2),
            rule,
            pw.SizedBox(height: 2),
            for (final item in activeItems) ...[
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    flex: is58mm ? 5 : 6,
                    child: pw.Text(
                      sanitizePdfText(item.name),
                      style: bodyStyle,
                    ),
                  ),
                  pw.SizedBox(
                    width: is58mm ? 16 : 20,
                    child: pw.Text(
                      '${item.qty}',
                      textAlign: pw.TextAlign.right,
                      style: bodyStyle,
                    ),
                  ),
                  pw.SizedBox(
                    width: is58mm ? 36 : 44,
                    child: pw.Text(
                      PgFormatters.inr(item.lineSubtotal, symbol: ''),
                      textAlign: pw.TextAlign.right,
                      style: bodyStyle,
                    ),
                  ),
                ],
              ),
              if (item.variantName != null && item.variantName!.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 4),
                  child: pw.Text(
                    'Variant: ${sanitizePdfText(item.variantName!)}',
                    style: smallStyle,
                  ),
                ),
              for (final addOn in item.addOns)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 4),
                  child: pw.Text(
                    '+ ${sanitizePdfText(addOn.name)} (${pdfMoney(addOn.price)})',
                    style: smallStyle,
                  ),
                ),
              if (!isCompact || isDetailedGst)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 4),
                  child: pw.Text(
                    '@ ${pdfMoney(item.effectiveUnitPrice)}'
                    '${bill.gstEnabled && config.printGstBreakdown ? ' (GST ${item.gstPercent.toStringAsFixed(item.gstPercent % 1 == 0 ? 0 : 1)}%)' : ''}',
                    style: smallStyle,
                  ),
                ),
              if (config.showItemNotesOnBill && item.notes.trim().isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 4),
                  child: pw.Text(
                    'Note: ${sanitizePdfText(item.notes)}',
                    style: smallStyle,
                  ),
                ),
              pw.SizedBox(height: isCompact ? 1.2 : 2.5),
            ],
            rule,
            pw.SizedBox(height: 2),
            _amountRow('Subtotal', pdfMoney(bill.subtotal), bodyStyle),
            if (bill.discountAmount > 0) ...[
              _amountRow(
                bill.discountType == DiscountType.percent
                    ? 'Discount (${bill.discountValue.toStringAsFixed(bill.discountValue % 1 == 0 ? 0 : 1)}%)'
                    : 'Discount',
                '-${pdfMoney(bill.discountAmount)}',
                bodyStyle,
              ),
            ],
            if (bill.gstEnabled && config.printGstBreakdown) ...[
              if (bill.discountAmount > 0 || isDetailedGst)
                _amountRow(
                  'Taxable Value',
                  pdfMoney(
                    PgFormatters.roundMoney(bill.subtotal - bill.discountAmount),
                  ),
                  smallStyle,
                ),
              _amountRow('CGST', pdfMoney(bill.cgstAmount), bodyStyle),
              _amountRow('SGST', pdfMoney(bill.sgstAmount), bodyStyle),
            ] else if (!bill.gstEnabled)
              pw.Text(
                'Tax-Exempt / Non-GST Bill',
                style: smallStyle,
              ),
            pw.SizedBox(height: 2),
            _solidRule(),
            pw.SizedBox(height: 2.5),
            pw.Container(
              padding: isModern
                  ? const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5)
                  : pw.EdgeInsets.zero,
              decoration: isModern
                  ? pw.BoxDecoration(
                      color: PdfColor.fromInt(0xFFF3F4F6),
                      borderRadius: const pw.BorderRadius.all(
                        pw.Radius.circular(3),
                      ),
                    )
                  : null,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'GRAND TOTAL',
                    style: pw.TextStyle(
                      font: config.boldGrandTotalOnBill
                          ? primaryBold
                          : primaryFont,
                      fontSize:
                          bodySize + (config.boldGrandTotalOnBill ? 1.5 : 0.4),
                    ),
                  ),
                  pw.Text(
                    pdfMoney(bill.grandTotal),
                    style: pw.TextStyle(
                      font: config.boldGrandTotalOnBill
                          ? primaryBold
                          : primaryFont,
                      fontSize:
                          bodySize + (config.boldGrandTotalOnBill ? 1.5 : 0.4),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 2.5),
            _solidRule(),
            pw.SizedBox(height: 2.5),
            if (!isInterim) ...[
              _metaRow(
                'Payment',
                sanitizePdfText(bill.paymentMode.label.toUpperCase()),
                smallStyle,
                boldStyle,
              ),
              if (bill.paymentMode == PaymentMode.cash) ...[
                _amountRow(
                  'Cash Tendered',
                  pdfMoney(bill.cashReceived),
                  smallStyle,
                ),
                _amountRow('Change Due', pdfMoney(bill.changeDue), boldStyle),
              ] else if (bill.paymentMode == PaymentMode.split) ...[
                for (final entry in bill.paymentBreakdown.entries)
                  if (entry.value > 0)
                    _amountRow(
                      sanitizePdfText(entry.key.toUpperCase()),
                      pdfMoney(entry.value),
                      smallStyle,
                    ),
              ],
            ] else
              pw.Text(
                'Interim check - payment pending.',
                textAlign: pw.TextAlign.center,
                style: smallStyle,
              ),
            if (bill.notes.trim().isNotEmpty) ...[
              pw.SizedBox(height: 3),
              pw.Text(
                'Notes: ${sanitizePdfText(bill.notes)}',
                style: smallStyle,
              ),
            ],
            if (qrPayload.isNotEmpty) ...[
              pw.SizedBox(height: 6),
              rule,
              pw.SizedBox(height: 5),
              if (config.customReceiptQrLabel.trim().isNotEmpty) ...[
                pw.Text(
                  sanitizePdfText(config.customReceiptQrLabel.trim()),
                  textAlign: pw.TextAlign.center,
                  style: boldStyle,
                ),
                pw.SizedBox(height: 3),
              ],
              pw.Center(
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: qrPayload,
                  width: is58mm ? 52 : 66,
                  height: is58mm ? 52 : 66,
                ),
              ),
            ],
            pw.SizedBox(height: 5),
            rule,
            pw.SizedBox(height: 3),
            if (config.receiptPromoText.trim().isNotEmpty) ...[
              pw.Text(
                sanitizePdfText(config.receiptPromoText.trim()),
                textAlign: pw.TextAlign.center,
                style: smallStyle,
              ),
              pw.SizedBox(height: 2.5),
            ],
            if (config.billFooterNote.trim().isNotEmpty)
              pw.Text(
                sanitizePdfText(config.billFooterNote),
                textAlign: pw.TextAlign.center,
                style: bodyStyle,
              ),
            pw.SizedBox(height: 2),
            pw.Text(
              'Powered by Dawatos POS',
              textAlign: pw.TextAlign.center,
              style: smallStyle,
            ),
          ],
        ),
        if (bill.isVoided)
          pw.Positioned.fill(
            child: pw.Center(
              child: pw.Transform.rotate(
                angle: -0.5,
                child: pw.Text(
                  'VOIDED',
                  style: pw.TextStyle(
                    font: monoBold,
                    fontSize: is58mm ? 22 : 30,
                    color: PdfColor.fromInt(0x40DC2626),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static List<pw.Widget> _buildA4Invoice(
    BillModel bill,
    RestaurantConfig config, {
    required bool isInterim,
  }) {
    final activeItems = bill.items.where((i) => !i.isVoided).toList();
    final mono = pw.Font.courier();
    final monoBold = pw.Font.courierBold();
    final bold = pw.Font.helveticaBold();

    final accent = PdfColor.fromInt(0xFF008771);
    final slate = PdfColor.fromInt(0xFF14171F);
    final muted = PdfColor.fromInt(0xFF64748B);
    final border = PdfColor.fromInt(0xFFE5E7EB);
    final softBg = PdfColor.fromInt(0xFFF7F5F0);

    final docHeading = isInterim
        ? 'INTERIM BILL'
        : (bill.gstEnabled ? 'TAX INVOICE' : 'BILL OF SUPPLY');
    final logoImage = _tryDecodeLogo(config);
    final qrPayload = config.printQrOnReceipt
        ? config.resolvedReceiptQrPayload(
            billAmount: bill.grandTotal,
            billNumber: bill.billNumber,
          )
        : '';

    return [
      if (bill.isVoided)
        pw.Container(
          width: double.infinity,
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromInt(0xFFFEE2E2),
            border: pw.Border.all(color: PdfColor.fromInt(0xFFDC2626), width: 1.5),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Text(
            'VOIDED INVOICE${bill.voidReason.trim().isNotEmpty ? ' - ${sanitizePdfText(bill.voidReason)}' : ''}',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              font: bold,
              fontSize: 12,
              color: PdfColor.fromInt(0xFFDC2626),
            ),
          ),
        ),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (logoImage != null) ...[
                  pw.Image(
                    logoImage,
                    width: 42,
                    height: 42,
                    fit: pw.BoxFit.contain,
                  ),
                  pw.SizedBox(width: 10),
                ],
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        sanitizePdfText(config.name),
                        style: pw.TextStyle(font: bold, fontSize: 20, color: slate),
                      ),
                      if (config.receiptHeaderText.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          sanitizePdfText(config.receiptHeaderText.trim()),
                          style: pw.TextStyle(fontSize: 9.5, color: muted),
                        ),
                      ],
                      if (config.address.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 3),
                        pw.Text(
                          sanitizePdfText(config.address),
                          style: pw.TextStyle(fontSize: 10, color: muted),
                        ),
                      ],
                      if (config.phone.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Phone: ${sanitizePdfText(config.phone)}',
                          style: pw.TextStyle(fontSize: 9.5, color: muted),
                        ),
                      ],
                      if (config.fssaiNumber.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'FSSAI: ${sanitizePdfText(config.fssaiNumber)}',
                          style: pw.TextStyle(fontSize: 9, color: muted),
                        ),
                      ],
                      if (bill.gstEnabled && config.gstin.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'GSTIN: ${sanitizePdfText(config.gstin.toUpperCase())}',
                          style: pw.TextStyle(font: monoBold, fontSize: 10, color: slate),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: pw.BoxDecoration(
              color: slate,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  docHeading,
                  style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.white),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  sanitizePdfText(bill.billNumber),
                  style: pw.TextStyle(font: monoBold, fontSize: 11, color: accent),
                ),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 16),
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: softBg,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          border: pw.Border.all(color: border),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'BILL DETAILS',
                    style: pw.TextStyle(font: bold, fontSize: 8.5, color: muted),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'Date: ${sanitizePdfText(PgFormatters.dateTime(bill.createdAt))}',
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                  pw.Text(
                    sanitizePdfText(
                      'Order Type: ${bill.orderType.label}'
                      '${bill.tableCode != null && bill.tableCode!.isNotEmpty ? ' (Table ${bill.tableCode})' : ''}',
                    ),
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                  pw.Text(
                    'Cashier: ${sanitizePdfText(bill.createdByName)}',
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                ],
              ),
            ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'CUSTOMER',
                    style: pw.TextStyle(font: bold, fontSize: 8.5, color: muted),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    bill.customerName.trim().isNotEmpty
                        ? sanitizePdfText(bill.customerName)
                        : 'Walk-in Guest',
                    style: pw.TextStyle(font: bold, fontSize: 10),
                  ),
                  if (bill.customerPhone.trim().isNotEmpty)
                    pw.Text(
                      'Phone: ${sanitizePdfText(bill.customerPhone)}',
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      pw.SizedBox(height: 16),
      pw.Table(
        border: pw.TableBorder(
          horizontalInside: pw.BorderSide(color: border, width: 0.7),
          bottom: pw.BorderSide(color: slate, width: 1),
          top: pw.BorderSide(color: slate, width: 1),
        ),
        columnWidths: {
          0: const pw.FixedColumnWidth(24),
          1: const pw.FlexColumnWidth(4),
          2: const pw.FixedColumnWidth(40),
          3: const pw.FixedColumnWidth(72),
          if (bill.gstEnabled) 4: const pw.FixedColumnWidth(48),
          bill.gstEnabled ? 5 : 4: const pw.FixedColumnWidth(82),
        },
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: softBg),
            children: [
              _th('#', align: pw.TextAlign.left),
              _th('Item Description', align: pw.TextAlign.left),
              _th('Qty', align: pw.TextAlign.right),
              _th('Rate', align: pw.TextAlign.right),
              if (bill.gstEnabled) _th('GST', align: pw.TextAlign.right),
              _th('Amount', align: pw.TextAlign.right),
            ],
          ),
          for (var i = 0; i < activeItems.length; i++)
            pw.TableRow(
              children: [
                _td('${i + 1}', font: mono),
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        sanitizePdfText(activeItems[i].name),
                        style: pw.TextStyle(font: bold, fontSize: 9.5, color: slate),
                      ),
                      if (activeItems[i].variantName != null &&
                          activeItems[i].variantName!.isNotEmpty)
                        pw.Text(
                          'Variant: ${sanitizePdfText(activeItems[i].variantName!)}',
                          style: pw.TextStyle(fontSize: 8.2, color: muted),
                        ),
                      if (activeItems[i].addOns.isNotEmpty)
                        pw.Text(
                          'Add-ons: ${activeItems[i].addOns.map((a) => '${sanitizePdfText(a.name)} (+${pdfMoney(a.price)})').join(', ')}',
                          style: pw.TextStyle(fontSize: 8.2, color: muted),
                        ),
                      if (activeItems[i].notes.trim().isNotEmpty)
                        pw.Text(
                          'Note: ${sanitizePdfText(activeItems[i].notes)}',
                          style: pw.TextStyle(fontSize: 8.2, color: muted),
                        ),
                    ],
                  ),
                ),
                _td('${activeItems[i].qty}', align: pw.TextAlign.right, font: mono),
                _td(
                  pdfMoney(activeItems[i].effectiveUnitPrice),
                  align: pw.TextAlign.right,
                  font: mono,
                ),
                if (bill.gstEnabled)
                  _td(
                    '${activeItems[i].gstPercent.toStringAsFixed(activeItems[i].gstPercent % 1 == 0 ? 0 : 1)}%',
                    align: pw.TextAlign.right,
                    font: mono,
                  ),
                _td(
                  pdfMoney(activeItems[i].lineSubtotal),
                  align: pw.TextAlign.right,
                  font: monoBold,
                ),
              ],
            ),
        ],
      ),
      pw.SizedBox(height: 16),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 5,
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: border),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    isInterim ? 'SETTLEMENT STATUS' : 'PAYMENT SUMMARY',
                    style: pw.TextStyle(font: bold, fontSize: 8.5, color: muted),
                  ),
                  pw.SizedBox(height: 5),
                  if (isInterim)
                    pw.Text(
                      'Interim bill issued for guest review. Session remains open.',
                      style: const pw.TextStyle(fontSize: 9),
                    )
                  else ...[
                    pw.Text(
                      'Mode: ${sanitizePdfText(bill.paymentMode.label.toUpperCase())}',
                      style: pw.TextStyle(font: bold, fontSize: 10),
                    ),
                    pw.SizedBox(height: 3),
                    if (bill.paymentMode == PaymentMode.cash) ...[
                      pw.Text(
                        'Cash Tendered: ${pdfMoney(bill.cashReceived)}',
                        style: pw.TextStyle(font: mono, fontSize: 9),
                      ),
                      pw.Text(
                        'Change Due: ${pdfMoney(bill.changeDue)}',
                        style: pw.TextStyle(font: monoBold, fontSize: 9),
                      ),
                    ] else if (bill.paymentMode == PaymentMode.split) ...[
                      for (final entry in bill.paymentBreakdown.entries)
                        if (entry.value > 0)
                          pw.Text(
                            '${sanitizePdfText(entry.key.toUpperCase())}: ${pdfMoney(entry.value)}',
                            style: pw.TextStyle(font: mono, fontSize: 9),
                          ),
                    ] else
                      pw.Text(
                        'Paid: ${pdfMoney(bill.grandTotal)}',
                        style: pw.TextStyle(font: mono, fontSize: 9),
                      ),
                  ],
                  if (bill.notes.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 6),
                    pw.Text(
                      'Notes: ${sanitizePdfText(bill.notes)}',
                      style: pw.TextStyle(fontSize: 8.5, color: muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
          pw.SizedBox(width: 24),
          pw.Expanded(
            flex: 4,
            child: pw.Column(
              children: [
                _a4SummaryRow('Subtotal', pdfMoney(bill.subtotal), mono),
                if (bill.discountAmount > 0)
                  _a4SummaryRow(
                    bill.discountType == DiscountType.percent
                        ? 'Discount (${bill.discountValue.toStringAsFixed(bill.discountValue % 1 == 0 ? 0 : 1)}%)'
                        : 'Discount',
                    '-${pdfMoney(bill.discountAmount)}',
                    mono,
                  ),
                if (bill.gstEnabled) ...[
                  if (bill.discountAmount > 0)
                    _a4SummaryRow(
                      'Taxable Amount',
                      pdfMoney(
                        PgFormatters.roundMoney(
                          bill.subtotal - bill.discountAmount,
                        ),
                      ),
                      mono,
                    ),
                  _a4SummaryRow('CGST', pdfMoney(bill.cgstAmount), mono),
                  _a4SummaryRow('SGST', pdfMoney(bill.sgstAmount), mono),
                ] else
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 3),
                    child: pw.Align(
                      alignment: pw.Alignment.centerRight,
                      child: pw.Text(
                        'Non-GST / Tax-Exempt Invoice',
                        style: pw.TextStyle(fontSize: 8.5, color: muted),
                      ),
                    ),
                  ),
                pw.SizedBox(height: 6),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: pw.BoxDecoration(
                    color: slate,
                    borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        'GRAND TOTAL',
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: 10.5,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.Text(
                        pdfMoney(bill.grandTotal),
                        style: pw.TextStyle(
                          font: monoBold,
                          fontSize: 12,
                          color: PdfColors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 22),
      pw.Divider(color: border),
      pw.SizedBox(height: 8),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  sanitizePdfText(
                    config.billFooterNote.trim().isNotEmpty
                        ? config.billFooterNote
                        : 'Thank you for dining with us!',
                  ),
                  style: pw.TextStyle(font: bold, fontSize: 9.5, color: slate),
                ),
                if (config.receiptPromoText.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    sanitizePdfText(config.receiptPromoText.trim()),
                    style: pw.TextStyle(fontSize: 8.5, color: muted),
                  ),
                ],
                pw.SizedBox(height: 2),
                pw.Text(
                  'Generated locally by Dawatos POS',
                  style: pw.TextStyle(fontSize: 8.5, color: muted),
                ),
              ],
            ),
          ),
          if (qrPayload.isNotEmpty) ...[
            pw.SizedBox(width: 14),
            pw.Column(
              children: [
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: qrPayload,
                  width: 58,
                  height: 58,
                ),
                if (config.customReceiptQrLabel.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 3),
                  pw.Text(
                    sanitizePdfText(config.customReceiptQrLabel.trim()),
                    style: pw.TextStyle(fontSize: 7.5, color: muted),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    ];
  }

  static pw.Widget _styleRule(ReceiptDividerStyle style) {
    return switch (style) {
      ReceiptDividerStyle.dashed => _dashedRule(),
      ReceiptDividerStyle.solid => _solidRule(),
      ReceiptDividerStyle.dotted => pw.LayoutBuilder(
        builder: (_, constraints) {
          final count = ((constraints?.maxWidth ?? 140) / 3.5).floor();
          return pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: List.generate(
              count.clamp(12, 80),
              (_) => pw.Container(
                width: 1.2,
                height: 0.9,
                color: PdfColors.grey700,
              ),
            ),
          );
        },
      ),
      ReceiptDividerStyle.minimal => pw.SizedBox(height: 3),
    };
  }

  static pw.Widget _th(String label, {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      child: pw.Text(
        label,
        textAlign: align,
        style: pw.TextStyle(font: pw.Font.helveticaBold(), fontSize: 9),
      ),
    );
  }

  static pw.Widget _td(
    String label, {
    pw.TextAlign align = pw.TextAlign.left,
    pw.Font? font,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      child: pw.Text(
        label,
        textAlign: align,
        style: pw.TextStyle(font: font, fontSize: 9),
      ),
    );
  }

  static pw.Widget _a4SummaryRow(String label, String value, pw.Font mono) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 9.5)),
          pw.Text(value, style: pw.TextStyle(font: mono, fontSize: 9.5)),
        ],
      ),
    );
  }

  static pw.Widget _metaRow(
    String label,
    String value,
    pw.TextStyle labelStyle,
    pw.TextStyle valueStyle,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 0.6),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('$label:', style: labelStyle),
          pw.SizedBox(width: 4),
          pw.Expanded(
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: valueStyle,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _amountRow(
    String label,
    String value,
    pw.TextStyle style,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 0.8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(child: pw.Text(label, style: style)),
          pw.Text(value, style: style),
        ],
      ),
    );
  }

  static pw.Widget _dashedRule() {
    return pw.Container(
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(
            style: pw.BorderStyle.dashed,
            width: 0.7,
            color: PdfColors.black,
          ),
        ),
      ),
    );
  }

  static pw.Widget _solidRule() {
    return pw.Container(
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(width: 0.9, color: PdfColors.black),
        ),
      ),
    );
  }
}

/// Opens a crisp offline Receipt Preview & Print modal with 58mm / 80mm / A4 selector.
Future<void> showReceiptPreviewDialog(
  BuildContext context, {
  required BillModel bill,
  required RestaurantConfig config,
  bool isInterim = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ReceiptPreviewDialog(
      bill: bill,
      config: config,
      isInterim: isInterim,
    ),
  );
}

/// In-app receipt preview dialog with thermal/A4 paper toggle, Print & Share actions.
class ReceiptPreviewDialog extends StatefulWidget {
  const ReceiptPreviewDialog({
    super.key,
    required this.bill,
    required this.config,
    this.isInterim = false,
  });

  final BillModel bill;
  final RestaurantConfig config;
  final bool isInterim;

  @override
  State<ReceiptPreviewDialog> createState() => _ReceiptPreviewDialogState();
}

class _ReceiptPreviewDialogState extends State<ReceiptPreviewDialog> {
  late PrinterPaperSize _paperSize;
  bool _isBusy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _paperSize = widget.config.printerPaperSize;
  }

  Future<void> _handlePrint() async {
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      await BillPrinterService.printBill(
        widget.bill,
        widget.config,
        paperSize: _paperSize,
        isInterim: widget.isInterim,
      );
      if (mounted) {
        setState(() {
          _statusMessage = 'Sent ${widget.bill.billNumber} (${_paperSize.label}) to printer.';
          _statusIsError = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusMessage =
              'Printing is unavailable on this device. Try Share PDF instead.';
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handleShare() async {
    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      await BillPrinterService.shareBillPdf(
        widget.bill,
        widget.config,
        paperSize: _paperSize,
        isInterim: widget.isInterim,
      );
      if (mounted) {
        setState(() {
          _statusMessage = 'Generated ${_paperSize.label} PDF for sharing.';
          _statusIsError = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Unable to export PDF on this device.';
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 640;

    return PopScope(
      canPop: !_isBusy,
      child: Dialog(
        backgroundColor: tokens.surfaceHigh,
        insetPadding: EdgeInsets.symmetric(
          horizontal: isWide ? AppSpacing.xl : AppSpacing.sm,
          vertical: AppSpacing.lg,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 820),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PgLinearProcessingBar(
                isProcessing: _isBusy,
                color: tokens.primary,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: tokens.primaryTint,
                        borderRadius: AppRadius.controlBorder,
                        border: Border.all(
                          color: tokens.primary.withValues(alpha: 0.4),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        LucideIcons.printer,
                        size: 18,
                        color: tokens.primary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.isInterim
                                ? 'Interim Bill Preview'
                                : 'Receipt Preview',
                            style: AppTextStyles.h2.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          Text(
                            widget.bill.billNumber,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PgAsyncIconButton(
                      tooltip: 'Close',
                      showSuccessFeedback: false,
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      onPressed: _isBusy
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: Icon(
                        LucideIcons.x,
                        size: 20,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final size in PrinterPaperSize.values)
                      PgAsyncInkWell(
                        borderRadius: AppRadius.pillBorder,
                        showProgressBar: false,
                        onTap: _isBusy
                            ? null
                            : () => setState(() => _paperSize = size),
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: AppSpacing.minTouchTarget,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md + 2,
                            vertical: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: _paperSize == size
                                ? tokens.primaryTint
                                : tokens.surfaceDefault,
                            borderRadius: AppRadius.pillBorder,
                            border: Border.all(
                              color: _paperSize == size
                                  ? tokens.primary
                                  : tokens.hairlineBorder,
                              width: _paperSize == size ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                size == PrinterPaperSize.mm58
                                    ? '58mm Roll'
                                    : size == PrinterPaperSize.mm80
                                    ? '80mm Roll'
                                    : 'A4 Tax Invoice',
                                style: AppTextStyles.caption.copyWith(
                                  color: _paperSize == size
                                      ? tokens.primary
                                      : tokens.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_statusMessage != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.sm,
                  ),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: (_statusIsError
                              ? tokens.danger
                              : tokens.primary)
                          .withValues(alpha: tokens.isDark ? 0.16 : 0.12),
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(
                        color: (_statusIsError
                                ? tokens.danger
                                : tokens.primary)
                            .withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _statusMessage!,
                      style: AppTextStyles.caption.copyWith(
                        color: _statusIsError
                            ? tokens.danger
                            : tokens.primary,
                      ),
                    ),
                  ),
                ),
            Flexible(
              child: Container(
                width: double.infinity,
                color: tokens.canvas,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: ReceiptPaperPreview(
                      bill: widget.bill,
                      config: widget.config,
                      paperSize: _paperSize,
                      isInterim: widget.isInterim,
                    ),
                  ),
                ),
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.end,
                children: [
                  PgButton(
                    label: 'Close',
                    variant: PgButtonVariant.outline,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  PgButton(
                    label: 'Share PDF',
                    icon: LucideIcons.share2,
                    variant: PgButtonVariant.secondary,
                    isLoading: _isBusy,
                    onPressed: _handleShare,
                  ),
                  PgButton(
                    label: 'Print Bill (${_paperSize.wireValue.toUpperCase()})',
                    icon: LucideIcons.printer,
                    isLoading: _isBusy,
                    onPressed: _handlePrint,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}

/// Crisp printable receipt/invoice preview shared by [ReceiptPreviewDialog]
/// and the Bills Ledger detail panel.
class ReceiptPaperPreview extends StatelessWidget {
  const ReceiptPaperPreview({
    super.key,
    required this.bill,
    required this.config,
    required this.paperSize,
    this.isInterim = false,
  });

  final BillModel bill;
  final RestaurantConfig config;
  final PrinterPaperSize paperSize;
  final bool isInterim;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final maxWidth = switch (paperSize) {
      PrinterPaperSize.mm58 => 260.0,
      PrinterPaperSize.mm80 => 340.0,
      PrinterPaperSize.a4 => 560.0,
    };

    final activeItems = bill.items.where((i) => !i.isVoided).toList();
    final docTitle = isInterim
        ? 'INTERIM BILL (UNSETTLED)'
        : (bill.gstEnabled ? 'TAX INVOICE' : 'BILL OF SUPPLY');

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: EdgeInsets.all(
        paperSize == PrinterPaperSize.a4 ? AppSpacing.xl : AppSpacing.lg,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bill.isVoided) ...[
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs + 2,
              ),
              decoration: BoxDecoration(
                color: tokens.danger.withValues(
                  alpha: tokens.isDark ? 0.16 : 0.10,
                ),
                borderRadius: AppRadius.controlBorder,
                border: Border.all(color: tokens.danger),
              ),
              child: Text(
                'VOIDED BILL${bill.voidReason.isNotEmpty ? ' • ${bill.voidReason}' : ''}',
                textAlign: TextAlign.center,
                style: AppTextStyles.label.copyWith(color: tokens.danger),
              ),
            ),
          ],
          Center(
            child: Container(
              width: 40,
              height: 40,
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              decoration: BoxDecoration(
                color: tokens.primary.withValues(
                  alpha: tokens.isDark ? 0.16 : 0.12,
                ),
                shape: BoxShape.circle,
                border: Border.all(
                  color: tokens.primary.withValues(alpha: 0.4),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                LucideIcons.utensilsCrossed,
                size: 18,
                color: tokens.primary,
              ),
            ),
          ),
          Text(
            config.name.toUpperCase(),
            textAlign: paperSize == PrinterPaperSize.a4
                ? TextAlign.left
                : TextAlign.center,
            style: (paperSize == PrinterPaperSize.a4
                    ? AppTextStyles.h2
                    : AppTextStyles.h3)
                .copyWith(color: tokens.textPrimary),
          ),
          if (config.address.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              config.address,
              textAlign: paperSize == PrinterPaperSize.a4
                  ? TextAlign.left
                  : TextAlign.center,
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
          if (config.phone.trim().isNotEmpty)
            Text(
              'Ph: ${config.phone}',
              textAlign: paperSize == PrinterPaperSize.a4
                  ? TextAlign.left
                  : TextAlign.center,
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textMuted,
              ),
            ),
          if (bill.gstEnabled && config.gstin.trim().isNotEmpty)
            Text(
              'GSTIN: ${config.gstin.toUpperCase()}',
              textAlign: paperSize == PrinterPaperSize.a4
                  ? TextAlign.left
                  : TextAlign.center,
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.sm),
          Center(
            child: Wrap(
              spacing: AppSpacing.xs + 2,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.center,
              children: [
                PgBadge(
                  label: docTitle,
                  tone: isInterim
                      ? PgBadgeTone.warning
                      : (bill.gstEnabled
                            ? PgBadgeTone.brand
                            : PgBadgeTone.neutral),
                ),
                if (!isInterim && !bill.isVoided)
                  const PgBadge(
                    label: 'PAID',
                    tone: PgBadgeTone.success,
                    showDot: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _previewMeta(context, 'Bill #', bill.billNumber, mono: true),
          _previewMeta(
            context,
            'Date',
            PgFormatters.dateTime(bill.createdAt),
            mono: true,
          ),
          _previewMeta(
            context,
            'Type',
            bill.tableCode != null && bill.tableCode!.isNotEmpty
                ? '${bill.orderType.label} (${bill.tableCode})'
                : bill.orderType.label,
          ),
          _previewMeta(context, 'Cashier', bill.createdByName),
          if (bill.customerName.trim().isNotEmpty)
            _previewMeta(context, 'Customer', bill.customerName),
          if (bill.customerPhone.trim().isNotEmpty)
            _previewMeta(
              context,
              'Phone',
              bill.customerPhone,
              mono: true,
            ),
          const SizedBox(height: AppSpacing.sm),
          const Divider(),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                flex: 6,
                child: Text(
                  'ITEM',
                  style: AppTextStyles.label.copyWith(
                    color: tokens.textMuted,
                    fontSize: 10,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              SizedBox(
                width: 34,
                child: Text(
                  'QTY',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.label.copyWith(
                    color: tokens.textMuted,
                    fontSize: 10,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 3,
                child: Text(
                  'AMOUNT',
                  textAlign: TextAlign.right,
                  style: AppTextStyles.label.copyWith(
                    color: tokens.textMuted,
                    fontSize: 10,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          const Divider(),
          const SizedBox(height: AppSpacing.sm),
          for (final item in activeItems) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      if (item.variantName != null &&
                          item.variantName!.isNotEmpty)
                        Text(
                          item.variantName!,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textMuted,
                          ),
                        ),
                      if (item.addOns.isNotEmpty)
                        Text(
                          item.addOns
                              .map(
                                (a) =>
                                    '+${a.name} (${PgFormatters.inr(a.price, trimZeroDecimals: true)})',
                              )
                              .join(', '),
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textMuted,
                          ),
                        ),
                      Text(
                        '@ ${PgFormatters.inr(item.effectiveUnitPrice)}'
                        '${bill.gstEnabled ? ' • GST ${item.gstPercent.toStringAsFixed(item.gstPercent % 1 == 0 ? 0 : 1)}%' : ''}',
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${item.qty}',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 3,
                  child: Text(
                    PgFormatters.inr(item.lineSubtotal),
                    textAlign: TextAlign.right,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          const Divider(),
          const SizedBox(height: AppSpacing.sm),
          _previewMoneyRow(context, 'Subtotal', bill.subtotal),
          if (bill.discountAmount > 0)
            _previewMoneyRow(
              context,
              bill.discountType == DiscountType.percent
                  ? 'Discount (${bill.discountValue.toStringAsFixed(bill.discountValue % 1 == 0 ? 0 : 1)}%)'
                  : 'Discount',
              -bill.discountAmount,
              color: tokens.primary,
            ),
          if (bill.gstEnabled) ...[
            _previewMoneyRow(context, 'CGST', bill.cgstAmount),
            _previewMoneyRow(context, 'SGST', bill.sgstAmount),
          ] else
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Without GST (Tax-Exempt)',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textMuted,
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + 2,
            ),
            decoration: BoxDecoration(
              color: tokens.surfaceLow,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(
                color: tokens.primary.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'GRAND TOTAL',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.primary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    PgFormatters.inr(bill.grandTotal),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.monoMedium.copyWith(
                      color: tokens.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!isInterim) ...[
            _previewMeta(context, 'Payment', bill.paymentMode.label),
            if (bill.paymentMode == PaymentMode.cash) ...[
              _previewMoneyRow(context, 'Cash Tendered', bill.cashReceived),
              _previewMoneyRow(
                context,
                'Change Due',
                bill.changeDue,
                color: tokens.primary,
              ),
            ] else if (bill.paymentMode == PaymentMode.split) ...[
              for (final entry in bill.paymentBreakdown.entries)
                if (entry.value > 0)
                  _previewMoneyRow(
                    context,
                    entry.key.toUpperCase(),
                    entry.value,
                  ),
            ],
          ],
          if (bill.notes.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Notes: ${bill.notes.trim()}',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          const Divider(),
          const SizedBox(height: AppSpacing.sm),
          Text(
            config.billFooterNote.trim().isNotEmpty
                ? config.billFooterNote
                : 'Thank you for dining with us!',
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Powered by PlateGrid Local',
            textAlign: TextAlign.center,
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textMuted,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewMeta(
    BuildContext context,
    String label,
    String value, {
    bool mono = false,
  }) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: tokens.textMuted,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: (mono ? AppTextStyles.monoSmall : AppTextStyles.caption)
                  .copyWith(color: tokens.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewMoneyRow(
    BuildContext context,
    String label,
    double amount, {
    Color? color,
  }) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: color ?? tokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            PgFormatters.inr(amount),
            style: AppTextStyles.monoSmall.copyWith(
              color: color ?? tokens.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
