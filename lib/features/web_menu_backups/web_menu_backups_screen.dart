import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'backup_utils.dart';
import 'web_menu_backups_providers.dart';

/// Local JSON Backup, Auto-Backup Scheduler & Verified Restore Control Center.
class WebMenuBackupsScreen extends ConsumerStatefulWidget {
  const WebMenuBackupsScreen({super.key});

  @override
  ConsumerState<WebMenuBackupsScreen> createState() =>
      _WebMenuBackupsScreenState();
}

class _WebMenuBackupsScreenState extends ConsumerState<WebMenuBackupsScreen> {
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

  Future<void> _startRestoreFlow() async {
    final ctrl = ref.read(webMenuBackupsControllerProvider.notifier);
    final picked = await ctrl.pickAndValidateBackup();
    if (picked == null || !mounted) return;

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
    final restoreDecision = await showDialog<_RestoreConfirmResult>(
      context: context,
      builder: (_) => _RestorePreviewDialog(
        filename: picked.filename,
        preview: picked.preview,
        currentCounts: currentCounts,
      ),
    );
    if (restoreDecision == null || !restoreDecision.confirmed || !mounted) {
      return;
    }

    await ctrl.restoreFromBackupJson(
      picked.rawJson,
      passphrase: restoreDecision.passphrase,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final appState = ref.watch(appDataProvider);
    final uiState = ref.watch(webMenuBackupsControllerProvider);
    final config = appState.config;

    final user = appState.currentUser;
    final canManage =
        user != null &&
        (user.role == UserRole.admin ||
            user.permissions.canManageWebMenuAndBackups);

    if (!canManage) {
      return ColoredBox(
        color: tokens.canvas,
        child: Center(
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

    return ColoredBox(
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1440,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final breakpoint = PgBreakpoints.ofWidth(constraints.maxWidth);
              final isPhone = breakpoint == PgBreakpoint.phone;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(tokens, config, uiState),
                  if (uiState.noticeMessage != null ||
                      uiState.errorMessage != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    _buildBanner(tokens, uiState),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  _buildBackupPanel(tokens, appState, uiState, isPhone),
                  const SizedBox(height: AppSpacing.xl),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    PgDesignTokens tokens,
    RestaurantConfig config,
    WebMenuBackupsState uiState,
  ) {
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Local Backups & Recovery',
              style: AppTextStyles.h1.copyWith(color: tokens.textPrimary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Safeguard local POS records with scheduled JSON snapshots, encrypted exports, and verified restores.',
              style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            PgBadge(
              label:
                  'Auto: ${AutoBackupScheduler.labelForInterval(config.autoBackupIntervalMinutes)}',
              tone: config.autoBackupIntervalMinutes > 0
                  ? PgBadgeTone.success
                  : PgBadgeTone.neutral,
              showDot: config.autoBackupIntervalMinutes > 0,
              monospace: true,
            ),
            PgBadge(
              label: '${uiState.snapshots.length} Snapshots',
              tone: PgBadgeTone.brand,
              icon: LucideIcons.databaseBackup,
              monospace: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBanner(PgDesignTokens tokens, WebMenuBackupsState uiState) {
    final isError = uiState.errorMessage != null;
    final fg = isError ? tokens.danger : tokens.success;
    final msg = uiState.errorMessage ?? uiState.noticeMessage ?? '';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: fg.withValues(alpha: 0.42)),
      ),
      child: Row(
        children: [
          Icon(
            isError ? LucideIcons.alertCircle : LucideIcons.checkCircle2,
            color: fg,
            size: 18,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              msg,
              style: AppTextStyles.bodyMedium.copyWith(color: fg),
            ),
          ),
          PgAsyncIconButton(
            tooltip: 'Dismiss',
            showSuccessFeedback: false,
            onPressed: () =>
                ref.read(webMenuBackupsControllerProvider.notifier).clearMessages(),
            icon: Icon(LucideIcons.x, size: 18, color: fg),
          ),
        ],
      ),
    );
  }

  Widget _buildBackupPanel(
    PgDesignTokens tokens,
    PlateGridState appState,
    WebMenuBackupsState uiState,
    bool isPhone,
  ) {
    final currentInterval = appState.config.autoBackupIntervalMinutes;
    final ctrl = ref.read(webMenuBackupsControllerProvider.notifier);

    return PgCard(
      padding: EdgeInsets.all(isPhone ? AppSpacing.lg : AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.databaseBackup,
                size: 20,
                color: tokens.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'JSON Backup & Restore',
                  style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'All 9 local collections stored atomically with SHA-256 checksums, optional HMAC passphrase protection, 25 MB safety cap, and 14 rolling snapshots.',
            style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              PgButton(
                label: 'Backup Now (.json)',
                icon: LucideIcons.save,
                isLoading: uiState.isBackupBusy,
                onPressed: ctrl.backupNow,
              ),
              PgButton(
                label: 'Export .json',
                icon: LucideIcons.download,
                variant: PgButtonVariant.secondary,
                onPressed: uiState.isBackupBusy ? null : _startExportFlow,
              ),
              PgButton(
                label: 'Restore from .json',
                icon: LucideIcons.upload,
                variant: PgButtonVariant.outline,
                onPressed: uiState.isBackupBusy ? null : _startRestoreFlow,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Divider(color: tokens.hairlineBorder),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Auto-Backup Schedule:',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final mins in AutoBackupScheduler.supportedIntervalsMinutes)
                _buildScheduleChip(
                  tokens,
                  label: AutoBackupScheduler.labelForInterval(mins),
                  selected: currentInterval == mins,
                  onTap: () => ctrl.setAutoBackupInterval(mins),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Snapshot History',
                    style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
                  ),
                  PgBadge(
                    label: '${uiState.snapshots.length} / 14',
                    monospace: true,
                  ),
                ],
              ),
              PgAsyncInkWell(
                onTap: ctrl.refreshSnapshots,
                borderRadius: AppRadius.controlBorder,
                showProgressBar: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.refreshCw,
                        size: 16,
                        color: tokens.primary,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        'Refresh',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (uiState.snapshots.isEmpty)
            const PgEmptyState(
              icon: LucideIcons.archive,
              title: 'No snapshots saved yet',
              message:
                  'Tap "Backup Now (.json)" to create a checksummed snapshot before your next shift.',
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: uiState.snapshots.length,
              separatorBuilder: (_, _) => Divider(
                height: AppSpacing.md,
                color: tokens.hairlineBorder,
              ),
              itemBuilder: (context, index) {
                final snap = uiState.snapshots[index];
                final totalRecords = snap.counts.values.fold<int>(
                  0,
                  (sum, v) => sum + v,
                );
                final checksumShort = snap.checksumSha256.length >= 10
                    ? snap.checksumSha256.substring(0, 10)
                    : snap.checksumSha256;
                final isSafety = snap.reason.contains('safety');

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: isSafety
                            ? tokens.secondaryTint
                            : tokens.surfaceHigh,
                        borderRadius: AppRadius.controlBorder,
                        border: Border.all(
                          color: isSafety
                              ? tokens.secondary.withValues(alpha: 0.4)
                              : tokens.hairlineBorder,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        isSafety
                            ? LucideIcons.shieldCheck
                            : LucideIcons.fileJson,
                        size: 18,
                        color: isSafety
                            ? tokens.secondary
                            : tokens.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            snap.filename,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              PgBadge(
                                label: snap.reason,
                                tone: isSafety
                                    ? PgBadgeTone.warning
                                    : PgBadgeTone.neutral,
                              ),
                              Text(
                                PgFormatters.dateTime(snap.createdAt),
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textMuted,
                                ),
                              ),
                              Text(
                                '${BackupUtils.formatBytes(snap.sizeBytes)} · $totalRecords records · sha256:$checksumShort',
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    PgAsyncIconButton(
                      tooltip: 'Share snapshot',
                      showSuccessFeedback: false,
                      onPressed: () => ctrl.shareBackupSnapshot(snap),
                      icon: Icon(
                        LucideIcons.share2,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildScheduleChip(
    PgDesignTokens tokens, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final selectedFg = tokens.onPrimary;
    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? tokens.primary : tokens.surfaceHigh,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected ? tokens.primary : tokens.hairlineBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.monoSmall.copyWith(
            color: selected ? selectedFg : tokens.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _RestoreConfirmResult {
  const _RestoreConfirmResult({required this.confirmed, this.passphrase});
  final bool confirmed;
  final String? passphrase;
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
  });

  final String filename;
  final BackupPreviewSummary preview;
  final Map<String, int> currentCounts;

  @override
  State<_RestorePreviewDialog> createState() => _RestorePreviewDialogState();
}

class _RestorePreviewDialogState extends State<_RestorePreviewDialog> {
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
    final labels = <String, String>{
      'accounts': 'Staff Accounts',
      'categories': 'Menu Categories',
      'menuItems': 'Menu Items',
      'tables': 'Tables',
      'sessions': 'Table Sessions',
      'kots': 'KOT Tickets',
      'bills': 'Bills / Invoices',
      'expenses': 'Expenses',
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
          label: 'Restore Now',
          variant: PgButtonVariant.danger,
          icon: LucideIcons.rotateCcw,
          onPressed: () => Navigator.of(context).pop(
            _RestoreConfirmResult(
              confirmed: true,
              passphrase: _passCtrl.text.trim().isEmpty
                  ? null
                  : _passCtrl.text.trim(),
            ),
          ),
        ),
      ],
    );
  }
}
