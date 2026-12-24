import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'lan_providers.dart';
import 'lan_utils.dart';

/// PlateGrid LAN Server, Network Security, Live Terminals, and JSON Backup Control Center.
class LanManagementScreen extends ConsumerStatefulWidget {
  const LanManagementScreen({super.key});

  @override
  ConsumerState<LanManagementScreen> createState() =>
      _LanManagementScreenState();
}

class _LanManagementScreenState extends ConsumerState<LanManagementScreen> {
  final TextEditingController _hostPortCtrl = TextEditingController();
  final TextEditingController _clientIpCtrl = TextEditingController(
    text: '192.168.1.10',
  );
  final TextEditingController _clientPortCtrl = TextEditingController(
    text: '8080',
  );
  final TextEditingController _hostAliasCtrl = TextEditingController();
  final TextEditingController _banIpCtrl = TextEditingController();

  bool _initializedControllers = false;

  @override
  void dispose() {
    _hostPortCtrl.dispose();
    _clientIpCtrl.dispose();
    _clientPortCtrl.dispose();
    _hostAliasCtrl.dispose();
    _banIpCtrl.dispose();
    super.dispose();
  }

  void _syncInitialFields(PlateGridState appState) {
    if (_initializedControllers) return;
    _initializedControllers = true;
    _hostPortCtrl.text = appState.config.lanPort.toString();
    _clientPortCtrl.text = appState.lanStatus.port.toString();
    _hostAliasCtrl.text = appState.config.hostAlias;
    if (appState.lanStatus.hostIp.isNotEmpty &&
        appState.lanStatus.hostIp != '127.0.0.1') {
      _clientIpCtrl.text = appState.lanStatus.hostIp;
    }
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    PgToast.success(
      context,
      '$label copied to clipboard.',
      dedupeKey: 'clipboard_copy',
    );
  }

  Future<void> _toggleHostServer(LanStatus lanStatus) async {
    final ctrl = ref.read(lanControllerProvider.notifier);
    if (lanStatus.mode == AppMode.host && lanStatus.isOnline) {
      final confirmed = await PgConfirmDialog.show(
        context,
        title: 'Stop LAN Host Server?',
        message:
            'Connected waiter, kitchen KDS, and customer QR pages will lose live sync until restarted.',
        confirmLabel: 'Stop Server',
        isDestructive: true,
      );
      if (!confirmed) return;
      await ctrl.stopHost();
      if (mounted) {
        PgToast.info(
          context,
          'LAN Host server stopped.',
          dedupeKey: 'lan_host_toggle',
        );
      }
      return;
    }

    final portError = PgValidators.port(_hostPortCtrl.text);
    if (portError != null) {
      PgToast.warning(context, portError, dedupeKey: 'lan_port_err');
      return;
    }
    final port = int.parse(_hostPortCtrl.text.trim());
    await ctrl.startHost(port: port);
    if (mounted) {
      PgToast.success(
        context,
        'LAN Host server started on port $port.',
        dedupeKey: 'lan_host_toggle',
      );
    }
  }

  Future<void> _handleClientConnect(LanStatus lanStatus) async {
    final ctrl = ref.read(lanControllerProvider.notifier);
    if (lanStatus.mode == AppMode.client && lanStatus.isOnline) {
      await ctrl.disconnectClient();
      if (mounted) {
        PgToast.info(
          context,
          'Disconnected from LAN Host.',
          dedupeKey: 'lan_client_toggle',
        );
      }
      return;
    }

    final hostError = PgValidators.lanHost(_clientIpCtrl.text);
    if (hostError != null) {
      PgToast.warning(context, hostError, dedupeKey: 'lan_host_err');
      return;
    }
    final portError = PgValidators.port(_clientPortCtrl.text);
    if (portError != null) {
      PgToast.warning(context, portError, dedupeKey: 'lan_port_err');
      return;
    }
    final host = _clientIpCtrl.text.trim();
    final port = int.parse(_clientPortCtrl.text.trim());
    await ctrl.connectClient(
      host: host,
      port: port,
    );
    if (mounted && ref.read(lanStatusProvider).isOnline) {
      PgToast.success(
        context,
        'Connected to LAN Host ($host:$port).',
        dedupeKey: 'lan_client_toggle',
      );
    }
  }

  Future<void> _openHostQrScanner() async {
    final scanned = await showDialog<String>(
      context: context,
      builder: (_) => const HostQrScannerDialog(),
    );
    if (scanned == null || scanned.trim().isEmpty || !mounted) return;
    final endpoint = LanNetworkUtils.parseQrConnectPayload(scanned);
    if (endpoint != null) {
      _clientIpCtrl.text = endpoint.host;
      _clientPortCtrl.text = endpoint.port.toString();
    }
    await ref.read(lanControllerProvider.notifier).connectClientFromQr(scanned);
  }

