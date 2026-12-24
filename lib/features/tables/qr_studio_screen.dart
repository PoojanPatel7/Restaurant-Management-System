import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'qr_pdf_service.dart';
import 'widgets/qr_customization_panel.dart';
import 'widgets/qr_live_preview_stage.dart';
import 'widgets/qr_studio_header.dart';
import 'widgets/qr_studio_models.dart';
import 'widgets/qr_table_selector_pane.dart';

/// 3-Column QR Studio & Printable Standee Designer.
///
/// Bound directly to live Riverpod providers (`tablesProvider`,
/// `lanStatusProvider`, `restaurantConfigProvider`).
class QrStudioScreen extends ConsumerStatefulWidget {
  const QrStudioScreen({super.key, this.initialTableId});

  final String? initialTableId;

  @override
  ConsumerState<QrStudioScreen> createState() => _QrStudioScreenState();
}

class _QrStudioScreenState extends ConsumerState<QrStudioScreen> {
  final GlobalKey _cardRepaintKey = GlobalKey();
  final TextEditingController _wifiSsidCtrl = TextEditingController();

  String? _activeTableId;
  final Set<String> _selectedExportIds = <String>{};
  QrCardDesignConfig _designConfig = const QrCardDesignConfig();
  bool _initialized = false;

  @override
  void dispose() {
    _wifiSsidCtrl.dispose();
    super.dispose();
  }

  void _ensureInitialized(List<TableModel> tables, RestaurantConfig config) {
    if (!_initialized) {
      _initialized = true;
      final defaultSsid = (config.guestWifiSsid ?? '').trim().isNotEmpty
          ? config.guestWifiSsid!.trim()
          : config.wifiSsid.trim();
      _wifiSsidCtrl.text = defaultSsid;
      _designConfig = QrCardDesignConfig(
        format: QrPrintFormat.tableTent,
        surface: QrCardSurface.fromWire(config.qrCardTheme),
        accent: QrAccentPreset.fromWire(config.qrAccentPreset),
        showGuestWifi: config.qrShowWifi ?? false,
        guestWifiSsid: defaultSsid,
        showTableBadge: config.qrShowTableBadge ?? true,
      );
    }

    if (tables.isEmpty) {
      _activeTableId = null;
      _selectedExportIds.clear();
      return;
    }

    final validIds = tables.map((t) => t.id).toSet();
    _selectedExportIds.removeWhere((id) => !validIds.contains(id));

    if (_activeTableId == null || !tables.any((t) => t.id == _activeTableId)) {
      final preferred = widget.initialTableId != null
          ? tables.where((t) => t.id == widget.initialTableId).firstOrNull
          : null;
      _activeTableId = (preferred ?? tables.first).id;
      if (_selectedExportIds.isEmpty) {
        _selectedExportIds.addAll(tables.map((t) => t.id));
      }
    }
  }

  String _urlForTable(
    TableModel table,
    LanStatus lanStatus,
    RestaurantConfig config,
  ) {
    final alias = config.hostAlias.trim();
    final host = alias.isNotEmpty && PgValidators.isValidLocalHostname(alias)
        ? alias
        : (lanStatus.hostIp.trim().isNotEmpty
              ? lanStatus.hostIp.trim()
              : '127.0.0.1');
    final port = lanStatus.port > 0 ? lanStatus.port : config.lanPort;
    return QrPdfService.buildSignedOrderUrl(
      host: host,
      port: port,
      table: table,
      config: config,
    );
  }

  String _hostPortLabel(LanStatus lanStatus, RestaurantConfig config) {
    final alias = config.hostAlias.trim();
    final host = alias.isNotEmpty && PgValidators.isValidLocalHostname(alias)
        ? alias
        : (lanStatus.hostIp.trim().isNotEmpty
              ? lanStatus.hostIp.trim()
              : '127.0.0.1');
    final port = lanStatus.port > 0 ? lanStatus.port : config.lanPort;
    return '$host:$port';
  }

