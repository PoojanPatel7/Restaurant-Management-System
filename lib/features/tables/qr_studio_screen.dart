import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'qr_pdf_service.dart';

/// Custom Table QR Tent Studio with live preview, brand swatches, logo embedding, and A4 PDF export.
class QrStudioScreen extends ConsumerStatefulWidget {
  const QrStudioScreen({super.key, this.initialTableId});

  final String? initialTableId;

  @override
  ConsumerState<QrStudioScreen> createState() => _QrStudioScreenState();
}

class _QrStudioScreenState extends ConsumerState<QrStudioScreen> {
  static const int _maxLogoBytes = 2 * 1024 * 1024;

  final TextEditingController _hostIpCtrl = TextEditingController();
  final TextEditingController _portCtrl = TextEditingController();
  final TextEditingController _headlineCtrl = TextEditingController();
  final TextEditingController _wifiCtrl = TextEditingController();

  String? _activeTableId;
  String _selectedColorHex = '#C2511E';
  String? _logoBase64;
  bool _showCafeName = true;
  bool _maskIpOnPrintedTent = true;
  bool _revealRawUrl = false;
  int _tentsPerPage = 4;
  final Set<String> _selectedExportIds = <String>{};
  bool _initializedEndpoint = false;
  bool _isBusy = false;

  @override
  void dispose() {
    _hostIpCtrl.dispose();
    _portCtrl.dispose();
    _headlineCtrl.dispose();
    _wifiCtrl.dispose();
    super.dispose();
  }

  void _ensureInitialized(
    List<TableModel> tables,
    LanStatus lanStatus,
    RestaurantConfig config,
  ) {
    if (!_initializedEndpoint) {
      _initializedEndpoint = true;
      _maskIpOnPrintedTent = config.maskHostIpInUi;
      final alias = config.hostAlias.trim();
      _hostIpCtrl.text =
          alias.isNotEmpty && PgValidators.isValidLocalHostname(alias)
          ? alias
          : (lanStatus.hostIp.trim().isNotEmpty
                ? lanStatus.hostIp.trim()
                : '127.0.0.1');
      _portCtrl.text = (lanStatus.port > 0 ? lanStatus.port : config.lanPort)
          .toString();
    }

    if (tables.isEmpty) {
      _activeTableId = null;
      _selectedExportIds.clear();
      return;
    }

    // Prune any deleted table IDs so selection badge counts stay accurate.
    final validIds = tables.map((t) => t.id).toSet();
    _selectedExportIds.removeWhere((id) => !validIds.contains(id));

    if (_activeTableId == null || !tables.any((t) => t.id == _activeTableId)) {
      final preferred = widget.initialTableId != null
          ? tables.where((t) => t.id == widget.initialTableId).firstOrNull
          : null;
      final first = preferred ?? tables.first;
      _loadTableIntoDraft(first, config);
      if (_selectedExportIds.isEmpty) {
        _selectedExportIds.addAll(tables.map((t) => t.id));
      }
    }
  }

  void _loadTableIntoDraft(TableModel table, RestaurantConfig config) {
    _activeTableId = table.id;
    _selectedColorHex = resolveQrSwatch(table.qrAccentColorHex).hex;
    _logoBase64 = table.customLogoBase64;
    _headlineCtrl.text = table.qrHeadline.trim().isEmpty
        ? 'Scan to Browse & Order'
        : table.qrHeadline;
    _wifiCtrl.text = table.qrWifiNote.trim().isNotEmpty
        ? table.qrWifiNote
        : QrPdfService.defaultWifiNote(config);
  }

  void _selectTable(TableModel table, RestaurantConfig config) {
    setState(() => _loadTableIntoDraft(table, config));
  }

  void _useDetectedEndpoint(LanStatus lanStatus, RestaurantConfig config) {
    setState(() {
      final alias = config.hostAlias.trim();
      _hostIpCtrl.text =
          alias.isNotEmpty && PgValidators.isValidLocalHostname(alias)
          ? alias
          : (lanStatus.hostIp.trim().isNotEmpty
                ? lanStatus.hostIp.trim()
                : '127.0.0.1');
      _portCtrl.text = (lanStatus.port > 0 ? lanStatus.port : config.lanPort)
          .toString();
    });
  }

  int _parsedPort(RestaurantConfig config) {
    final p = int.tryParse(_portCtrl.text.trim());
    return (p != null && p > 0 && p <= 65535) ? p : config.lanPort;
  }

