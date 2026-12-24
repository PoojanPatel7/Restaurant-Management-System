import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/models/models.dart';
import '../../core/utils/formatters.dart';
import '../billing/bill_printer_service.dart';
import 'reports_calculator.dart';

/// Offline A4 PDF generator for PlateGrid Local Executive P&L & Analytics reports.
///
/// Uses built-in PDF Type 1 Helvetica & Courier fonts with ASCII-safe text
/// sanitization so offline PDF generation never fails or emits tofu glyphs.
abstract final class ReportsPdfService {
  static String _money(double amount) =>
      PgFormatters.inr(amount, symbol: 'Rs. ');

  static String _clean(String text) => BillPrinterService.sanitizePdfText(text);

  /// Builds an A4 offline Executive P&L PDF report for [summary].
  static Future<Uint8List> buildPnlReportPdf(
    ReportSummary summary, {
    required RestaurantConfig config,
  }) async {
    final doc = pw.Document(
      title: 'PlateGrid P&L Report - ${_clean(summary.range.displayLabel)}',
      author: _clean(config.name),
      creator: 'PlateGrid Local',
    );

    final baseTheme = pw.ThemeData.withFont(
      base: pw.Font.helvetica(),
      bold: pw.Font.helveticaBold(),
      italic: pw.Font.helveticaOblique(),
      boldItalic: pw.Font.helveticaBoldOblique(),
    );

    final marginStr = summary.profitMarginPercent == null
        ? '--'
        : '${summary.profitMarginPercent!.toStringAsFixed(1)}%';
    final deltaStr = summary.netSalesDeltaPercent == null
        ? 'No prior baseline'
        : '${summary.netSalesDeltaPercent! >= 0 ? '+' : ''}${summary.netSalesDeltaPercent!.toStringAsFixed(1)}% vs ${_clean(summary.previousPeriodLabel)}';

    doc.addPage(
      pw.MultiPage(
        theme: baseTheme,
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(14 * PdfPageFormat.mm),
        build: (_) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    _clean(config.name),
                    style: pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (config.address.trim().isNotEmpty)
                    pw.Text(
                      _clean(config.address),
                      style: const pw.TextStyle(
                        fontSize: 9,
                        color: PdfColors.grey700,
                      ),
                    ),
                  if (config.gstin.trim().isNotEmpty)
                    pw.Text(
                      'GSTIN: ${_clean(config.gstin)}',
                      style: const pw.TextStyle(
                        fontSize: 9,
                        color: PdfColors.grey700,
                      ),
                    ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'EXECUTIVE P&L REPORT',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromInt(0xFF008771),
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    _clean(summary.range.displayLabel),
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                  pw.Text(
                    'Generated ${PgFormatters.dateTime(DateTime.now())}',
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Divider(color: PdfColors.grey400),
          pw.SizedBox(height: 10),
          pw.Text(
            'KEY FINANCIAL METRICS',
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey900,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 5,
            ),
            headers: const ['Metric', 'Value', 'Detail'],
            data: [
              [
                'Net Profit (P&L)',
                _money(summary.netProfit),
                'Margin: $marginStr (Net Sales - Expenses)',
              ],
              [
                'Net Sales',
                _money(summary.netSales),
                '$deltaStr | ${summary.activeBillCount} active bills',
              ],
              [
                'Gross Sales',
                _money(summary.grossSales),
                'Discounts ${_money(summary.totalDiscounts)} | ${summary.voidedBillCount} voided (${_money(summary.voidedAmount)})',
              ],
              [
                'GST Collected',
                _money(summary.totalTax),
                'CGST ${_money(summary.totalCgst)} | SGST ${_money(summary.totalSgst)}',
              ],
              [
                'Average Order Value',
                _money(summary.aov),
                '${summary.channels.tableCount} Dine-In | ${summary.channels.directAndTakeawayCount} Direct/Takeaway',
              ],
              [
                'Total Expenses',
                _money(summary.totalExpenses),
                '${summary.expenseCount} recorded entries',
              ],
              [
                'Expected Cash Drawer',
                _money(summary.paymentBreakdown.expectedCashInDrawer),
                'Opening ${_money(summary.paymentBreakdown.openingFloat)} + Cash ${_money(summary.paymentBreakdown.cash)} - Cash Out ${_money(summary.paymentBreakdown.cashExpenses)}',
              ],
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'SALES CHANNELS',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 5),
                    pw.TableHelper.fromTextArray(
                      headerStyle: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                      cellStyle: const pw.TextStyle(fontSize: 8.5),
                      cellPadding: const pw.EdgeInsets.all(5),
                      headers: const ['Channel', 'Bills', 'Share', 'Amount'],
                      data: [
                        [
                          'Dine-In',
                          '${summary.channels.tableCount}',
                          '${summary.channels.tableSharePercent.toStringAsFixed(1)}%',
                          _money(summary.channels.tableTotal),
                        ],
                        [
                          'Direct Counter',
                          '${summary.channels.directCounterCount}',
                          '${summary.channels.directCounterSharePercent.toStringAsFixed(1)}%',
                          _money(summary.channels.directCounterTotal),
                        ],
                        [
                          'Takeaway',
                          '${summary.channels.takeawayCount}',
                          '${summary.channels.takeawaySharePercent.toStringAsFixed(1)}%',
                          _money(summary.channels.takeawayTotal),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'PAYMENT MODES',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 5),
                    pw.TableHelper.fromTextArray(
                      headerStyle: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                      cellStyle: const pw.TextStyle(fontSize: 8.5),
                      cellPadding: const pw.EdgeInsets.all(5),
                      headers: const ['Mode', 'Bills', 'Share', 'Amount'],
                      data: [
                        [
                          'UPI',
                          '${summary.paymentBreakdown.upiBillCount}',
                          '${summary.paymentBreakdown.upiSharePercent.toStringAsFixed(1)}%',
                          _money(summary.paymentBreakdown.upi),
                        ],
                        [
                          'Cash',
                          '${summary.paymentBreakdown.cashBillCount}',
                          '${summary.paymentBreakdown.cashSharePercent.toStringAsFixed(1)}%',
                          _money(summary.paymentBreakdown.cash),
                        ],
                        [
                          'Card',
                          '${summary.paymentBreakdown.cardBillCount}',
                          '${summary.paymentBreakdown.cardSharePercent.toStringAsFixed(1)}%',
                          _money(summary.paymentBreakdown.card),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (summary.topDishes.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'TOP PERFORMING DISHES',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 5),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellPadding: const pw.EdgeInsets.all(5),
              headers: const ['#', 'Dish', 'Qty Sold', 'Share', 'Revenue'],
              data: [
                for (var i = 0; i < summary.topDishes.length; i++)
                  [
                    '#${i + 1}',
                    _clean(summary.topDishes[i].name),
                    '${summary.topDishes[i].qty}',
                    '${summary.topDishes[i].sharePercent.toStringAsFixed(1)}%',
                    _money(summary.topDishes[i].revenue),
                  ],
              ],
            ),
          ],
          if (summary.expensesInRange.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              'DAILY EXPENSES LEDGER',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 5),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellPadding: const pw.EdgeInsets.all(5),
              headers: const ['Date', 'Title', 'Category', 'Mode', 'Amount'],
              data: [
                for (final exp in summary.expensesInRange)
                  [
                    PgFormatters.dateShort(exp.date),
                    _clean(exp.title),
                    _clean(exp.category),
                    _clean(exp.paymentMode.label),
                    _money(exp.amount),
                  ],
              ],
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  /// Shares or saves a generated PDF through `printing` as a fallback.
  static Future<bool> sharePdfBytes(
    Uint8List bytes, {
    required String filename,
  }) {
    return Printing.sharePdf(bytes: bytes, filename: filename);
  }
}
