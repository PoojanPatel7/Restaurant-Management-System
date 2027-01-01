import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../billing/bill_printer_service.dart';
import '../cloud_sync/cloud_sync_providers.dart';
import 'widgets/apple_settings_kit.dart';

/// Dedicated Apple-style Printers, Station Routing & Receipt Customization
/// Studio (`/printers`).
class PrintersSetupScreen extends ConsumerStatefulWidget {
  const PrintersSetupScreen({super.key});

  @override
  ConsumerState<PrintersSetupScreen> createState() =>
      _PrintersSetupScreenState();
}

class _PrintersSetupScreenState extends ConsumerState<PrintersSetupScreen> {
  List<Printer> _printers = const [];
  bool _loadingPrinters = false;
  bool _printingTest = false;
  bool _printingKotTest = false;
  bool _recentlySaved = false;
  bool _previewKotMode = false;
  Timer? _savedIndicatorTimer;
  String? _printerDiscoveryNote;

  late final TextEditingController _headerTextCtrl;
  late final TextEditingController _promoTextCtrl;
  late final TextEditingController _footerTextCtrl;
  late final TextEditingController _qrDataCtrl;
  late final TextEditingController _qrLabelCtrl;
  late final TextEditingController _manualPrinterCtrl;
  bool _controllersSeeded = false;

