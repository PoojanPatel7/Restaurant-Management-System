import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/local_file_helper.dart';
import '../../core/widgets/widgets.dart';
import 'widgets/audit_event_inspector.dart';
import 'widgets/audit_filter_toolbar.dart';
import 'widgets/audit_kpi_strip.dart';
import 'widgets/audit_ledger_table.dart';
import 'widgets/audit_log_classifier.dart';
import 'widgets/audit_logs_header.dart';

export 'widgets/audit_log_classifier.dart';

/// Production Master-Detail Audit Logs & Security Ledger screen.
///
/// Orchestrates live reactive filtering, KPI risk spotlighting, deterministic
/// SHA-256 integrity verification, RFC 4180 formula-safe CSV export, and
/// responsive Desktop (68/32 split) / Tablet & Mobile (modal inspector drawer)
/// layouts under Dual-Mode Agave Teal & Antique Brass theming.
class AuditLogsScreen extends ConsumerStatefulWidget {
  const AuditLogsScreen({
    super.key,
    this.onVerifyIntegrityOverride,
    this.onExportCsvOverride,
    this.onCopyEventOverride,
  });

  /// Optional test override for deterministic async integrity verification.
  final Future<AuditIntegrityResult> Function(List<AuditLog> logs)?
  onVerifyIntegrityOverride;

  /// Optional test override for deterministic async CSV export testing.
  final Future<void> Function(List<AuditLog> filtered)? onExportCsvOverride;

  /// Optional test override for deterministic async clipboard copy testing.
  final Future<void> Function(AuditClassifiedEvent event)? onCopyEventOverride;

  @override
  ConsumerState<AuditLogsScreen> createState() => _AuditLogsScreenState();
}

