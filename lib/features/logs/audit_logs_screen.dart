import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/local_file_helper.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';

/// Date range preset options for filtering audit logs.
enum AuditDatePreset {
  today('Today'),
  week('7 Days'),
  month('30 Days'),
  all('All'),
  custom('Custom');

  const AuditDatePreset(this.label);
  final String label;
}

/// Pure CSV / JSON formatting helper for filtered [AuditLog] exports.
abstract final class AuditLogExporter {
  static const List<String> csvHeaders = [
    'ID',
    'Timestamp (ISO)',
    'Category',
    'Severity',
    'Action',
    'Message',
    'User ID',
    'User Name',
    'User Role',
    'Device ID',
    'Metadata JSON',
  ];

  static const Set<String> _safeMetadataFlags = <String>{
    'pinchanged',
    'passwordchanged',
    'pinreset',
    'passwordreset',
    'checksumsha256',
  };

  static bool _isSensitiveKey(String rawKey) {
    final key = rawKey.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (key.isEmpty || _safeMetadataFlags.contains(key)) return false;
    return key == 'pin' ||
        key == 'sig' ||
        key == 'signature' ||
        key.contains('token') ||
        key.contains('password') ||
        key.contains('passwd') ||
        key.contains('secret') ||
        key.contains('hash') ||
        key.contains('salt') ||
        key.contains('bearer') ||
        key.contains('authorization') ||
        key.contains('cookie') ||
        key.contains('hmac') ||
        key.contains('boundclientip') ||
        key.contains('bounddevicefingerprint');
  }

  static dynamic _redactValue(dynamic value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _isSensitiveKey(entry.key.toString())
              ? '[REDACTED]'
              : _redactValue(entry.value),
      };
    }
    if (value is List) {
      return value.map(_redactValue).toList();
    }
    return value;
  }

  /// Recursively redacts tokens, hashes, salts, PINs, passwords, and secrets.
  static Map<String, dynamic> redactMetadata(Map<String, dynamic> metadata) {
    if (metadata.isEmpty) return const <String, dynamic>{};
    return Map<String, dynamic>.from(_redactValue(metadata) as Map);
  }

  /// Returns a redacted JSON representation of [entry] safe for UI, clipboard, or export.
  static Map<String, dynamic> redactedLogJson(AuditLog entry) {
    final map = entry.toJson();
    map['metadata'] = redactMetadata(entry.metadata);
    return map;
  }

  /// Converts [logs] into RFC-4180 formula-safe CSV text with redacted metadata.
  static String buildCsv(List<AuditLog> logs) {
    final rows = logs.map((entry) {
      final safeMeta = redactMetadata(entry.metadata);
      return <Object?>[
        entry.id,
        entry.timestamp.toUtc().toIso8601String(),
        entry.category.wireValue,
        entry.severity.wireValue,
        entry.action,
        entry.message,
        entry.userId,
        entry.userName,
        entry.userRole,
        entry.deviceId,
        jsonEncode(safeMeta),
      ];
    }).toList();
    return CsvJsonUtils.toCsv(csvHeaders, rows);
  }

  /// Converts [logs] into indented JSON text with sensitive metadata redacted.
  static String buildJson(List<AuditLog> logs) {
    return CsvJsonUtils.prettyJson({
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'count': logs.length,
      'logs': logs.map(redactedLogJson).toList(),
    });
  }
}

/// Live reactive system audit log viewer with filters, metadata inspection,
/// and CSV/JSON export.
class AuditLogsScreen extends ConsumerStatefulWidget {
  const AuditLogsScreen({super.key});

  @override
  ConsumerState<AuditLogsScreen> createState() => _AuditLogsScreenState();
}