  QrTentPrintItem _printItemFor(
    TableModel table,
    LanStatus lanStatus,
    RestaurantConfig config,
  ) {
    final url = _urlForTable(table, lanStatus, config);
    final wifiNote = _designConfig.showGuestWifi &&
            _designConfig.guestWifiSsid.trim().isNotEmpty
        ? 'Wi-Fi: ${_designConfig.guestWifiSsid.trim()}'
        : '';
    return QrTentPrintItem(
      table: table,
      orderUrl: url,
      headline: table.qrHeadline,
      wifiNote: wifiNote,
      accentColorHex: _designConfig.accent.hex,
      logoBase64: table.customLogoBase64,
      showCafeName: true,
      maskUrlOnTent: config.maskHostIpInUi,
      displayUrlLabel: QrPdfService.buildPrintedCaption(
        table: table,
        orderUrl: url,
        config: config,
        maskRawIp: config.maskHostIpInUi,
      ),
    );
  }

  Future<void> _persistConfig(RestaurantConfig updated) async {
    final repo = ref.read(appDataProvider.notifier);
    await repo.updateConfig(updated);
  }

  Future<void> _handlePreviewWebMenu(
    TableModel table,
    LanStatus lanStatus,
    RestaurantConfig config,
  ) async {
    final url = _urlForTable(table, lanStatus, config);
    if (!lanStatus.isOnline) {
      PgToast.warning(
        context,
        'LAN Host is offline. Start LAN Host to open live guest menus.',
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    PgToast.info(
      context,
      'Live menu URL copied for Table ${table.code}. Open it on any LAN device.',
    );
  }

  Future<void> _handleRegenerateAll(List<TableModel> tables) async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Regenerate All QR Tokens?',
      message:
          'This invalidates previously printed QR codes across all ${tables.length} tables. You will need to reprint table standees.',
      confirmLabel: 'Regenerate All',
    );
    if (!confirmed || !mounted) return;

    final config = ref.read(restaurantConfigProvider);
    final updated = config.copyWith(
      qrKeyVersion: config.qrKeyVersion + 1,
      updatedAt: DateTime.now().toUtc(),
    );
    await _persistConfig(updated);
    if (!mounted) return;
    PgToast.success(context, 'Rotated QR tokens for all ${tables.length} tables');
  }

