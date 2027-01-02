import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../settings/widgets/apple_settings_kit.dart';
import 'backup_utils.dart';
import 'web_menu_backups_providers.dart';

/// Apple Time Machine-style Local Backups, Auto-Scheduler & Verified Recovery
/// page (`/web-menu`).
class WebMenuBackupsScreen extends ConsumerStatefulWidget {
  const WebMenuBackupsScreen({super.key});

  @override
  ConsumerState<WebMenuBackupsScreen> createState() =>
      _WebMenuBackupsScreenState();
}

class _WebMenuBackupsScreenState extends ConsumerState<WebMenuBackupsScreen> {
  bool _copyingJson = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(webMenuBackupsControllerProvider.notifier).refreshSnapshots();
    });
  }

  Future<void> _startExportFlow() async {
    final passphrase = await showDialog<String?>(
      context: context,
      builder: (_) => const _BackupPassphraseDialog(),
    );
    if (passphrase == null || !mounted) return;
    await ref
        .read(webMenuBackupsControllerProvider.notifier)
        .exportBackupToFile(
          passphrase: passphrase.trim().isEmpty ? null : passphrase.trim(),
        );
  }

  Future<void> _copyChecksummedJson() async {
    if (_copyingJson) return;
    setState(() => _copyingJson = true);
    try {
      final raw = await ref
          .read(appDataProvider.notifier)
          .exportFullBackupJson(reason: 'clipboard_backups_page');
      await Clipboard.setData(ClipboardData(text: raw));
      if (!mounted) return;
      PgToast.success(
        context,
        'Copied Checksummed Backup JSON',
        subtitle:
            '${BackupUtils.formatBytes(raw.length)} ready to paste into your vault or email.',
      );
    } catch (e) {
      if (mounted) PgToast.error(context, 'Copy failed: $e');
    } finally {
      if (mounted) setState(() => _copyingJson = false);
    }
  }

  Future<void> _confirmAndRestorePicked(PickedBackupFile picked) async {
    if (!picked.preview.isValid) {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          final tokens = ctx.pgTokens;
          return AlertDialog(
            title: Row(
              children: [
                Icon(LucideIcons.shieldAlert, color: tokens.danger, size: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Invalid Backup File',
                    style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    picked.filename,
                    style: AppTextStyles.monoSmall.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    picked.preview.errorMessage ?? 'Integrity check failed.',
                    style: AppTextStyles.body.copyWith(color: tokens.danger),
                  ),
                ],
              ),
            ),
            actions: [
              PgButton(
                label: 'Close',
                variant: PgButtonVariant.outline,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          );
        },
      );
      return;
    }

    final currentCounts = ref.read(jsonDatabaseProvider).currentCounts();
    final isCloudPaired = ref.read(appDataProvider).cloudStatus.isPaired;
    final restoreDecision = await showDialog<_RestoreConfirmResult>(
      context: context,
      builder: (_) => _RestorePreviewDialog(
        filename: picked.filename,
        preview: picked.preview,
        currentCounts: currentCounts,
        isCloudPaired: isCloudPaired,
      ),
    );
    if (restoreDecision == null || !restoreDecision.confirmed || !mounted) {
      return;
    }

    final ctrl = ref.read(webMenuBackupsControllerProvider.notifier);
    final safety = await ctrl.restoreFromBackupJson(
      picked.rawJson,
      passphrase: restoreDecision.passphrase,
      uploadToCloud: restoreDecision.uploadToCloud,
    );
    if (!mounted) return;
    if (safety != null) {
      final restored = ref.read(appDataProvider);
      final latestUi = ref.read(webMenuBackupsControllerProvider);
      if (latestUi.errorMessage != null) {
        PgToast.warning(
          context,
          'Backup Restored Locally',
          subtitle: latestUi.errorMessage!,
        );
      } else {
        PgToast.success(
          context,
          restoreDecision.uploadToCloud && isCloudPaired
              ? 'Backup Restored & Uploaded to Cloud'
              : 'Backup Restored Successfully',
          subtitle:
              '${restored.bills.length} bills · ${restored.expenses.length} expenses · ${restored.menuItems.length} dishes · ${restored.stockItems.length} stock SKUs',
        );
      }
    } else {
      final err = ref.read(webMenuBackupsControllerProvider).errorMessage;
      if (err != null) PgToast.error(context, err);
    }
  }

  Future<void> _confirmAndUploadToCloud() async {
    final appState = ref.read(appDataProvider);
    if (!appState.cloudStatus.isPaired) {
      PgToast.warning(
        context,
        'Terminal Not Paired',
        subtitle: 'Pair with Dawatos Cloud in Cloud & Sync first.',
      );
      return;
    }
    final ok = await PgConfirmDialog.show(
      context,
      title: 'Upload Local Data to Cloud?',
      message:
          'Pushes your local dataset (${appState.menuItems.length} dishes, ${appState.tables.length} tables, ${appState.bills.length} bills, ${appState.expenses.length} expenses & ${appState.stockItems.length} stock SKUs) directly to ${appState.cloudStatus.displayEndpoint} and syncs all terminals.',
      confirmLabel: 'Upload to Cloud',
    );
    if (!ok || !mounted) return;

    final result = await ref
        .read(webMenuBackupsControllerProvider.notifier)
        .uploadLocalDataToCloud();
    if (!mounted) return;
    if (result != null) {
      PgToast.success(
        context,
        'Uploaded Data to Cloud',
        subtitle: result.message,
      );
    } else {
      final err = ref.read(webMenuBackupsControllerProvider).errorMessage;
      if (err != null) PgToast.error(context, err);
    }
  }

  Future<void> _startRestoreFlow() async {
    final ctrl = ref.read(webMenuBackupsControllerProvider.notifier);
    final picked = await ctrl.pickAndValidateBackup();
    if (picked == null || !mounted) return;
    await _confirmAndRestorePicked(picked);
  }

  Future<void> _startSnapshotRestoreFlow(BackupSnapshot snap) async {
    final ctrl = ref.read(webMenuBackupsControllerProvider.notifier);
    final picked = await ctrl.loadSnapshotForRestore(snap);
    if (picked == null || !mounted) return;
    await _confirmAndRestorePicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final appState = ref.watch(appDataProvider);
    final uiState = ref.watch(webMenuBackupsControllerProvider);
    final config = appState.config;
    final ctrl = ref.read(webMenuBackupsControllerProvider.notifier);

    final user = appState.currentUser;
    final canManage =
        user != null &&
        (user.role == UserRole.admin ||
            user.permissions.canManageWebMenuAndBackups);

    if (!canManage) {
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: PgCard(
                borderColor: tokens.danger,
                child: const PgEmptyState(
                  icon: LucideIcons.shieldAlert,
                  title: 'Restricted: Admin / Manager Only',
                  message:
                      'Sign in as an Admin or Manager with Backups permission to export and restore local POS data.',
                ),
              ),
            ),
          ),
        ),
      );
    }

    final totalBytes = uiState.snapshots.fold<int>(
      0,
      (sum, s) => sum + s.sizeBytes,
    );
    final latestSnap = uiState.snapshots.isNotEmpty
        ? uiState.snapshots.first
        : null;
    final autoOn = config.autoBackupIntervalMinutes > 0;
    final totalRecordsNow =
        appState.bills.length +
        appState.menuItems.length +
        appState.tables.length +
        appState.kots.length +
        appState.accounts.length +
        appState.expenses.length +
        appState.stockItems.length +
        appState.logs.length;

    return Scaffold(
      key: const Key('backups_screen'),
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
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AppleSettingsBackBar(
                        currentTitle: 'Backups & Data Safety',
                      ),
                      const SizedBox(height: 14),

                      // Hero Data Protection Banner
                      AppleSettingsHeroCard(
                        icon: LucideIcons.databaseBackup,
                        accentColor: const Color(0xFF34C759),
                        title: 'Backups & Data Safety',
                        subtitle:
                            'Atomic local JSON snapshots with SHA-256 verification, optional HMAC passphrases, and pre-restore safety shields.',
                        badges: [
                          AppleStatusPill(
                            label: autoOn
                                ? 'Auto: ${AutoBackupScheduler.labelForInterval(config.autoBackupIntervalMinutes)}'
                                : 'Manual Only',
                            color: autoOn
                                ? tokens.success
                                : const Color(0xFFD97706),
                            showDot: true,
                          ),
                          AppleStatusPill(
                            label: '${uiState.snapshots.length} / 14 Snapshots',
                            color: tokens.primary,
                            icon: LucideIcons.archive,
                          ),
                        ],
                        actions: [
                          if (appState.cloudStatus.isPaired)
                            PgButton(
                              key: const Key('backups_upload_to_cloud_btn'),
                              label: uiState.isUploadingToCloud
                                  ? 'Uploading...'
                                  : 'Upload to Cloud',
                              icon: LucideIcons.cloudUpload,
                              variant: PgButtonVariant.outline,
                              isLoading: uiState.isUploadingToCloud,
                              onPressed: uiState.isBusy
                                  ? null
                                  : _confirmAndUploadToCloud,
                            ),
                          PgButton(
                            key: const Key('backups_now_btn'),
                            label: 'Backup Now',
                            icon: LucideIcons.save,
                            isLoading: uiState.isBackupBusy,
                            onPressed: uiState.isBusy ? null : ctrl.backupNow,
                          ),
                        ],
                      ),

                      if (uiState.isUploadingToCloud ||
                          uiState.uploadProgress != null) ...[
                        const SizedBox(height: 14),
                        _buildCloudUploadProgressCard(tokens, uiState),
                      ] else if (appState.cloudStatus.isPaired) ...[
                        const SizedBox(height: 14),
                        _buildCloudUploadReadyBanner(
                          tokens,
                          appState,
                          uiState,
                        ),
                      ],
                      if (uiState.noticeMessage != null ||
                          uiState.errorMessage != null) ...[
                        const SizedBox(height: 14),
                        _buildBanner(tokens, uiState),
                      ],
                      const SizedBox(height: 18),

                      // Protection Telemetry Strip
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
                                  label: 'Latest Snapshot',
                                  value: latestSnap != null
                                      ? PgFormatters.time(
                                          latestSnap.createdAt.toLocal(),
                                        )
                                      : 'None yet',
                                  icon: LucideIcons.clock,
                                  accentColor: const Color(0xFF34C759),
                                  subtitle: latestSnap != null
                                      ? PgFormatters.date(
                                          latestSnap.createdAt.toLocal(),
                                        )
                                      : 'Tap Backup Now',
                                ),
                              ),
                              SizedBox(
                                width: tileW,
                                child: AppleSettingsMetricTile(
                                  label: 'Protected Records',
                                  value: '$totalRecordsNow',
                                  icon: LucideIcons.layers,
                                  accentColor: const Color(0xFF007AFF),
                                  subtitle: 'Across 10 collections',
                                ),
                              ),
                              SizedBox(
                                width: tileW,
                                child: AppleSettingsMetricTile(
                                  label: 'Storage Used',
                                  value: BackupUtils.formatBytes(totalBytes),
                                  icon: LucideIcons.hardDrive,
                                  accentColor: const Color(0xFF5856D6),
                                  subtitle: '25 MB safety cap',
                                ),
                              ),
                              SizedBox(
                                width: tileW,
                                child: AppleSettingsMetricTile(
                                  label: 'Integrity Shield',
                                  value: 'HMAC-256',
                                  icon: LucideIcons.shieldCheck,
                                  accentColor: const Color(0xFF008771),
                                  subtitle: 'Pre-restore backup on',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 22),

                      // Primary Action Cards Trio
                      LayoutBuilder(
                        builder: (ctx, c) {
                          final cards = [
                            _BackupActionCard(
                              key: const Key('backup_action_export'),
                              icon: LucideIcons.download,
                              accent: const Color(0xFF007AFF),
                              title: 'Export Signed .json',
                              subtitle:
                                  'Save an off-device copy with optional HMAC passphrase protection.',
                              buttonLabel: 'Export .json',
                              enabled: !uiState.isBackupBusy,
                              onTap: _startExportFlow,
                            ),
                            _BackupActionCard(
                              key: const Key('backup_action_restore'),
                              icon: LucideIcons.upload,
                              accent: const Color(0xFFFF9500),
                              title: 'Verified Restore',
                              subtitle:
                                  'Preview counts, save safety backup & upload straight to Cloud.',
                              buttonLabel: 'Restore from .json',
                              enabled: !uiState.isBusy,
                              onTap: _startRestoreFlow,
                            ),
                            _BackupActionCard(
                              key: const Key('backup_action_copy'),
                              icon: LucideIcons.copy,
                              accent: const Color(0xFF008771),
                              title: 'Quick Clipboard JSON',
                              subtitle:
                                  'Copy checksummed full POS state directly to your clipboard.',
                              buttonLabel: _copyingJson
                                  ? 'Copying...'
                                  : 'Copy JSON',
                              enabled: !uiState.isBackupBusy && !_copyingJson,
                              onTap: _copyChecksummedJson,
                            ),
                          ];
                          if (c.maxWidth < 740) {
                            return Column(
                              children: [
                                for (var i = 0; i < cards.length; i++) ...[
                                  cards[i],
                                  if (i < cards.length - 1)
                                    const SizedBox(height: 12),
                                ],
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < cards.length; i++) ...[
                                Expanded(child: cards[i]),
                                if (i < cards.length - 1)
                                  const SizedBox(width: 14),
                              ],
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 22),

                      // Auto-Backup Schedule + Live Collection Breakdown
                      AppleSettingsGroup(
                        title: 'Automatic Backup Schedule',
                        footer:
                            'Keeps the latest 14 rolling snapshots automatically so storage stays lightweight while every shift is protected.',
                        showDividers: false,
                        padding: const EdgeInsets.all(18),
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final mins
                                  in AutoBackupScheduler
                                      .supportedIntervalsMinutes)
                                _ScheduleSegmentPill(
                                  label: AutoBackupScheduler.labelForInterval(
                                    mins,
                                  ),
                                  selected:
                                      config.autoBackupIntervalMinutes == mins,
                                  onTap: () => ctrl.setAutoBackupInterval(mins),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Divider(height: 1, color: tokens.hairlineBorder),
                          const SizedBox(height: 14),
                          Text(
                            'What is Included in Every Snapshot',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _CollectionCountPill(
                                'Bills',
                                appState.bills.length,
                              ),
                              _CollectionCountPill(
                                'Menu Items',
                                appState.menuItems.length,
                              ),
                              _CollectionCountPill(
                                'Tables',
                                appState.tables.length,
                              ),
                              _CollectionCountPill(
                                'KOTs',
                                appState.kots.length,
                              ),
                              _CollectionCountPill(
                                'Staff',
                                appState.accounts.length,
                              ),
                              _CollectionCountPill(
                                'Expenses',
                                appState.expenses.length,
                              ),
                              _CollectionCountPill(
                                'Stock Items',
                                appState.stockItems.length,
                              ),
                              _CollectionCountPill(
                                'Audit Logs',
                                appState.logs.length,
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),

                      // Snapshot History Grouped List
                      AppleSettingsGroup(
                        title:
                            'Snapshot History (${uiState.snapshots.length} / 14)',
                        trailing: PgPressable(
                          onTap: ctrl.refreshSnapshots,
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
                                  'Refresh',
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
                        showDividers: uiState.snapshots.isNotEmpty,
                        dividerIndent: isCompact ? 16 : 64,
                        children: uiState.snapshots.isEmpty
                            ? [
                                const Padding(
                                  padding: EdgeInsets.all(24),
                                  child: PgEmptyState(
                                    icon: LucideIcons.archive,
                                    title: 'No snapshots saved yet',
                                    message:
                                        'Tap "Backup Now" above to create your first checksummed snapshot before your next shift.',
                                  ),
                                ),
                              ]
                            : [
                                for (final snap in uiState.snapshots)
                                  _SnapshotRow(
                                    snapshot: snap,
                                    onRestore: () =>
                                        _startSnapshotRestoreFlow(snap),
                                    onShare: () =>
                                        ctrl.shareBackupSnapshot(snap),
                                  ),
                              ],
                      ),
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

  Widget _buildCloudUploadReadyBanner(
    PgDesignTokens tokens,
    PlateGridState appState,
    WebMenuBackupsState uiState,
  ) {
    const accent = Color(0xFF007AFF);
    final infoRow = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: tokens.isDark ? 0.24 : 0.14),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: const Icon(LucideIcons.cloudUpload, color: accent, size: 17),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Direct Cloud Backup Upload',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Restoring a backup automatically pushes records to ${appState.cloudStatus.displayEndpoint} with zero sync pause. You can also upload all local data anytime.',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final uploadBtn = PgButton(
      key: const Key('backups_push_cloud_card_btn'),
      label: 'Upload Data to Cloud',
      icon: LucideIcons.cloudUpload,
      compact: true,
      isLoading: uiState.isUploadingToCloud,
      onPressed: uiState.isBusy ? null : _confirmAndUploadToCloud,
    );

    return Container(
      key: const Key('backups_cloud_upload_card'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: tokens.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.30)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 640) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                infoRow,
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: uploadBtn),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: infoRow),
              const SizedBox(width: 16),
              uploadBtn,
            ],
          );
        },
      ),
    );
  }

  Widget _buildCloudUploadProgressCard(
    PgDesignTokens tokens,
    WebMenuBackupsState uiState,
  ) {
    const accent = Color(0xFF007AFF);
    final p = uiState.uploadProgress;
    final pct = p != null ? (p.fraction * 100).round() : 0;
    return Container(
      key: const Key('backups_cloud_upload_progress'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  p?.stage ?? 'Uploading dataset to Cloud...',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              Text(
                '$pct%',
                style: AppTextStyles.monoSmall.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (p != null && p.detail.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              p.detail,
              style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
            ),
          ],
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: AppRadius.pillBorder,
            child: LinearProgressIndicator(
              value: p != null && p.totalSteps > 0 ? p.fraction : null,
              minHeight: 6,
              backgroundColor: tokens.surfaceLowest,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBanner(PgDesignTokens tokens, WebMenuBackupsState uiState) {
    final isError = uiState.errorMessage != null;
    final fg = isError ? tokens.danger : tokens.success;
    final msg = uiState.errorMessage ?? uiState.noticeMessage ?? '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: fg.withValues(alpha: 0.38)),
      ),
      child: Row(
        children: [
          Icon(
            isError ? LucideIcons.alertCircle : LucideIcons.checkCircle2,
            color: fg,
            size: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              msg,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 13.5,
                color: tokens.textPrimary,
              ),
            ),
          ),
          PgAsyncIconButton(
            tooltip: 'Dismiss',
            showSuccessFeedback: false,
            onPressed: () => ref
                .read(webMenuBackupsControllerProvider.notifier)
                .clearMessages(),
            icon: Icon(LucideIcons.x, size: 16, color: fg),
          ),
        ],
      ),
    );
  }
}

