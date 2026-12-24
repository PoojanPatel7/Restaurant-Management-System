import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'widgets/floor_layout_engine.dart';
import 'widgets/table_furniture_painter.dart';

/// Dialog for adding or editing a dining table in the floor plan, including
/// Zone, Seats (2–16 quick presets), Furniture Style, and live mini vector preview.
class TableFormDialog extends ConsumerStatefulWidget {
  const TableFormDialog({
    super.key,
    this.existing,
    this.suggestedZones = const [],
  });

  final TableModel? existing;
  final List<String> suggestedZones;

  /// Opens the table form dialog and returns the saved [TableModel] if committed.
  static Future<TableModel?> show(
    BuildContext context, {
    TableModel? existing,
    List<String> suggestedZones = const [],
  }) {
    return showDialog<TableModel>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TableFormDialog(
        existing: existing,
        suggestedZones: suggestedZones,
      ),
    );
  }

  @override
  ConsumerState<TableFormDialog> createState() => _TableFormDialogState();
}

class _TableFormDialogState extends ConsumerState<TableFormDialog> {
  static const Uuid _uuid = Uuid();
  static const List<String> _defaultZones = <String>[
    'Main Hall',
    'Outdoor',
    'AC Lounge',
  ];
  static const List<int> _seatPresets = <int>[2, 4, 6, 8, 12, 16];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _zoneCtrl;
  late final TextEditingController _capacityCtrl;
  late final TextEditingController _headlineCtrl;
  late final TextEditingController _wifiCtrl;

  late PgTableShape _selectedShape;
  bool _isSaving = false;

  bool get _isEditing => widget.existing != null;

  int get _previewCapacity =>
      (int.tryParse(_capacityCtrl.text.trim()) ?? 4).clamp(1, 24);

  @override
  void initState() {
    super.initState();
    final table = widget.existing;
    final config = ref.read(restaurantConfigProvider);
    final defaultWifi = config.wifiSsid.trim().isEmpty
        ? ''
        : (config.wifiPassword.trim().isEmpty
              ? 'Wi-Fi: ${config.wifiSsid.trim()}'
              : 'Wi-Fi: ${config.wifiSsid.trim()} · Pass: ${config.wifiPassword.trim()}');

    _codeCtrl = TextEditingController(text: table?.code ?? '');
    _nameCtrl = TextEditingController(text: table?.name ?? '');
    _zoneCtrl = TextEditingController(text: table?.zone ?? 'Main Hall');
    _capacityCtrl = TextEditingController(
      text: (table?.capacity ?? 4).toString(),
    );
    _headlineCtrl = TextEditingController(
      text: table?.qrHeadline ?? 'Scan to Browse & Order',
    );
    _wifiCtrl = TextEditingController(text: table?.qrWifiNote ?? defaultWifi);
    _selectedShape =
        table?.effectiveShape ??
        PgTableShape.infer(
          capacity: table?.capacity ?? 4,
          name: table?.name ?? '',
          zone: table?.zone ?? 'Main Hall',
        );
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _zoneCtrl.dispose();
    _capacityCtrl.dispose();
    _headlineCtrl.dispose();
    _wifiCtrl.dispose();
    super.dispose();
  }

  List<String> _zoneChips(List<TableModel> tables) {
    final seen = <String>{};
    final result = <String>[];
    void add(String z) {
      final trimmed = z.trim();
      if (trimmed.isEmpty) return;
      if (seen.add(trimmed.toLowerCase())) {
        result.add(trimmed);
      }
    }

    for (final z in _defaultZones) {
      add(z);
    }
    for (final z in widget.suggestedZones) {
      add(z);
    }
    for (final t in tables) {
      add(t.zone);
    }
    return result;
  }