  Future<void> _handleRotateTableToken(TableModel table) async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Rotate Table ${table.code} Token?',
      message:
          'Previously saved QR screenshots for Table ${table.code} will be invalidated. Other tables remain unaffected.',
      confirmLabel: 'Rotate Token',
    );
    if (!confirmed || !mounted) return;

    final repo = ref.read(appDataProvider.notifier);
    await repo.upsertTable(table.copyWith(updatedAt: DateTime.now().toUtc()));
    if (!mounted) return;
    PgToast.success(context, 'Rotated QR token for Table ${table.code}');
  }

  Future<void> _handleToggleWaiterGate(bool value) async {
    final config = ref.read(restaurantConfigProvider);
    await _persistConfig(
      config.copyWith(
        requireWaiterQrApproval: value,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    if (!mounted) return;
    PgToast.info(
      context,
      value
          ? 'Waiter Approval Gate enabled'
          : 'Direct KDS mode enabled for guest scans',
    );
  }

  Future<void> _handleDownloadPng(TableModel table) async {
    final toast = PgToast.loading(
      context,
      'Rendering 300-DPI PNG for Table ${table.code}...',
    );
    ui.Image? image;
    try {
      final boundary = _cardRepaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        toast.resolveError('Preview card is not ready yet.');
        return;
      }
      image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        toast.resolveError('Failed to encode PNG bytes.');
        return;
      }
      final bytes = byteData.buffer.asUint8List();
      final fileName = 'PlateGrid_QR_${table.code}.png';
      final uri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'image/png',
        dialogTitle: 'Save Table QR PNG',
      );
      if (uri == null) {
        toast.dismiss();
      } else {
        toast.resolveSuccess('Saved $fileName');
      }
    } catch (e) {
      toast.resolveError('PNG export failed: $e');
    } finally {
      image?.dispose();
    }
  }

  Future<void> _handlePrintSingle(
    TableModel table,
    LanStatus lanStatus,
    RestaurantConfig config,
  ) async {
    final toast = PgToast.loading(
      context,
      'Preparing print PDF for Table ${table.code}...',
    );
    try {
      final bytes = await QrPdfService.buildSingleTablePdf(
        item: _printItemFor(table, lanStatus, config),
        config: config,
        designConfig: _designConfig,
      );
      final fileName = 'PlateGrid_QR_${table.code}.pdf';
      await QrPdfService.printPdf(bytes, jobName: fileName);
      toast.resolveSuccess('Sent Table ${table.code} to print preview');
    } catch (e) {
      toast.resolveError('Print failed: $e');
    }
  }

  Future<void> _handleExportBatchPdf(
    List<TableModel> tables,
    LanStatus lanStatus,
    RestaurantConfig config,
  ) async {
    final chosen =
        tables.where((t) => _selectedExportIds.contains(t.id)).toList();
    if (chosen.isEmpty) return;

    final toast = PgToast.loading(
      context,
      'Building print PDF for ${chosen.length} tables...',
    );
    try {
      final items = chosen
          .map((t) => _printItemFor(t, lanStatus, config))
          .toList();
      final bytes = await QrPdfService.buildAllTablesPdf(
        items: items,
        config: config,
        designConfig: _designConfig,
      );
      final fileName = 'PlateGrid_QR_${chosen.length}tables.pdf';
      final uri = await QrPdfService.savePdf(bytes, fileName: fileName);
      if (uri == null) {
        toast.dismiss();
      } else {
        toast.resolveSuccess('PDF ready for ${chosen.length} tables');
      }
    } catch (e) {
      toast.resolveError('PDF export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));
    final lanStatus = ref.watch(lanStatusProvider);
    final config = ref.watch(restaurantConfigProvider);

    _ensureInitialized(tables, config);

    final colors = context.pgColors;

    if (tables.isEmpty) {
      return ColoredBox(
        color: colors.surface,
        child: const PgEmptyState(
          title: 'No tables configured',
          message: 'Add dining tables in Floor Plan to design printable QR standees.',
          icon: Icons.qr_code_2_rounded,
        ),
      );
    }

    final activeTable = tables.firstWhere(
      (t) => t.id == _activeTableId,
      orElse: () => tables.first,
    );
    final orderUrl = _urlForTable(activeTable, lanStatus, config);
    final hostPort = _hostPortLabel(lanStatus, config);
    final selectedCount =
        tables.where((t) => _selectedExportIds.contains(t.id)).length;

    return ColoredBox(
      color: colors.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isWideDesktop = width >= 1140;
          final isTablet = width >= 780 && width < 1140;

          final header = QrStudioHeader(
            isLanOnline: lanStatus.isOnline,
            compact: !isWideDesktop && !isTablet,
            onPreviewWebMenu: () =>
                _handlePreviewWebMenu(activeTable, lanStatus, config),
            onRegenerateAll: () => _handleRegenerateAll(tables),
          );

          final previewStage = QrLivePreviewStage(
            table: activeTable,
            restaurantName: config.name,
            orderUrl: orderUrl,
            displayHostPort: hostPort,
            isLanOnline: lanStatus.isOnline,
            designConfig: _designConfig,
            repaintBoundaryKey: _cardRepaintKey,
            onFormatChanged: (fmt) => setState(
              () => _designConfig = _designConfig.copyWith(format: fmt),
            ),
            onCopyLink: () async {
              await Clipboard.setData(ClipboardData(text: orderUrl));
              if (!context.mounted) return;
              PgToast.info(
                context,
                'Table ${activeTable.code} QR link copied',
              );
            },
          );

          final customizationPanel = QrCustomizationPanel(
            activeTable: activeTable,
            selectedCount: selectedCount,
            designConfig: _designConfig,
            requireWaiterApproval: config.requireWaiterQrApproval,
            wifiSsidController: _wifiSsidCtrl,
            onSurfaceChanged: (surface) => setState(
              () => _designConfig = _designConfig.copyWith(surface: surface),
            ),
            onAccentChanged: (accent) => setState(
              () => _designConfig = _designConfig.copyWith(accent: accent),
            ),
            onToggleShowWifi: (v) {
              setState(
                () => _designConfig = _designConfig.copyWith(showGuestWifi: v),
              );
            },
            onWifiSsidChanged: (v) {
              setState(
                () => _designConfig = _designConfig.copyWith(guestWifiSsid: v),
              );
            },
            onToggleTableBadge: (v) {
              setState(
                () => _designConfig = _designConfig.copyWith(showTableBadge: v),
              );
            },
            onToggleWaiterGate: _handleToggleWaiterGate,
            onRotateTableToken: () => _handleRotateTableToken(activeTable),
            onDownloadPng: () => _handleDownloadPng(activeTable),
            onPrintSingle: () =>
                _handlePrintSingle(activeTable, lanStatus, config),
            onExportBatchPdf: () =>
                _handleExportBatchPdf(tables, lanStatus, config),
          );

          final selectorPane = QrTableSelectorPane(
            tables: tables,
            activeTableId: activeTable.id,
            selectedIds: _selectedExportIds,
            isLanOnline: lanStatus.isOnline,
            onSelectPreview: (t) => setState(() => _activeTableId = t.id),
            onToggleBatch: (t) => setState(() {
              if (_selectedExportIds.contains(t.id)) {
                _selectedExportIds.remove(t.id);
              } else {
                _selectedExportIds.add(t.id);
              }
            }),
            onToggleSelectAll: () => setState(() {
              if (selectedCount == tables.length) {
                _selectedExportIds.clear();
              } else {
                _selectedExportIds.addAll(tables.map((t) => t.id));
              }
            }),
          );

          if (isWideDesktop) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: AppSpacing.md),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: (width * 0.22).clamp(230.0, 280.0),
                          child: selectorPane,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: previewStage),
                        const SizedBox(width: AppSpacing.md),
                        SizedBox(
                          width: (width * 0.35).clamp(310.0, 370.0),
                          child: customizationPanel,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          if (isTablet) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: AppSpacing.sm),
                  _CompactTableStrip(
                    tables: tables,
                    activeTableId: activeTable.id,
                    selectedIds: _selectedExportIds,
                    onSelect: (t) => setState(() => _activeTableId = t.id),
                    onToggleBatch: (t) => setState(() {
                      if (_selectedExportIds.contains(t.id)) {
                        _selectedExportIds.remove(t.id);
                      } else {
                        _selectedExportIds.add(t.id);
                      }
                    }),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: previewStage),
                        const SizedBox(width: AppSpacing.md),
                        SizedBox(width: 320, child: customizationPanel),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }

          // Mobile vertical flow (< 780px)
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: AppSpacing.sm),
                _CompactTableStrip(
                  tables: tables,
                  activeTableId: activeTable.id,
                  selectedIds: _selectedExportIds,
                  onSelect: (t) => setState(() => _activeTableId = t.id),
                  onToggleBatch: (t) => setState(() {
                    if (_selectedExportIds.contains(t.id)) {
                      _selectedExportIds.remove(t.id);
                    } else {
                      _selectedExportIds.add(t.id);
                    }
                  }),
                ),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(height: 460, child: previewStage),
                const SizedBox(height: AppSpacing.md),
                SizedBox(height: 520, child: customizationPanel),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CompactTableStrip extends StatelessWidget {
  const _CompactTableStrip({
    required this.tables,
    required this.activeTableId,
    required this.selectedIds,
    required this.onSelect,
    required this.onToggleBatch,
  });

  final List<TableModel> tables;
  final String activeTableId;
  final Set<String> selectedIds;
  final ValueChanged<TableModel> onSelect;
  final ValueChanged<TableModel> onToggleBatch;

  @override
  Widget build(BuildContext context) {
    final colors = context.pgColors;
    final tokens = context.pgTokens;

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tables.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, index) {
          final table = tables[index];
          final isActive = table.id == activeTableId;
          final isChecked = selectedIds.contains(table.id);

          return InkWell(
            onTap: () => onSelect(table),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                color: isActive
                    ? colors.primary.withValues(alpha: 0.12)
                    : colors.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isActive ? colors.primary : tokens.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: isChecked,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    activeColor: colors.primary,
                    checkColor: colors.onPrimary,
                    onChanged: (_) => onToggleBatch(table),
                  ),
                  Text(
                    table.code,
                    style: AppTextStyles.monoSmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isActive
                          ? colors.primary
                          : colors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