class _AuditLogsScreenState extends ConsumerState<AuditLogsScreen> {
  static final DateFormat _csvFileStamp = DateFormat('yyyyMMdd_HHmm');

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'audit_logs_search');
  VoidCallback? _unregisterSearchShortcut;

  AuditDatePreset _datePreset = AuditDatePreset.all;
  AuditEventCategory _categoryFilter = AuditEventCategory.all;
  AuditKpiSpotlight _kpiSpotlight = AuditKpiSpotlight.none;
  String? _userIdFilter;
  String _searchQuery = '';
  String? _selectedLogId;

  AuditIntegrityResult? _integrityResult;
  int _verifiedLogCount = -1;
  String? _verifiedTopId;

  @override
  void initState() {
    super.initState();
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _searchFocusNode.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _datePreset != AuditDatePreset.all ||
      _categoryFilter != AuditEventCategory.all ||
      _kpiSpotlight != AuditKpiSpotlight.none ||
      _userIdFilter != null ||
      _searchQuery.trim().isNotEmpty;

  Future<void> _clearFilters() async {
    _searchCtrl.clear();
    if (!mounted) return;
    setState(() {
      _datePreset = AuditDatePreset.all;
      _categoryFilter = AuditEventCategory.all;
      _kpiSpotlight = AuditKpiSpotlight.none;
      _userIdFilter = null;
      _searchQuery = '';
    });
  }

  void _selectCategory(AuditEventCategory category) {
    setState(() {
      _categoryFilter = category;
      if (category != AuditEventCategory.all) {
        _kpiSpotlight = AuditKpiSpotlight.none;
      }
    });
  }

  void _selectKpiSpotlight(AuditKpiSpotlight spotlight) {
    setState(() {
      if (_kpiSpotlight == spotlight) {
        _kpiSpotlight = AuditKpiSpotlight.none;
        if (spotlight == AuditKpiSpotlight.eventsToday) {
          _datePreset = AuditDatePreset.all;
        } else {
          _categoryFilter = AuditEventCategory.all;
        }
        return;
      }

      _kpiSpotlight = spotlight;
      switch (spotlight) {
        case AuditKpiSpotlight.eventsToday:
          _categoryFilter = AuditEventCategory.all;
          _datePreset = AuditDatePreset.today;
        case AuditKpiSpotlight.voidsRefunds:
          _datePreset = AuditDatePreset.all;
          _categoryFilter = AuditEventCategory.voids;
        case AuditKpiSpotlight.discountsEdits:
          _datePreset = AuditDatePreset.all;
          _categoryFilter = AuditEventCategory.all;
        case AuditKpiSpotlight.securityAlerts:
          _datePreset = AuditDatePreset.all;
          _categoryFilter = AuditEventCategory.security;
        case AuditKpiSpotlight.none:
          break;
      }
    });
  }

  List<AuditStaffOption> _buildStaffOptions(
    List<UserAccount> accounts,
    List<AuditLog> logs,
  ) {
    final byId = <String, String>{};
    for (final acc in accounts) {
      byId[acc.id] = '${acc.displayName} (${acc.role.label})';
    }
    for (final entry in logs) {
      byId.putIfAbsent(entry.userId, () {
        final role = entry.userRole.trim();
        if (role.isEmpty || role.toLowerCase() == 'system') {
          return entry.userName;
        }
        final formattedRole = '${role[0].toUpperCase()}${role.substring(1)}';
        return '${entry.userName} ($formattedRole)';
      });
    }
    final list = byId.entries
        .map((e) => AuditStaffOption(id: e.key, label: e.value))
        .toList()
      ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return list;
  }

  Future<void> _verifyIntegrity(List<AuditLog> allLogs) async {
    final result = widget.onVerifyIntegrityOverride != null
        ? await widget.onVerifyIntegrityOverride!(allLogs)
        : AuditLogClassifier.verifyLedger(allLogs);

    if (!mounted) return;
    setState(() {
      _integrityResult = result;
      _verifiedLogCount = allLogs.length;
      _verifiedTopId = allLogs.isEmpty ? null : allLogs.first.id;
    });

    if (result.status == AuditIntegrityStatus.mismatch) {
      PgToast.error(context, result.summaryMessage);
    } else {
      PgToast.success(context, result.summaryMessage);
    }
  }

  Future<void> _exportCsv(List<AuditClassifiedEvent> filteredEvents) async {
    final rawLogs = filteredEvents.map((e) => e.entry).toList();
    if (rawLogs.isEmpty) {
      PgToast.error(context, 'No matching audit events to export.');
      return;
    }

    if (widget.onExportCsvOverride != null) {
      final toast = PgToast.loading(
        context,
        'Exporting ${rawLogs.length} audit events...',
      );
      try {
        await widget.onExportCsvOverride!(rawLogs);
        if (mounted) {
          toast.resolveSuccess('Exported ${rawLogs.length} events to CSV');
        }
      } catch (e) {
        if (mounted) {
          toast.resolveError('Export failed: $e');
        }
      }
      return;
    }

    final toast = PgToast.loading(
      context,
      'Exporting ${rawLogs.length} audit events...',
    );
    final csvContent = AuditLogExporter.buildCsv(rawLogs);
    final fileName =
        'PlateGrid_AuditLogs_${_csvFileStamp.format(DateTime.now())}.csv';

    var exported = false;
    try {
      final savedUri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(csvContent)),
        mimeType: 'text/csv',
        dialogTitle: 'Export Audit Logs (.csv)',
      );
      if (savedUri == null) {
        toast.dismiss();
        if (mounted) PgToast.info(context, 'Export cancelled.');
      } else {
        exported = true;
        toast.resolveSuccess('Exported ${rawLogs.length} events to CSV');
      }
    } catch (_) {
      try {
        final savedPath = await writeTempTextFile(fileName, csvContent);
        if (savedPath == null) {
          toast.resolveError('Export is unavailable in this browser.');
        } else {
          exported = true;
          toast.resolveSuccess('Exported ${rawLogs.length} events to CSV');
        }
      } catch (e) {
        toast.resolveError('Export failed: $e');
      }
    }

    if (exported && mounted) {
      await ref.read(appDataProvider.notifier).logEvent(
        category: AuditCategory.auth,
        action: 'AUDIT_LOGS_EXPORTED',
        message: 'Exported ${rawLogs.length} audit log entries as .CSV.',
        metadata: {
          'format': 'csv',
          'fileName': fileName,
          'count': rawLogs.length,
          'filtered': _hasActiveFilters,
        },
      );
    }
  }

  Future<void> _copyEventDetails(AuditClassifiedEvent event) async {
    if (widget.onCopyEventOverride != null) {
      await widget.onCopyEventOverride!(event);
    } else {
      await Clipboard.setData(
        ClipboardData(text: AuditLogClassifier.formatCopySnippet(event)),
      );
    }
    if (!mounted) return;
    PgToast.info(context, 'Event details copied to clipboard');
  }

  void _handleSelectEvent(
    AuditClassifiedEvent event, {
    required bool openSheet,
    required Set<String> flaggedIds,
  }) {
    setState(() => _selectedLogId = event.entry.id);
    if (!openSheet) return;

    showPgBottomSheet<void>(
      context: context,
      builder: (sheetCtx) {
        final maxHeight = MediaQuery.sizeOf(sheetCtx).height * 0.85;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: AuditEventInspector(
            event: event,
            isFlagged: flaggedIds.contains(event.entry.id),
            onCopyDetails: _copyEventDetails,
            isSheet: true,
          ),
        );
      },
    );
  }

  void _stepSelection(List<AuditClassifiedEvent> filtered, int delta) {
    if (filtered.isEmpty) return;
    final currentIndex = filtered.indexWhere((e) => e.entry.id == _selectedLogId);
    final nextIndex = currentIndex < 0
        ? 0
        : (currentIndex + delta).clamp(0, filtered.length - 1);
    setState(() => _selectedLogId = filtered[nextIndex].entry.id);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final currentUser = ref.watch(currentUserProvider);
    final canViewLogs =
        currentUser != null &&
        currentUser.isActive &&
        (currentUser.role == UserRole.admin ||
            currentUser.role == UserRole.manager);

    if (!canViewLogs) {
      return ColoredBox(
        color: colors.surface,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: PgCard(
                borderColor: colors.error,
                child: const PgEmptyState(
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

    final topId = allLogs.isEmpty ? null : allLogs.first.id;
    final verificationCurrent =
        _integrityResult != null &&
        _verifiedLogCount == allLogs.length &&
        _verifiedTopId == topId;
    final integrityStatus = verificationCurrent
        ? _integrityResult!.status
        : AuditIntegrityStatus.pending;
    final flaggedIds = verificationCurrent
        ? _integrityResult!.flaggedEntryIds
        : const <String>{};

    final staffOptions = _buildStaffOptions(accounts, allLogs);
    final activeUserValue =
        staffOptions.any((s) => s.id == _userIdFilter) ? _userIdFilter : null;

    final metrics = AuditLogClassifier.computeMetrics(allLogs);
    final filtered = AuditLogClassifier.filterAndSort(
      logs: allLogs,
      datePreset: _datePreset,
      categoryFilter: _categoryFilter,
      kpiSpotlight: _kpiSpotlight,
      userIdFilter: activeUserValue,
      searchQuery: _searchQuery,
    );

    final selectedEvent = filtered.isEmpty
        ? null
        : filtered.firstWhere(
            (e) => e.entry.id == _selectedLogId,
            orElse: () => filtered.first,
          );

    return ColoredBox(
      color: colors.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportWidth = constraints.maxWidth;
          final viewportHeight = constraints.maxHeight;
          final pagePadding = PgScreenMetrics.pagePaddingFor(viewportWidth);
          final horizontalPad = pagePadding.horizontal;
          final contentWidth =
              (viewportWidth - horizontalPad).clamp(0.0, 1440.0);

          final isDesktopSplit = viewportWidth >= 1120;
          final isMobile = viewportWidth < 740;
          final isTodayRange =
              _datePreset == AuditDatePreset.today ||
              _kpiSpotlight == AuditKpiSpotlight.eventsToday;

          final headerWidget = AuditLogsHeader(
            integrityStatus: integrityStatus,
            integritySummary:
                verificationCurrent ? _integrityResult!.summaryMessage : null,
            filteredCount: filtered.length,
            onVerifyIntegrity: () => _verifyIntegrity(allLogs),
            onExportCsv: () => _exportCsv(filtered),
          );

          final kpiWidget = AuditKpiStrip(
            metrics: metrics,
            activeSpotlight: _kpiSpotlight,
            availableWidth: contentWidth,
            onSelectSpotlight: _selectKpiSpotlight,
          );

          final toolbarWidget = AuditFilterToolbar(
            availableWidth: contentWidth,
            searchController: _searchCtrl,
            searchFocusNode: _searchFocusNode,
            activeCategory: _categoryFilter,
            activeDatePreset: _datePreset,
            activeUserId: activeUserValue,
            staffOptions: staffOptions,
            hasActiveFilters: _hasActiveFilters,
            onSearchChanged: (v) => setState(() => _searchQuery = v),
            onCategorySelected: _selectCategory,
            onDatePresetChanged: (preset) => setState(() {
              _datePreset = preset;
              if (_kpiSpotlight == AuditKpiSpotlight.eventsToday &&
                  preset != AuditDatePreset.today) {
                _kpiSpotlight = AuditKpiSpotlight.none;
              }
            }),
            onUserChanged: (v) => setState(() => _userIdFilter = v),
            onClearFilters: _clearFilters,
          );

          final ledgerTable = AuditLedgerTable(
            events: filtered,
            selectedId: selectedEvent?.entry.id,
            isMobile: isMobile,
            isTodayRange: isTodayRange,
            hasActiveFilters: _hasActiveFilters,
            flaggedIds: flaggedIds,
            onSelectEvent: (event) => _handleSelectEvent(
              event,
              openSheet: !isDesktopSplit,
              flaggedIds: flaggedIds,
            ),
            onStepSelection: (delta) => _stepSelection(filtered, delta),
            onResetFilters: _clearFilters,
          );

          if (isDesktopSplit) {
            final inspectorWidth = (contentWidth * 0.32).clamp(330.0, 370.0);
            final masterDetailRow = Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: ledgerTable),
                const SizedBox(width: AppSpacing.lg),
                SizedBox(
                  width: inspectorWidth,
                  child: AuditEventInspector(
                    event: selectedEvent,
                    isFlagged:
                        selectedEvent != null &&
                        flaggedIds.contains(selectedEvent.entry.id),
                    onCopyDetails: _copyEventDetails,
                  ),
                ),
              ],
            );

            final useBoundedSplit = viewportHeight >= 560;
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Padding(
                  padding: pagePadding,
                  child: useBoundedSplit
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            headerWidget,
                            const SizedBox(height: AppSpacing.lg),
                            kpiWidget,
                            const SizedBox(height: AppSpacing.md),
                            toolbarWidget,
                            const SizedBox(height: AppSpacing.md + 2),
                            Expanded(child: masterDetailRow),
                          ],
                        )
                      : SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              headerWidget,
                              const SizedBox(height: AppSpacing.lg),
                              kpiWidget,
                              const SizedBox(height: AppSpacing.md),
                              toolbarWidget,
                              const SizedBox(height: AppSpacing.md + 2),
                              SizedBox(height: 460, child: masterDetailRow),
                            ],
                          ),
                        ),
                ),
              ),
            );
          }

          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1440),
              child: NestedScrollView(
                headerSliverBuilder: (context, _) => [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      pagePadding.left,
                      pagePadding.top,
                      pagePadding.right,
                      AppSpacing.md,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          headerWidget,
                          const SizedBox(height: AppSpacing.md + 2),
                          kpiWidget,
                          const SizedBox(height: AppSpacing.md),
                          toolbarWidget,
                        ],
                      ),
                    ),
                  ),
                ],
                body: Padding(
                  padding: EdgeInsets.fromLTRB(
                    pagePadding.left,
                    0,
                    pagePadding.right,
                    pagePadding.bottom,
                  ),
                  child: ledgerTable,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
