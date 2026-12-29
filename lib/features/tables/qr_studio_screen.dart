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
import '../web_menu_backups/cloud_menu_sync_service.dart';
import 'qr_pdf_service.dart';

/// Live Web Menu Table QR Tent Studio with real-time preview, brand swatches,
/// center logo embedding, and offline A4 PDF print/save/share export.
class QrStudioScreen extends ConsumerStatefulWidget {
  const QrStudioScreen({super.key, this.initialTableId});

  final String? initialTableId;

  @override
  ConsumerState<QrStudioScreen> createState() => _QrStudioScreenState();
}

class _QrStudioScreenState extends ConsumerState<QrStudioScreen> {
  static const int _maxLogoBytes = 2 * 1024 * 1024;

  final TextEditingController _baseUrlCtrl = TextEditingController();
  final TextEditingController _headlineCtrl = TextEditingController();
  final TextEditingController _footerNoteCtrl = TextEditingController();

  String? _activeTableId;
  String _selectedColorHex = '#0071E3';
  String? _logoBase64;
  bool _showCafeName = true;
  bool _showUrlOnTent = true;
  int _tentsPerPage = 4;
  final Set<String> _selectedExportIds = <String>{};
  bool _initializedBaseUrl = false;
  bool _isBusy = false;

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _headlineCtrl.dispose();
    _footerNoteCtrl.dispose();
    super.dispose();
  }

  void _ensureInitialized(
    List<TableModel> tables,
    RestaurantConfig config,
  ) {
    if (!_initializedBaseUrl) {
      _initializedBaseUrl = true;
      _baseUrlCtrl.text = config.normalizedHostedMenuUrl;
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
      final first = preferred ?? tables.first;
      _loadTableIntoDraft(first);
      if (_selectedExportIds.isEmpty) {
        _selectedExportIds.addAll(tables.map((t) => t.id));
      }
    }
  }

  void _loadTableIntoDraft(TableModel table) {
    _activeTableId = table.id;
    _selectedColorHex = resolveQrSwatch(table.qrAccentColorHex).hex;
    _logoBase64 = table.customLogoBase64;
    _headlineCtrl.text = table.qrHeadline.trim().isEmpty
        ? 'Scan to Browse Menu'
        : table.qrHeadline;
    _footerNoteCtrl.text = table.qrWifiNote.trim();
  }

  void _selectTable(TableModel table) {
    setState(() => _loadTableIntoDraft(table));
  }

  String _effectiveBaseUrl(RestaurantConfig config) {
    final typed = _baseUrlCtrl.text.trim();
    if (typed.isEmpty) return config.normalizedHostedMenuUrl;
    return typed.replaceAll(RegExp(r'/+$'), '');
  }

  String _urlForTable(TableModel table, RestaurantConfig config) {
    return QrPdfService.buildHostedTableMenuUrl(
      baseUrl: _effectiveBaseUrl(config),
      table: table,
    );
  }

  Future<void> _saveHostedUrlToConfig(RestaurantConfig config) async {
    final err = CloudMenuSyncService.validateHostedUrl(_baseUrlCtrl.text);
    if (err != null) {
      PgToast.error(context, err);
      return;
    }
    final clean = _baseUrlCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    await ref
        .read(appDataProvider.notifier)
        .updateConfig(config.copyWith(hostedMenuUrl: clean));
    if (!mounted) return;
    PgToast.success(context, 'Saved Live Web Menu URL.');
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
            ? 'Scan to Browse Menu'
            : _headlineCtrl.text.trim(),
        qrAccentColorHex: _selectedColorHex,
        qrWifiNote: _footerNoteCtrl.text.trim(),
        customLogoBase64: _logoBase64,
        clearCustomLogo: _logoBase64 == null || _logoBase64!.trim().isEmpty,
        updatedAt: DateTime.now().toUtc(),
      );
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertTable(updated);
      await repo.logEvent(
        category: AuditCategory.tables,
        action: 'TABLE_QR_STYLE_SAVED',
        message: 'Updated QR tent styling for table ${table.code}.',
        metadata: {'tableId': table.id, 'colorHex': _selectedColorHex},
      );
      if (!mounted) return;
      PgToast.success(
        context,
        'Saved QR style to ${table.code}.',
        dedupeKey: 'qr_style_${table.id}',
      );
    } on PosActionException catch (e) {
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
          'Copy the current QR color, logo, headline, and footer note to all ${tables.length} tables?',
      confirmLabel: 'Apply to All',
    );
    if (!confirmed || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      final headline = _headlineCtrl.text.trim().isEmpty
          ? 'Scan to Browse Menu'
          : _headlineCtrl.text.trim();
      final footerNote = _footerNoteCtrl.text.trim();
      final clearLogo = _logoBase64 == null || _logoBase64!.trim().isEmpty;
      final now = DateTime.now().toUtc();

      for (final t in tables) {
        await repo.upsertTable(
          t.copyWith(
            qrHeadline: headline,
            qrAccentColorHex: _selectedColorHex,
            qrWifiNote: footerNote,
            customLogoBase64: _logoBase64,
            clearCustomLogo: clearLogo,
            updatedAt: now,
          ),
        );
      }
      await repo.logEvent(
        category: AuditCategory.tables,
        action: 'TABLE_QR_STYLE_APPLIED_ALL',
        message: 'Applied QR tent styling to all ${tables.length} tables.',
        metadata: {'count': tables.length, 'colorHex': _selectedColorHex},
      );
      if (!mounted) return;
      PgToast.success(
        context,
        'Applied QR style to all ${tables.length} tables.',
      );
    } on PosActionException catch (e) {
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
      footerNote: _footerNoteCtrl.text.trim(),
      accentColorHex: _selectedColorHex,
      logoBase64: _logoBase64 ?? config.logoBase64,
      showCafeName: _showCafeName,
      showUrlOnTent: _showUrlOnTent,
      displayUrlLabel: QrPdfService.buildPrintedCaption(
        table: activeTable,
        orderUrl: url,
        showUrlOnTent: _showUrlOnTent,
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
        footerNote: t.qrWifiNote,
        accentColorHex: t.qrAccentColorHex,
        logoBase64: t.customLogoBase64 ?? config.logoBase64,
        showCafeName: _showCafeName,
        showUrlOnTent: _showUrlOnTent,
        displayUrlLabel: QrPdfService.buildPrintedCaption(
          table: t,
          orderUrl: url,
          showUrlOnTent: _showUrlOnTent,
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
          'dawatos_qr_${table.code.toLowerCase()}_${PgFormatters.fileTimestamp(DateTime.now())}.pdf';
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
          'dawatos_qr_sheet_${items.length}tables_${PgFormatters.fileTimestamp(DateTime.now())}.pdf';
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
      'Live Web Menu URL copied to clipboard.',
      dedupeKey: 'clipboard_copy',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tables = List<TableModel>.from(ref.watch(tablesProvider))
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));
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
            currentUser.permissions.canManageWebMenuAndBackups);

    _ensureInitialized(tables, config);

    final tokens = context.pgTokens;

    if (tables.isEmpty) {
      return ColoredBox(
        color: tokens.canvas,
        child: const PgEmptyState(
          title: 'No tables configured',
          message:
              'Add dining tables in Floor Plan to generate Live Web Menu QR tents.',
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
    final logoBytes = QrPdfService.decodeLogoBytes(
      _logoBase64 ?? config.logoBase64,
    );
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
            allSelected: allSelected,
            vertical: isDesktop,
          );

          final controlsPanel = _buildControlsPanel(
            tables: tables,
            activeTable: activeTable,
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
          );

          return SingleChildScrollView(
            padding: pad,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(config, tables.length),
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

  Widget _buildHeader(RestaurantConfig config, int tableCount) {
    final tokens = context.pgTokens;
    final uri = Uri.tryParse(_effectiveBaseUrl(config));
    final hostLabel =
        uri != null && uri.host.isNotEmpty ? uri.host : config.normalizedHostedMenuUrl;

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
              'Table QR Studio',
              style: AppTextStyles.display.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: tokens.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Print table QR tents pointing to your live hosted web menu — works on any guest smartphone without Wi-Fi.',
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
              label: 'Live Web · $hostLabel',
              icon: LucideIcons.globe,
              tone: PgBadgeTone.success,
              showDot: true,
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
                  onTap: () => _selectTable(table),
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
              onTap: () => _selectTable(table),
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
    required RestaurantConfig config,
    required bool canManageTables,
    required bool isAdminOrManager,
  }) {
    final tokens = context.pgTokens;
    final logoBytes = QrPdfService.decodeLogoBytes(
      _logoBase64 ?? config.logoBase64,
    );
    final urlError = _baseUrlCtrl.text.trim().isEmpty
        ? null
        : CloudMenuSyncService.validateHostedUrl(_baseUrlCtrl.text);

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

          // Live Hosted Web URL
          if (isAdminOrManager) ...[
            Text(
              'LIVE WEB HOSTING URL',
              style: AppTextStyles.label.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.7,
                color: tokens.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.xs + 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('qr_studio_hosted_url_field'),
                    controller: _baseUrlCtrl,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textPrimary,
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Hosted Customer Menu URL',
                      hintText: DefaultCloudMenuConfig.hostedMenuUrl,
                      errorText: urlError,
                      prefixIcon: const Icon(LucideIcons.globe, size: 16),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                PgButton(
                  label: 'Save',
                  variant: PgButtonVariant.outline,
                  compact: true,
                  onPressed: urlError == null
                      ? () => _saveHostedUrlToConfig(config)
                      : null,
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

          // Custom Cafe Logo Upload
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

          TextField(
            controller: _headlineCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Table Tent Headline',
              hintText: 'Scan to Browse Menu',
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          TextField(
            controller: _footerNoteCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Footer Helper Note (Optional)',
              hintText: 'Build your cart & call waiter to confirm',
            ),
          ),
          const SizedBox(height: AppSpacing.md),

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
                      'Show Restaurant Name',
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
                      'Show Web Link on Printed Tent',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w500,
                        color: tokens.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Displays your clean hosted domain under the QR code.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                    value: _showUrlOnTent,
                    onChanged: (v) => setState(() => _showUrlOnTent = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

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
  }) {
    final tokens = context.pgTokens;
    final headline = _headlineCtrl.text.trim().isEmpty
        ? 'Scan to Browse Menu'
        : _headlineCtrl.text.trim();
    final footerNote = _footerNoteCtrl.text.trim();
    final exportCount = _selectedExportIds.isEmpty
        ? tables.length
        : tables.where((t) => _selectedExportIds.contains(t.id)).length;
    final tentPreviewItem = _printItemForActive(activeTable, config);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                          if (footerNote.isNotEmpty) ...[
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
                                    LucideIcons.sparkles,
                                    size: 14,
                                    color: AppColors.lightPrimary,
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Flexible(
                                    child: Text(
                                      footerNote,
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

        PgCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Encoded Live Web Menu URL',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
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
                      child: SelectableText(
                        orderUrl,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    PgAsyncIconButton(
                      tooltip: 'Copy Live Menu URL',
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
              Text(
                'Export & Print (A4 PDF)',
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