class _BackupActionCard extends StatelessWidget {
  const _BackupActionCard({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: AppTextStyles.h3.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: tokens.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: AppTextStyles.caption.copyWith(
              fontSize: 12.2,
              color: tokens.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          PgButton(
            label: buttonLabel,
            variant: PgButtonVariant.outline,
            compact: true,
            expand: true,
            onPressed: enabled ? onTap : null,
          ),
        ],
      ),
    );
  }
}

class _ScheduleSegmentPill extends StatelessWidget {
  const _ScheduleSegmentPill({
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
    return PgPressable(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, const Duration(milliseconds: 160)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.surfaceLowest,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? tokens.onPrimary : tokens.textSecondary,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ),
    );
  }
}

class _CollectionCountPill extends StatelessWidget {
  const _CollectionCountPill(this.label, this.count);

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: AppRadius.pillBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Text(
        '$label: $count',
        style: AppTextStyles.caption.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: tokens.textPrimary,
          fontFeatures: AppTextStyles.tabular,
        ),
      ),
    );
  }
}

class _SnapshotRow extends StatelessWidget {
  const _SnapshotRow({
    required this.snapshot,
    required this.onRestore,
    required this.onShare,
  });

  final BackupSnapshot snapshot;
  final VoidCallback onRestore;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final totalRecords = snapshot.counts.values.fold<int>(0, (s, v) => s + v);
    final checksumShort = snapshot.checksumSha256.length >= 10
        ? snapshot.checksumSha256.substring(0, 10)
        : snapshot.checksumSha256;
    final isSafety = snapshot.reason.contains('safety');
    final accent = isSafety ? const Color(0xFFD97706) : tokens.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Icon(
              isSafety ? LucideIcons.shieldCheck : LucideIcons.fileJson,
              size: 18,
              color: accent,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  snapshot.filename,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.monoSmall.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppleStatusPill(
                      label: snapshot.reason,
                      color: accent,
                    ),
                    Text(
                      PgFormatters.dateTime(snapshot.createdAt),
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: tokens.textSecondary,
                      ),
                    ),
                    Text(
                      '${BackupUtils.formatBytes(snapshot.sizeBytes)} · $totalRecords records · sha256:$checksumShort',
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 11,
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          PgAsyncIconButton(
            tooltip: 'Restore snapshot',
            showSuccessFeedback: false,
            onPressed: onRestore,
            icon: Icon(
              LucideIcons.rotateCcw,
              size: 17,
              color: tokens.primary,
            ),
          ),
          PgAsyncIconButton(
            tooltip: 'Share snapshot',
            showSuccessFeedback: false,
            onPressed: onShare,
            icon: Icon(
              LucideIcons.share2,
              size: 17,
              color: tokens.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RestoreConfirmResult {
  const _RestoreConfirmResult({
    required this.confirmed,
    this.passphrase,
    this.uploadToCloud = true,
  });
  final bool confirmed;
  final String? passphrase;
  final bool uploadToCloud;
}

class _BackupPassphraseDialog extends StatefulWidget {
  const _BackupPassphraseDialog();

  @override
  State<_BackupPassphraseDialog> createState() =>
      _BackupPassphraseDialogState();
}

class _BackupPassphraseDialogState extends State<_BackupPassphraseDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return AlertDialog(
      title: Row(
        children: [
          Icon(LucideIcons.shieldCheck, color: tokens.primary, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Export Signed Backup',
              style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Optionally set an integrity passphrase (HMAC-SHA256) so restoring this backup requires the same passphrase. Leave blank to sign with the local backup key.',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _passCtrl,
              obscureText: _obscure,
              style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
              decoration: InputDecoration(
                labelText: 'Integrity Passphrase (Optional)',
                suffixIcon: PgAsyncIconButton(
                  tooltip: _obscure ? 'Show' : 'Hide',
                  showSuccessFeedback: false,
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 18,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        PgButton(
          label: 'Export .json',
          icon: LucideIcons.download,
          onPressed: () => Navigator.of(context).pop(_passCtrl.text),
        ),
      ],
    );
  }
}

class _RestorePreviewDialog extends StatefulWidget {
  const _RestorePreviewDialog({
    required this.filename,
    required this.preview,
    required this.currentCounts,
    this.isCloudPaired = false,
  });

  final String filename;
  final BackupPreviewSummary preview;
  final Map<String, int> currentCounts;
  final bool isCloudPaired;

  @override
  State<_RestorePreviewDialog> createState() => _RestorePreviewDialogState();
}

class _RestorePreviewDialogState extends State<_RestorePreviewDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;
  late bool _uploadToCloud;

  @override
  void initState() {
    super.initState();
    _uploadToCloud = widget.isCloudPaired;
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final labels = <String, String>{
      'accounts': 'Staff Accounts',
      'categories': 'Menu Categories',
      'menuItems': 'Menu Items',
      'tables': 'Tables',
      'sessions': 'Table Sessions',
      'kots': 'KOT Tickets',
      'bills': 'Bills / Invoices',
      'expenses': 'Expenses',
      'stockItems': 'Stock Items',
      'logs': 'Audit Logs',
    };
    final checksumShort = widget.preview.checksumSha256.length >= 16
        ? widget.preview.checksumSha256.substring(0, 16)
        : widget.preview.checksumSha256;

    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: tokens.secondaryTint,
              borderRadius: AppRadius.controlBorder,
            ),
            alignment: Alignment.center,
            child: Icon(
              LucideIcons.databaseBackup,
              color: tokens.secondary,
              size: 18,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Confirm Backup Restore',
              style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 500),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.filename,
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                widget.preview.hasIntegrityHmac
                    ? 'SHA-256 + HMAC (${widget.preview.hmacKind}) · $checksumShort...'
                    : 'Checksum verified · sha256:$checksumShort...',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.primary,
                  fontSize: 11,
                ),
              ),
              if (widget.preview.requiresPassphrase) ...[
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscure,
                  style: AppTextStyles.body.copyWith(color: tokens.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Backup Integrity Passphrase (Required)',
                    prefixIcon: const Icon(LucideIcons.keyRound, size: 18),
                    suffixIcon: PgAsyncIconButton(
                      tooltip: _obscure ? 'Show' : 'Hide',
                      showSuccessFeedback: false,
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: tokens.secondaryTint,
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(
                    color: tokens.secondary.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      LucideIcons.shieldCheck,
                      size: 16,
                      color: tokens.secondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'An automatic pre-restore safety snapshot will be saved before overwriting local collections.',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.isCloudPaired) ...[
                const SizedBox(height: AppSpacing.md),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primaryTint,
                    borderRadius: AppRadius.controlBorder,
                    border: Border.all(
                      color: tokens.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.cloudUpload,
                        size: 18,
                        color: tokens.primary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Upload restored data to Cloud',
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              'Push all restored records live to your cloud workspace immediately.',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11.5,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _uploadToCloud,
                        activeTrackColor: tokens.primary,
                        onChanged: (v) => setState(() => _uploadToCloud = v),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Container(
                decoration: BoxDecoration(
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceLow,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(AppRadius.control - 1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'COLLECTION',
                              style: AppTextStyles.label.copyWith(
                                color: tokens.textMuted,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 64,
                            child: Text(
                              'NOW',
                              textAlign: TextAlign.right,
                              style: AppTextStyles.label.copyWith(
                                color: tokens.textMuted,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 64,
                            child: Text(
                              'BACKUP',
                              textAlign: TextAlign.right,
                              style: AppTextStyles.label.copyWith(
                                color: tokens.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final entry in labels.entries)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(color: tokens.hairlineBorder),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.value,
                                style: AppTextStyles.body.copyWith(
                                  color: tokens.textPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            SizedBox(
                              width: 64,
                              child: Text(
                                '${widget.currentCounts[entry.key] ?? 0}',
                                textAlign: TextAlign.right,
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 64,
                              child: Text(
                                '${widget.preview.counts[entry.key] ?? 0}',
                                textAlign: TextAlign.right,
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(
            context,
          ).pop(const _RestoreConfirmResult(confirmed: false)),
        ),
        PgButton(
          label: _uploadToCloud && widget.isCloudPaired
              ? 'Restore & Upload to Cloud'
              : 'Restore Now',
          variant: PgButtonVariant.danger,
          icon: _uploadToCloud && widget.isCloudPaired
              ? LucideIcons.cloudUpload
              : LucideIcons.rotateCcw,
          onPressed: () => Navigator.of(context).pop(
            _RestoreConfirmResult(
              confirmed: true,
              passphrase: _passCtrl.text.trim().isEmpty
                  ? null
                  : _passCtrl.text.trim(),
              uploadToCloud: _uploadToCloud,
            ),
          ),
        ),
      ],
    );
  }
}