  @override
  void initState() {
    super.initState();
    _headerTextCtrl = TextEditingController();
    _promoTextCtrl = TextEditingController();
    _footerTextCtrl = TextEditingController();
    _qrDataCtrl = TextEditingController();
    _qrLabelCtrl = TextEditingController();
    _manualPrinterCtrl = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _seedControllers(ref.read(restaurantConfigProvider));
      unawaited(_discoverPrinters());
    });
  }

  void _seedControllers(RestaurantConfig config) {
    if (_controllersSeeded) return;
    _controllersSeeded = true;
    _headerTextCtrl.text = config.receiptHeaderText;
    _promoTextCtrl.text = config.receiptPromoText;
    _footerTextCtrl.text = config.billFooterNote;
    _qrDataCtrl.text = config.customReceiptQrData;
    _qrLabelCtrl.text = config.customReceiptQrLabel;
  }

  @override
  void dispose() {
    _savedIndicatorTimer?.cancel();
    _headerTextCtrl.dispose();
    _promoTextCtrl.dispose();
    _footerTextCtrl.dispose();
    _qrDataCtrl.dispose();
    _qrLabelCtrl.dispose();
    _manualPrinterCtrl.dispose();
    super.dispose();
  }

  void _flashSavedIndicator() {
    _savedIndicatorTimer?.cancel();
    if (!mounted) return;
    setState(() => _recentlySaved = true);
    _savedIndicatorTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _recentlySaved = false);
    });
  }

  Future<void> _discoverPrinters() async {
    if (_loadingPrinters) return;
    setState(() {
      _loadingPrinters = true;
      _printerDiscoveryNote = null;
    });
    try {
      final found = await Printing.listPrinters();
      if (!mounted) return;
      setState(() {
        _printers = found;
        _loadingPrinters = false;
        _printerDiscoveryNote = found.isEmpty
            ? 'No OS printers detected yet. Connect a USB/LAN thermal printer or add a printer name manually below.'
            : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _printers = const [];
        _loadingPrinters = false;
        _printerDiscoveryNote =
            'Direct OS printer enumeration is unavailable here — you can still type a printer name below or use the System Print Dialog.';
      });
    }
  }

  Future<void> _updateConfig(
    RestaurantConfig Function(RestaurantConfig current) mutate, {
    String? auditMessage,
  }) async {
    try {
      final repo = ref.read(appDataProvider.notifier);
      final current = ref.read(restaurantConfigProvider);
      final next = mutate(current);
      await repo.updateLocalPrinterConfig(next);
      if (auditMessage != null) {
        unawaited(
          repo.logEvent(
            category: AuditCategory.webMenu,
            action: 'PRINTER_SETTINGS_UPDATED',
            message: auditMessage,
            metadata: {
              'paperSize': next.printerPaperSize.wireValue,
              'receiptStyle': next.receiptStyle.wireValue,
              'preferredPrinter': next.preferredPrinterName,
              'kitchenPrinter': next.kitchenPrinterName,
              'barPrinter': next.barPrinterName,
            },
          ),
        );
      }
      _flashSavedIndicator();
    } catch (e) {
      if (mounted) PgToast.error(context, 'Failed to save printer setting: $e');
    }
  }

  Future<void> _saveCustomTextAndQr() async {
    await _updateConfig(
      (c) => c.copyWith(
        receiptHeaderText: _headerTextCtrl.text.trim(),
        receiptPromoText: _promoTextCtrl.text.trim(),
        billFooterNote: _footerTextCtrl.text.trim().isEmpty
            ? 'Thank you for dining with us!'
            : _footerTextCtrl.text.trim(),
        customReceiptQrData: _qrDataCtrl.text.trim(),
        customReceiptQrLabel: _qrLabelCtrl.text.trim().isEmpty
            ? 'Scan to Pay or Review'
            : _qrLabelCtrl.text.trim(),
      ),
      auditMessage: 'Updated custom receipt text and QR configuration.',
    );
  }

  Future<void> _pickLogoImage() async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Select Restaurant Logo (PNG or JPG)',
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg'],
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        PgToast.warning(context, 'Could not read image bytes from file.');
        return;
      }
      if (bytes.length > 2 * 1024 * 1024) {
        PgToast.warning(context, 'Please choose a logo image under 2 MB.');
        return;
      }
      final b64 = base64Encode(bytes);
      await _updateConfig(
        (c) => c.copyWith(logoBase64: b64, printLogoOnReceipt: true),
        auditMessage: 'Updated receipt logo image.',
      );
    } catch (e) {
      if (mounted) PgToast.warning(context, 'Logo upload failed: $e');
    }
  }

  Future<void> _printTestSlip(RestaurantConfig config) async {
    if (_printingTest) return;
    setState(() => _printingTest = true);
    try {
      final now = DateTime.now().toUtc();
      final totalTax = config.gstEnabledByDefault
          ? PgFormatters.roundMoney(480 * config.defaultGstPercent / 100)
          : 0.0;
      final halfTax = PgFormatters.roundMoney(totalTax / 2);
      final sampleBill = BillModel(
        id: 'test-slip',
        billNumber: '${config.billPrefix}-TEST',
        orderType: OrderType.table,
        tableCode: 'T01',
        items: const [
          OrderLineItem(
            menuItemId: 'sample-1',
            name: 'Paneer Tikka Platter',
            qty: 1,
            unitPrice: 320,
            gstPercent: 5,
            notes: 'Medium spicy',
          ),
          OrderLineItem(
            menuItemId: 'sample-2',
            name: 'Butter Garlic Naan',
            qty: 2,
            unitPrice: 80,
            gstPercent: 5,
          ),
        ],
        subtotal: 480,
        gstEnabled: config.gstEnabledByDefault,
        cgstAmount: halfTax,
        sgstAmount: PgFormatters.roundMoney(totalTax - halfTax),
        totalTax: totalTax,
        grandTotal: PgFormatters.roundMoney(480 + totalTax),
        paymentMode: PaymentMode.upi,
        createdByUserId: 'test',
        createdByName: 'Counter Staff',
        createdAt: now,
      );

      await BillPrinterService.printBill(
        sampleBill,
        config,
        paperSize: config.printerPaperSize,
      );
      if (mounted) {
        final target = config.preferredPrinterName.isNotEmpty
            ? config.preferredPrinterName
            : config.printerPaperSize.label;
        PgToast.success(context, 'Test bill sent to $target');
      }
    } catch (e) {
      if (mounted) {
        PgToast.warning(context, 'Could not open OS print dialog: $e');
      }
    } finally {
      if (mounted) setState(() => _printingTest = false);
    }
  }

  Future<void> _printTestKitchenKot(RestaurantConfig config) async {
    if (_printingKotTest) return;
    setState(() => _printingKotTest = true);
    try {
      final now = DateTime.now().toUtc();
      final sampleTable = TableModel(
        id: 'test-t1',
        code: 'T04',
        name: 'Table 4',
        zone: 'Main Hall',
        capacity: 4,
        updatedAt: now,
      );
      final sampleKot = KotOrder(
        id: 'kot-test-1',
        kotNumber: 'KOT-TEST',
        sessionId: 'sess-test',
        tableId: 'test-t1',
        tableCode: 'T04',
        items: const [
          OrderLineItem(
            menuItemId: 'sample-1',
            name: 'Paneer Tikka Platter',
            qty: 1,
            unitPrice: 320,
            notes: 'Extra char, mint chutney',
          ),
          OrderLineItem(
            menuItemId: 'sample-2',
            name: 'Dal Makhani',
            qty: 1,
            unitPrice: 280,
            notes: 'Less butter',
          ),
        ],
        notes: 'VIP guest · Serve hot together',
        createdByUserId: 'test',
        createdByName: 'Rohan (Waiter)',
        createdAt: now,
        updatedAt: now,
      );

      await BillPrinterService.printKotTickets(
        kots: [sampleKot],
        table: sampleTable,
        config: config,
        stationKey: 'kitchen',
      );
      if (mounted) {
        final target = config.kitchenPrinterName.isNotEmpty
            ? config.kitchenPrinterName
            : 'Kitchen Print Dialog';
        PgToast.success(context, 'Test Kitchen KOT sent to $target');
      }
    } catch (e) {
      if (mounted) {
        PgToast.warning(context, 'Could not print Kitchen KOT: $e');
      }
    } finally {
      if (mounted) setState(() => _printingKotTest = false);
    }
  }

  /// Combines live OS printers + any manually saved printer names so user can
  /// always see and re-assign roles cleanly.
  List<_PrinterListEntry> _buildPrinterList(RestaurantConfig config) {
    final seen = <String>{};
    final out = <_PrinterListEntry>[];
    for (final p in _printers) {
      final key = p.name.trim().toLowerCase();
      if (key.isEmpty || !seen.add(key)) continue;
      out.add(
        _PrinterListEntry(
          name: p.name.trim(),
          subtitle: p.isDefault
              ? 'OS Default Printer · Connected'
              : (p.isAvailable ? 'Connected on PC' : 'Offline / Saved in OS'),
          isConnected: p.isAvailable,
          isOsDefault: p.isDefault,
        ),
      );
    }
    for (final saved in [
      config.preferredPrinterName,
      config.kitchenPrinterName,
      config.barPrinterName,
      config.dessertPrinterName,
    ]) {
      final clean = saved.trim();
      if (clean.isEmpty) continue;
      if (seen.add(clean.toLowerCase())) {
        out.add(
          _PrinterListEntry(
            name: clean,
            subtitle: 'Saved custom printer profile',
            isConnected: false,
            isOsDefault: false,
          ),
        );
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final config = state.config;
    _seedControllers(config);
    final cloud = state.cloudStatus;
    final syncSvc = ref.read(cloudSyncServiceProvider);
    final categories = state.menuCategories;
    final printerList = _buildPrinterList(config);

    // Build live preview config combining persisted toggles + unsaved text edits
    final previewConfig = config.copyWith(
      receiptHeaderText: _headerTextCtrl.text,
      receiptPromoText: _promoTextCtrl.text,
      billFooterNote: _footerTextCtrl.text,
      customReceiptQrData: _qrDataCtrl.text,
      customReceiptQrLabel: _qrLabelCtrl.text,
    );

    final hasKitchenPrinter = config.kitchenPrinterName.trim().isNotEmpty;

    return Scaffold(
      key: const Key('printers_setup_screen'),
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 1040;
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);

            final controlsColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ────────────────────────────────────────────────────────────
                // 1. CONNECTED PRINTERS & KITCHEN / STATION ROUTING
                // ────────────────────────────────────────────────────────────
                AppleSettingsGroup(
                  title: 'Connected Printers & Kitchen Routing',
                  footer:
                      'Tap Bill, Kitchen, Bar, or Dessert on any printer to route tickets automatically where your restaurant needs them.',
                  trailing: PgPressable(
                    onTap: _loadingPrinters ? null : _discoverPrinters,
                    borderRadius: AppRadius.pillBorder,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.refreshCw,
                            size: 13,
                            color: tokens.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _loadingPrinters ? 'Scanning...' : 'Scan Printers',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  showDividers: true,
                  dividerIndent: 16,
                  children: [
                    // Station Routing Summary Bar
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: _StationRoutingSummaryGrid(
                        config: config,
                        onClearStation: (station) {
                          _updateConfig(
                            (c) => switch (station) {
                              'bill' => c.copyWith(preferredPrinterName: ''),
                              'kitchen' => c.copyWith(kitchenPrinterName: ''),
                              'bar' => c.copyWith(barPrinterName: ''),
                              'dessert' => c.copyWith(dessertPrinterName: ''),
                              _ => c,
                            },
                            auditMessage: 'Cleared $station printer assignment.',
                          );
                        },
                      ),
                    ),
                    // Discovered & saved printers list
                    if (printerList.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: tokens.surfaceLowest,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                LucideIcons.printer,
                                size: 17,
                                color: tokens.textMuted,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _printerDiscoveryNote ??
                                    'No OS printers detected yet. Add a printer name below or click Scan Printers.',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 12.5,
                                  color: tokens.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      for (final p in printerList)
                        _PrinterRoleAssignRow(
                          entry: p,
                          isBill: config.preferredPrinterName.trim() == p.name,
                          isKitchen: config.kitchenPrinterName.trim() == p.name,
                          isBar: config.barPrinterName.trim() == p.name,
                          isDessert: config.dessertPrinterName.trim() == p.name,
                          onToggleRole: (role) {
                            _updateConfig(
                              (c) {
                                final isAlready = switch (role) {
                                  'bill' => c.preferredPrinterName.trim() == p.name,
                                  'kitchen' => c.kitchenPrinterName.trim() == p.name,
                                  'bar' => c.barPrinterName.trim() == p.name,
                                  'dessert' => c.dessertPrinterName.trim() == p.name,
                                  _ => false,
                                };
                                final nextVal = isAlready ? '' : p.name;
                                return switch (role) {
                                  'bill' => c.copyWith(preferredPrinterName: nextVal),
                                  'kitchen' => c.copyWith(kitchenPrinterName: nextVal),
                                  'bar' => c.copyWith(barPrinterName: nextVal),
                                  'dessert' => c.copyWith(dessertPrinterName: nextVal),
                                  _ => c,
                                };
                              },
                              auditMessage:
                                  'Updated $role printer assignment to "${p.name}".',
                            );
                          },
                        ),

                    // Add / Assign Custom Printer Name row (USB/LAN/Shared Windows printer)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick Assign Printer by Name (USB / LAN / Shared)',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: 240,
                                child: TextField(
                                  key: const Key('printer_manual_name_field'),
                                  controller: _manualPrinterCtrl,
                                  style: AppTextStyles.body.copyWith(
                                    fontSize: 13,
                                    color: tokens.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'e.g. Epson TM-T82 Kitchen',
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    filled: true,
                                    fillColor: tokens.surfaceLowest,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(11),
                                      borderSide: BorderSide(
                                        color: tokens.hairlineBorder,
                                      ),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(11),
                                      borderSide: BorderSide(
                                        color: tokens.hairlineBorder,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              PgButton(
                                key: const Key('printer_assign_kitchen_btn'),
                                label: 'Set Kitchen',
                                icon: LucideIcons.chefHat,
                                variant: PgButtonVariant.secondary,
                                compact: true,
                                onPressed: () {
                                  final name = _manualPrinterCtrl.text.trim();
                                  if (name.isEmpty) return;
                                  _manualPrinterCtrl.clear();
                                  _updateConfig(
                                    (c) => c.copyWith(
                                      kitchenPrinterName: name,
                                      autoRouteKotToKitchen: true,
                                    ),
                                    auditMessage:
                                        'Set Kitchen KOT printer to "$name".',
                                  );
                                },
                              ),
                              PgButton(
                                key: const Key('printer_assign_bill_btn'),
                                label: 'Set Bill',
                                icon: LucideIcons.receipt,
                                variant: PgButtonVariant.outline,
                                compact: true,
                                onPressed: () {
                                  final name = _manualPrinterCtrl.text.trim();
                                  if (name.isEmpty) return;
                                  _manualPrinterCtrl.clear();
                                  _updateConfig(
                                    (c) => c.copyWith(
                                      preferredPrinterName: name,
                                    ),
                                    auditMessage:
                                        'Set Bill Counter printer to "$name".',
                                  );
                                },
                              ),
                              PgButton(
                                label: 'Set Bar',
                                icon: LucideIcons.cupSoda,
                                variant: PgButtonVariant.outline,
                                compact: true,
                                onPressed: () {
                                  final name = _manualPrinterCtrl.text.trim();
                                  if (name.isEmpty) return;
                                  _manualPrinterCtrl.clear();
                                  _updateConfig(
                                    (c) => c.copyWith(barPrinterName: name),
                                    auditMessage:
                                        'Set Bar Station printer to "$name".',
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    AppleSettingsSwitchRow(
                      key: const Key('printer_auto_route_kitchen_switch'),
                      icon: LucideIcons.chefHat,
                      iconColor: const Color(0xFFFF9500),
                      title: 'Route KOTs Directly to Kitchen Printer',
                      subtitle: hasKitchenPrinter
                          ? 'KOTs send directly to "${config.kitchenPrinterName}" instead of Counter.'
                          : 'Select a Kitchen Printer above to print KOTs directly in the kitchen.',
                      value: config.autoRouteKotToKitchen,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(autoRouteKotToKitchen: v),
                      ),
                    ),
                    AppleSettingsSwitchRow(
                      key: const Key('printer_direct_silent_switch'),
                      icon: LucideIcons.zap,
                      iconColor: const Color(0xFF007AFF),
                      title: 'Direct Silent Print (Skip OS Dialog)',
                      subtitle:
                          'Send bills & KOTs straight to assigned thermal printers with zero popups.',
                      value: config.directSilentPrint,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(directSilentPrint: v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Category -> Station Printer Router (if menu categories exist)
                if (categories.isNotEmpty) ...[
                  AppleSettingsGroup(
                    title: 'Category-to-Station KOT Routing',
                    footer:
                        'Tap any menu category to choose whether its items print at Kitchen, Bar, Dessert, or Counter.',
                    showDividers: false,
                    padding: const EdgeInsets.all(14),
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final cat in categories)
                            _CategoryStationChip(
                              categoryName: cat.name,
                              station: config.categoryPrinterRoutes[cat.id] ??
                                  'kitchen',
                              onCycle: () {
                                const order = [
                                  'kitchen',
                                  'bar',
                                  'dessert',
                                  'counter',
                                ];
                                final curr =
                                    config.categoryPrinterRoutes[cat.id] ??
                                        'kitchen';
                                final next = order[(order.indexOf(curr) + 1) %
                                    order.length];
                                final updatedMap = Map<String, String>.from(
                                  config.categoryPrinterRoutes,
                                )..[cat.id] = next;
                                _updateConfig(
                                  (c) => c.copyWith(
                                    categoryPrinterRoutes: updatedMap,
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],

                // ────────────────────────────────────────────────────────────
                // 2. RECEIPT STYLE, PAPER WIDTH & TYPOGRAPHY
                // ────────────────────────────────────────────────────────────
                AppleSettingsGroup(
                  title: 'Receipt Style & Paper Customization',
                  footer:
                      'Switch templates, paper width, text scale, and divider style — watch the live preview update instantly.',
                  showDividers: true,
                  dividerIndent: 16,
                  children: [
                    // Paper Width cards
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: LayoutBuilder(
                        builder: (ctx, c) {
                          final stack = c.maxWidth < 460;
                          final cards = [
                            for (final size in PrinterPaperSize.values)
                              _PaperFormatCard(
                                key: Key('printer_paper_${size.name}'),
                                size: size,
                                selected: config.printerPaperSize == size,
                                onTap: () => _updateConfig(
                                  (curr) =>
                                      curr.copyWith(printerPaperSize: size),
                                  auditMessage:
                                      'Changed paper format to ${size.label}.',
                                ),
                              ),
                          ];
                          if (stack) {
                            return Column(
                              children: [
                                for (var i = 0; i < cards.length; i++) ...[
                                  cards[i],
                                  if (i < cards.length - 1)
                                    const SizedBox(height: 10),
                                ],
                              ],
                            );
                          }
                          return Row(
                            children: [
                              for (var i = 0; i < cards.length; i++) ...[
                                Expanded(child: cards[i]),
                                if (i < cards.length - 1)
                                  const SizedBox(width: 10),
                              ],
                            ],
                          );
                        },
                      ),
                    ),

                    // 4 Receipt Template Style Cards
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Receipt Design Style',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          LayoutBuilder(
                            builder: (ctx, c) {
                              final cols = c.maxWidth >= 520 ? 2 : 1;
                              final itemW = cols == 2
                                  ? (c.maxWidth - 10) / 2
                                  : c.maxWidth;
                              return Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  for (final style in ReceiptPrintStyle.values)
                                    SizedBox(
                                      width: itemW,
                                      child: _ReceiptStyleCard(
                                        key: Key('receipt_style_${style.name}'),
                                        style: style,
                                        selected: config.receiptStyle == style,
                                        onTap: () => _updateConfig(
                                          (curr) =>
                                              curr.copyWith(receiptStyle: style),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    // Text Size & Divider Style Segmented Pills
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SegmentedOptionRow<ReceiptFontSize>(
                            label: 'Text Size',
                            options: ReceiptFontSize.values,
                            selected: config.receiptFontSize,
                            labelOf: (e) => e.label,
                            onSelect: (v) => _updateConfig(
                              (c) => c.copyWith(receiptFontSize: v),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _SegmentedOptionRow<ReceiptDividerStyle>(
                            label: 'Divider Line',
                            options: ReceiptDividerStyle.values,
                            selected: config.receiptDividerStyle,
                            labelOf: (e) => e.label,
                            onSelect: (v) => _updateConfig(
                              (c) => c.copyWith(receiptDividerStyle: v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ────────────────────────────────────────────────────────────
                // 3. LOGO, CUSTOM QR & CUSTOM TEXT ON EVERY BILL
                // ────────────────────────────────────────────────────────────
                AppleSettingsGroup(
                  title: 'Logo, Custom QR & Text on Every Bill',
                  footer:
                      'Your logo, custom QR code (UPI / Feedback / Web Menu / Custom), and custom header/promo/footer text print automatically on every customer bill.',
                  showDividers: true,
                  dividerIndent: 16,
                  children: [
                    // Logo toggle + upload button
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          _LogoThumbPreview(logoBase64: config.logoBase64),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Print Restaurant Logo on Bills',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                                Text(
                                  config.hasLogo
                                      ? 'Custom logo uploaded · prints centered at top'
                                      : 'Upload PNG/JPG logo to brand every bill',
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 12,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PgButton(
                            key: const Key('printer_upload_logo_btn'),
                            label: config.hasLogo ? 'Change' : 'Upload',
                            icon: LucideIcons.upload,
                            variant: PgButtonVariant.outline,
                            compact: true,
                            onPressed: _pickLogoImage,
                          ),
                          const SizedBox(width: 8),
                          Switch.adaptive(
                            key: const Key('printer_logo_switch'),
                            value: config.printLogoOnReceipt,
                            activeTrackColor: tokens.primary,
                            onChanged: (v) => _updateConfig(
                              (c) => c.copyWith(printLogoOnReceipt: v),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Custom QR Studio
                    AppleSettingsSwitchRow(
                      key: const Key('printer_custom_qr_switch'),
                      icon: LucideIcons.qrCode,
                      iconColor: const Color(0xFF34C759),
                      title: 'Print Custom QR Code on Every Bill',
                      subtitle:
                          'Add a scannable UPI Payment QR, Google Review link, Web Menu, or custom text.',
                      value: config.printQrOnReceipt,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(printQrOnReceipt: v),
                      ),
                    ),
                    if (config.printQrOnReceipt)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SegmentedOptionRow<ReceiptQrMode>(
                              label: 'QR Type',
                              options: ReceiptQrMode.values,
                              selected: config.receiptQrMode,
                              labelOf: (e) => e.label,
                              onSelect: (mode) => _updateConfig(
                                (c) => c.copyWith(
                                  receiptQrMode: mode,
                                  customReceiptQrLabel: switch (mode) {
                                    ReceiptQrMode.upiPayment =>
                                      'Scan to Pay via UPI',
                                    ReceiptQrMode.webMenu =>
                                      'Scan for Live Menu',
                                    ReceiptQrMode.feedbackUrl =>
                                      'Rate Us on Google',
                                    ReceiptQrMode.customText => 'Scan QR Code',
                                  },
                                ),
                              ).then((_) {
                                if (mounted) {
                                  _qrLabelCtrl.text = ref
                                      .read(restaurantConfigProvider)
                                      .customReceiptQrLabel;
                                  setState(() {});
                                }
                              }),
                            ),
                            const SizedBox(height: 12),
                            _StyledTextField(
                              fieldKey: const Key(
                                'printer_custom_qr_data_field',
                              ),
                              controller: _qrDataCtrl,
                              label: switch (config.receiptQrMode) {
                                ReceiptQrMode.upiPayment =>
                                  'UPI ID (VPA) or UPI Payment Link',
                                ReceiptQrMode.webMenu =>
                                  'Web Menu URL (leave blank for default)',
                                ReceiptQrMode.feedbackUrl =>
                                  'Google Review / Feedback URL',
                                ReceiptQrMode.customText =>
                                  'Custom QR Text, Promo Code or Link',
                              },
                              hint: switch (config.receiptQrMode) {
                                ReceiptQrMode.upiPayment =>
                                  'e.g. gulmoharbistro@okicici (auto-fills bill total!)',
                                ReceiptQrMode.webMenu =>
                                  'https://order.plategrid.in/your-resto',
                                ReceiptQrMode.feedbackUrl =>
                                  'https://g.page/r/your-restaurant/review',
                                ReceiptQrMode.customText =>
                                  'Any custom URL, Wi-Fi code or message',
                              },
                              icon: LucideIcons.qrCode,
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 10),
                            _StyledTextField(
                              fieldKey: const Key(
                                'printer_custom_qr_label_field',
                              ),
                              controller: _qrLabelCtrl,
                              label: 'QR Caption Text (Printed Above QR)',
                              hint: 'e.g. Scan to Pay via UPI',
                              icon: LucideIcons.tag,
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                      ),

                    // Custom Text Inputs (Header, Promo, Footer)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _StyledTextField(
                            fieldKey: const Key('printer_header_text_field'),
                            controller: _headerTextCtrl,
                            label: 'Custom Header Tagline (Top of Every Bill)',
                            hint: 'e.g. Pure Veg Family Kitchen · Est. 2021',
                            icon: LucideIcons.type,
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 10),
                          _StyledTextField(
                            fieldKey: const Key('printer_promo_text_field'),
                            controller: _promoTextCtrl,
                            label:
                                'Custom Notice / Wi-Fi / Offer Text (Bottom)',
                            hint:
                                'e.g. Free Wi-Fi: GulmoharGuest · 10% off weekday lunch',
                            icon: LucideIcons.sparkles,
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 10),
                          _StyledTextField(
                            fieldKey: const Key('printer_footer_text_field'),
                            controller: _footerTextCtrl,
                            label: 'Thank You Footer Line',
                            hint: 'Thank you for dining with us! Visit again.',
                            icon: LucideIcons.heart,
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: PgButton(
                              key: const Key('printer_save_custom_text_btn'),
                              label: 'Save Text & QR',
                              icon: LucideIcons.check,
                              compact: true,
                              onPressed: _saveCustomTextAndQr,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Receipt Content Toggles
                    AppleSettingsSwitchRow(
                      icon: LucideIcons.percent,
                      iconColor: const Color(0xFFB68524),
                      title: 'Show CGST / SGST Breakdown',
                      subtitle:
                          'Print itemized tax split and GSTIN on customer invoices.',
                      value: config.printGstBreakdown,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(printGstBreakdown: v),
                      ),
                    ),
                    AppleSettingsSwitchRow(
                      icon: LucideIcons.userCheck,
                      iconColor: const Color(0xFF5856D6),
                      title: 'Show Table Number & Cashier Name',
                      subtitle:
                          'Displays table code, order type, and attending staff.',
                      value: config.showTableAndStaffOnBill,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(showTableAndStaffOnBill: v),
                      ),
                    ),
                    AppleSettingsSwitchRow(
                      icon: LucideIcons.clock,
                      iconColor: const Color(0xFF007AFF),
                      title: 'Show Date & Order Timestamp',
                      subtitle: 'Prints bill date and exact checkout time.',
                      value: config.showOrderTimeOnBill,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(showOrderTimeOnBill: v),
                      ),
                    ),
                    AppleSettingsSwitchRow(
                      icon: LucideIcons.stickyNote,
                      iconColor: const Color(0xFF008771),
                      title: 'Show Item Cooking Notes',
                      subtitle:
                          'Include guest dish instructions on printed receipts.',
                      value: config.showItemNotesOnBill,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(showItemNotesOnBill: v),
                      ),
                    ),
                    AppleSettingsSwitchRow(
                      icon: LucideIcons.bold,
                      iconColor: const Color(0xFF1D1D1F),
                      title: 'Emphasize Grand Total',
                      subtitle: 'Larger bold typography for the payable total.',
                      value: config.boldGrandTotalOnBill,
                      onChanged: (v) => _updateConfig(
                        (c) => c.copyWith(boldGrandTotalOnBill: v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // ────────────────────────────────────────────────────────────
                // 4. AUTO-PRINT DISPATCH & COPY COUNTS
                // ────────────────────────────────────────────────────────────
                AppleSettingsGroup(
                  title: 'Counter Auto-Print & Copy Counts',
                  footer: cloud.isPaired
                      ? 'Auto-print dispatch is deduplicated locally via SQLite so tickets never print twice.'
                      : 'Pair this Counter PC in Cloud & Sync to auto-print wireless waiter KOTs & bills.',
                  children: [
                    AppleSettingsSwitchRow(
                      key: const Key('printer_auto_kot_switch'),
                      icon: LucideIcons.chefHat,
                      iconColor: const Color(0xFFFF9500),
                      title: 'Auto-Print Incoming Kitchen KOTs',
                      subtitle:
                          'Print new table & QR kitchen tickets automatically on arrival.',
                      value: cloud.autoPrintKots,
                      onChanged: cloud.isPaired
                          ? (v) => syncSvc.updateDeviceSettings(
                              autoPrintKots: v,
                              isPrintHost: v || cloud.autoPrintBills,
                            )
                          : null,
                    ),
                    AppleSettingsSwitchRow(
                      key: const Key('printer_auto_bill_switch'),
                      icon: LucideIcons.receipt,
                      iconColor: const Color(0xFF007AFF),
                      title: 'Auto-Print Settled Bills',
                      subtitle:
                          'Trigger receipt printing immediately when bills are settled.',
                      value: cloud.autoPrintBills,
                      onChanged: cloud.isPaired
                          ? (v) => syncSvc.updateDeviceSettings(
                              autoPrintBills: v,
                              isPrintHost: v || cloud.autoPrintKots,
                            )
                          : null,
                    ),
                    _CopyStepperRow(
                      key: const Key('printer_kot_copies_row'),
                      icon: LucideIcons.copy,
                      iconColor: const Color(0xFF5856D6),
                      title: 'Kitchen KOT Copies',
                      subtitle: 'Print extra copy for pass / expediter',
                      value: config.kotPrintCopies,
                      onChanged: (next) => _updateConfig(
                        (c) => c.copyWith(kotPrintCopies: next),
                      ),
                    ),
                    _CopyStepperRow(
                      key: const Key('printer_bill_copies_row'),
                      icon: LucideIcons.files,
                      iconColor: const Color(0xFF008771),
                      title: 'Customer Receipt Copies',
                      subtitle: 'Customer copy + optional counter duplicate',
                      value: config.billPrintCopies,
                      onChanged: (next) => _updateConfig(
                        (c) => c.copyWith(billPrintCopies: next),
                      ),
                    ),
                  ],
                ),
              ],
            );

            final previewColumn = _LiveThermalReceiptPreview(
              config: previewConfig,
              showKot: _previewKotMode,
              onToggleMode: (isKot) => setState(() => _previewKotMode = isKot),
            );

            return SingleChildScrollView(
              padding: pad.copyWith(top: 14, bottom: 40),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AppleSettingsBackBar(
                        currentTitle: 'Printers & Receipt Setup',
                      ),
                      const SizedBox(height: 14),
                      AppleSettingsHeroCard(
                        icon: LucideIcons.printer,
                        accentColor: const Color(0xFF5856D6),
                        title: 'Printers & Receipt Setup',
                        subtitle:
                            'Connect Counter, Kitchen, Bar & Station printers, customize receipt styles, add your logo, custom QR, and bill text.',
                        badges: [
                          AppleStatusPill(
                            label: config.printerPaperSize.label,
                            color: tokens.primary,
                            icon: LucideIcons.fileText,
                          ),
                          AppleStatusPill(
                            label: config.receiptStyle.label,
                            color: const Color(0xFF5856D6),
                            icon: LucideIcons.sparkles,
                          ),
                          AppleStatusPill(
                            label: hasKitchenPrinter
                                ? 'Kitchen: ${config.kitchenPrinterName}'
                                : 'Kitchen Printer Unset',
                            color: hasKitchenPrinter
                                ? tokens.success
                                : const Color(0xFFFF9500),
                            showDot: true,
                          ),
                          if (_recentlySaved)
                            AppleStatusPill(
                              key: const Key('printer_saved_pill'),
                              label: 'Saved',
                              color: tokens.success,
                              icon: LucideIcons.check,
                            ),
                        ],
                        actions: [
                          PgButton(
                            key: const Key('printer_test_kot_btn'),
                            label: 'Test Kitchen KOT',
                            icon: LucideIcons.chefHat,
                            variant: PgButtonVariant.outline,
                            isLoading: _printingKotTest,
                            onPressed: () => _printTestKitchenKot(previewConfig),
                          ),
                          PgButton(
                            key: const Key('printer_test_slip_btn'),
                            label: 'Test Bill Print',
                            icon: LucideIcons.printer,
                            isLoading: _printingTest,
                            onPressed: () => _printTestSlip(previewConfig),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 63, child: controlsColumn),
                            const SizedBox(width: 22),
                            Expanded(flex: 37, child: previewColumn),
                          ],
                        )
                      else ...[
                        controlsColumn,
                        const SizedBox(height: 20),
                        previewColumn,
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PrinterListEntry {
  const _PrinterListEntry({
    required this.name,
    required this.subtitle,
    required this.isConnected,
    required this.isOsDefault,
  });

  final String name;
  final String subtitle;
  final bool isConnected;
  final bool isOsDefault;
}

class _StationRoutingSummaryGrid extends StatelessWidget {
  const _StationRoutingSummaryGrid({
    required this.config,
    required this.onClearStation,
  });

  final RestaurantConfig config;
  final ValueChanged<String> onClearStation;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final stations = [
      (
        id: 'bill',
        label: 'Counter / Bill',
        icon: LucideIcons.receipt,
        color: tokens.primary,
        value: config.preferredPrinterName.trim(),
        fallback: 'System Print Dialog',
      ),
      (
        id: 'kitchen',
        label: 'Kitchen KOT',
        icon: LucideIcons.chefHat,
        color: const Color(0xFFFF9500),
        value: config.kitchenPrinterName.trim(),
        fallback: 'Same as Counter',
      ),
      (
        id: 'bar',
        label: 'Bar / Drinks',
        icon: LucideIcons.cupSoda,
        color: const Color(0xFF5856D6),
        value: config.barPrinterName.trim(),
        fallback: 'Routes to Kitchen',
      ),
      (
        id: 'dessert',
        label: 'Dessert / Bakery',
        icon: LucideIcons.cakeSlice,
        color: const Color(0xFF34C759),
        value: config.dessertPrinterName.trim(),
        fallback: 'Routes to Kitchen',
      ),
    ];

    return LayoutBuilder(
      builder: (ctx, c) {
        final cols = c.maxWidth >= 520 ? 2 : 1;
        final w = cols == 2 ? (c.maxWidth - 10) / 2 : c.maxWidth;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final s in stations)
              Container(
                key: Key('station_route_card_${s.id}'),
                width: w,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surfaceLowest,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: s.value.isNotEmpty
                        ? s.color.withValues(alpha: 0.35)
                        : tokens.hairlineBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: s.color.withValues(
                          alpha: tokens.isDark ? 0.20 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      alignment: Alignment.center,
                      child: Icon(s.icon, size: 15, color: s.color),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.label,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tokens.textSecondary,
                            ),
                          ),
                          Text(
                            s.value.isNotEmpty ? s.value : s.fallback,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: s.value.isNotEmpty
                                  ? tokens.textPrimary
                                  : tokens.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (s.value.isNotEmpty)
                      IconButton(
                        tooltip: 'Clear ${s.label} printer',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => onClearStation(s.id),
                        icon: Icon(
                          LucideIcons.x,
                          size: 14,
                          color: tokens.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PrinterRoleAssignRow extends StatelessWidget {
  const _PrinterRoleAssignRow({
    required this.entry,
    required this.isBill,
    required this.isKitchen,
    required this.isBar,
    required this.isDessert,
    required this.onToggleRole,
  });

  final _PrinterListEntry entry;
  final bool isBill;
  final bool isKitchen;
  final bool isBar;
  final bool isDessert;
  final ValueChanged<String> onToggleRole;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final anyAssigned = isBill || isKitchen || isBar || isDessert;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: (anyAssigned ? tokens.primary : tokens.textMuted)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.printer,
                  size: 16,
                  color: anyAssigned ? tokens.primary : tokens.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: tokens.textPrimary,
                      ),
                    ),
                    Text(
                      entry.subtitle,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (entry.isConnected)
                AppleStatusPill(
                  label: 'Online',
                  color: tokens.success,
                  showDot: true,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _RoleToggleChip(
                label: 'Bill Counter',
                icon: LucideIcons.receipt,
                selected: isBill,
                color: tokens.primary,
                onTap: () => onToggleRole('bill'),
              ),
              _RoleToggleChip(
                label: 'Kitchen KOT',
                icon: LucideIcons.chefHat,
                selected: isKitchen,
                color: const Color(0xFFFF9500),
                onTap: () => onToggleRole('kitchen'),
              ),
              _RoleToggleChip(
                label: 'Bar / Drinks',
                icon: LucideIcons.cupSoda,
                selected: isBar,
                color: const Color(0xFF5856D6),
                onTap: () => onToggleRole('bar'),
              ),
              _RoleToggleChip(
                label: 'Dessert',
                icon: LucideIcons.cakeSlice,
                selected: isDessert,
                color: const Color(0xFF34C759),
                onTap: () => onToggleRole('dessert'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoleToggleChip extends StatelessWidget {
  const _RoleToggleChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgPressable(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, const Duration(milliseconds: 140)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: tokens.isDark ? 0.24 : 0.14)
              : tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? color : tokens.hairlineBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? LucideIcons.check : icon,
              size: 12.5,
              color: selected ? color : tokens.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? color : tokens.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryStationChip extends StatelessWidget {
  const _CategoryStationChip({
    required this.categoryName,
    required this.station,
    required this.onCycle,
  });

  final String categoryName;
  final String station;
  final VoidCallback onCycle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final (label, color) = switch (station) {
      'bar' => ('Bar', const Color(0xFF5856D6)),
      'dessert' => ('Dessert', const Color(0xFF34C759)),
      'counter' => ('Counter', tokens.primary),
      _ => ('Kitchen', const Color(0xFFFF9500)),
    };
    return PgPressable(
      onTap: onCycle,
      borderRadius: AppRadius.pillBorder,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              categoryName,
              style: AppTextStyles.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(width: 7),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: tokens.isDark ? 0.24 : 0.14),
                borderRadius: AppRadius.pillBorder,
              ),
              child: Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptStyleCard extends StatelessWidget {
  const _ReceiptStyleCard({
    super.key,
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final ReceiptPrintStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final icon = switch (style) {
      ReceiptPrintStyle.classic => LucideIcons.receipt,
      ReceiptPrintStyle.modern => LucideIcons.sparkles,
      ReceiptPrintStyle.compact => LucideIcons.minimize2,
      ReceiptPrintStyle.detailedGst => LucideIcons.fileSpreadsheet,
    };

    return PgPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: PgMotion.duration(context, const Duration(milliseconds: 160)),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? tokens.primary.withValues(alpha: tokens.isDark ? 0.20 : 0.09)
              : tokens.surfaceLowest,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: (selected ? tokens.primary : tokens.textSecondary)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: 16,
                color: selected ? tokens.primary : tokens.textSecondary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    style.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                  Text(
                    style.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(LucideIcons.checkCircle2, size: 16, color: tokens.primary),
          ],
        ),
      ),
    );
  }
}

class _SegmentedOptionRow<T> extends StatelessWidget {
  const _SegmentedOptionRow({
    required this.label,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onSelect,
  });

  final String label;
  final List<T> options;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tokens.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: tokens.surfaceLowest,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final opt in options)
                    PgPressable(
                      onTap: () => onSelect(opt),
                      borderRadius: AppRadius.pillBorder,
                      child: AnimatedContainer(
                        duration: PgMotion.duration(
                          context,
                          const Duration(milliseconds: 140),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: opt == selected
                              ? tokens.surfaceCard
                              : Colors.transparent,
                          borderRadius: AppRadius.pillBorder,
                          boxShadow: opt == selected
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.06),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : const [],
                        ),
                        child: Text(
                          labelOf(opt),
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            fontWeight: opt == selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: opt == selected
                                ? tokens.textPrimary
                                : tokens.textSecondary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StyledTextField extends StatelessWidget {
  const _StyledTextField({
    this.fieldKey,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.onChanged,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tokens.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        TextField(
          key: fieldKey,
          controller: controller,
          onChanged: onChanged,
          style: AppTextStyles.body.copyWith(
            fontSize: 13,
            color: tokens.textPrimary,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            prefixIcon: Icon(icon, size: 15, color: tokens.textMuted),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            filled: true,
            fillColor: tokens.surfaceLowest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: tokens.hairlineBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: tokens.hairlineBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: tokens.primary, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }
}

class _LogoThumbPreview extends StatelessWidget {
  const _LogoThumbPreview({required this.logoBase64});

  final String? logoBase64;

  Uint8List? _decode() {
    final raw = logoBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final clean = raw.contains(',') ? raw.split(',').last : raw;
      return base64Decode(clean);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bytes = _decode();
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      child: bytes != null && bytes.isNotEmpty
          ? Image.memory(bytes, width: 34, height: 34, fit: BoxFit.contain)
          : Icon(LucideIcons.image, size: 17, color: tokens.textSecondary),
    );
  }
}

class _PaperFormatCard extends StatelessWidget {
  const _PaperFormatCard({
    super.key,
    required this.size,
    required this.selected,
    required this.onTap,
  });

  final PrinterPaperSize size;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final subtitle = switch (size) {
      PrinterPaperSize.mm58 => 'Compact · 32 chars/line',
      PrinterPaperSize.mm80 => 'Standard POS · 48 chars',
      PrinterPaperSize.a4 => 'Full Tax Invoice Sheet',
    };
    return PgPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: PgMotion.duration(context, const Duration(milliseconds: 160)),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: selected
              ? tokens.primary.withValues(alpha: tokens.isDark ? 0.20 : 0.10)
              : tokens.surfaceLowest,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  size == PrinterPaperSize.a4
                      ? LucideIcons.fileText
                      : LucideIcons.receipt,
                  size: 16,
                  color: selected ? tokens.primary : tokens.textSecondary,
                ),
                const Spacer(),
                if (selected)
                  Icon(
                    LucideIcons.checkCircle2,
                    size: 16,
                    color: tokens.primary,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              size.label,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CopyStepperRow extends StatelessWidget {
  const _CopyStepperRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 17, color: iconColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.surfaceLowest,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StepIconBtn(
                  icon: LucideIcons.minus,
                  enabled: value > 1,
                  onTap: () => onChanged(value - 1),
                ),
                SizedBox(
                  width: 32,
                  child: Text(
                    '$value',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.monoMedium.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                _StepIconBtn(
                  icon: LucideIcons.plus,
                  enabled: value < 5,
                  onTap: () => onChanged(value + 1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepIconBtn extends StatelessWidget {
  const _StepIconBtn({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: enabled ? tokens.surfaceCard : Colors.transparent,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 13,
          color: enabled
              ? tokens.textPrimary
              : tokens.textMuted.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}

class _LiveThermalReceiptPreview extends StatelessWidget {
  const _LiveThermalReceiptPreview({
    required this.config,
    required this.showKot,
    required this.onToggleMode,
  });

  final RestaurantConfig config;
  final bool showKot;
  final ValueChanged<bool> onToggleMode;

  Uint8List? _decodeLogo() {
    final raw = config.logoBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      final clean = raw.contains(',') ? raw.split(',').last : raw;
      return base64Decode(clean);
    } catch (_) {
      return null;
    }
  }

  Widget _buildDivider() {
    switch (config.receiptDividerStyle) {
      case ReceiptDividerStyle.solid:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 5),
          child: Divider(height: 1, thickness: 1, color: Color(0xFF9E9EA4)),
        );
      case ReceiptDividerStyle.dotted:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 3),
          child: Text(
            '· · · · · · · · · · · · · · · · · · · · ·',
            maxLines: 1,
            overflow: TextOverflow.clip,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 9.5, color: Color(0xFFAEAEB2)),
          ),
        );
      case ReceiptDividerStyle.minimal:
        return const SizedBox(height: 6);
      case ReceiptDividerStyle.dashed:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 3),
          child: Text(
            '- - - - - - - - - - - - - - - - - - - - -',
            maxLines: 1,
            overflow: TextOverflow.clip,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 9.5, color: Color(0xFFAEAEB2)),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final is58 = config.printerPaperSize == PrinterPaperSize.mm58;
    final isA4 = config.printerPaperSize == PrinterPaperSize.a4;
    final isModern = config.receiptStyle == ReceiptPrintStyle.modern;
    final isCompact = config.receiptStyle == ReceiptPrintStyle.compact;
    final isDetailedGst = config.receiptStyle == ReceiptPrintStyle.detailedGst;
    final paperWidth = is58 ? 252.0 : (isA4 ? 326.0 : 290.0);
    final curr = config.currencySymbol.trim().isEmpty
        ? '₹'
        : config.currencySymbol;
    const subtotal = 480.0;
    final gstAmt = config.gstEnabledByDefault
        ? PgFormatters.roundMoney(subtotal * config.defaultGstPercent / 100)
        : 0.0;
    final total = subtotal + gstAmt;

    final fontSizeDelta = switch (config.receiptFontSize) {
      ReceiptFontSize.small => -1.0,
      ReceiptFontSize.medium => 0.0,
      ReceiptFontSize.large => 1.2,
    };
    final baseFontSize = (is58 ? 10.5 : 11.5) + fontSizeDelta;
    final logoBytes = config.printLogoOnReceipt ? _decodeLogo() : null;
    final qrPayload = config.printQrOnReceipt
        ? config.resolvedReceiptQrPayload(
            billAmount: total,
            billNumber: '${config.billPrefix}-0108',
          )
        : '';

    return AppleSettingsGroup(
      title: 'Live Print Preview',
      trailing: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PreviewTabChip(
              label: 'Bill',
              selected: !showKot,
              onTap: () => onToggleMode(false),
            ),
            _PreviewTabChip(
              label: 'Kitchen KOT',
              selected: showKot,
              onTap: () => onToggleMode(true),
            ),
          ],
        ),
      ),
      footer: showKot
          ? 'Routes to ${config.kitchenPrinterName.trim().isNotEmpty ? config.kitchenPrinterName.trim() : "default printer"} · ${config.kotPrintCopies} cop${config.kotPrintCopies == 1 ? "y" : "ies"}'
          : '${config.receiptStyle.label} · ${config.printerPaperSize.label} · ${config.billPrintCopies} cop${config.billPrintCopies == 1 ? "y" : "ies"}',
      showDividers: false,
      padding: const EdgeInsets.all(18),
      children: [
        Center(
          child: AnimatedContainer(
            duration: PgMotion.duration(
              context,
              const Duration(milliseconds: 220),
            ),
            curve: Curves.easeOutCubic,
            width: paperWidth,
            padding: EdgeInsets.symmetric(
              horizontal: isCompact ? 14 : 18,
              vertical: isCompact ? 14 : 20,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFDF9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black.withValues(alpha: 0.12)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: tokens.isDark ? 0.36 : 0.08,
                  ),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: DefaultTextStyle(
              style: (isModern ? AppTextStyles.body : AppTextStyles.monoSmall)
                  .copyWith(
                    fontSize: baseFontSize,
                    color: const Color(0xFF1D1D1F),
                    height: isCompact ? 1.25 : 1.45,
                  ),
              child: showKot
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'KITCHEN ORDER TICKET',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        Text(
                          'TABLE T04 · MAIN HALL',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: baseFontSize + 1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        _buildDivider(),
                        const _ReceiptLine('KOT-0042', '08:14 PM'),
                        const Text(
                          'Waiter: Rohan · Station: Kitchen',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF5A5A60),
                          ),
                        ),
                        _buildDivider(),
                        const Text(
                          '1x Paneer Tikka Platter',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const Padding(
                          padding: EdgeInsets.only(left: 10),
                          child: Text(
                            'Note: Extra char, mint chutney',
                            style: TextStyle(
                              fontSize: 10,
                              color: Color(0xFF5A5A60),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '2x Butter Garlic Naan',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '1x Dal Makhani',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        _buildDivider(),
                        Text(
                          'Printer: ${config.kitchenPrinterName.trim().isNotEmpty ? config.kitchenPrinterName.trim() : "System Default"}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10,
                            color: Color(0xFF5A5A60),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (config.printLogoOnReceipt) ...[
                          Center(
                            child: logoBytes != null && logoBytes.isNotEmpty
                                ? Image.memory(
                                    logoBytes,
                                    width: 44,
                                    height: 44,
                                    fit: BoxFit.contain,
                                  )
                                : const Icon(
                                    LucideIcons.utensils,
                                    size: 22,
                                    color: Color(0xFF1D1D1F),
                                  ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        Text(
                          config.name.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: (is58 ? 12.5 : 14.5) + fontSizeDelta,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF1D1D1F),
                          ),
                        ),
                        if (config.receiptHeaderText.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              config.receiptHeaderText.trim(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF48484A),
                              ),
                            ),
                          ),
                        if (config.address.trim().isNotEmpty)
                          Text(
                            config.address.trim(),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Color(0xFF5A5A60),
                            ),
                          ),
                        if (config.gstin.trim().isNotEmpty)
                          Text(
                            'GSTIN: ${config.gstin}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (config.fssaiNumber.trim().isNotEmpty)
                          Text(
                            'FSSAI: ${config.fssaiNumber}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 10),
                          ),
                        _buildDivider(),
                        if (isDetailedGst)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 3),
                            child: Text(
                              'GST TAX INVOICE',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Bill: ${config.billPrefix}-0108',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (config.showTableAndStaffOnBill)
                              const Text('T01 · Rohan'),
                          ],
                        ),
                        if (config.showOrderTimeOnBill)
                          const Text(
                            '01 Jan 2027 · 08:25 PM',
                            style: TextStyle(
                              fontSize: 9.5,
                              color: Color(0xFF5A5A60),
                            ),
                          ),
                        _buildDivider(),
                        const _ReceiptLine('1x Paneer Tikka', '₹320'),
                        if (config.showItemNotesOnBill)
                          const Padding(
                            padding: EdgeInsets.only(left: 8),
                            child: Text(
                              'Note: Medium spicy',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: Color(0xFF636366),
                              ),
                            ),
                          ),
                        const _ReceiptLine('2x Butter Naan', '₹160'),
                        _buildDivider(),
                        _ReceiptLine(
                          'Subtotal',
                          '$curr${subtotal.toStringAsFixed(0)}',
                        ),
                        if (config.printGstBreakdown &&
                            config.gstEnabledByDefault) ...[
                          _ReceiptLine(
                            'CGST ${(config.defaultGstPercent / 2).toStringAsFixed(1)}%',
                            '$curr${(gstAmt / 2).toStringAsFixed(2)}',
                          ),
                          _ReceiptLine(
                            'SGST ${(config.defaultGstPercent / 2).toStringAsFixed(1)}%',
                            '$curr${(gstAmt / 2).toStringAsFixed(2)}',
                          ),
                        ],
                        const SizedBox(height: 5),
                        Container(
                          padding: isModern
                              ? const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                )
                              : EdgeInsets.zero,
                          decoration: isModern
                              ? BoxDecoration(
                                  color: const Color(0xFFF2F2F7),
                                  borderRadius: BorderRadius.circular(8),
                                )
                              : null,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'GRAND TOTAL',
                                  style: TextStyle(
                                    fontWeight: config.boldGrandTotalOnBill
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    fontSize: config.boldGrandTotalOnBill
                                        ? baseFontSize + 2
                                        : baseFontSize + 0.5,
                                  ),
                                ),
                              ),
                              Text(
                                '$curr${total.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontWeight: config.boldGrandTotalOnBill
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  fontSize: config.boldGrandTotalOnBill
                                      ? baseFontSize + 2
                                      : baseFontSize + 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (qrPayload.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          _buildDivider(),
                          if (config.customReceiptQrLabel.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                config.customReceiptQrLabel.trim(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          Center(
                            child: QrImageView(
                              key: const Key('preview_custom_qr_image'),
                              data: qrPayload,
                              size: 86,
                              backgroundColor: Colors.white,
                              eyeStyle: const QrEyeStyle(
                                eyeShape: QrEyeShape.square,
                                color: Color(0xFF1D1D1F),
                              ),
                              dataModuleStyle: const QrDataModuleStyle(
                                dataModuleShape: QrDataModuleShape.square,
                                color: Color(0xFF1D1D1F),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        if (config.receiptPromoText.trim().isNotEmpty) ...[
                          Text(
                            config.receiptPromoText.trim(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF48484A),
                            ),
                          ),
                          const SizedBox(height: 3),
                        ],
                        Text(
                          config.billFooterNote.trim().isEmpty
                              ? 'Thank you for dining with us!'
                              : config.billFooterNote.trim(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF5A5A60),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PreviewTabChip extends StatelessWidget {
  const _PreviewTabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, const Duration(milliseconds: 140)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? tokens.surfaceCard : Colors.transparent,
          borderRadius: AppRadius.pillBorder,
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? tokens.textPrimary : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ReceiptLine extends StatelessWidget {
  const _ReceiptLine(this.left, this.right);

  final String left;
  final String right;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          Expanded(
            child: Text(left, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text(right),
        ],
      ),
    );
  }
}