class _AuditLogsScreenState extends ConsumerState<AuditLogsScreen>
    with SingleTickerProviderStateMixin {
  static const int _pageSize = 150;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'audit_logs_search');
  VoidCallback? _unregisterSearchShortcut;
  late final AnimationController _pulseCtrl;
  String? _lastTopLogId;

  AuditDatePreset _datePreset = AuditDatePreset.all;
  DateTimeRange? _customRange;
  AuditCategory? _categoryFilter;
  AuditSeverity? _severityFilter;
  String? _userIdFilter;
  String _searchQuery = '';

  final Set<String> _expandedLogIds = <String>{};
  int _visibleLimit = _pageSize;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _searchFocusNode.dispose();
    _searchCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _datePreset != AuditDatePreset.all ||
      _categoryFilter != null ||
      _severityFilter != null ||
      _userIdFilter != null ||
      _searchQuery.trim().isNotEmpty;

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _datePreset = AuditDatePreset.all;
      _customRange = null;
      _categoryFilter = null;
      _severityFilter = null;
      _userIdFilter = null;
      _searchQuery = '';
      _visibleLimit = _pageSize;
    });
  }

  Future<void> _selectDatePreset(AuditDatePreset preset) async {
    if (preset == AuditDatePreset.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 3),
        lastDate: DateTime(now.year + 1),
        initialDateRange:
            _customRange ??
            DateTimeRange(
              start: now.subtract(const Duration(days: 7)),
              end: now,
            ),
        builder: (context, child) {
          return Theme(
            data: PlateGridTheme.light(),
            child: child ?? const SizedBox.shrink(),
          );
        },
      );
      if (picked != null && mounted) {
        setState(() {
          _datePreset = AuditDatePreset.custom;
          _customRange = picked;
          _visibleLimit = _pageSize;
        });
      }
      return;
    }

    setState(() {
      _datePreset = preset;
      _customRange = null;
      _visibleLimit = _pageSize;
    });
  }

  List<AuditLog> _applyFilters(List<AuditLog> logs) {
    final nowLocal = DateTime.now();
    final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final query = _searchQuery.trim().toLowerCase();

    final sorted = List<AuditLog>.from(logs)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return sorted.where((entry) {
      final localTs = entry.timestamp.toLocal();

      // Date range filter
      switch (_datePreset) {
        case AuditDatePreset.today:
          if (localTs.isBefore(todayStart)) return false;
        case AuditDatePreset.week:
          if (localTs.isBefore(todayStart.subtract(const Duration(days: 6)))) {
            return false;
          }
        case AuditDatePreset.month:
          if (localTs.isBefore(todayStart.subtract(const Duration(days: 29)))) {
            return false;
          }
        case AuditDatePreset.custom:
          final range = _customRange;
          if (range != null) {
            final start = DateTime(
              range.start.year,
              range.start.month,
              range.start.day,
            );
            final endExclusive = DateTime(
              range.end.year,
              range.end.month,
              range.end.day + 1,
            );
            if (localTs.isBefore(start) || !localTs.isBefore(endExclusive)) {
              return false;
            }
          }
        case AuditDatePreset.all:
          break;
      }

      if (_categoryFilter != null && entry.category != _categoryFilter) {
        return false;
      }
      if (_severityFilter != null && entry.severity != _severityFilter) {
        return false;
      }
      if (_userIdFilter != null && entry.userId != _userIdFilter) {
        return false;
      }

      if (query.isNotEmpty) {
        final safeMeta = AuditLogExporter.redactMetadata(entry.metadata);
        final metaStr = safeMeta.isEmpty
            ? ''
            : jsonEncode(safeMeta).toLowerCase();
        final matches =
            entry.action.toLowerCase().contains(query) ||
            entry.message.toLowerCase().contains(query) ||
            entry.userName.toLowerCase().contains(query) ||
            entry.userId.toLowerCase().contains(query) ||
            entry.userRole.toLowerCase().contains(query) ||
            entry.deviceId.toLowerCase().contains(query) ||
            entry.category.label.toLowerCase().contains(query) ||
            metaStr.contains(query);
        if (!matches) return false;
      }

      return true;
    }).toList();
  }

  List<_UserFilterOption> _buildUserOptions(
    List<UserAccount> accounts,
    List<AuditLog> logs,
  ) {
    final byId = <String, String>{};
    for (final acc in accounts) {
      byId[acc.id] = '${acc.displayName} (${acc.role.label})';
    }
    for (final entry in logs) {
      byId.putIfAbsent(
        entry.userId,
        () => entry.userRole == 'system'
            ? entry.userName
            : '${entry.userName} (${entry.userRole})',
      );
    }
    final list = byId.entries
        .map((e) => _UserFilterOption(id: e.key, label: e.value))
        .toList()
      ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return list;
  }

  Future<void> _exportLogs(
    List<AuditLog> filtered, {
    required bool asCsv,
  }) async {
    if (_isExporting) return;
    if (filtered.isEmpty) {
      _showNotice('No filtered log entries to export.', isError: true);
      return;
    }

    setState(() => _isExporting = true);
    final ext = asCsv ? 'csv' : 'json';
    final mime = asCsv ? 'text/csv' : 'application/json';
    final content = asCsv
        ? AuditLogExporter.buildCsv(filtered)
        : AuditLogExporter.buildJson(filtered);
    final fileName =
        'plategrid_audit_logs_${PgFormatters.fileTimestamp(DateTime.now())}.$ext';

    var exported = false;
    try {
      final savedUri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
        mimeType: mime,
        dialogTitle: 'Export Audit Logs (.$ext)',
      );
      if (savedUri == null) {
        _showNotice('Export cancelled.');
      } else {
        exported = true;
        _showNotice('Exported ${filtered.length} logs to $savedUri');
      }
    } catch (_) {
      // Graceful desktop/headless fallback when native save picker is unavailable.
      try {
        final savedPath = await writeTempTextFile(fileName, content);
        if (savedPath == null) {
          _showNotice('Export is unavailable in this browser.', isError: true);
        } else {
          exported = true;
          _showNotice('Saved ${filtered.length} logs to $savedPath');
        }
      } catch (e) {
        _showNotice('Export failed: $e', isError: true);
      }
    } finally {
      if (exported) {
        await ref.read(appDataProvider.notifier).logEvent(
          category: AuditCategory.auth,
          action: 'AUDIT_LOGS_EXPORTED',
          message:
              'Exported ${filtered.length} audit log entries as .${ext.toUpperCase()}.',
          metadata: {
            'format': ext,
            'count': filtered.length,
            'filtered': _hasActiveFilters,
          },
        );
      }
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _showNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? AppColors.crimson : AppColors.obsidianSlate,
        content: Text(
          message,
          style: AppTextStyles.body.copyWith(color: AppColors.textDarkPrimary),
        ),
      ),
    );
  }

  void _toggleExpanded(String logId) {
    setState(() {
      if (_expandedLogIds.contains(logId)) {
        _expandedLogIds.remove(logId);
      } else {
        _expandedLogIds.add(logId);
      }
    });
  }

  Future<void> _copyLogJson(AuditLog entry) async {
    await Clipboard.setData(
      ClipboardData(
        text: CsvJsonUtils.prettyJson(AuditLogExporter.redactedLogJson(entry)),
      ),
    );
    _showNotice('Copied redacted log ${entry.action} JSON to clipboard.');
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(currentUserProvider);
    final canViewLogs =
        currentUser != null &&
        currentUser.isActive &&
        (currentUser.role == UserRole.admin ||
            currentUser.role == UserRole.manager);

    if (!canViewLogs) {
      return ColoredBox(
        color: AppColors.warmIvory,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: const PgCard(
                borderColor: AppColors.crimson,
                child: PgEmptyState(
                  icon: LucideIcons.shieldAlert,
                  title: 'Audit Logs Restricted',
                  message:
                      'Only Admin and Manager accounts can view or export system audit logs.',
                ),
              ),
            ),
          ),
        ),
      );
    }

    final allLogs = ref.watch(logsProvider);
    final accounts = ref.watch(accountsProvider);

    // One-shot pulse animation whenever a new log arrives (never repeats forever).
    final topId = allLogs.isEmpty ? null : allLogs.first.id;
    if (topId != null && _lastTopLogId != null && topId != _lastTopLogId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pulseCtrl.forward(from: 0);
      });
    }
    _lastTopLogId = topId;

    final filtered = _applyFilters(allLogs);
    final infoCount =
        filtered.where((l) => l.severity == AuditSeverity.info).length;
    final warningCount =
        filtered.where((l) => l.severity == AuditSeverity.warning).length;
    final criticalCount =
        filtered.where((l) => l.severity == AuditSeverity.critical).length;
    final userOptions = _buildUserOptions(accounts, allLogs);
    final activeUserValue =
        userOptions.any((u) => u.id == _userIdFilter) ? _userIdFilter : null;

    final visibleLogs = filtered.take(_visibleLimit).toList();
    final remainingCount = filtered.length - visibleLogs.length;

    return ColoredBox(
      color: AppColors.warmIvory,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 680;
                final titleGroup = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        Text(
                          'System Audit Logs',
                          style: AppTextStyles.h1.copyWith(
                            color: AppColors.textLightPrimary,
                          ),
                        ),
                        _LivePulsePill(animation: _pulseCtrl),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Immutable compliance stream across auth, orders, billing, sessions, and LAN events.',
                      style: AppTextStyles.body.copyWith(
                        color: AppColors.textLightSecondary,
                      ),
                    ),
                  ],
                );
                final exportButtons = Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    PgButton(
                      key: const Key('logs_export_csv_btn'),
                      label: 'Export CSV',
                      icon: LucideIcons.fileSpreadsheet,
                      variant: PgButtonVariant.outline,
                      compact: true,
                      isLoading: _isExporting,
                      onPressed: () => _exportLogs(filtered, asCsv: true),
                    ),
                    PgButton(
                      key: const Key('logs_export_json_btn'),
                      label: 'Export JSON',
                      icon: LucideIcons.download,
                      variant: PgButtonVariant.primary,
                      compact: true,
                      isLoading: _isExporting,
                      onPressed: () => _exportLogs(filtered, asCsv: false),
                    ),
                  ],
                );
                if (compact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleGroup,
                      const SizedBox(height: AppSpacing.md),
                      exportButtons,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: titleGroup),
                    const SizedBox(width: AppSpacing.md),
                    exportButtons,
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.xl),

            // KPI Strip
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 900 ? 4 : 2;
                final gap = AppSpacing.md;
                final tileWidth =
                    (constraints.maxWidth - gap * (cols - 1)) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    SizedBox(
                      width: tileWidth,
                      child: PgStatTile(
                        label: 'Total Events',
                        value: '${filtered.length}',
                        subtitle: _hasActiveFilters
                            ? 'of ${allLogs.length} total'
                            : 'Stored in logs.json',
                        icon: LucideIcons.scrollText,
                        accentColor: AppColors.obsidianSlate,
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: PgStatTile(
                        label: 'Info',
                        value: '$infoCount',
                        subtitle: 'Standard operations',
                        icon: LucideIcons.info,
                        accentColor: AppColors.deepTeal,
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: PgStatTile(
                        label: 'Warnings',
                        value: '$warningCount',
                        subtitle: 'Auth fails & changes',
                        icon: LucideIcons.triangleAlert,
                        accentColor: AppColors.warmAmber,
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: PgStatTile(
                        label: 'Critical',
                        value: '$criticalCount',
                        subtitle: 'Voids, restores & kicks',
                        icon: LucideIcons.shieldAlert,
                        accentColor: AppColors.crimson,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.lg),

            // Filters Card
            PgCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 760;
                      final search = PgSearchField(
                        key: const Key('logs_search_field'),
                        controller: _searchCtrl,
                        focusNode: _searchFocusNode,
                        hintText:
                            'Search action, message, user, device, or metadata... (F4)',
                        onChanged: (v) => setState(() {
                          _searchQuery = v;
                          _visibleLimit = _pageSize;
                        }),
                      );
                      final userDropdown = DropdownButtonFormField<String>(
                        key: const Key('logs_user_filter'),
                        initialValue: activeUserValue,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Staff User',
                          prefixIcon: Icon(LucideIcons.user, size: 18),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm + 2,
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('All Users'),
                          ),
                          for (final opt in userOptions)
                            DropdownMenuItem<String>(
                              value: opt.id,
                              child: Text(
                                opt.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _userIdFilter = v;
                          _visibleLimit = _pageSize;
                        }),
                      );
                      if (!wide) {
                        return Column(
                          children: [
                            search,
                            const SizedBox(height: AppSpacing.md),
                            userDropdown,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(flex: 3, child: search),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(flex: 2, child: userDropdown),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Date range row
                  Text(
                    'Date Range',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textLightMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs + 2),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final preset in AuditDatePreset.values)
                        _LogFilterPill(
                          pillKey: Key('logs_date_${preset.name}'),
                          label:
                              preset == AuditDatePreset.custom &&
                                  _customRange != null
                              ? '${PgFormatters.dateShort(_customRange!.start)} – ${PgFormatters.dateShort(_customRange!.end)}'
                              : preset.label,
                          icon: preset == AuditDatePreset.custom
                              ? LucideIcons.calendar
                              : null,
                          selected: _datePreset == preset,
                          onTap: () => _selectDatePreset(preset),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Severity row
                  Text(
                    'Severity',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textLightMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs + 2),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      _LogFilterPill(
                        pillKey: const Key('logs_severity_all'),
                        label: 'All',
                        selected: _severityFilter == null,
                        onTap: () => setState(() {
                          _severityFilter = null;
                          _visibleLimit = _pageSize;
                        }),
                      ),
                      for (final sev in AuditSeverity.values)
                        _LogFilterPill(
                          pillKey: Key('logs_severity_${sev.wireValue}'),
                          label: sev.label,
                          selected: _severityFilter == sev,
                          accentColor: _severityColor(sev),
                          onTap: () => setState(() {
                            _severityFilter = _severityFilter == sev
                                ? null
                                : sev;
                            _visibleLimit = _pageSize;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Category row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Category',
                        style: AppTextStyles.label.copyWith(
                          color: AppColors.textLightMuted,
                        ),
                      ),
                      if (_hasActiveFilters)
                        TextButton.icon(
                          key: const Key('logs_clear_filters_btn'),
                          onPressed: _clearFilters,
                          icon: const Icon(LucideIcons.rotateCcw, size: 14),
                          label: const Text('Clear Filters'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              0,
                              AppSpacing.minTouchTarget,
                            ),
                            foregroundColor: AppColors.burntSaffron,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs + 2),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      _LogFilterPill(
                        pillKey: const Key('logs_category_all'),
                        label: 'All Categories',
                        selected: _categoryFilter == null,
                        onTap: () => setState(() {
                          _categoryFilter = null;
                          _visibleLimit = _pageSize;
                        }),
                      ),
                      for (final cat in AuditCategory.values)
                        _LogFilterPill(
                          pillKey: Key('logs_category_${cat.wireValue}'),
                          label: cat.label,
                          selected: _categoryFilter == cat,
                          accentColor: AppColors.obsidianSlate,
                          onTap: () => setState(() {
                            _categoryFilter = _categoryFilter == cat
                                ? null
                                : cat;
                            _visibleLimit = _pageSize;
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),

            // Log Entries List / Table
            if (visibleLogs.isEmpty)
              PgCard(
                child: PgEmptyState(
                  icon: LucideIcons.scrollText,
                  title: 'No audit logs match these filters',
                  message: _hasActiveFilters
                      ? 'Adjust or clear your filters to see more system events.'
                      : 'Events recorded across POS, KDS, and LAN actions appear here live.',
                  actionLabel: _hasActiveFilters ? 'Clear Filters' : null,
                  onAction: _hasActiveFilters ? _clearFilters : null,
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final isDesktopTable = constraints.maxWidth >= 960;
                  if (isDesktopTable) {
                    return _DesktopLogTable(
                      logs: visibleLogs,
                      expandedIds: _expandedLogIds,
                      onToggleExpand: _toggleExpanded,
                      onCopyJson: _copyLogJson,
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final entry in visibleLogs) ...[
                        _CompactLogCard(
                          entry: entry,
                          expanded: _expandedLogIds.contains(entry.id),
                          onToggleExpand: () => _toggleExpanded(entry.id),
                          onCopyJson: () => _copyLogJson(entry),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                    ],
                  );
                },
              ),

            if (remainingCount > 0) ...[
              const SizedBox(height: AppSpacing.lg),
              Center(
                child: PgButton(
                  label: 'Load More ($remainingCount remaining)',
                  variant: PgButtonVariant.outline,
                  icon: LucideIcons.chevronDown,
                  onPressed: () =>
                      setState(() => _visibleLimit += _pageSize),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LivePulsePill extends StatelessWidget {
  const _LivePulsePill({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = animation.value;
        final scale = 1.0 + (0.28 * (1.0 - (2 * t - 1).abs()) * (t > 0 ? 1 : 0));
        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: AppColors.deepTealSoft,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: AppColors.deepTeal.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform.scale(
                scale: scale,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppColors.deepTeal,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              Text(
                'LIVE',
                style: AppTextStyles.monoSmall.copyWith(
                  color: AppColors.deepTeal,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DesktopLogTable extends StatelessWidget {
  const _DesktopLogTable({
    required this.logs,
    required this.expandedIds,
    required this.onToggleExpand,
    required this.onCopyJson,
  });

  final List<AuditLog> logs;
  final Set<String> expandedIds;
  final ValueChanged<String> onToggleExpand;
  final ValueChanged<AuditLog> onCopyJson;

  @override
  Widget build(BuildContext context) {
    return PgCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header strip
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            decoration: const BoxDecoration(
              color: AppColors.obsidianSlate,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppRadius.card),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 152,
                  child: Text(
                    'TIMESTAMP',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textDarkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 136,
                  child: Text(
                    'SEVERITY',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textDarkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 168,
                  child: Text(
                    'CATEGORY',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textDarkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'ACTION & MESSAGE',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textDarkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 170,
                  child: Text(
                    'ACTOR / DEVICE',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.textDarkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 32),
              ],
            ),
          ),
          for (var i = 0; i < logs.length; i++) ...[
            if (i > 0) const Divider(color: AppColors.borderLight),
            _DesktopLogRow(
              entry: logs[i],
              expanded: expandedIds.contains(logs[i].id),
              onTap: () => onToggleExpand(logs[i].id),
              onCopyJson: () => onCopyJson(logs[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _DesktopLogRow extends StatelessWidget {
  const _DesktopLogRow({
    required this.entry,
    required this.expanded,
    required this.onTap,
    required this.onCopyJson,
  });

  final AuditLog entry;
  final bool expanded;
  final VoidCallback onTap;
  final VoidCallback onCopyJson;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: Key('log_row_${entry.id}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 152,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PgFormatters.dateShort(entry.timestamp),
                        style: AppTextStyles.monoSmall.copyWith(
                          color: AppColors.textLightMuted,
                        ),
                      ),
                      Text(
                        PgFormatters.time24(entry.timestamp),
                        style: AppTextStyles.monoSmall.copyWith(
                          color: AppColors.textLightPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 136,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PgBadge(
                      label: entry.severity.label.toUpperCase(),
                      tone: _severityTone(entry.severity),
                      showDot: true,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 168,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PgBadge(
                      label: entry.category.label,
                      tone: PgBadgeTone.neutral,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.action,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: AppColors.burntSaffron,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        entry.message,
                        style: AppTextStyles.body.copyWith(
                          color: AppColors.textLightPrimary,
                        ),
                        maxLines: expanded ? null : 2,
                        overflow: expanded ? null : TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 170,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.userName,
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textLightPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${entry.userRole} · ${entry.deviceId}',
                        style: AppTextStyles.monoSmall.copyWith(
                          color: AppColors.textLightMuted,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 32,
                  child: Icon(
                    expanded
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 18,
                    color: AppColors.textLightMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: _ExpandedMetadataPanel(
              entry: entry,
              onCopyJson: onCopyJson,
            ),
          ),
      ],
    );
  }
}

class _CompactLogCard extends StatelessWidget {
  const _CompactLogCard({
    required this.entry,
    required this.expanded,
    required this.onToggleExpand,
    required this.onCopyJson,
  });

  final AuditLog entry;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onCopyJson;

  @override
  Widget build(BuildContext context) {
    final accent = _severityColor(entry.severity);
    return PgCard(
      padding: EdgeInsets.zero,
      borderColor: expanded ? accent.withValues(alpha: 0.55) : null,
      child: InkWell(
        key: Key('log_row_${entry.id}'),
        borderRadius: AppRadius.cardBorder,
        onTap: onToggleExpand,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: accent, width: 4)),
            borderRadius: AppRadius.cardBorder,
          ),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  PgBadge(
                    label: entry.severity.label,
                    tone: _severityTone(entry.severity),
                    showDot: true,
                  ),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: PgBadge(label: entry.category.label),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Icon(
                    expanded
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 16,
                    color: AppColors.textLightMuted,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                entry.action,
                style: AppTextStyles.monoSmall.copyWith(
                  color: AppColors.burntSaffron,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                entry.message,
                style: AppTextStyles.body.copyWith(
                  color: AppColors.textLightPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    PgFormatters.dateTime(entry.timestamp),
                    style: AppTextStyles.monoSmall.copyWith(
                      color: AppColors.textLightMuted,
                      fontSize: 11,
                    ),
                  ),
                  Text(
                    '${entry.userName} (${entry.userRole})',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textLightSecondary,
                    ),
                  ),
                ],
              ),
              if (expanded) ...[
                const SizedBox(height: AppSpacing.md),
                _ExpandedMetadataPanel(
                  entry: entry,
                  onCopyJson: onCopyJson,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpandedMetadataPanel extends StatelessWidget {
  const _ExpandedMetadataPanel({
    required this.entry,
    required this.onCopyJson,
  });

  final AuditLog entry;
  final VoidCallback onCopyJson;

  @override
  Widget build(BuildContext context) {
    final safeMeta = AuditLogExporter.redactMetadata(entry.metadata);
    final prettyMeta = safeMeta.isEmpty
        ? '{}'
        : CsvJsonUtils.prettyJson(safeMeta);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.obsidianSlate,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: AppColors.borderDark),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  _DetailChip(label: 'ID', value: entry.id),
                  _DetailChip(label: 'USER ID', value: entry.userId),
                  _DetailChip(label: 'ROLE', value: entry.userRole),
                  _DetailChip(label: 'DEVICE', value: entry.deviceId),
                  _DetailChip(
                    label: 'UTC',
                    value: entry.timestamp.toUtc().toIso8601String(),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: onCopyJson,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, AppSpacing.minTouchTarget),
                  foregroundColor: AppColors.textDarkPrimary,
                ),
                icon: const Icon(LucideIcons.copy, size: 14),
                label: const Text('Copy JSON'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'METADATA',
            style: AppTextStyles.label.copyWith(
              color: AppColors.textDarkSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.elevatedObsidian,
              borderRadius: AppRadius.controlBorder,
              border: Border.all(color: AppColors.borderDark),
            ),
            child: SelectableText(
              prettyMeta,
              style: AppTextStyles.monoSmall.copyWith(
                color: AppColors.textDarkPrimary,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailChip extends StatelessWidget {
  const _DetailChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.elevatedObsidian,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: AppColors.borderDark),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: AppTextStyles.label.copyWith(
                color: AppColors.textDarkSecondary,
                fontSize: 10,
              ),
            ),
            TextSpan(
              text: value,
              style: AppTextStyles.monoSmall.copyWith(
                color: AppColors.textDarkPrimary,
                fontSize: 11,
              ),
            ),
          ],
        ),
        softWrap: true,
      ),
    );
  }
}

class _LogFilterPill extends StatelessWidget {
  const _LogFilterPill({
    this.pillKey,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.accentColor = AppColors.burntSaffron,
  });

  final Key? pillKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accentColor : AppColors.pureSurface,
      borderRadius: AppRadius.pillBorder,
      child: InkWell(
        key: pillKey,
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? accentColor : AppColors.borderLight,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 13,
                  color: selected
                      ? AppColors.pureSurface
                      : AppColors.textLightSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: selected
                      ? AppColors.pureSurface
                      : AppColors.textLightSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserFilterOption {
  const _UserFilterOption({required this.id, required this.label});
  final String id;
  final String label;
}

Color _severityColor(AuditSeverity severity) {
  return switch (severity) {
    AuditSeverity.info => AppColors.deepTeal,
    AuditSeverity.warning => AppColors.warmAmber,
    AuditSeverity.critical => AppColors.crimson,
  };
}

PgBadgeTone _severityTone(AuditSeverity severity) {
  return switch (severity) {
    AuditSeverity.info => PgBadgeTone.success,
    AuditSeverity.warning => PgBadgeTone.warning,
    AuditSeverity.critical => PgBadgeTone.danger,
  };
}