  Future<void> _confirmDisconnectDevice(LanDevice device) async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Disconnect Terminal?',
      message:
          'Kick "${device.name}" (${device.ip}) from the live LAN WebSocket hub? It can reconnect when authorized.',
      confirmLabel: 'Disconnect',
      isDestructive: true,
    );
    if (!confirmed) return;
    await ref
        .read(lanControllerProvider.notifier)
        .disconnectDevice(device.deviceId);
  }

  Future<void> _confirmBanIp(String ip, {String? deviceName}) async {
    final normalized = PgValidators.normalizeIp(ip);
    if (!PgValidators.isValidIpv4(normalized) ||
        PgValidators.isLoopbackIp(normalized)) {
      PgToast.warning(
        context,
        'Enter a valid non-loopback IPv4 address to ban.',
        dedupeKey: 'lan_ban_ip_err',
      );
      return;
    }
    final targetLabel = deviceName == null
        ? normalized
        : '"$deviceName" ($normalized)';
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Ban Network Address?',
      message:
          'Block all HTTP & WebSocket traffic from $targetLabel and revoke its active staff sessions?',
      confirmLabel: 'Ban IP',
      isDestructive: true,
    );
    if (!confirmed) return;
    await ref.read(lanControllerProvider.notifier).banIp(normalized);
    _banIpCtrl.clear();
  }

  Future<void> _confirmRotateQrKey(int currentVersion) async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Rotate QR Signing Key?',
      message:
          'This advances the table QR HMAC key from v$currentVersion to v${currentVersion + 1}. All previously printed table QR tents will immediately become invalid and must be reprinted from QR Studio.',
      confirmLabel: 'Rotate Key',
      isDestructive: true,
    );
    if (!confirmed) return;
    await ref.read(lanControllerProvider.notifier).rotateQrSigningKey();
  }

  Future<void> _confirmRevokeAllTokens() async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Revoke All LAN Staff Sessions?',
      message:
          'Every connected waiter, cashier, and kitchen terminal will be signed out immediately and must re-enter their PIN.',
      confirmLabel: 'Revoke All',
      isDestructive: true,
    );
    if (!confirmed) return;
    await ref.read(lanControllerProvider.notifier).revokeAllStaffTokens();
  }

  Future<void> _saveHostAlias() async {
    final err = PgValidators.hostAliasOptional(_hostAliasCtrl.text);
    if (err != null) {
      PgToast.warning(context, err, dedupeKey: 'lan_alias_err');
      return;
    }
    await ref
        .read(lanControllerProvider.notifier)
        .updateSecuritySettings(hostAlias: _hostAliasCtrl.text.trim());
  }

  Future<void> _startExportFlow() async {
    final passphrase = await showDialog<String?>(
      context: context,
      builder: (_) => const _BackupPassphraseDialog(),
    );
    // null indicates user dismissed/cancelled the dialog; '' means no passphrase.
    if (passphrase == null || !mounted) return;
    await ref
        .read(lanControllerProvider.notifier)
        .exportBackupToFile(
          passphrase: passphrase.trim().isEmpty ? null : passphrase.trim(),
        );
  }

  Future<void> _startRestoreFlow() async {
    final ctrl = ref.read(lanControllerProvider.notifier);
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
                Icon(
                  LucideIcons.shieldAlert,
                  color: tokens.danger,
                  size: 20,
                ),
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
    final lanUi = ref.watch(lanControllerProvider);
    _syncInitialFields(appState);

    final user = appState.currentUser;
    final canManageLan =
        user != null &&
        (user.role == UserRole.admin ||
            user.permissions.canManageLanAndBackups);

    if (!canManageLan) {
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
                  title: 'Restricted: LAN & Backup Admin Only',
                  message:
                      'Sign in as an Admin or Manager with LAN & Backups permission to manage local server security and JSON recovery.',
                ),
              ),
            ),
          ),
        ),
      );
    }

    final openSessions = appState.sessions.where((s) => s.isOpen).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return ColoredBox(
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1440,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final innerWidth = constraints.maxWidth;
              final breakpoint = PgBreakpoints.ofWidth(innerWidth);
              final isDesktop = innerWidth >= 960;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildPageHeader(tokens, appState, lanUi),
                  if (lanUi.noticeMessage != null ||
                      lanUi.errorMessage != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    _buildBanner(tokens, lanUi),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  _buildHubHeroCard(
                    context,
                    tokens,
                    appState,
                    lanUi,
                    breakpoint,
                    innerWidth: innerWidth,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _buildSecurityHardeningCard(
                    tokens,
                    appState,
                    lanUi,
                    breakpoint,
                    innerWidth: innerWidth,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (isDesktop)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: _buildConnectedDevicesCard(
                            context,
                            tokens,
                            appState,
                            breakpoint,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          flex: 5,
                          child: _buildActiveSessionsCard(tokens, openSessions),
                        ),
                      ],
                    )
                  else ...[
                    _buildConnectedDevicesCard(
                      context,
                      tokens,
                      appState,
                      breakpoint,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _buildActiveSessionsCard(tokens, openSessions),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  _buildBackupPanel(tokens, appState, lanUi, breakpoint),
                  const SizedBox(height: AppSpacing.xl),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPageHeader(
    PgDesignTokens tokens,
    PlateGridState appState,
    LanUiState lanUi,
  ) {
    final lanStatus = appState.lanStatus;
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
              'LAN Server & Backups',
              style: AppTextStyles.h1.copyWith(color: tokens.textPrimary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Offline Wi-Fi hub, IP-locked security, real-time terminal sync, and signed JSON recovery.',
              style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            PgBadge(
              label: lanStatus.isOnline
                  ? '${lanStatus.mode.label} · Online'
                  : 'Offline Standalone',
              tone: lanStatus.isOnline
                  ? PgBadgeTone.success
                  : PgBadgeTone.neutral,
              showDot: true,
              pulseDot: lanStatus.isOnline,
            ),
            PgBadge(
              label: appState.config.enableSubnetLock
                  ? 'Subnet Lock ON'
                  : 'Subnet Lock OFF',
              tone: appState.config.enableSubnetLock
                  ? PgBadgeTone.success
                  : PgBadgeTone.warning,
              icon: LucideIcons.shieldCheck,
            ),
            PgBadge(
              label:
                  '${appState.connectedDevices.where((d) => !d.isHost).length} Clients',
              tone: PgBadgeTone.brand,
              icon: LucideIcons.smartphone,
              monospace: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBanner(PgDesignTokens tokens, LanUiState lanUi) {
    final isError = lanUi.errorMessage != null;
    final fg = isError ? tokens.danger : tokens.primary;
    final msg = lanUi.errorMessage ?? lanUi.noticeMessage ?? '';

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
          SizedBox(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            child: PgAsyncIconButton(
              tooltip: 'Dismiss',
              showSuccessFeedback: false,
              onPressed: () =>
                  ref.read(lanControllerProvider.notifier).clearMessages(),
              icon: Icon(LucideIcons.x, size: 18, color: fg),
            ),
          ),
        ],
      ),
    );
  }

  // --- Hub Control Hero Card ---

  Widget _buildHubHeroCard(
    BuildContext context,
    PgDesignTokens tokens,
    PlateGridState appState,
    LanUiState lanUi,
    PgBreakpoint breakpoint, {
    required double innerWidth,
  }) {
    final reducedMotion = PgMotion.reduced(context);
    final isCompact = breakpoint == PgBreakpoint.phone;
    final isHostSelected = lanUi.selectedMode == AppMode.host;
    final lanStatus = appState.lanStatus;
    final isHostRunning = lanStatus.mode == AppMode.host && lanStatus.isOnline;
    final isClientConnected =
        lanStatus.mode == AppMode.client && lanStatus.isOnline;
    final isLive = isHostRunning || isClientConnected;

    final badgeTone = isLive ? PgBadgeTone.success : PgBadgeTone.neutral;
    final badgeLabel = isHostRunning
        ? 'HUB ACTIVE'
        : isClientConnected
        ? 'SYNCED TO HOST'
        : 'STANDBY';

    final titleBlock = Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: isLive
                ? tokens.lanOnlineColor.withValues(alpha: 0.18)
                : tokens.surfaceHigh,
            borderRadius: AppRadius.controlBorder,
            border: Border.all(
              color: isLive ? tokens.lanOnlineColor : tokens.hairlineBorder,
            ),
            boxShadow: isLive
                ? tokens.subtleGlow(
                    tokens.lanOnlineColor,
                    intensity: 0.65,
                    reducedMotion: reducedMotion,
                  )
                : null,
          ),
          alignment: Alignment.center,
          child: Icon(
            isHostSelected ? LucideIcons.server : LucideIcons.wifi,
            color: isLive ? tokens.lanOnlineColor : tokens.textSecondary,
            size: 20,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    isHostSelected ? 'Host Hub Control' : 'LAN Client Terminal',
                    style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                  ),
                  PgBadge(
                    label: badgeLabel,
                    tone: badgeTone,
                    showDot: true,
                    pulseDot: isLive,
                    monospace: true,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                appState.config.hostDeviceName,
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );

    return PgCard(
      backgroundColor: tokens.surfaceLow,
      borderColor: isLive
          ? tokens.lanOnlineColor.withValues(alpha: 0.42)
          : tokens.hairlineBorder,
      padding: EdgeInsets.all(isCompact ? AppSpacing.lg : AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCompact) ...[
            titleBlock,
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: _buildModeToggle(tokens, lanUi.selectedMode),
            ),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: titleBlock),
                const SizedBox(width: AppSpacing.lg),
                _buildModeToggle(tokens, lanUi.selectedMode),
              ],
            ),
          const SizedBox(height: AppSpacing.xl),
          if (isHostSelected)
            _buildHostHeroContent(
              tokens,
              appState,
              lanUi,
              isHostRunning,
              breakpoint,
              innerWidth: innerWidth,
            )
          else
            _buildClientHeroContent(
              tokens,
              appState,
              lanUi,
              isClientConnected,
              breakpoint,
            ),
        ],
      ),
    );
  }

  Widget _buildModeToggle(PgDesignTokens tokens, AppMode selected) {
    final activeFg = tokens.onPrimary;
    Widget segment(AppMode mode, String label, IconData icon) {
      final active = selected == mode;
      return PgAsyncInkWell(
        onTap: () => ref.read(lanControllerProvider.notifier).selectMode(mode),
        borderRadius: AppRadius.controlBorder,
        showProgressBar: false,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: active ? tokens.primary : Colors.transparent,
            borderRadius: AppRadius.controlBorder,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? activeFg : tokens.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: active ? activeFg : tokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          segment(AppMode.host, 'Host Mode', LucideIcons.server),
          segment(AppMode.client, 'Client Mode', LucideIcons.smartphone),
        ],
      ),
    );
  }

  Widget _buildHostHeroContent(
    PgDesignTokens tokens,
    PlateGridState appState,
    LanUiState lanUi,
    bool isRunning,
    PgBreakpoint breakpoint, {
    required double innerWidth,
  }) {
    final lanStatus = appState.lanStatus;
    final config = appState.config;
    final portText = isRunning ? lanStatus.port.toString() : _hostPortCtrl.text;
    final qrPayload = LanNetworkUtils.buildQrConnectPayload(
      host: lanStatus.hostIp,
      port: lanStatus.port,
      restaurantName: config.name,
      hostAlias: config.hostAlias,
    );
    final uptimeStr = isRunning
        ? PgFormatters.uptime(Duration(seconds: lanUi.uptimeSeconds))
        : '—';
    final ssidText = lanStatus.ssid.isNotEmpty
        ? lanStatus.ssid
        : (config.wifiSsid.isNotEmpty ? config.wifiSsid : 'Local LAN');

    final sampleTable = appState.tables.isNotEmpty ? appState.tables.first : null;
    final signedSampleUrl = sampleTable == null
        ? lanStatus.publicBaseUrl
        : LanNetworkUtils.buildSignedTableOrderUrl(
            host: lanStatus.hostIp,
            port: lanStatus.port,
            table: sampleTable,
            config: config,
          );
    final displayHostPort = lanStatus.displayEndpoint(isAdminOrManager: true);

    final leftColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: _hostPortCtrl,
                enabled: !isRunning && !lanUi.isBusy,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: AppTextStyles.monoMedium.copyWith(
                  color: tokens.textPrimary,
                ),
                decoration: const InputDecoration(
                  labelText: 'Server Port',
                  hintText: '8080',
                ),
              ),
            ),
            PgButton(
              label: isRunning ? 'Stop LAN Server' : 'Start LAN Server',
              icon: isRunning ? LucideIcons.square : LucideIcons.play,
              variant: isRunning
                  ? PgButtonVariant.danger
                  : PgButtonVariant.primary,
              isLoading: lanUi.isBusy,
              onPressed: () => _toggleHostServer(lanStatus),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        LayoutBuilder(
          builder: (context, constraints) {
            final tileWidth = constraints.maxWidth >= 520
                ? (constraints.maxWidth - AppSpacing.md) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              children: [
                SizedBox(
                  width: tileWidth,
                  child: PgStatTile(
                    label: config.hostAlias.isNotEmpty
                        ? 'Local Alias & Port'
                        : 'Local IPv4 & Port',
                    value: config.hostAlias.isNotEmpty
                        ? '${config.hostAlias}:$portText'
                        : '${lanStatus.hostIp}:$portText',
                    subtitle: 'Wi-Fi SSID: $ssidText',
                    icon: LucideIcons.globe,
                    accentColor: tokens.primary,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: PgStatTile(
                    label: 'Uptime & Terminals',
                    value: uptimeStr,
                    subtitle:
                        '${lanStatus.connectedClientCount} authenticated staff device(s)',
                    icon: LucideIcons.activity,
                    accentColor: tokens.secondary,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            _buildEndpointChip(
              tokens,
              label: 'Hub Endpoint',
              displayValue: displayHostPort,
              copyValue: lanStatus.publicBaseUrl,
              icon: LucideIcons.link,
            ),
            if (sampleTable != null)
              _buildEndpointChip(
                tokens,
                label: config.requireSignedQrUrls
                    ? 'Signed Menu (${sampleTable.code})'
                    : 'Customer Menu (${sampleTable.code})',
                displayValue: config.requireSignedQrUrls
                    ? '/order/${sampleTable.code}?sig=••••••'
                    : '/order/${sampleTable.code}',
                copyValue: signedSampleUrl,
                icon: LucideIcons.shieldCheck,
              ),
          ],
        ),
      ],
    );

    final qrCard = Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tokens.surfaceDefault,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.lightSurfaceCard,
              borderRadius: AppRadius.controlBorder,
            ),
            child: QrImageView(
              data: qrPayload,
              size: 168,
              backgroundColor: AppColors.lightSurfaceCard,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.square,
                color: AppColors.darkCanvas,
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.square,
                color: AppColors.darkCanvas,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Staff Connect QR',
            style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Staff PIN sign-in required after scan',
            style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            displayHostPort,
            style: AppTextStyles.monoSmall.copyWith(color: tokens.primary),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    if (innerWidth < 760) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          leftColumn,
          const SizedBox(height: AppSpacing.lg),
          Center(child: qrCard),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: leftColumn),
        const SizedBox(width: AppSpacing.xl),
        SizedBox(width: 224, child: qrCard),
      ],
    );
  }

  Widget _buildClientHeroContent(
    PgDesignTokens tokens,
    PlateGridState appState,
    LanUiState lanUi,
    bool isConnected,
    PgBreakpoint breakpoint,
  ) {
    final lanStatus = appState.lanStatus;
    final lastSync = lanStatus.lastSyncAt == null
        ? 'Never'
        : PgFormatters.time24(lanStatus.lastSyncAt!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: breakpoint == PgBreakpoint.phone ? double.infinity : 260,
              child: TextField(
                controller: _clientIpCtrl,
                enabled: !isConnected && !lanUi.isBusy,
                style: AppTextStyles.mono.copyWith(color: tokens.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Private LAN IP or .local Alias',
                  hintText: '192.168.1.10',
                  prefixIcon: Icon(LucideIcons.globe, size: 18),
                ),
              ),
            ),
            SizedBox(
              width: 120,
              child: TextField(
                controller: _clientPortCtrl,
                enabled: !isConnected && !lanUi.isBusy,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: AppTextStyles.mono.copyWith(color: tokens.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Port',
                  hintText: '8080',
                ),
              ),
            ),
            PgButton(
              label: isConnected ? 'Disconnect' : 'Connect to Host',
              icon: isConnected ? LucideIcons.unplug : LucideIcons.plug,
              variant: isConnected
                  ? PgButtonVariant.danger
                  : PgButtonVariant.primary,
              isLoading: lanUi.isBusy,
              onPressed: () => _handleClientConnect(lanStatus),
            ),
            PgButton(
              label: 'Scan Host QR',
              icon: LucideIcons.scanLine,
              variant: PgButtonVariant.outline,
              onPressed: lanUi.isBusy ? null : _openHostQrScanner,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth >= 520
                ? (constraints.maxWidth - AppSpacing.md) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.md,
              children: [
                SizedBox(
                  width: width,
                  child: PgStatTile(
                    label: 'Host Endpoint',
                    value: isConnected
                        ? lanStatus.displayEndpoint(isAdminOrManager: true)
                        : 'Disconnected',
                    subtitle: isConnected
                        ? 'Private-LAN & Bearer auth active'
                        : 'RFC1918 / .local connections only',
                    icon: LucideIcons.link,
                    accentColor: tokens.primary,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: PgStatTile(
                    label: 'Last Live Sync',
                    value: lastSync,
                    subtitle: isConnected
                        ? 'Auto-reconnect active'
                        : 'Waiting for connection',
                    icon: LucideIcons.refreshCw,
                    accentColor: tokens.secondary,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildEndpointChip(
    PgDesignTokens tokens, {
    required String label,
    required String displayValue,
    required String copyValue,
    required IconData icon,
  }) {
    return PgAsyncInkWell(
      onTap: () => _copyText(copyValue, label),
      borderRadius: AppRadius.controlBorder,
      showProgressBar: false,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: tokens.surfaceDefault,
          borderRadius: AppRadius.controlBorder,
          border: Border.all(color: tokens.hairlineBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: tokens.textSecondary),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label: ',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    TextSpan(
                      text: displayValue,
                      style: AppTextStyles.monoSmall.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Icon(
              LucideIcons.copy,
              size: 14,
              color: tokens.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  // --- Network Security & IP Lock Panel ---

  Widget _buildSecurityHardeningCard(
    PgDesignTokens tokens,
    PlateGridState appState,
    LanUiState lanUi,
    PgBreakpoint breakpoint, {
    required double innerWidth,
  }) {
    final config = appState.config;
    final ctrl = ref.read(lanControllerProvider.notifier);
    final isPhone = breakpoint == PgBreakpoint.phone;
    final subnetLabel = PgValidators.isPrivateLanIpv4(appState.lanStatus.hostIp)
        ? '${appState.lanStatus.hostIp.split('.').take(3).join('.')}.0/24'
        : 'Loopback / Local LAN';

    return PgCard(
      padding: EdgeInsets.all(isPhone ? AppSpacing.lg : AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.shieldCheck,
                size: 20,
                color: tokens.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Network Security & IP Lock',
                  style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              PgBadge(
                label: subnetLabel,
                tone: PgBadgeTone.success,
                monospace: true,
              ),
              PgBadge(
                label: 'QR Key v${config.qrKeyVersion}',
                tone: PgBadgeTone.brand,
                monospace: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Protects local APIs, WebSockets, and table QR URLs from IP leaks, DNS rebinding, session hijacking, and off-subnet access.',
            style: AppTextStyles.caption.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(color: tokens.hairlineBorder),
          _buildSecurityToggleRow(
            tokens,
            title: 'Private-LAN & Same-Subnet IP Lock',
            subtitle:
                'Restrict HTTP & WebSocket access to RFC1918 private LAN on $subnetLabel (ignores spoofed X-Forwarded-For).',
            value: config.enableSubnetLock,
            onChanged: (v) => ctrl.updateSecuritySettings(enableSubnetLock: v),
          ),
          Divider(color: tokens.hairlineBorder),
          _buildSecurityToggleRow(
            tokens,
            title: 'HMAC-Signed Table QR URLs',
            subtitle:
                'Require server-signed ?sig= tokens on /order/<tableId> and public APIs to block table enumeration & spoofing.',
            value: config.requireSignedQrUrls,
            onChanged: (v) =>
                ctrl.updateSecuritySettings(requireSignedQrUrls: v),
          ),
          Divider(color: tokens.hairlineBorder),
          _buildSecurityToggleRow(
            tokens,
            title: 'Bind Customer Sessions to Client IP & Device',
            subtitle:
                'Lock customer self-order tokens to the originating Wi-Fi IP/device and rotate tokens upon waiter verification.',
            value: config.bindSessionToClientIp,
            onChanged: (v) =>
                ctrl.updateSecuritySettings(bindSessionToClientIp: v),
          ),
          Divider(color: tokens.hairlineBorder),
          _buildSecurityToggleRow(
            tokens,
            title: 'Mask Raw Host IP in Non-Admin & Public Views',
            subtitle:
                'Hide raw 192.168.x.x IP in waiter/kitchen headers and printed QR table tents.',
            value: config.maskHostIpInUi,
            onChanged: (v) => ctrl.updateSecuritySettings(maskHostIpInUi: v),
          ),
          Divider(color: tokens.hairlineBorder),
          const SizedBox(height: AppSpacing.md),
          // Host Alias + Key Rotation + Revoke All Staff Tokens
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: isPhone ? double.infinity : 280,
                child: TextField(
                  controller: _hostAliasCtrl,
                  style: AppTextStyles.mono.copyWith(color: tokens.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Local Host Alias (optional .local)',
                    hintText: 'plategrid.local',
                    prefixIcon: Icon(LucideIcons.globe, size: 18),
                  ),
                ),
              ),
              PgButton(
                label: 'Save Alias',
                icon: LucideIcons.check,
                variant: PgButtonVariant.secondary,
                onPressed: _saveHostAlias,
              ),
              PgButton(
                label: 'Rotate QR Key',
                icon: LucideIcons.keyRound,
                variant: PgButtonVariant.outline,
                isLoading: lanUi.isBusy,
                onPressed: () => _confirmRotateQrKey(config.qrKeyVersion),
              ),
              PgButton(
                label: 'Revoke All Staff Tokens',
                icon: LucideIcons.shieldOff,
                variant: PgButtonVariant.danger,
                onPressed: _confirmRevokeAllTokens,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Divider(color: tokens.hairlineBorder),
          const SizedBox(height: AppSpacing.md),
          // Active Staff Auth Sessions + Banned IPs
          if (innerWidth >= 900)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _buildStaffSessionsSubPanel(tokens, lanUi, isPhone),
                ),
                const SizedBox(width: AppSpacing.xl),
                Expanded(
                  child: _buildBannedIpsSubPanel(tokens, config, isPhone),
                ),
              ],
            )
          else ...[
            _buildStaffSessionsSubPanel(tokens, lanUi, isPhone),
            const SizedBox(height: AppSpacing.lg),
            _buildBannedIpsSubPanel(tokens, config, isPhone),
          ],
        ],
      ),
    );
  }

  Widget _buildSecurityToggleRow(
    PgDesignTokens tokens, {
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          SizedBox(
            height: AppSpacing.minTouchTarget,
            child: Center(
              child: PgAsyncSwitch(
                value: value,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffSessionsSubPanel(
    PgDesignTokens tokens,
    LanUiState lanUi,
    bool isPhone,
  ) {
    final sessions = lanUi.activeStaffSessions;
    final ctrl = ref.read(lanControllerProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Active Staff LAN Tokens',
                style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
              ),
            ),
            PgBadge(
              label: '${sessions.length}',
              tone: sessions.isNotEmpty
                  ? PgBadgeTone.success
                  : PgBadgeTone.neutral,
              monospace: true,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (sessions.isEmpty)
          Text(
            'No remote staff Bearer tokens currently active.',
            style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
          )
        else
          Column(
            children: [
              for (final s in sessions)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: tokens.surfaceLow,
                      borderRadius: AppRadius.controlBorder,
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.displayName} (${s.role.toUpperCase()})',
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${s.ip} · Issued ${PgFormatters.time24(s.issuedAt)}',
                              style: AppTextStyles.monoSmall.copyWith(
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                        PgButton(
                          label: 'Revoke',
                          icon: LucideIcons.logOut,
                          variant: PgButtonVariant.outline,
                          compact: true,
                          onPressed: () => ctrl.revokeStaffSession(s.jti),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildBannedIpsSubPanel(
    PgDesignTokens tokens,
    RestaurantConfig config,
    bool isPhone,
  ) {
    final banned = config.bannedIps;
    final ctrl = ref.read(lanControllerProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Blocked Network IPs',
                style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
              ),
            ),
            PgBadge(
              label: '${banned.length}',
              tone: banned.isNotEmpty
                  ? PgBadgeTone.danger
                  : PgBadgeTone.neutral,
              monospace: true,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: isPhone ? double.infinity : 200,
              child: TextField(
                controller: _banIpCtrl,
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textPrimary,
                ),
                decoration: const InputDecoration(
                  labelText: 'IPv4 to Block',
                  hintText: '192.168.1.99',
                ),
              ),
            ),
            PgButton(
              label: 'Ban IP',
              icon: LucideIcons.ban,
              variant: PgButtonVariant.danger,
              onPressed: () => _confirmBanIp(_banIpCtrl.text),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (banned.isEmpty)
          Text(
            'No IPs blocked. Misbehaving LAN devices can be banned immediately.',
            style: AppTextStyles.caption.copyWith(color: tokens.textMuted),
          )
        else
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final ip in banned)
                Container(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  padding: const EdgeInsets.only(
                    left: AppSpacing.md,
                    right: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.danger.withValues(alpha: 0.14),
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(
                      color: tokens.danger.withValues(alpha: 0.42),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ip,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(
                        width: AppSpacing.minTouchTarget,
                        height: AppSpacing.minTouchTarget,
                        child: PgAsyncIconButton(
                          tooltip: 'Unban $ip',
                          showSuccessFeedback: false,
                          onPressed: () => ctrl.unbanIp(ip),
                          icon: Icon(
                            LucideIcons.x,
                            size: 16,
                            color: tokens.danger,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  // --- Connected Devices & Active Sessions ---

  Widget _buildConnectedDevicesCard(
    BuildContext context,
    PgDesignTokens tokens,
    PlateGridState appState,
    PgBreakpoint breakpoint,
  ) {
    final reducedMotion = PgMotion.reduced(context);
    final devices = appState.connectedDevices;
    final user = appState.currentUser;
    final canDisconnect =
        user != null &&
        (user.role == UserRole.admin ||
            user.permissions.canManageLanAndBackups);
    final isPhone = breakpoint == PgBreakpoint.phone;

    return PgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.monitorSmartphone,
                size: 18,
                color: tokens.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Live Connected Devices',
                  style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                ),
              ),
              PgBadge(
                label: '${devices.length}',
                tone: devices.isNotEmpty
                    ? PgBadgeTone.success
                    : PgBadgeTone.neutral,
                monospace: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (devices.isEmpty)
            const PgEmptyState(
              icon: LucideIcons.wifiOff,
              title: 'No terminals connected yet',
              message:
                  'Start the LAN Host Server and scan the Staff Connect QR from a waiter phone or KDS tablet.',
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: devices.length,
              separatorBuilder: (_, _) => Divider(
                height: AppSpacing.lg,
                color: tokens.hairlineBorder,
              ),
              itemBuilder: (context, index) {
                final d = devices[index];
                final actions = (!d.isHost && canDisconnect)
                    ? Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          PgButton(
                            label: 'Disconnect',
                            icon: LucideIcons.logOut,
                            variant: PgButtonVariant.outline,
                            compact: true,
                            onPressed: () => _confirmDisconnectDevice(d),
                          ),
                          if (!PgValidators.isLoopbackIp(d.ip))
                            PgButton(
                              label: 'Ban IP',
                              icon: LucideIcons.ban,
                              variant: PgButtonVariant.danger,
                              compact: true,
                              onPressed: () =>
                                  _confirmBanIp(d.ip, deviceName: d.name),
                            ),
                        ],
                      )
                    : null;

                final infoRow = Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: tokens.lanOnlineColor,
                        shape: BoxShape.circle,
                        boxShadow: tokens.subtleGlow(
                          tokens.lanOnlineColor,
                          intensity: 0.7,
                          reducedMotion: reducedMotion,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                d.name,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              PgBadge(
                                label: d.isHost
                                    ? 'HOST'
                                    : d.role.toUpperCase(),
                                tone: d.isHost
                                    ? PgBadgeTone.brand
                                    : PgBadgeTone.neutral,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${d.ip} · Last seen ${PgFormatters.time24(d.lastHeartbeat)}',
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textMuted,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (!isPhone && actions != null) ...[
                      const SizedBox(width: AppSpacing.sm),
                      actions,
                    ],
                  ],
                );

                if (isPhone && actions != null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      infoRow,
                      const SizedBox(height: AppSpacing.sm),
                      Padding(
                        padding: const EdgeInsets.only(left: 22),
                        child: actions,
                      ),
                    ],
                  );
                }
                return infoRow;
              },
            ),
        ],
      ),
    );
  }

  Widget _buildActiveSessionsCard(
    PgDesignTokens tokens,
    List<TableSession> openSessions,
  ) {
    return PgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.qrCode,
                size: 18,
                color: tokens.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Active Table Sessions',
                  style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
                ),
              ),
              PgBadge(
                label: '${openSessions.length}',
                tone: openSessions.isNotEmpty
                    ? PgBadgeTone.warning
                    : PgBadgeTone.neutral,
                monospace: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (openSessions.isEmpty)
            const PgEmptyState(
              icon: LucideIcons.clipboardCheck,
              title: 'No open table sessions',
              message:
                  'Customer QR draft carts and waiter-verified dining sessions will appear here live.',
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: openSessions.length,
              separatorBuilder: (_, _) => Divider(
                height: AppSpacing.lg,
                color: tokens.hairlineBorder,
              ),
              itemBuilder: (context, index) {
                final s = openSessions[index];
                final (tone, label) = switch (s.status) {
                  SessionStatus.draftQr => (PgBadgeTone.warning, 'Draft QR'),
                  SessionStatus.waiterVerified => (
                    PgBadgeTone.success,
                    'Verified',
                  ),
                  SessionStatus.billing => (PgBadgeTone.brand, 'Billing'),
                  SessionStatus.closed => (PgBadgeTone.neutral, 'Closed'),
                };
                return Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: tokens.surfaceLow,
                        borderRadius: AppRadius.controlBorder,
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        s.tableCode,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.sessionId,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.kotIds.length} KOT(s) · ${PgFormatters.time(s.createdAt)}',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textMuted,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    PgBadge(label: label, tone: tone, showDot: true),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  // --- JSON Backup & Restore Panel ---

  Widget _buildBackupPanel(
    PgDesignTokens tokens,
    PlateGridState appState,
    LanUiState lanUi,
    PgBreakpoint breakpoint,
  ) {
    final currentInterval = appState.config.autoBackupIntervalMinutes;
    final ctrl = ref.read(lanControllerProvider.notifier);
    final isPhone = breakpoint == PgBreakpoint.phone;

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
            'All 9 collections stored atomically with SHA-256 checksums, optional HMAC passphrase protection, 25 MB safety cap, and 14 rolling snapshots.',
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
                isLoading: lanUi.isBusy,
                onPressed: ctrl.backupNow,
              ),
              PgButton(
                label: 'Export .json',
                icon: LucideIcons.download,
                variant: PgButtonVariant.secondary,
                onPressed: lanUi.isBusy ? null : _startExportFlow,
              ),
              PgButton(
                label: 'Restore from .json',
                icon: LucideIcons.upload,
                variant: PgButtonVariant.outline,
                onPressed: lanUi.isBusy ? null : _startRestoreFlow,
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
                    label: '${lanUi.snapshots.length} / 14',
                    monospace: true,
                  ),
                ],
              ),
              PgAsyncInkWell(
                onTap: ctrl.refreshSnapshots,
                borderRadius: AppRadius.controlBorder,
                showProgressBar: false,
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.minTouchTarget,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  alignment: Alignment.center,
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
          if (lanUi.snapshots.isEmpty)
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
              itemCount: lanUi.snapshots.length,
              separatorBuilder: (_, _) => Divider(
                height: AppSpacing.md,
                color: tokens.hairlineBorder,
              ),
              itemBuilder: (context, index) {
                final snap = lanUi.snapshots[index];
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
                                '${LanNetworkUtils.formatBytes(snap.sizeBytes)} · $totalRecords records · sha256:$checksumShort',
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
                    SizedBox(
                      width: AppSpacing.minTouchTarget,
                      height: AppSpacing.minTouchTarget,
                      child: PgAsyncIconButton(
                        tooltip: 'Share snapshot',
                        showSuccessFeedback: false,
                        onPressed: () => ctrl.shareBackupSnapshot(snap),
                        icon: Icon(
                          LucideIcons.share2,
                          size: 18,
                          color: tokens.textSecondary,
                        ),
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

/// Optional passphrase prompt for HMAC-signing exported `.json` backup bundles.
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
          Icon(
            LucideIcons.shieldCheck,
            color: tokens.primary,
            size: 20,
          ),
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
              'Optionally set an integrity passphrase (HMAC-SHA256) so restoring this backup requires the same passphrase. Leave blank to sign with the local server key.',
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

/// Modal preview comparing current live DB counts vs selected backup bundle.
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
                        'An automatic pre-restore safety snapshot will be saved first. All connected LAN devices will receive a FULL_RELOAD sync.',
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

/// Modal QR scanner for connecting staff terminals to a Host Hub.
class HostQrScannerDialog extends StatefulWidget {
  const HostQrScannerDialog({super.key});

  @override
  State<HostQrScannerDialog> createState() => _HostQrScannerDialogState();
}

class _HostQrScannerDialogState extends State<HostQrScannerDialog> {
  final MobileScannerController _scannerController = MobileScannerController();
  final TextEditingController _pasteCtrl = TextEditingController();
  bool _handled = false;

  @override
  void dispose() {
    _scannerController.dispose();
    _pasteCtrl.dispose();
    super.dispose();
  }

  void _acceptPayload(String value) {
    if (_handled || value.trim().isEmpty) return;
    _handled = true;
    Navigator.of(context).pop(value.trim());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return AlertDialog(
      backgroundColor: tokens.surfaceHigh,
      title: Text(
        'Scan Host Connect QR',
        style: AppTextStyles.h2.copyWith(color: tokens.textPrimary),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: AppRadius.controlBorder,
              child: SizedBox(
                height: 240,
                child: MobileScanner(
                  controller: _scannerController,
                  onDetect: (BarcodeCapture capture) {
                    for (final code in capture.barcodes) {
                      final raw = code.rawValue;
                      if (raw != null && raw.isNotEmpty) {
                        _acceptPayload(raw);
                        return;
                      }
                    }
                  },
                  errorBuilder: (context, error) {
                    return Container(
                      color: tokens.surfaceDefault,
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.cameraOff,
                            size: 32,
                            color: tokens.textSecondary,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            'Camera scanner unavailable on this device.',
                            textAlign: TextAlign.center,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Enter a private LAN IP or paste the PlateGrid QR payload below.',
                            textAlign: TextAlign.center,
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _pasteCtrl,
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textPrimary,
              ),
              decoration: const InputDecoration(
                labelText: 'Or paste Private LAN URL / QR JSON',
                hintText: 'http://192.168.1.10:8080',
              ),
              onSubmitted: _acceptPayload,
            ),
          ],
        ),
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(),
        ),
        PgButton(
          label: 'Use Address',
          onPressed: () => _acceptPayload(_pasteCtrl.text),
        ),
      ],
    );
  }
}
