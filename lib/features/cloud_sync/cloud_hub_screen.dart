import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../settings/widgets/apple_settings_kit.dart';
import 'cloud_sync_providers.dart';
import 'cloud_sync_service.dart';

/// Dedicated Apple-style Cloud, Sync & Terminals page (`/cloud` + `/lan`).
///
/// Printing settings live on the separate `/printers` page so Cloud Sync stays
/// focused on pairing, real-time WSS sync, offline outbox health, connected
/// terminals, latency diagnostics, and security key rotations.
class CloudHubScreen extends ConsumerStatefulWidget {
  const CloudHubScreen({super.key});

  @override
  ConsumerState<CloudHubScreen> createState() => _CloudHubScreenState();
}

class _CloudHubScreenState extends ConsumerState<CloudHubScreen> {
  final TextEditingController _apiUrlCtrl = TextEditingController();
  final TextEditingController _pairingCodeCtrl = TextEditingController();
  final TextEditingController _deviceNameCtrl = TextEditingController();

  bool _initialized = false;
  bool _busy = false;
  bool _uploadingData = false;
  CloudUploadProgress? _uploadProgress;
  bool _testingLatency = false;
  int? _lastLatencyMs;
  String? _latencyMessage;
  bool _latencyOk = false;

  @override
  void dispose() {
    _apiUrlCtrl.dispose();
    _pairingCodeCtrl.dispose();
    _deviceNameCtrl.dispose();
    super.dispose();
  }

  void _syncInitialControllers(PlateGridState state) {
    if (_initialized) return;
    _initialized = true;
    _apiUrlCtrl.text = state.cloudStatus.cloudApiBaseUrl.isNotEmpty
        ? state.cloudStatus.cloudApiBaseUrl
        : const String.fromEnvironment(
            'CLOUD_API_BASE_URL',
            defaultValue: 'https://api.plategrid.in',
          );
    _pairingCodeCtrl.text = state.config.pairingCode;
    _deviceNameCtrl.text = state.cloudStatus.deviceName.isNotEmpty
        ? state.cloudStatus.deviceName
        : state.config.hostDeviceName;
  }