  String _urlForTable(TableModel table, RestaurantConfig config) {
    return QrPdfService.buildSignedOrderUrl(
      host: _hostIpCtrl.text.trim(),
      port: _parsedPort(config),
      table: table,
      config: config,
    );
  }

  String _maskedDisplayUrl(String orderUrl) {
    final uri = Uri.tryParse(orderUrl);
    if (uri == null) return 'Protected Local URL';
    final host = uri.host;
    final maskedHost = PgValidators.isValidLocalHostname(host)
        ? host
        : SecurityUtils.maskIpAddress(host);
    final portPart = uri.hasPort ? ':${uri.port}' : '';
    final sigSuffix = uri.queryParameters.containsKey('sig') ? '?sig=••••••••' : '';
    return '${uri.scheme}://$maskedHost$portPart${uri.path}$sigSuffix';
  }

  Future<void> _pickLogo() async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Select Cafe Logo (PNG or JPG)',
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg'],
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) return;
      if (bytes.length > _maxLogoBytes) {
        if (!mounted) return;
        PgToast.warning(
          context,
          'Logo image is too large. Please pick a file under 2 MB.',
        );
        return;
      }
      if (!QrPdfService.isValidPngOrJpeg(bytes)) {
        if (!mounted) return;
        PgToast.error(
          context,
          'Invalid image file. Only genuine PNG or JPEG logos are allowed.',
        );
        return;
      }
      setState(() => _logoBase64 = base64Encode(bytes));
      if (mounted && bytes.length > 512 * 1024) {
        PgToast.info(
          context,
          'Large logo loaded. Smaller PNGs (<512 KB) sync faster over LAN.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      PgToast.error(context, 'Could not load logo: $e');
    }
  }

  Future<void> _saveStyleToTable(TableModel table) async {
    setState(() => _isBusy = true);
    try {
      final updated = table.copyWith(
        qrHeadline: _headlineCtrl.text.trim().isEmpty
            ? 'Scan to Browse & Order'
            : _headlineCtrl.text.trim(),
        qrAccentColorHex: _selectedColorHex,
        qrWifiNote: _wifiCtrl.text.trim(),
        customLogoBase64: _logoBase64,
        clearCustomLogo: _logoBase64 == null || _logoBase64!.trim().isEmpty,
        updatedAt: DateTime.now().toUtc(),
      );
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertTable(updated);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.tables,
          action: 'TABLE_QR_STYLE_SAVED',
          message: 'Updated QR tent styling for table ${table.code}.',
          metadata: {'tableId': table.id, 'colorHex': _selectedColorHex},
        );
      }
      if (!mounted) return;
      PgToast.success(
        context,
        'Saved QR style to ${table.code}.',
        dedupeKey: 'qr_style_${table.id}',
      );
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _applyStyleToAll(List<TableModel> tables) async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Apply Style to All Tables?',
      message:
          'Copy the current QR color, logo, headline, and Wi-Fi note to all ${tables.length} tables?',
      confirmLabel: 'Apply to All',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      final headline = _headlineCtrl.text.trim().isEmpty
          ? 'Scan to Browse & Order'
          : _headlineCtrl.text.trim();
      final wifiNote = _wifiCtrl.text.trim();
      final clearLogo = _logoBase64 == null || _logoBase64!.trim().isEmpty;
      final now = DateTime.now().toUtc();

      for (final t in tables) {
        await repo.upsertTable(
          t.copyWith(
            qrHeadline: headline,
            qrAccentColorHex: _selectedColorHex,
            qrWifiNote: wifiNote,
            customLogoBase64: _logoBase64,
            clearCustomLogo: clearLogo,
            updatedAt: now,
          ),
        );
      }
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.tables,
          action: 'TABLE_QR_STYLE_APPLIED_ALL',
          message: 'Applied QR tent styling to all ${tables.length} tables.',
          metadata: {'count': tables.length, 'colorHex': _selectedColorHex},
        );
      }
      if (!mounted) return;
      PgToast.success(
        context,
        'Applied QR style to all ${tables.length} tables.',
      );
    } on LanMutationException catch (e) {
      if (!mounted) return;
      PgToast.error(context, e.message);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  QrTentPrintItem _printItemForActive(
    TableModel activeTable,
    RestaurantConfig config,
  ) {
    final url = _urlForTable(activeTable, config);
    return QrTentPrintItem(
      table: activeTable,
      orderUrl: url,
      headline: _headlineCtrl.text.trim(),
      wifiNote: _wifiCtrl.text.trim(),
      accentColorHex: _selectedColorHex,
      logoBase64: _logoBase64,
      showCafeName: _showCafeName,
      maskUrlOnTent: _maskIpOnPrintedTent,
      displayUrlLabel: QrPdfService.buildPrintedCaption(
        table: activeTable,
        orderUrl: url,
        config: config,
        maskRawIp: _maskIpOnPrintedTent,
      ),
    );
  }

  List<QrTentPrintItem> _printItemsForBatch(
    List<TableModel> tables,
    TableModel activeTable,
    RestaurantConfig config,
  ) {
    final chosen = tables.where((t) => _selectedExportIds.contains(t.id)).toList();
    final target = chosen.isEmpty ? tables : chosen;
    return target.map((t) {
      if (t.id == activeTable.id) {
        return _printItemForActive(activeTable, config);
      }
      final url = _urlForTable(t, config);
      return QrTentPrintItem(
        table: t,
        orderUrl: url,
        headline: t.qrHeadline,
        wifiNote: t.qrWifiNote.trim().isNotEmpty
            ? t.qrWifiNote
            : QrPdfService.defaultWifiNote(config),
        accentColorHex: t.qrAccentColorHex,
        logoBase64: t.customLogoBase64,
        showCafeName: _showCafeName,
        maskUrlOnTent: _maskIpOnPrintedTent,
        displayUrlLabel: QrPdfService.buildPrintedCaption(
          table: t,
          orderUrl: url,
          config: config,
          maskRawIp: _maskIpOnPrintedTent,
        ),
      );
    }).toList();
  }

  Future<void> _exportSinglePdf({
    required TableModel table,
    required RestaurantConfig config,
    required _ExportMode mode,
  }) async {
    setState(() => _isBusy = true);
    try {
      final bytes = await QrPdfService.buildSingleTablePdf(
        item: _printItemForActive(table, config),
        config: config,
      );
      final fileName =
          'plategrid_qr_${table.code.toLowerCase()}_${PgFormatters.fileTimestamp(DateTime.now())}.pdf';
      await _dispatchPdf(bytes, fileName: fileName, mode: mode);
    } catch (e) {
      if (mounted) {
        PgToast.error(context, 'PDF generation failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _exportBatchPdf({
    required List<TableModel> tables,
    required TableModel activeTable,
    required RestaurantConfig config,
    required _ExportMode mode,
  }) async {
    setState(() => _isBusy = true);
    try {
      final items = _printItemsForBatch(tables, activeTable, config);
      final bytes = await QrPdfService.buildAllTablesPdf(
        items: items,
        config: config,
        tentsPerPage: _tentsPerPage,
      );
      final fileName =
          'plategrid_qr_sheet_${items.length}tables_${PgFormatters.fileTimestamp(DateTime.now())}.pdf';
      await _dispatchPdf(bytes, fileName: fileName, mode: mode);
    } catch (e) {
      if (mounted) {
        PgToast.error(context, 'Batch PDF failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _dispatchPdf(
    Uint8List bytes, {
    required String fileName,
    required _ExportMode mode,
  }) async {
    switch (mode) {
      case _ExportMode.print:
        await QrPdfService.printPdf(bytes, jobName: fileName);
      case _ExportMode.save:
        final uri = await QrPdfService.savePdf(bytes, fileName: fileName);
        if (!mounted) return;
        if (uri == null) {
          PgToast.info(context, 'PDF save cancelled.');
        } else {
          PgToast.success(context, 'Saved QR PDF: $fileName');
        }
      case _ExportMode.share:
        await QrPdfService.sharePdf(bytes, fileName: fileName);
    }
  }

  Future<void> _copyUrl(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    PgToast.success(
      context,
      'Table ordering URL copied to clipboard.',
      dedupeKey: 'clipboard_copy',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));
    final lanStatus = ref.watch(lanStatusProvider);
    final config = ref.watch(restaurantConfigProvider);
    final currentUser = ref.watch(currentUserProvider);
    final isAdmin = currentUser?.role == UserRole.admin;
    final canManageTables =
        currentUser != null &&
        currentUser.isActive &&
        (isAdmin || currentUser.permissions.canManageTables);
    final isAdminOrManager =
        currentUser != null &&
        currentUser.isActive &&
        (isAdmin ||
            currentUser.role == UserRole.manager ||
            currentUser.permissions.canManageLanAndBackups);

    _ensureInitialized(tables, lanStatus, config);

    final tokens = context.pgTokens;

    if (tables.isEmpty) {
      return ColoredBox(
        color: tokens.canvas,
        child: const PgEmptyState(
          title: 'No tables configured',
          message: 'Add dining tables in Floor Plan to generate custom QR tents.',
          icon: LucideIcons.qrCode,
        ),
      );
    }

    final activeTable = tables.firstWhere(
      (t) => t.id == _activeTableId,
      orElse: () => tables.first,
    );
    final orderUrl = _urlForTable(activeTable, config);
    final activeSwatch = resolveQrSwatch(_selectedColorHex);
    final logoBytes = QrPdfService.decodeLogoBytes(_logoBase64);
    final allSelected =
        tables.isNotEmpty && tables.every((t) => _selectedExportIds.contains(t.id));

    return ColoredBox(
      color: tokens.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 1040;
          final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);

          final selectorPanel = _buildTableSelector(
            tables: tables,
            activeTable: activeTable,
            config: config,
            allSelected: allSelected,
            vertical: isDesktop,
          );

          final controlsPanel = _buildControlsPanel(
            tables: tables,
            activeTable: activeTable,
            lanStatus: lanStatus,
            config: config,
            canManageTables: canManageTables,
            isAdminOrManager: isAdminOrManager,
          );

          final previewPanel = _buildPreviewAndExportPanel(
            tables: tables,
            activeTable: activeTable,
            config: config,
            orderUrl: orderUrl,
            swatch: activeSwatch,
            logoBytes: logoBytes,
            isAdminOrManager: isAdminOrManager,
          );

          return SingleChildScrollView(
            padding: pad,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(lanStatus, config, tables.length, isAdminOrManager),
                    const SizedBox(height: AppSpacing.lg),
                    if (isDesktop)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 224, child: selectorPanel),
                          const SizedBox(width: AppSpacing.lg),
                          Expanded(flex: 5, child: controlsPanel),
                          const SizedBox(width: AppSpacing.lg),
                          Expanded(flex: 5, child: previewPanel),
                        ],
                      )
                    else ...[
                      selectorPanel,
                      const SizedBox(height: AppSpacing.lg),
                      previewPanel,
                      const SizedBox(height: AppSpacing.lg),
                      controlsPanel,
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(
    LanStatus lanStatus,
    RestaurantConfig config,
    int tableCount,
    bool isAdminOrManager,
  ) {
    final tokens = context.pgTokens;
    final endpointText = lanStatus
        .copyWith(
          hostAlias: config.hostAlias.trim().isNotEmpty
              ? config.hostAlias.trim()
              : lanStatus.hostAlias,
          maskHostIp: config.maskHostIpInUi,
        )
        .displayEndpoint(isAdminOrManager: isAdminOrManager);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Custom Table QR Studio',
              style: AppTextStyles.display.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Design and print offline A4 table tents with your brand color and logo.',
              style: AppTextStyles.caption.copyWith(
                fontSize: 13,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            PgBadge(
              label: lanStatus.isOnline
                  ? 'LAN Live · $endpointText'
                  : 'LAN Offline · Local Mode',
              tone: lanStatus.isOnline
                  ? PgBadgeTone.success
                  : PgBadgeTone.warning,
              showDot: true,
              monospace: true,
            ),
            if (config.requireSignedQrUrls)
              PgBadge(
                label: 'Signed QR · v${config.qrKeyVersion}',
                icon: LucideIcons.shieldCheck,
                tone: PgBadgeTone.brand,
                monospace: true,
              ),
            PgBadge(
              label: '${_selectedExportIds.length}/$tableCount selected',
              tone: PgBadgeTone.neutral,
              monospace: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTableSelector({
    required List<TableModel> tables,
    required TableModel activeTable,
    required RestaurantConfig config,
    required bool allSelected,
    required bool vertical,
  }) {
    final tokens = context.pgTokens;
    final toggleAllButton = PgAsyncInkWell(
      borderRadius: AppRadius.controlBorder,
      showProgressBar: false,
      onTap: () {
        setState(() {
          if (allSelected) {
            _selectedExportIds.clear();
          } else {
            _selectedExportIds.addAll(tables.map((t) => t.id));
          }
        });
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                allSelected ? LucideIcons.checkSquare : LucideIcons.square,
                size: 15,
                color: tokens.primary,
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              Text(
                allSelected ? 'Clear All' : 'Select All',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: tokens.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!vertical) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            toggleAllButton,
            const SizedBox(width: AppSpacing.xs),
            ...tables.map((table) {
              final isActive = table.id == activeTable.id;
              final isChecked = _selectedExportIds.contains(table.id);
              return Padding(
                padding: const EdgeInsets.only(right: AppSpacing.xs + 2),
                child: PgAsyncInkWell(
                  borderRadius: AppRadius.pillBorder,
                  showProgressBar: false,
                  onTap: () => _selectTable(table, config),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 38),
                    padding: const EdgeInsets.fromLTRB(4, 2, 12, 2),
                    decoration: BoxDecoration(
                      color: isActive ? tokens.primaryTint : tokens.surfaceCard,
                      borderRadius: AppRadius.pillBorder,
                      border: Border.all(
                        color: isActive
                            ? tokens.primary.withValues(alpha: 0.35)
                            : tokens.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: isChecked,
                          visualDensity: VisualDensity.compact,
                          activeColor: tokens.primary,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selectedExportIds.add(table.id);
                              } else {
                                _selectedExportIds.remove(table.id);
                              }
                            });
                          },
                        ),
                        Text(
                          table.code,
                          style: AppTextStyles.monoSmall.copyWith(
                            color: isActive
                                ? tokens.primary
                                : tokens.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      );
    }

    return PgCard(
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 0, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'TABLES (${tables.length})',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.7,
                      color: tokens.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                toggleAllButton,
              ],
            ),
          ),
          Divider(height: 1, color: tokens.border),
          const SizedBox(height: 6),
          for (final table in tables) ...[
            PgAsyncInkWell(
              borderRadius: BorderRadius.circular(10),
              showProgressBar: false,
              onTap: () => _selectTable(table, config),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  color: table.id == activeTable.id
                      ? tokens.primaryTint
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Checkbox(
                      value: _selectedExportIds.contains(table.id),
                      visualDensity: VisualDensity.compact,
                      activeColor: tokens.primary,
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _selectedExportIds.add(table.id);
                          } else {
                            _selectedExportIds.remove(table.id);
                          }
                        });
                      },
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            table.code,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: table.id == activeTable.id
                                  ? tokens.primary
                                  : tokens.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            table.zone,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              color: tokens.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: resolveQrSwatch(table.qrAccentColorHex).color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 2),
          ],
        ],
      ),
    );
  }

  Widget _buildControlsPanel({
    required List<TableModel> tables,
    required TableModel activeTable,
    required LanStatus lanStatus,
    required RestaurantConfig config,
    required bool canManageTables,
    required bool isAdminOrManager,
  }) {
    final tokens = context.pgTokens;
    final logoBytes = QrPdfService.decodeLogoBytes(_logoBase64);
    final hostError = _hostIpCtrl.text.trim().isEmpty
        ? null
        : PgValidators.lanHost(_hostIpCtrl.text.trim());
    final hasAlias =
        config.hostAlias.trim().isNotEmpty &&
        PgValidators.isValidLocalHostname(config.hostAlias.trim());

    return PgCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.slidersHorizontal,
                size: 18,
                color: tokens.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Customize ${activeTable.code}',
                  style: AppTextStyles.h2,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),

          // Host IP & Port override (Admin/Manager only, strictly private LAN / .local validated)
          if (isAdminOrManager) ...[
            Text(
              'NETWORK & SERVER',
              style: AppTextStyles.label.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
                color: tokens.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    hasAlias
                        ? 'Host Alias Active (${config.hostAlias.trim()})'
                        : 'Server Address in QR (LAN / .local)',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(7),
                  onTap: () => _useDetectedEndpoint(lanStatus, config),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Text(
                      'Use Detected',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _hostIpCtrl,
                    enabled: !hasAlias,
                    style: AppTextStyles.mono,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: hasAlias
                          ? 'Configured Host Alias'
                          : 'Host LAN IP or .local',
                      hintText: '192.168.1.10 or plategrid.local',
                      errorText: hostError,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: AppTextStyles.mono,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Port',
                      hintText: '8080',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
          ],

          // Brand-safe QR color swatches
          Text(
            'APPEARANCE',
            style: AppTextStyles.label.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
              color: tokens.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Text(
            'QR Color',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs + 2,
            runSpacing: AppSpacing.xs + 2,
            children: kQrBrandSwatches.map((swatch) {
              final selected =
                  swatch.hex.toUpperCase() == _selectedColorHex.toUpperCase();
              return Tooltip(
                message: '${swatch.name} (${swatch.hex})',
                child: PgAsyncInkWell(
                  key: ValueKey<String>('qr-swatch-${swatch.hex}'),
                  borderRadius: AppRadius.pillBorder,
                  showProgressBar: false,
                  onTap: () => setState(() => _selectedColorHex = swatch.hex),
                  child: AnimatedContainer(
                    duration: PgMotion.duration(context, PgMotion.fast),
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    decoration: BoxDecoration(
                      color: selected
                          ? swatch.color.withValues(
                              alpha: tokens.isDark ? 0.22 : 0.12,
                            )
                          : (tokens.isDark
                                ? tokens.surfaceElevated.withValues(alpha: 0.45)
                                : tokens.canvas),
                      borderRadius: AppRadius.pillBorder,
                      border: Border.all(
                        color: selected
                            ? swatch.color.withValues(alpha: 0.65)
                            : Colors.transparent,
                        width: 1.4,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: swatch.color,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: selected
                              ? const Icon(
                                  LucideIcons.check,
                                  size: 11,
                                  color: Color(0xFFFFFFFF),
                                )
                              : null,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          swatch.name,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Custom Cafe Logo Upload (borderless Apple inset box)
          Text(
            'Center Logo (Error Correction H)',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: tokens.isDark
                  ? tokens.surfaceElevated.withValues(alpha: 0.45)
                  : tokens.canvas,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.lightSurfaceCard,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: tokens.border),
                      ),
                      alignment: Alignment.center,
                      clipBehavior: Clip.antiAlias,
                      child: logoBytes != null
                          ? Image.memory(
                              logoBytes,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => Icon(
                                LucideIcons.imageOff,
                                size: 20,
                                color: tokens.danger,
                              ),
                            )
                          : Icon(
                              LucideIcons.imagePlus,
                              size: 18,
                              color: tokens.textMuted,
                            ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            logoBytes != null
                                ? 'Custom logo active'
                                : 'No logo uploaded',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.w600,
                              color: tokens.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'PNG or JPG · white quiet-zone pad',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textMuted,
                              fontSize: 11.5,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    PgButton(
                      label: logoBytes != null ? 'Replace' : 'Upload Logo',
                      icon: LucideIcons.upload,
                      variant: PgButtonVariant.outline,
                      compact: true,
                      onPressed: _isBusy ? null : _pickLogo,
                    ),
                    if (logoBytes != null)
                      PgButton(
                        label: 'Clear',
                        icon: LucideIcons.x,
                        variant: PgButtonVariant.ghost,
                        compact: true,
                        onPressed: _isBusy
                            ? null
                            : () => setState(() => _logoBase64 = null),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          Text(
            'TENT CONTENT',
            style: AppTextStyles.label.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
              color: tokens.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),

          // Tent Headline
          TextField(
            controller: _headlineCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Table Tent Headline',
              hintText: 'Scan to Browse & Order',
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Wi-Fi Helper Text
          TextField(
            controller: _wifiCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Wi-Fi Helper Text',
              hintText: 'Wi-Fi: Cafe_LAN · Pass: welcome123',
              suffixIcon: PgAsyncIconButton(
                tooltip: 'Auto-fill from Settings',
                showSuccessFeedback: false,
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.minTouchTarget,
                  minHeight: AppSpacing.minTouchTarget,
                ),
                icon: const Icon(LucideIcons.wifi, size: 17),
                onPressed: () {
                  setState(
                    () => _wifiCtrl.text = QrPdfService.defaultWifiNote(config),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Grouped Apple Settings toggles
          Container(
            decoration: BoxDecoration(
              color: tokens.isDark
                  ? tokens.surfaceElevated.withValues(alpha: 0.45)
                  : tokens.canvas,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    activeThumbColor: tokens.switchActive,
                    title: Text(
                      'Show Cafe Name',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w500,
                        color: tokens.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      config.name,
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                    value: _showCafeName,
                    onChanged: (v) => setState(() => _showCafeName = v),
                  ),
                  Divider(
                    height: 1,
                    indent: AppSpacing.md,
                    color: tokens.border,
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    activeThumbColor: tokens.switchActive,
                    title: Text(
                      'Hide Raw IP on Printed Tent',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w500,
                        color: tokens.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Prints a clean Wi-Fi scan prompt instead of internal LAN IP.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                    value: _maskIpOnPrintedTent,
                    onChanged: (v) => setState(() => _maskIpOnPrintedTent = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Tents per A4 page (Apple segmented control)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              Text(
                'Batch PDF Layout',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: tokens.surfaceLowest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final count in const [2, 4])
                      PgAsyncInkWell(
                        borderRadius: BorderRadius.circular(7),
                        debounceCooldown: Duration.zero,
                        showProgressBar: false,
                        onTap: () => setState(() => _tentsPerPage = count),
                        child: AnimatedContainer(
                          duration: PgMotion.duration(context, PgMotion.fast),
                          constraints: const BoxConstraints(minHeight: 32),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _tentsPerPage == count
                                ? (tokens.isDark
                                      ? tokens.surfaceElevated
                                      : tokens.surfaceCard)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                            boxShadow: _tentsPerPage == count
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: tokens.isDark ? 0.32 : 0.08,
                                      ),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Text(
                            '$count / A4',
                            style: AppTextStyles.caption.copyWith(
                              color: _tentsPerPage == count
                                  ? tokens.textPrimary
                                  : tokens.textSecondary,
                              fontWeight: _tentsPerPage == count
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              fontFeatures: AppTextStyles.tabular,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),

          // Persistence buttons
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              PgButton(
                label: 'Save Style to ${activeTable.code}',
                icon: LucideIcons.check,
                isLoading: _isBusy,
                onPressed: canManageTables
                    ? () => _saveStyleToTable(activeTable)
                    : null,
              ),
              PgButton(
                label: 'Apply to All Tables',
                icon: LucideIcons.layers,
                variant: PgButtonVariant.outline,
                antiDoubleClick: false,
                showSuccessFeedback: false,
                onPressed: (canManageTables && !_isBusy)
                    ? () {
                        _applyStyleToAll(tables);
                      }
                    : null,
              ),
            ],
          ),
          if (!canManageTables) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Table management permission is required to save style changes. Printing and PDF export remain available.',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPreviewAndExportPanel({
    required List<TableModel> tables,
    required TableModel activeTable,
    required RestaurantConfig config,
    required String orderUrl,
    required QrBrandSwatch swatch,
    required Uint8List? logoBytes,
    required bool isAdminOrManager,
  }) {
    final tokens = context.pgTokens;
    final headline = _headlineCtrl.text.trim().isEmpty
        ? 'Scan to Browse & Order'
        : _headlineCtrl.text.trim();
    final wifiText = _wifiCtrl.text.trim();
    final exportCount = _selectedExportIds.isEmpty
        ? tables.length
        : tables.where((t) => _selectedExportIds.contains(t.id)).length;
    final tentPreviewItem = _printItemForActive(activeTable, config);
    final showMaskedTarget = config.maskHostIpInUi && !_revealRawUrl;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Studio Stage housing the Live Printable Table Tent Card
        Container(
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: BoxDecoration(
            color: tokens.isDark ? tokens.surfaceLow : tokens.surfaceLowest,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.lightSurfaceCard,
                  borderRadius: AppRadius.cardBorder,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: tokens.isDark ? 0.45 : 0.10,
                      ),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(height: 8, color: swatch.color),
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      children: [
                        if (_showCafeName) ...[
                          Text(
                            config.name.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: AppTextStyles.label.copyWith(
                              color: swatch.color,
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
                            vertical: AppSpacing.xs + 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.darkCanvas,
                            borderRadius: AppRadius.pillBorder,
                          ),
                          child: Text(
                            '${activeTable.code} · ${activeTable.zone}',
                            style: AppTextStyles.monoSmall.copyWith(
                              color: AppColors.darkTextPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          headline,
                          textAlign: TextAlign.center,
                          style: AppTextStyles.h1.copyWith(
                            color: AppColors.lightTextPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),

                        // High-contrast QR container with quiet-zone pad & optional center logo
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: AppColors.lightSurfaceCard,
                            borderRadius: AppRadius.cardBorder,
                            border: Border.all(color: AppColors.lightBorder),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              QrImageView(
                                data: orderUrl,
                                version: QrVersions.auto,
                                size: 204,
                                backgroundColor: AppColors.lightSurfaceCard,
                                errorCorrectionLevel: QrErrorCorrectLevel.H,
                                eyeStyle: QrEyeStyle(
                                  eyeShape: QrEyeShape.square,
                                  color: swatch.color,
                                ),
                                dataModuleStyle: QrDataModuleStyle(
                                  dataModuleShape: QrDataModuleShape.square,
                                  color: swatch.color,
                                ),
                              ),
                              if (logoBytes != null)
                                Container(
                                  width: 48,
                                  height: 48,
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: AppColors.lightSurfaceCard,
                                    borderRadius: AppRadius.controlBorder,
                                    border: Border.all(
                                      color: AppColors.lightBorder,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Image.memory(
                                    logoBytes,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => Icon(
                                      LucideIcons.imageOff,
                                      size: 20,
                                      color: tokens.danger,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // Printed Tent Footer Caption (masks raw IP on customer-facing print)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.lightSurfaceElevated,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(color: AppColors.lightBorder),
                          ),
                          child: Text(
                            tentPreviewItem.effectivePrintedCaption,
                            textAlign: TextAlign.center,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: AppColors.lightTextSecondary,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),

                        if (wifiText.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.lightSurfaceElevated,
                              borderRadius: AppRadius.controlBorder,
                              border: Border.all(color: AppColors.lightBorder),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  LucideIcons.wifi,
                                  size: 14,
                                  color: AppColors.lightPrimary,
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Flexible(
                                  child: Text(
                                    wifiText,
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.monoSmall.copyWith(
                                      color: AppColors.lightTextPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Export Actions Card
        PgCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isAdminOrManager) ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  children: [
                    Text(
                      config.requireSignedQrUrls
                          ? 'Signed QR Target (Admin/Manager)'
                          : 'Encoded QR Target (Admin/Manager)',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (config.maskHostIpInUi)
                      PgAsyncInkWell(
                        borderRadius: AppRadius.controlBorder,
                        showProgressBar: false,
                        onTap: () =>
                            setState(() => _revealRawUrl = !_revealRawUrl),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: AppSpacing.minTouchTarget,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: AppSpacing.xs,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _revealRawUrl
                                      ? LucideIcons.eyeOff
                                      : LucideIcons.eye,
                                  size: 14,
                                  color: tokens.primary,
                                ),
                                const SizedBox(width: AppSpacing.xs + 2),
                                Text(
                                  _revealRawUrl ? 'Mask URL' : 'Reveal URL',
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: tokens.primary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.isDark
                        ? tokens.surfaceElevated.withValues(alpha: 0.45)
                        : tokens.canvas,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          showMaskedTarget
                              ? _maskedDisplayUrl(orderUrl)
                              : orderUrl,
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textPrimary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      PgAsyncIconButton(
                        tooltip: 'Copy Signed URL',
                        onPressed: () => _copyUrl(orderUrl),
                        icon: const Icon(LucideIcons.copy, size: 15),
                        constraints: const BoxConstraints(
                          minWidth: AppSpacing.minTouchTarget,
                          minHeight: AppSpacing.minTouchTarget,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(),
                const SizedBox(height: AppSpacing.md),
              ],
              Text(
                'Export & Print (Offline A4 PDF)',
                style: AppTextStyles.h3,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Single tent creates a foldable A4 card with cut & fold guides. Batch export lays out $_tentsPerPage tents per A4 sheet.',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  PgButton(
                    label: 'Print ${activeTable.code} Tent',
                    icon: LucideIcons.printer,
                    isLoading: _isBusy,
                    onPressed: () => _exportSinglePdf(
                      table: activeTable,
                      config: config,
                      mode: _ExportMode.print,
                    ),
                  ),
                  PgButton(
                    label: 'Save PDF',
                    icon: LucideIcons.download,
                    variant: PgButtonVariant.outline,
                    onPressed: _isBusy
                        ? null
                        : () => _exportSinglePdf(
                            table: activeTable,
                            config: config,
                            mode: _ExportMode.save,
                          ),
                  ),
                  PgButton(
                    label: 'Share',
                    icon: LucideIcons.share2,
                    variant: PgButtonVariant.outline,
                    onPressed: _isBusy
                        ? null
                        : () => _exportSinglePdf(
                            table: activeTable,
                            config: config,
                            mode: _ExportMode.share,
                          ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              const Divider(),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  PgButton(
                    label: 'Print Sheet ($exportCount)',
                    icon: LucideIcons.printer,
                    variant: PgButtonVariant.secondary,
                    onPressed: _isBusy
                        ? null
                        : () => _exportBatchPdf(
                            tables: tables,
                            activeTable: activeTable,
                            config: config,
                            mode: _ExportMode.print,
                          ),
                  ),
                  PgButton(
                    label: 'Save All PDF ($exportCount)',
                    icon: LucideIcons.download,
                    variant: PgButtonVariant.outline,
                    onPressed: _isBusy
                        ? null
                        : () => _exportBatchPdf(
                            tables: tables,
                            activeTable: activeTable,
                            config: config,
                            mode: _ExportMode.save,
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _ExportMode { print, save, share }
