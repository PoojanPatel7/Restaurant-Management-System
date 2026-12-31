import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'cloud_sync_providers.dart';
import 'cloud_sync_service.dart';

/// Repurposed Cloud, Devices & Print Hub (`/cloud` + `/lan` alias).
///
/// Manages terminal pairing, cloud WSS sync & delta telemetry, Counter PC
/// offline SQLite WAL outbox & reconciliation conflicts, Counter Auto-Print
/// host toggles, paired device revocation, and encrypted JSON backup snapshots.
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
  List<BackupSnapshot> _snapshots = const [];

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
  }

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

  Future<void> _loadSnapshots() async {
    try {
      final list = await ref.read(appDataProvider.notifier).listSnapshots();
      if (mounted) setState(() => _snapshots = list);
    } catch (_) {}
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
        subtitle: 'Slug: ${info.restaurantSlug} • Device: ${info.deviceName}',
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleScanPairingQr() async {
    String? scanned;
    await showPgModalDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.pgColors.surfaceContainer,
        child: SizedBox(
          width: 380,
          height: 400,
          child: Column(
            children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Scan Terminal Pairing QR',
                          style: AppTextStyles.h3,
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
                child: ClipRRect(
                  borderRadius: AppRadius.cardBorder,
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

  Future<void> _saveSnapshot() async {
    try {
      final snap = await ref
          .read(appDataProvider.notifier)
          .saveSnapshot(reason: 'manual_cloud_hub');
      await _loadSnapshots();
      if (!mounted) return;
      PgToast.success(
        context,
        'Saved backup snapshot',
        subtitle: snap.filename,
      );
    } catch (e) {
      if (mounted) PgToast.error(context, 'Snapshot failed: $e');
    }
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

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: PgContentContainer(
        maxWidth: 1120,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cloud, Devices & Print Hub',
                        style: AppTextStyles.h1.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        cloud.isPaired
                            ? '${cloud.restaurantName} • ${cloud.displayEndpoint} • SQLite ${state.accounts.isNotEmpty ? (ref.read(appDataProvider.notifier).database.isEncryptedSqlite ? 'SQLCipher WAL' : 'WAL') : ''}'
                            : 'Pair this terminal with your Dawatos cloud workspace.',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.sm,
                    children: [
                      PgBadge(
                        label: cloud.isOnline
                            ? 'Cloud Live'
                            : (cloud.isPaired
                                  ? 'Offline Outbox'
                                  : 'Unpaired'),
                        tone: cloud.isOnline
                            ? PgBadgeTone.success
                            : (cloud.isPaired
                                  ? PgBadgeTone.warning
                                  : PgBadgeTone.neutral),
                        showDot: true,
                        pulseDot: cloud.isOnline,
                      ),
                      if (cloud.isPaired)
                        PgButton(
                          label: 'Sync Now',
                          icon: LucideIcons.refreshCw,
                          compact: true,
                          isLoading: _busy,
                          onPressed: () async {
                            setState(() => _busy = true);
                            try {
                              await syncSvc.syncNow();
                              if (!context.mounted) return;
                              PgToast.success(context, 'Cloud sync completed.');
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),

              // Reconciliation Banner when any offline conflict exists
              if (state.reconciliationConflicts.isNotEmpty) ...[
                _ReconciliationConflictsBanner(
                  conflicts: state.reconciliationConflicts,
                  onDismiss: (key) => ref
                      .read(appDataProvider.notifier)
                      .dismissConflict(key),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              // Offline Outbox & Sync Telemetry
              _SectionCard(
                title: 'Dawatos Cloud Sync & Counter Offline Outbox',
                icon: LucideIcons.cloud,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _MetricTile(
                          label: 'Last Event Seq',
                          value: '#${cloud.lastEventSeq}',
                        ),
                        _MetricTile(
                          label: 'Pending Outbox',
                          value: '${cloud.pendingOutboxCount}',
                        ),
                        _MetricTile(
                          label: 'Sync Conflicts',
                          value: '${cloud.conflictCount}',
                        ),
                        _MetricTile(
                          label: 'Active Terminals',
                          value: '${cloud.connectedDeviceCount}',
                        ),
                      ],
                    ),
                    if (cloud.errorMessage != null &&
                        cloud.errorMessage!.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: tokens.lanWarningColor.withValues(alpha: 0.14),
                          borderRadius: AppRadius.controlBorder,
                        ),
                        child: Text(
                          cloud.errorMessage!,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.lanWarningColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Terminal Pairing Card
              _SectionCard(
                title: 'One-Time Terminal Pairing',
                icon: LucideIcons.link2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _apiUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Cloud API Base URL',
                        hintText: 'https://api.plategrid.in',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    LayoutBuilder(
                      builder: (context, fieldConstraints) {
                        final stackVertically = fieldConstraints.maxWidth < 600;
                        final pairingCodeField = TextField(
                          controller: _pairingCodeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Restaurant Pairing Code',
                            hintText: 'DAWAT-01',
                          ),
                        );
                        final deviceNameField = TextField(
                          controller: _deviceNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Terminal Name',
                            hintText: 'Counter Master PC',
                          ),
                        );
                        if (stackVertically) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              pairingCodeField,
                              const SizedBox(height: AppSpacing.md),
                              deviceNameField,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: pairingCodeField),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(child: deviceNameField),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        PgButton(
                          label: cloud.isPaired
                              ? 'Re-Pair Terminal'
                              : 'Pair Terminal',
                          icon: LucideIcons.checkCircle2,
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
                            onPressed: () async {
                              await syncSvc.unpairTerminal();
                              if (mounted) {
                                PgToast.info(context, 'Terminal unpaired.');
                              }
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Counter Auto-Print & Thermal Host Toggles
              _SectionCard(
                title: 'Counter Auto-Print & Receipt Dispatch',
                icon: LucideIcons.printer,
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto-Print Incoming Cloud KOTs'),
                      subtitle: const Text(
                        'Automatically send incoming WSS KOT_CREATED tickets to the local thermal printer (deduplicated via SQLite).',
                      ),
                      value: cloud.autoPrintKots,
                      onChanged: cloud.isPaired
                          ? (v) => syncSvc.updateDeviceSettings(
                              autoPrintKots: v,
                              isPrintHost: v || cloud.autoPrintBills,
                            )
                          : null,
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto-Print Settled Bills'),
                      subtitle: const Text(
                        'Automatically trigger receipt printing on BILL_CREATED events from floor terminals.',
                      ),
                      value: cloud.autoPrintBills,
                      onChanged: cloud.isPaired
                          ? (v) => syncSvc.updateDeviceSettings(
                              autoPrintBills: v,
                              isPrintHost: v || cloud.autoPrintKots,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Paired Devices & Revocation
              if (state.connectedDevices.isNotEmpty) ...[
                _SectionCard(
                  title: 'Paired Restaurant Terminals',
                  icon: LucideIcons.monitorSmartphone,
                  child: Column(
                    children: [
                      for (final dev in state.connectedDevices)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            dev.isPrintHost
                                ? LucideIcons.printer
                                : LucideIcons.smartphone,
                            color: dev.isRevoked
                                ? tokens.danger
                                : tokens.primary,
                          ),
                          title: Text(
                            dev.name,
                            style: TextStyle(color: tokens.textPrimary),
                          ),
                          subtitle: Text(
                            '${dev.platform.toUpperCase()} • ${dev.isRevoked ? 'Revoked' : 'Active'}'
                            '${dev.deviceId == cloud.deviceId ? ' • This Device' : ''}',
                            style: TextStyle(color: tokens.textSecondary),
                          ),
                          trailing: isAdminOrMgr && !dev.isRevoked
                              ? PgButton(
                                  label: 'Revoke',
                                  compact: true,
                                  variant: PgButtonVariant.outline,
                                  onPressed: () async {
                                    try {
                                      await syncSvc.revokeDevice(dev.deviceId);
                                      if (mounted) {
                                        PgToast.success(
                                          context,
                                          'Revoked ${dev.name}',
                                        );
                                      }
                                    } on SyncMutationException catch (e) {
                                      if (mounted) {
                                        PgToast.error(context, e.message);
                                      }
                                    }
                                  },
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],

              // Security Controls & Local Encrypted Backup
              if (isAdminOrMgr)
                _SectionCard(
                  title: 'Security Keys & Encrypted SQLite Backups',
                  icon: LucideIcons.shieldCheck,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          if (cloud.isOnline)
                            PgButton(
                              label: 'Rotate Table QR Key',
                              icon: LucideIcons.keyRound,
                              variant: PgButtonVariant.outline,
                              onPressed: () async {
                                try {
                                  await syncSvc.rotateQrKey();
                                  if (mounted) {
                                    PgToast.success(
                                      context,
                                      'Rotated QR signing key & re-signed tables.',
                                    );
                                  }
                                } on SyncMutationException catch (e) {
                                  if (mounted) {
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
                                try {
                                  await syncSvc.revokeAllStaffTokens();
                                  if (mounted) {
                                    PgToast.success(
                                      context,
                                      'All active staff JWT tokens revoked.',
                                    );
                                  }
                                } on SyncMutationException catch (e) {
                                  if (mounted) {
                                    PgToast.error(context, e.message);
                                  }
                                }
                              },
                            ),
                          PgButton(
                            label: 'Save Local Backup Snapshot',
                            icon: LucideIcons.archive,
                            variant: PgButtonVariant.outline,
                            onPressed: _saveSnapshot,
                          ),
                          PgButton(
                            label: 'Copy Checksummed JSON',
                            icon: LucideIcons.copy,
                            variant: PgButtonVariant.outline,
                            onPressed: () async {
                              final raw = await ref
                                  .read(appDataProvider.notifier)
                                  .exportFullBackupJson(reason: 'clipboard');
                              await Clipboard.setData(ClipboardData(text: raw));
                              if (mounted) {
                                PgToast.success(
                                  context,
                                  'Copied signed backup JSON.',
                                );
                              }
                            },
                          ),
                        ],
                      ),
                      if (_snapshots.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Recent Local Snapshots (${_snapshots.length})',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final s in _snapshots.take(5))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              '• ${s.filename} (${(s.sizeBytes / 1024).toStringAsFixed(1)} KB)',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: tokens.textSecondary,
                              ),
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
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: tokens.lanWarningColor.withValues(alpha: 0.14),
          borderRadius: AppRadius.cardBorder,
          border: Border.all(
            color: tokens.lanWarningColor.withValues(alpha: 0.5),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.alertTriangle,
                  size: 18,
                  color: tokens.lanWarningColor,
                ),
              const SizedBox(width: AppSpacing.sm),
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
          const SizedBox(height: AppSpacing.sm),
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

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: tokens.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: tokens.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    title,
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            child,
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      width: 150,
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: AppTextStyles.monoMedium.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