  Future<void> _testCloudLatency() async {
    if (_testingLatency) return;
    final raw = _apiUrlCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    final err = PgValidators.cloudUrl(raw);
    if (err != null) {
      setState(() {
        _latencyOk = false;
        _lastLatencyMs = null;
        _latencyMessage = err;
      });
      return;
    }
    setState(() {
      _testingLatency = true;
      _latencyMessage = null;
    });
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.parse('$raw/health');
      final resp = await http.get(uri).timeout(const Duration(seconds: 6));
      sw.stop();
      if (!mounted) return;
      final ok = resp.statusCode >= 200 && resp.statusCode < 500;
      setState(() {
        _testingLatency = false;
        _latencyOk = ok;
        _lastLatencyMs = sw.elapsedMilliseconds;
        _latencyMessage = ok
            ? 'Cloud reachable in ${sw.elapsedMilliseconds} ms (HTTP ${resp.statusCode})'
            : 'Server returned HTTP ${resp.statusCode} after ${sw.elapsedMilliseconds} ms';
      });
    } catch (_) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _testingLatency = false;
        _latencyOk = false;
        _lastLatencyMs = null;
        _latencyMessage =
            'Could not reach server. Terminal continues safely in Offline Counter Mode.';
      });
    }
  }

  Future<void> _handlePair() async {
    if (_busy) return;
    final urlErr = PgValidators.cloudUrl(_apiUrlCtrl.text);
    final codeErr = PgValidators.pairingCode(_pairingCodeCtrl.text);
    if (urlErr != null || codeErr != null) {
      PgToast.warning(context, urlErr ?? codeErr!);
      return;
    }
    setState(() => _busy = true);
    try {
      final info = await ref.read(cloudSyncServiceProvider).pairTerminal(
            cloudApiBaseUrl: _apiUrlCtrl.text.trim(),
            pairingCode: _pairingCodeCtrl.text.trim(),
            deviceName: _deviceNameCtrl.text.trim(),
          );
      if (!mounted) return;
      PgToast.success(
        context,
        'Terminal paired with ${info.restaurantName}',
        subtitle: 'Slug: ${info.restaurantSlug} · Device: ${info.deviceName}',
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleUnpair(CloudSyncService syncSvc) async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Unpair This Terminal?',
      message:
          'Cloud sync will stop on this device until you re-pair with your restaurant pairing code. Local POS data remains safe.',
      confirmLabel: 'Unpair Device',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    await syncSvc.unpairTerminal();
    if (mounted) {
      PgToast.info(context, 'Terminal unpaired.');
    }
  }

  Future<void> _handleUploadLocalDataToCloud() async {
    if (_uploadingData || _busy) return;
    final state = ref.read(appDataProvider);
    if (!state.cloudStatus.isPaired) {
      PgToast.warning(context, 'Pair this terminal with Dawatos Cloud first.');
      return;
    }
    final ok = await PgConfirmDialog.show(
      context,
      title: 'Upload All Local Data to Cloud?',
      message:
          'Uploads ${state.menuItems.length} dishes, ${state.tables.length} tables, ${state.bills.length} bills, ${state.expenses.length} expenses & ${state.stockItems.length} stock SKUs directly to ${state.cloudStatus.displayEndpoint}.',
      confirmLabel: 'Upload to Cloud',
    );
    if (!ok || !mounted) return;

    setState(() {
      _uploadingData = true;
      _uploadProgress = const CloudUploadProgress(
        stage: 'Preparing local dataset...',
        completedSteps: 0,
        totalSteps: 1,
      );
    });
    try {
      final result = await ref
          .read(appDataProvider.notifier)
          .uploadLocalDataToCloud(
            onProgress: (p) {
              if (mounted) setState(() => _uploadProgress = p);
            },
          );
      if (!mounted) return;
      PgToast.success(
        context,
        'Data Uploaded to Cloud',
        subtitle: result.message,
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } catch (e) {
      if (mounted) PgToast.error(context, 'Cloud upload failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _uploadingData = false;
          _uploadProgress = null;
        });
      }
    }
  }

  Future<void> _handleScanPairingQr() async {
    String? scanned;
    await showPgModalDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.pgTokens.surfaceCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: SizedBox(
          width: 390,
          height: 420,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Scan Terminal Pairing QR',
                        style: AppTextStyles.h3.copyWith(
                          color: ctx.pgTokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(LucideIcons.x),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: MobileScanner(
                      onDetect: (capture) {
                        final code = capture.barcodes.firstOrNull?.rawValue;
                        if (code != null && code.trim().isNotEmpty) {
                          scanned = code;
                          Navigator.of(ctx).pop();
                        }
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (scanned == null || !mounted) return;
    final parsed = CloudSyncService.parsePairingQr(scanned!);
    if (parsed == null) {
      PgToast.warning(context, 'QR code is not a valid Dawatos pairing QR.');
      return;
    }
    _apiUrlCtrl.text = parsed.cloudApiBaseUrl;
    _pairingCodeCtrl.text = parsed.pairingCode;
    await _handlePair();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final cloud = state.cloudStatus;
    final user = state.currentUser;
    final isAdminOrMgr =
        user?.role == UserRole.admin || user?.role == UserRole.manager;
    final syncSvc = ref.read(cloudSyncServiceProvider);
    _syncInitialControllers(state);

    final statusColor = cloud.isOnline
        ? tokens.success
        : (cloud.isPaired ? const Color(0xFFD97706) : tokens.textSecondary);
    final statusLabel = cloud.isOnline
        ? 'Cloud Live'
        : (cloud.isPaired ? 'Offline Outbox' : 'Local Unpaired');

    return Scaffold(
      key: const Key('cloud_hub_screen'),
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
            final isCompact = constraints.maxWidth < 720;

            return SingleChildScrollView(
              padding: pad.copyWith(top: 14, bottom: 44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AppleSettingsBackBar(currentTitle: 'Cloud & Sync'),
                      const SizedBox(height: 14),

                      // Hero Header
                      AppleSettingsHeroCard(
                        icon: LucideIcons.cloud,
                        accentColor: const Color(0xFF007AFF),
                        title: 'Cloud & Sync',
                        subtitle: cloud.isPaired
                            ? '${cloud.restaurantName} · ${cloud.displayEndpoint} · Encrypted local WAL outbox active'
                            : 'Pair this Counter PC or handheld with your Dawatos Cloud workspace for live multi-device sync.',
                        badges: [
                          AppleStatusPill(
                            label: statusLabel,
                            color: statusColor,
                            showDot: true,
                          ),
                          if (_lastLatencyMs != null)
                            AppleStatusPill(
                              label: '${_lastLatencyMs}ms ping',
                              color: _latencyOk ? tokens.success : tokens.danger,
                              icon: LucideIcons.activity,
                            ),
                        ],
                        actions: [
                          PgButton(
                            key: const Key('cloud_ping_btn'),
                            label: 'Test Connection',
                            icon: LucideIcons.activity,
                            variant: PgButtonVariant.outline,
                            compact: true,
                            isLoading: _testingLatency,
                            onPressed: _testCloudLatency,
                          ),
                          if (cloud.isPaired)
                            PgButton(
                              key: const Key('cloud_sync_now_btn'),
                              label: 'Sync Now',
                              icon: LucideIcons.refreshCw,
                              compact: true,
                              isLoading: _busy,
                              onPressed: () async {
                                setState(() => _busy = true);
                                try {
                                  await syncSvc.syncNow();
                                  if (!context.mounted) return;
                                  PgToast.success(
                                    context,
                                    'Cloud sync completed.',
                                  );
                                } finally {
                                  if (mounted) setState(() => _busy = false);
                                }
                              },
                            ),
                        ],
                      ),

                      if (_latencyMessage != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: (_latencyOk
                                    ? tokens.success
                                    : const Color(0xFFD97706))
                                .withValues(alpha: tokens.isDark ? 0.16 : 0.09),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: (_latencyOk
                                      ? tokens.success
                                      : const Color(0xFFD97706))
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _latencyOk
                                    ? LucideIcons.checkCircle2
                                    : LucideIcons.wifiOff,
                                size: 16,
                                color: _latencyOk
                                    ? tokens.success
                                    : const Color(0xFFD97706),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _latencyMessage!,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),

                      // Live Telemetry Strip
                      LayoutBuilder(
                        builder: (ctx, c) {
                          final cols = c.maxWidth >= 820 ? 4 : 2;
                          final tileW = (c.maxWidth - (12 * (cols - 1))) / cols;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: tileW,
                                child: AppleSettingsMetricTile(
                                  label: 'Last Event Seq',
                                  value: '#${cloud.lastEventSeq}',
                                  icon: LucideIcons.gitCommitHorizontal,
                                  accentColor: const Color(0xFF007AFF),
                                  subtitle: 'Delta sync cursor',
                                ),
                              ),
                              SizedBox(
                                width: tileW,
                                child: AppleSettingsMetricTile(
                                  label: 'Pending Outbox',
                                  value: '${cloud.pendingOutboxCount}',
                                  icon: LucideIcons.uploadCloud,
                                  accentColor: cloud.pendingOutboxCount > 0
                                      ? const Color(0xFFD97706)
                                      : tokens.success,
                                  subtitle: cloud.pendingOutboxCount == 0
                                      ? 'All synced'
                                      : 'Waiting to upload',
                                ),
                              ),
                              SizedBox(
                                width: tileW,
                                child: AppleSettingsMetricTile(
                                  label: 'Sync Conflicts',
                                  value: '${cloud.conflictCount}',
                                  icon: LucideIcons.alertTriangle,
                                  accentColor: cloud.conflictCount > 0
                                      ? tokens.danger
                                      : tokens.success,
                                  subtitle: cloud.conflictCount == 0
                                      ? 'Zero conflicts'
                                      : 'Review below',
                                ),
                              ),
                              SizedBox(
                                width: tileW,
                                child: AppleSettingsMetricTile(
                                  label: 'Active Terminals',
                                  value: '${cloud.connectedDeviceCount}',
                                  icon: LucideIcons.monitorSmartphone,
                                  accentColor: const Color(0xFF008771),
                                  subtitle: 'Paired devices',
                                ),
                              ),
                            ],
                          );
                        },
                      ),

                      if (cloud.errorMessage != null &&
                          cloud.errorMessage!.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFFD97706)
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.info,
                                size: 16,
                                color: Color(0xFFD97706),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  cloud.errorMessage!,
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      if (state.reconciliationConflicts.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _ReconciliationConflictsBanner(
                          conflicts: state.reconciliationConflicts,
                          onDismiss: (key) => ref
                              .read(appDataProvider.notifier)
                              .dismissConflict(key),
                        ),
                      ],

                      const SizedBox(height: 22),

                      // One-Time Terminal Pairing
                      AppleSettingsGroup(
                        title: 'Workspace Pairing',
                        footer:
                            'Pair once per device. Even if Wi-Fi disconnects, Dawatos queues bills safely in the offline outbox.',
                        showDividers: false,
                        padding: const EdgeInsets.all(18),
                        children: [
                          TextField(
                            controller: _apiUrlCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Cloud API Base URL',
                              hintText: 'https://api.plategrid.in',
                              prefixIcon: Icon(LucideIcons.globe, size: 16),
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (isCompact) ...[
                            TextField(
                              controller: _pairingCodeCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Restaurant Pairing Code',
                                hintText: 'DAWAT-01',
                                prefixIcon: Icon(LucideIcons.keyRound, size: 16),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _deviceNameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Terminal Name',
                                hintText: 'Counter Master PC',
                                prefixIcon: Icon(LucideIcons.monitor, size: 16),
                              ),
                            ),
                          ] else
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _pairingCodeCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Restaurant Pairing Code',
                                      hintText: 'DAWAT-01',
                                      prefixIcon: Icon(
                                        LucideIcons.keyRound,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: TextField(
                                    controller: _deviceNameCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Terminal Name',
                                      hintText: 'Counter Master PC',
                                      prefixIcon: Icon(
                                        LucideIcons.monitor,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              PgButton(
                                label: cloud.isPaired
                                    ? 'Re-Pair Terminal'
                                    : 'Pair Terminal',
                                icon: LucideIcons.link2,
                                isLoading: _busy,
                                onPressed: _handlePair,
                              ),
                              PgButton(
                                label: 'Scan Pairing QR',
                                icon: LucideIcons.qrCode,
                                variant: PgButtonVariant.outline,
                                onPressed: _handleScanPairingQr,
                              ),
                              if (cloud.isPaired && isAdminOrMgr)
                                PgButton(
                                  label: 'Unpair Device',
                                  icon: LucideIcons.unlink,
                                  variant: PgButtonVariant.outline,
                                  onPressed: () => _handleUnpair(syncSvc),
                                ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Direct Local Dataset -> Cloud Upload Card
                      if (cloud.isPaired && isAdminOrMgr) ...[
                        AppleSettingsGroup(
                          title: 'Cloud Data Upload',
                          footer:
                              'Uploads restored backups, menu catalog, tables, bills, expenses, and stock inventory directly to your cloud workspace with no sync pause.',
                          showDividers: false,
                          padding: const EdgeInsets.all(18),
                          children: [
                            if (_uploadingData && _uploadProgress != null) ...[
                              Row(
                                children: [
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF007AFF),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _uploadProgress!.stage,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${(_uploadProgress!.fraction * 100).round()}%',
                                    style: AppTextStyles.monoSmall.copyWith(
                                      color: const Color(0xFF007AFF),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              if (_uploadProgress!.detail.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _uploadProgress!.detail,
                                  style: AppTextStyles.caption.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: AppRadius.pillBorder,
                                child: LinearProgressIndicator(
                                  value: _uploadProgress!.totalSteps > 0
                                      ? _uploadProgress!.fraction
                                      : null,
                                  minHeight: 6,
                                  backgroundColor: tokens.surfaceLowest,
                                  color: const Color(0xFF007AFF),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                AppleStatusPill(
                                  label: '${state.menuItems.length} Dishes',
                                  color: const Color(0xFF007AFF),
                                  icon: LucideIcons.utensils,
                                ),
                                AppleStatusPill(
                                  label: '${state.tables.length} Tables',
                                  color: const Color(0xFF34C759),
                                  icon: LucideIcons.grid,
                                ),
                                AppleStatusPill(
                                  label: '${state.bills.length} Bills',
                                  color: const Color(0xFF5856D6),
                                  icon: LucideIcons.receipt,
                                ),
                                AppleStatusPill(
                                  label: '${state.expenses.length} Expenses',
                                  color: const Color(0xFFFF9500),
                                  icon: LucideIcons.wallet,
                                ),
                                AppleStatusPill(
                                  label: '${state.stockItems.length} Stock SKUs',
                                  color: const Color(0xFF008771),
                                  icon: LucideIcons.package,
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: PgButton(
                                key: const Key('cloud_upload_local_data_btn'),
                                label: _uploadingData
                                    ? 'Uploading Data to Cloud...'
                                    : 'Upload Local Data to Cloud',
                                icon: LucideIcons.cloudUpload,
                                isLoading: _uploadingData,
                                onPressed: _uploadingData || _busy
                                    ? null
                                    : _handleUploadLocalDataToCloud,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Related Hardware & Safety Shortcuts (Printers + Backups separated cleanly!)
                      AppleSettingsGroup(
                        title: 'Related Settings',
                        children: [
                          AppleSettingsLinkTile(
                            key: const Key('cloud_goto_printers_link'),
                            icon: LucideIcons.printer,
                            iconBg: const Color(0xFF5856D6),
                            title: 'Printers & Receipt Setup',
                            subtitle:
                                'Auto-print KOT/Bills, thermal paper size, copies & test slip',
                            trailingValue: state.config.printerPaperSize.label,
                            onTap: () =>
                                GoRouter.maybeOf(context)?.go(AppRoutes.printers),
                          ),
                          AppleSettingsLinkTile(
                            key: const Key('cloud_goto_backups_link'),
                            icon: LucideIcons.databaseBackup,
                            iconBg: const Color(0xFF34C759),
                            title: 'Backups & Data Safety',
                            subtitle:
                                'Create snapshots, encrypted exports & verified restores',
                            onTap: () =>
                                GoRouter.maybeOf(context)?.go(AppRoutes.webMenu),
                          ),
                        ],
                      ),

                      if (state.connectedDevices.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        AppleSettingsGroup(
                          title: 'Paired Restaurant Terminals',
                          children: [
                            for (final dev in state.connectedDevices)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: (dev.isRevoked
                                                ? tokens.danger
                                                : tokens.primary)
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        dev.isPrintHost
                                            ? LucideIcons.printer
                                            : LucideIcons.smartphone,
                                        size: 17,
                                        color: dev.isRevoked
                                            ? tokens.danger
                                            : tokens.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            dev.name,
                                            style: AppTextStyles.bodyMedium
                                                .copyWith(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                  color: tokens.textPrimary,
                                                ),
                                          ),
                                          Text(
                                            '${dev.platform.toUpperCase()} · ${dev.isRevoked ? 'Revoked' : 'Active'}'
                                            '${dev.deviceId == cloud.deviceId ? ' · This Device' : ''}'
                                            '${dev.isPrintHost ? ' · Print Host' : ''}',
                                            style: AppTextStyles.caption
                                                .copyWith(
                                                  fontSize: 12,
                                                  color: tokens.textSecondary,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isAdminOrMgr && !dev.isRevoked)
                                      PgButton(
                                        label: 'Revoke',
                                        compact: true,
                                        variant: PgButtonVariant.outline,
                                        onPressed: () async {
                                      try {
                                        await syncSvc.revokeDevice(
                                          dev.deviceId,
                                        );
                                        if (context.mounted) {
                                          PgToast.success(
                                            context,
                                            'Revoked ${dev.name}',
                                          );
                                        }
                                      } on SyncMutationException catch (e) {
                                        if (context.mounted) {
                                          PgToast.error(context, e.message);
                                        }
                                      }
                                        },
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],

                      if (isAdminOrMgr) ...[
                        const SizedBox(height: 20),
                        AppleSettingsGroup(
                          title: 'Security Keys & Session Controls',
                          footer:
                              'Rotating Table QR keys invalidates old printed QR standees — reprint from QR Studio after rotation.',
                          showDividers: false,
                          padding: const EdgeInsets.all(18),
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                if (cloud.isOnline)
                                  PgButton(
                                    label: 'Rotate Table QR Key',
                                    icon: LucideIcons.keyRound,
                                    variant: PgButtonVariant.outline,
                                    onPressed: () async {
                                      final ok = await PgConfirmDialog.show(
                                        context,
                                        title: 'Rotate Table QR Signing Key?',
                                        message:
                                            'Generates a fresh signing key and re-signs all tables. Previously printed standees will need reprinting.',
                                        confirmLabel: 'Rotate Key',
                                      );
                                      if (!ok || !mounted) return;
                                      try {
                                        await syncSvc.rotateQrKey();
                                        if (context.mounted) {
                                          PgToast.success(
                                            context,
                                            'Rotated QR signing key & re-signed tables.',
                                          );
                                        }
                                      } on SyncMutationException catch (e) {
                                        if (context.mounted) {
                                          PgToast.error(context, e.message);
                                        }
                                      }
                                    },
                                  ),
                                if (cloud.isOnline)
                                  PgButton(
                                    label: 'Revoke All Staff Sessions',
                                    icon: LucideIcons.logOut,
                                    variant: PgButtonVariant.outline,
                                    onPressed: () async {
                                      final ok = await PgConfirmDialog.show(
                                        context,
                                        title: 'Revoke All Staff Sessions?',
                                        message:
                                            'Every paired device will prompt staff to enter their PIN again.',
                                        confirmLabel: 'Revoke All',
                                        isDestructive: true,
                                      );
                                      if (!ok || !mounted) return;
                                      try {
                                        await syncSvc.revokeAllStaffTokens();
                                        if (context.mounted) {
                                          PgToast.success(
                                            context,
                                            'All active staff JWT tokens revoked.',
                                          );
                                        }
                                      } on SyncMutationException catch (e) {
                                        if (context.mounted) {
                                          PgToast.error(context, e.message);
                                        }
                                      }
                                    },
                                  ),
                                PgButton(
                                  label: 'Copy Signed JSON Snapshot',
                                  icon: LucideIcons.copy,
                                  variant: PgButtonVariant.outline,
                                  onPressed: () async {
                                    final raw = await ref
                                        .read(appDataProvider.notifier)
                                        .exportFullBackupJson(
                                          reason: 'clipboard',
                                        );
                                    await Clipboard.setData(
                                      ClipboardData(text: raw),
                                    );
                                    if (context.mounted) {
                                      PgToast.success(
                                        context,
                                        'Copied checksummed backup JSON to clipboard.',
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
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

class _ReconciliationConflictsBanner extends StatelessWidget {
  const _ReconciliationConflictsBanner({
    required this.conflicts,
    required this.onDismiss,
  });

  final List<SyncConflictItem> conflicts;
  final ValueChanged<String> onDismiss;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    const amber = Color(0xFFD97706);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: amber.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: amber.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.alertTriangle, size: 18, color: amber),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Reconciliation Needed (${conflicts.length} offline conflict${conflicts.length == 1 ? '' : 's'})',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in conflicts)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${item.billNumber ?? item.entity}'
                      '${item.tableCode != null ? ' (Table ${item.tableCode})' : ''}: '
                      '${item.reason}',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => onDismiss(item.idempotencyKey),
                    child: const Text('Acknowledge'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