  Future<void> _save() async {
    final actor = ref.read(currentUserProvider);
    final canManage =
        actor != null &&
        actor.isActive &&
        (actor.role == UserRole.admin || actor.permissions.canManageTables);
    if (!canManage) {
      PgToast.warning(
        context,
        'Table management permission is required to save tables.',
        dedupeKey: 'perm_table_manage',
      );
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final existing = widget.existing;
    final code = _codeCtrl.text.trim().toUpperCase();
    final name = _nameCtrl.text.trim();
    final zone = _zoneCtrl.text.trim();
    final capacity = int.tryParse(_capacityCtrl.text.trim()) ?? 4;
    final headline = _headlineCtrl.text.trim().isEmpty
        ? 'Scan to Order · $code'
        : _headlineCtrl.text.trim();
    final wifiNote = _wifiCtrl.text.trim();

    final saved =
        (existing ??
                TableModel(
                  id: 'tbl-${code.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}-${_uuid.v4().substring(0, 4)}',
                  code: code,
                  name: name,
                  zone: zone,
                  capacity: capacity,
                  shape: _selectedShape,
                  updatedAt: DateTime.now().toUtc(),
                ))
            .copyWith(
              code: code,
              name: name,
              zone: zone,
              capacity: capacity,
              shape: _selectedShape,
              qrHeadline: headline,
              qrWifiNote: wifiNote,
              updatedAt: DateTime.now().toUtc(),
            );

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertTable(saved);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.tables,
          action: _isEditing ? 'TABLE_UPDATED' : 'TABLE_CREATED',
          message:
              '${_isEditing ? "Updated" : "Created"} table ${saved.code} (${saved.name}) in ${saved.zone}.',
          metadata: {
            'tableId': saved.id,
            'code': saved.code,
            'zone': saved.zone,
            'capacity': saved.capacity,
            'shape': saved.effectiveShape.wireValue,
          },
        );
      }
      if (mounted) Navigator.of(context).pop(saved);
    } on LanMutationException catch (e) {
      if (mounted) {
        PgToast.error(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final tables = ref.watch(tablesProvider);
    final zones = _zoneChips(tables);
    final media = MediaQuery.sizeOf(context);
    final isPhone = PgBreakpoints.ofWidth(media.width) == PgBreakpoint.phone;
    final maxWidth = (media.width - (isPhone ? 24 : 32)).clamp(280.0, 580.0);
    final maxHeight = (media.height * 0.90).clamp(360.0, 780.0);
    final bodyPad = isPhone ? AppSpacing.lg : AppSpacing.xl;

    return Dialog(
      insetPadding: EdgeInsets.all(isPhone ? AppSpacing.md : AppSpacing.lg),
      backgroundColor: tokens.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(
                bodyPad,
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: tokens.surfaceLow,
                border: Border(
                  bottom: BorderSide(color: tokens.hairlineBorder),
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.card),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: tokens.primaryTint,
                      borderRadius: AppRadius.controlBorder,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _isEditing ? LucideIcons.pencil : LucideIcons.layoutGrid,
                      size: 18,
                      color: tokens.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      _isEditing
                          ? 'Edit Table ${widget.existing!.code}'
                          : 'Add New Table',
                      style: AppTextStyles.h2.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  PgAsyncIconButton(
                    tooltip: 'Close',
                    showSuccessFeedback: false,
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(null),
                    icon: Icon(
                      LucideIcons.x,
                      size: 18,
                      color: tokens.textSecondary,
                    ),
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.minTouchTarget,
                      minHeight: AppSpacing.minTouchTarget,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(bodyPad),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Live Mini Vector Preview
                      _buildFurniturePreview(tokens),
                      const SizedBox(height: AppSpacing.lg),

                      if (isPhone) ...[
                        _buildCodeField(tables),
                        const SizedBox(height: AppSpacing.md),
                        _buildCapacityField(),
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: _buildCodeField(tables)),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(flex: 2, child: _buildCapacityField()),
                          ],
                        ),
                      const SizedBox(height: AppSpacing.sm),

                      // Quick Seat Presets (2-16)
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Seats:',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textMuted,
                            ),
                          ),
                          for (final seats in _seatPresets)
                            PgAsyncInkWell(
                              borderRadius: AppRadius.pillBorder,
                              showProgressBar: false,
                              onTap: () => setState(() {
                                _capacityCtrl.text = seats.toString();
                              }),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: _previewCapacity == seats
                                      ? tokens.primary
                                      : tokens.surfaceDefault,
                                  borderRadius: AppRadius.pillBorder,
                                  border: Border.all(
                                    color: _previewCapacity == seats
                                        ? tokens.primary
                                        : tokens.hairlineBorder,
                                  ),
                                ),
                                child: Text(
                                  '${seats}p',
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: _previewCapacity == seats
                                        ? tokens.onPrimary
                                        : tokens.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),

                      // Furniture Style Picker
                      Text(
                        'Furniture Style',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs + 2),
                      Wrap(
                        spacing: AppSpacing.xs + 2,
                        runSpacing: AppSpacing.xs + 2,
                        children: PgTableShape.values.map((shape) {
                          final selected = _selectedShape == shape;
                          return PgAsyncInkWell(
                            borderRadius: AppRadius.pillBorder,
                            showProgressBar: false,
                            onTap: () => setState(() => _selectedShape = shape),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? tokens.primaryTint
                                    : tokens.surfaceDefault,
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: selected
                                      ? tokens.primary
                                      : tokens.hairlineBorder,
                                ),
                              ),
                              child: Text(
                                shape.label,
                                style: AppTextStyles.caption.copyWith(
                                  color: selected
                                      ? tokens.primary
                                      : tokens.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: AppSpacing.md),

                      TextFormField(
                        controller: _nameCtrl,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) =>
                            PgValidators.required(v, label: 'Table name') ??
                            PgValidators.maxLength(v, 50, label: 'Table name'),
                        decoration: const InputDecoration(
                          labelText: 'Display Name *',
                          hintText: 'e.g., Window Booth 09',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _zoneCtrl,
                        textCapitalization: TextCapitalization.words,
                        validator: (v) =>
                            PgValidators.required(v, label: 'Zone') ??
                            PgValidators.maxLength(v, 40, label: 'Zone'),
                        decoration: const InputDecoration(
                          labelText: 'Floor Zone *',
                          hintText: 'e.g., Main Hall, Outdoor, Rooftop',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: zones.map((zone) {
                          final selected =
                              _zoneCtrl.text.trim().toLowerCase() ==
                              zone.toLowerCase();
                          return PgAsyncInkWell(
                            borderRadius: AppRadius.pillBorder,
                            showProgressBar: false,
                            onTap: () => setState(() => _zoneCtrl.text = zone),
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: AppSpacing.minTouchTarget,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: AppSpacing.sm,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: selected
                                    ? tokens.primary
                                    : tokens.surfaceDefault,
                                borderRadius: AppRadius.pillBorder,
                                border: Border.all(
                                  color: selected
                                      ? tokens.primary
                                      : tokens.hairlineBorder,
                                ),
                              ),
                              child: Text(
                                zone,
                                style: AppTextStyles.caption.copyWith(
                                  color: selected
                                      ? tokens.onPrimary
                                      : tokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      TextFormField(
                        controller: _headlineCtrl,
                        validator: (v) => PgValidators.maxLength(
                          v,
                          80,
                          label: 'QR headline',
                        ),
                        decoration: const InputDecoration(
                          labelText: 'QR Tent Headline',
                          hintText: 'Scan to Browse & Order',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _wifiCtrl,
                        validator: (v) => PgValidators.maxLength(
                          v,
                          120,
                          label: 'Wi-Fi helper note',
                        ),
                        decoration: const InputDecoration(
                          labelText: 'QR Wi-Fi Helper Note',
                          hintText: 'Wi-Fi: Cafe_LAN · Pass: welcome123',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: bodyPad,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: tokens.surfaceLow,
                border: Border(
                  top: BorderSide(color: tokens.hairlineBorder),
                ),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppRadius.card),
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  PgButton(
                    label: 'Cancel',
                    variant: PgButtonVariant.outline,
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(null),
                  ),
                  PgButton(
                    label: _isEditing ? 'Save Table' : 'Create Table',
                    icon: LucideIcons.check,
                    isLoading: _isSaving,
                    onPressed: _save,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFurniturePreview(PgDesignTokens tokens) {
    final cap = _previewCapacity;
    final footprint = FloorLayoutEngine.footprintFor(
      capacity: cap,
      shape: _selectedShape,
    );
    final codeText = _codeCtrl.text.trim().isEmpty
        ? 'NEW'
        : _codeCtrl.text.trim().toUpperCase();

    return Container(
      height: 124,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: footprint.width,
                  height: footprint.height,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: PgArchitecturalTablePainter(
                            shape: _selectedShape,
                            capacity: cap,
                            isVacant: false,
                            accentColor: tokens.primary,
                            isSelected: false,
                            isHovered: false,
                            guestCount: cap,
                            reducedMotion: true,
                            isDark: tokens.isDark,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.canvas.withValues(alpha: 0.86),
                          borderRadius: AppRadius.pillBorder,
                          border: Border.all(color: tokens.border),
                        ),
                        child: Text(
                          '$codeText • ${cap}p',
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'VECTOR PREVIEW',
                style: AppTextStyles.label.copyWith(
                  color: tokens.textMuted,
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _selectedShape.label,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '$cap seats • ${footprint.width.round()}×${footprint.height.round()}',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.primary,
                ),
              ),
            ],
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
    );
  }

  Widget _buildCodeField(List<TableModel> tables) => TextFormField(
    controller: _codeCtrl,
    textCapitalization: TextCapitalization.characters,
    onChanged: (_) => setState(() {}),
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_-]')),
      LengthLimitingTextInputFormatter(16),
    ],
    style: AppTextStyles.mono,
    validator: (v) {
      final base = PgValidators.tableCode(v);
      if (base != null) return base;
      final normalized = v!.trim().toUpperCase();
      final dup = tables.any(
        (t) =>
            t.id != widget.existing?.id &&
            t.code.trim().toUpperCase() == normalized,
      );
      if (dup) return 'Code "$normalized" already exists';
      return null;
    },
    decoration: const InputDecoration(
      labelText: 'Table Code *',
      hintText: 'T09',
    ),
  );

  Widget _buildCapacityField() => TextFormField(
    controller: _capacityCtrl,
    keyboardType: TextInputType.number,
    onChanged: (_) => setState(() {}),
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    style: AppTextStyles.mono,
    validator: (v) {
      final n = int.tryParse((v ?? '').trim());
      if (n == null || n < 1) return 'Min 1 seat';
      if (n > 50) return 'Max 50 seats';
      return null;
    },
    decoration: const InputDecoration(
      labelText: 'Capacity *',
      suffixText: 'seats',
      hintText: '4',
    ),
  );
}
