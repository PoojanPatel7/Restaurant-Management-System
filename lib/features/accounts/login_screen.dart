import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../lan_server/lan_server.dart';

enum _AuthMode { pin, password }

/// Dual-mode staff sign-in screen for PlateGrid Local.
///
/// Supports:
/// - **Quick Staff PIN Mode** (selected staff chip OR PIN-only quick match)
///   with tactile keypad (`>=56x56dp` buttons) and physical keyboard input.
/// - **Username & Password Mode** with validated credentials form.
///
/// Automatically authenticates against the embedded local store in Host/Offline
/// mode, or forwards auth to the Host REST server via [lanClientServiceProvider]
/// when running in LAN Client mode.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.onLoginSuccess,
    this.onOpenLanSettings,
  });

  /// Optional callback invoked after sign-in succeeds.
  /// Defaults to `context.go(defaultRouteForRole(user.role))`.
  final ValueChanged<UserAccount>? onLoginSuccess;

  /// Optional callback when tapping the live LAN Status Pill.
  /// When null, displays a compact read-only LAN status modal.
  final VoidCallback? onOpenLanSettings;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  static const int _maxPinLength = 6;

  final GlobalKey<FormState> _passwordFormKey = GlobalKey<FormState>();
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final FocusNode _pinFocusNode = FocusNode(debugLabel: 'login_pin_keypad');
  late final AnimationController _errorShakeCtrl;

  _AuthMode _authMode = _AuthMode.pin;
  String? _selectedAccountId;
  String _pin = '';
  bool _obscurePassword = true;
  bool _isBusy = false;
  bool _isUnlockSuccess = false;
  String? _errorMessage;
  Timer? _lockoutTicker;

  @override
  void initState() {
    super.initState();
    _errorShakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
  }

  @override
  void dispose() {
    _lockoutTicker?.cancel();
    _errorShakeCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  void _triggerErrorShake() {
    HapticFeedback.heavyImpact();
    if (!mounted || PgMotion.reduced(context)) return;
    _errorShakeCtrl.forward(from: 0.0);
  }

  Future<void> _completeSignInWithFeedback(UserAccount user) async {
    if (!PgMotion.reduced(context) && !PgMotion.isTestEnvironment) {
      setState(() {
        _isBusy = false;
        _isUnlockSuccess = true;
      });
      HapticFeedback.mediumImpact();
      await Future<void>.delayed(const Duration(milliseconds: 180));
      if (!mounted) return;
    } else {
      setState(() => _isBusy = false);
    }
    _finishLogin(user);
  }

  void _syncLockoutTicker(DateTime? lockoutUntil) {
    final now = DateTime.now().toUtc();
    final active = lockoutUntil != null && lockoutUntil.isAfter(now);
    if (active && _lockoutTicker == null) {
      _lockoutTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) {
          _lockoutTicker?.cancel();
          _lockoutTicker = null;
          return;
        }
        final until = ref.read(authLockoutUntilProvider);
        if (until == null || !until.isAfter(DateTime.now().toUtc())) {
          _lockoutTicker?.cancel();
          _lockoutTicker = null;
          ref.read(appDataProvider.notifier).clearAuthLockout();
        }
        setState(() {});
      });
    } else if (!active && _lockoutTicker != null) {
      _lockoutTicker?.cancel();
      _lockoutTicker = null;
    }
  }

  Duration? _remainingLockout(DateTime? lockoutUntil) {
    if (lockoutUntil == null) return null;
    final rem = lockoutUntil.difference(DateTime.now().toUtc());
    return rem > Duration.zero ? rem : null;
  }

  void _switchMode(_AuthMode mode) {
    if (_authMode == mode) return;
    setState(() {
      _authMode = mode;
      _errorMessage = null;
    });
    if (mode == _AuthMode.pin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pinFocusNode.requestFocus();
      });
    }
  }

  void _selectAccount(UserAccount? account) {
    setState(() {
      _selectedAccountId = account?.id;
      _pin = '';
      _errorMessage = null;
    });
    _pinFocusNode.requestFocus();
  }

  void _appendDigit(String digit) {
    final locked = _remainingLockout(ref.read(authLockoutUntilProvider)) != null;
    if (_isBusy || locked || _pin.length >= _maxPinLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _errorMessage = null;
    });
  }

  void _backspace() {
    final locked = _remainingLockout(ref.read(authLockoutUntilProvider)) != null;
    if (_isBusy || locked || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _errorMessage = null;
    });
  }

  void _clearPin() {
    final locked = _remainingLockout(ref.read(authLockoutUntilProvider)) != null;
    if (_isBusy || locked || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin = '';
      _errorMessage = null;
    });
  }

  KeyEventResult _handlePinKeyEvent(FocusNode node, KeyEvent event) {
    if (_authMode != _AuthMode.pin || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _submitPin();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _clearPin();
      return KeyEventResult.handled;
    }
    final char = event.character;
    if (char != null && char.length == 1 && RegExp(r'^\d$').hasMatch(char)) {
      _appendDigit(char);
      return KeyEventResult.handled;
    }
    final digit = _digitFromLogicalKey(key);
    if (digit != null) {
      _appendDigit(digit);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String? _digitFromLogicalKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      return '0';
    }
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
      return '1';
    }
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) {
      return '2';
    }
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) {
      return '3';
    }
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) {
      return '4';
    }
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) {
      return '5';
    }
    if (key == LogicalKeyboardKey.digit6 || key == LogicalKeyboardKey.numpad6) {
      return '6';
    }
    if (key == LogicalKeyboardKey.digit7 || key == LogicalKeyboardKey.numpad7) {
      return '7';
    }
    if (key == LogicalKeyboardKey.digit8 || key == LogicalKeyboardKey.numpad8) {
      return '8';
    }
    if (key == LogicalKeyboardKey.digit9 || key == LogicalKeyboardKey.numpad9) {
      return '9';
    }
    return null;
  }

  Future<void> _submitPin() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) {
      setState(() {
        _pin = '';
        _errorMessage =
            'Too many failed attempts. Try again in ${lockout.inSeconds.clamp(1, 3600)}s.';
      });
      return;
    }
    final validationError = PgValidators.pin(_pin);
    if (validationError != null) {
      setState(() => _errorMessage = validationError);
      return;
    }

    final accounts = ref.read(accountsProvider);
    final selected = _selectedAccountId == null
        ? null
        : accounts.where((a) => a.id == _selectedAccountId).firstOrNull;
    final lanStatus = ref.read(lanStatusProvider);

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    UserAccount? authed;
    String? authToken;
    String? clientNetworkError;
    if (lanStatus.mode == AppMode.client) {
      if (!lanStatus.isOnline) {
        if (!mounted) return;
        setState(() {
          _isBusy = false;
          _errorMessage =
              'Disconnected from LAN Host. Reconnect on the local network to sign in.';
        });
        return;
      }
      final result = await ref
          .read(lanClientServiceProvider)
          .authenticatePinDetailed(username: selected?.username, pin: _pin);
      if (result.isRateLimited) {
        final retrySecs = (result.retryAfterSeconds ?? 60).clamp(1, 3600);
        ref
            .read(appDataProvider.notifier)
            .applyExternalAuthLockout(Duration(seconds: retrySecs));
      } else if (result.isSuccess) {
        authed = result.user;
        authToken = result.token;
      } else if (result.statusCode == 0) {
        clientNetworkError =
            'Unable to reach LAN Host. Check local Wi-Fi connection.';
      }
    } else {
      final repo = ref.read(appDataProvider.notifier);
      // AppDataRepository logs LOGIN_PIN / LOGIN_QUICK_PIN / LOGIN_FAILED directly.
      authed = selected != null
          ? await repo.loginWithPin(username: selected.username, pin: _pin)
          : await repo.loginByPinOnly(_pin);
    }

    if (!mounted) return;

    if (authed == null || !authed.isActive) {
      if (authed != null && !authed.isActive) {
        ref.read(appDataProvider.notifier).setCurrentUser(null);
      }
      final nextLockout = _remainingLockout(ref.read(authLockoutUntilProvider));
      setState(() {
        _isBusy = false;
        _pin = '';
        _errorMessage = nextLockout != null
            ? 'Too many failed attempts. Try again in ${nextLockout.inSeconds.clamp(1, 3600)}s.'
            : (clientNetworkError ??
                  'Invalid credentials or account unavailable.');
      });
      _triggerErrorShake();
      _pinFocusNode.requestFocus();
      return;
    }

    if (authToken != null && authToken.isNotEmpty) {
      ref
          .read(appDataProvider.notifier)
          .setCurrentUser(authed, authToken: authToken);
    }

    await _completeSignInWithFeedback(authed);
  }

  Future<void> _submitPassword() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) {
      setState(() {
        _errorMessage =
            'Too many failed attempts. Try again in ${lockout.inSeconds.clamp(1, 3600)}s.';
      });
      return;
    }
    if (!(_passwordFormKey.currentState?.validate() ?? false)) return;

    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;
    final lanStatus = ref.read(lanStatusProvider);

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    UserAccount? authed;
    String? authToken;
    String? clientNetworkError;
    if (lanStatus.mode == AppMode.client) {
      if (!lanStatus.isOnline) {
        if (!mounted) return;
        setState(() {
          _isBusy = false;
          _errorMessage =
              'Disconnected from LAN Host. Reconnect on the local network to sign in.';
        });
        return;
      }
      final result = await ref
          .read(lanClientServiceProvider)
          .authenticatePasswordDetailed(username: username, password: password);
      if (result.isRateLimited) {
        final retrySecs = (result.retryAfterSeconds ?? 60).clamp(1, 3600);
        ref
            .read(appDataProvider.notifier)
            .applyExternalAuthLockout(Duration(seconds: retrySecs));
      } else if (result.isSuccess) {
        authed = result.user;
        authToken = result.token;
      } else if (result.statusCode == 0) {
        clientNetworkError =
            'Unable to reach LAN Host. Check local Wi-Fi connection.';
      }
    } else {
      // AppDataRepository logs LOGIN_PASSWORD / LOGIN_FAILED directly.
      authed = await ref
          .read(appDataProvider.notifier)
          .loginWithPassword(username: username, password: password);
    }

    if (!mounted) return;

    if (authed == null || !authed.isActive) {
      if (authed != null && !authed.isActive) {
        ref.read(appDataProvider.notifier).setCurrentUser(null);
      }
      final nextLockout = _remainingLockout(ref.read(authLockoutUntilProvider));
      setState(() {
        _isBusy = false;
        _errorMessage = nextLockout != null
            ? 'Too many failed attempts. Try again in ${nextLockout.inSeconds.clamp(1, 3600)}s.'
            : (clientNetworkError ??
                  'Invalid credentials or account unavailable.');
      });
      _triggerErrorShake();
      return;
    }

    if (authToken != null && authToken.isNotEmpty) {
      ref
          .read(appDataProvider.notifier)
          .setCurrentUser(authed, authToken: authToken);
    }

    await _completeSignInWithFeedback(authed);
  }

  void _finishLogin(UserAccount user) {
    final callback = widget.onLoginSuccess;
    if (callback != null) {
      callback(user);
      return;
    }
    context.go(defaultRouteForUser(user));
  }

  Future<void> _openConnectHostDialog() async {
    final connected = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ConnectHostDialog(),
    );
    if (!mounted || connected != true) return;
    setState(() {
      _selectedAccountId = null;
      _pin = '';
      _errorMessage = null;
    });
    PgToast.success(
      context,
      'Connected to Counter Host. Select your staff profile or enter your PIN.',
      dedupeKey: 'lan_host_connected',
    );
    if (_authMode == _AuthMode.pin) {
      _pinFocusNode.requestFocus();
    }
  }

  Future<void> _disconnectClientHost() async {
    await ref.read(lanControllerProvider.notifier).disconnectClient();
    if (!mounted) return;
    setState(() {
      _selectedAccountId = null;
      _pin = '';
      _errorMessage = null;
    });
  }

  void _handleLanPillTap(LanStatus status) {
    if (widget.onOpenLanSettings != null) {
      widget.onOpenLanSettings!();
      return;
    }
    final tokens = context.pgTokens;
    final isRunningHost = status.mode == AppMode.host && status.isOnline;
    final isConnectedClient = status.mode == AppMode.client && status.isOnline;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              status.isOnline ? LucideIcons.wifi : LucideIcons.wifiOff,
              size: 20,
              color: status.isOnline ? tokens.neonCyan : tokens.amberWarn,
            ),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(child: Text('Local Network Status')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoRow(label: 'Mode', value: status.mode.label),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                label: 'State',
                value: status.isOnline ? 'Online' : 'Offline',
              ),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                label: 'Endpoint',
                value: status.mode == AppMode.offline
                    ? 'Local JSON only'
                    : status
                          .copyWith(
                            hostAlias:
                                ref.read(restaurantConfigProvider).hostAlias,
                            maskHostIp: true,
                          )
                          .displayEndpoint(isAdminOrManager: false),
                mono: true,
              ),
              if (!isRunningHost) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  isConnectedClient
                      ? 'Paired with the Counter PC over local Wi-Fi. Switch hosts or disconnect below.'
                      : 'Pairing a staff phone or tablet? Scan the Counter PC Connect QR or enter its local LAN IP.',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (isConnectedClient)
            PgButton(
              label: 'Disconnect',
              variant: PgButtonVariant.outline,
              onPressed: () {
                Navigator.of(ctx).pop();
                unawaited(_disconnectClientHost());
              },
            ),
          if (!isRunningHost)
            PgButton(
              key: const Key('lan_dialog_connect_host_btn'),
              label: isConnectedClient
                  ? 'Switch Host'
                  : 'Connect to Counter Host',
              icon: LucideIcons.qrCode,
              onPressed: () {
                Navigator.of(ctx).pop();
                unawaited(_openConnectHostDialog());
              },
            ),
          PgButton(
            label: 'Close',
            variant: PgButtonVariant.outline,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  List<UserAccount> _resolveDirectoryStaff(
    List<UserAccount> localActive,
    LanStatus lanStatus,
  ) {
    if (lanStatus.mode != AppMode.client) return localActive;
    final dir = ref.read(lanClientServiceProvider).loginStaffDirectory;
    if (dir.isEmpty) return localActive;
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return dir
        .map((m) {
          final role = UserRole.fromWire(m['role']?.toString());
          return UserAccount(
            id: (m['id'] ?? '').toString(),
            username: (m['username'] ?? '').toString(),
            displayName: (m['displayName'] ?? m['username'] ?? '').toString(),
            role: role,
            pinSalt: '',
            pinHash: '',
            passwordSalt: '',
            passwordHash: '',
            isActive: true,
            permissions: UserPermissions.defaultsForRole(role),
            createdAt: epoch,
            updatedAt: epoch,
          );
        })
        .where((a) => a.id.isNotEmpty && a.username.isNotEmpty)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(restaurantConfigProvider);
    final rawLanStatus = ref.watch(lanStatusProvider);
    final lanStatus = rawLanStatus.copyWith(
      hostAlias: config.hostAlias,
      maskHostIp: true,
    );
    final allAccounts = ref.watch(accountsProvider);
    final lockoutUntil = ref.watch(authLockoutUntilProvider);
    final localActive = allAccounts.where((a) => a.isActive).toList();
    final activeAccounts = _resolveDirectoryStaff(localActive, lanStatus);
    final lockoutRemaining = _remainingLockout(lockoutUntil);
    _syncLockoutTicker(lockoutUntil);

    final tokens = context.pgTokens;
    // Clear selection if the selected account was disabled or deleted remotely.
    if (_selectedAccountId != null &&
        !activeAccounts.any((a) => a.id == _selectedAccountId)) {
      _selectedAccountId = null;
    }

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: Stack(
                  children: [
                    Positioned(
                      top: -140,
                      left: -120,
                      width: 480,
                      height: 480,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              tokens.electricApricot.withValues(alpha: 0.06),
                              tokens.electricApricot.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: -160,
                      right: -140,
                      width: 520,
                      height: 520,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              tokens.neonCyan.withValues(alpha: 0.05),
                              tokens.neonCyan.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 780;
              if (isWide) {
                final panelWidth = constraints.maxWidth >= PgBreakpoints.wideDesktopMin
                    ? 460.0
                    : (constraints.maxWidth >= 1120 ? 420.0 : 330.0);
                return Row(
                  children: [
                    SizedBox(
                      width: panelWidth,
                      child: _BrandPanel(
                        config: config,
                        lanStatus: lanStatus,
                        activeStaffCount: activeAccounts.length,
                        onLanTap: () => _handleLanPillTap(lanStatus),
                      ),
                    ),
                    Expanded(
                      child: _AuthWorkspace(
                        maxWidth: 520,
                        child: _buildAuthCard(
                          activeAccounts,
                          lanStatus,
                          lockoutRemaining,
                          isCompact: false,
                        ),
                      ),
                    ),
                  ],
                );
              }

              final pagePad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
              return SafeArea(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _CompactMobileBrandHeader(
                        config: config,
                        lanStatus: lanStatus,
                        onLanTap: () => _handleLanPillTap(lanStatus),
                      ),
                      PgContentContainer(
                        maxWidth: 540,
                        padding: pagePad,
                        child: _buildAuthCard(
                          activeAccounts,
                          lanStatus,
                          lockoutRemaining,
                          isCompact: constraints.maxWidth < 400,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAuthCard(
    List<UserAccount> activeAccounts,
    LanStatus lanStatus,
    Duration? lockoutRemaining, {
    required bool isCompact,
  }) {
    final tokens = context.pgTokens;
    final isLockedOut = lockoutRemaining != null;
    return PgCard(
      padding: EdgeInsets.all(isCompact ? AppSpacing.lg : AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Staff Sign In',
                      style: AppTextStyles.h1.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      lanStatus.mode == AppMode.client
                          ? 'Authenticating securely via Local LAN Host.'
                          : 'Select your profile or enter credentials to open your station.',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          _ModeSwitcher(selected: _authMode, onSelect: _switchMode),
          if (isLockedOut) ...[
            const SizedBox(height: AppSpacing.lg),
            _LockoutBanner(
              secondsRemaining: lockoutRemaining.inSeconds.clamp(1, 3600),
            ),
          ] else if (_errorMessage != null) ...[
            const SizedBox(height: AppSpacing.lg),
            AnimatedBuilder(
              animation: _errorShakeCtrl,
              builder: (context, child) {
                final v = _errorShakeCtrl.value;
                final dx = v > 0 && v < 1
                    ? math.sin(v * math.pi * 6) * 6.0 * (1.0 - v)
                    : 0.0;
                return Transform.translate(
                  offset: Offset(dx, 0),
                  child: child,
                );
              },
              child: _ErrorBanner(message: _errorMessage!),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          if (_authMode == _AuthMode.pin)
            _buildPinSection(activeAccounts, isLockedOut: isLockedOut)
          else
            _buildPasswordSection(isLockedOut: isLockedOut),
          if (!(lanStatus.mode == AppMode.host && lanStatus.isOnline)) ...[
            const SizedBox(height: AppSpacing.lg),
            Divider(color: tokens.hairlineBorder),
            const SizedBox(height: AppSpacing.md),
            _buildCounterHostPairingSection(lanStatus),
          ],
        ],
      ),
    );
  }

  Widget _buildCounterHostPairingSection(LanStatus lanStatus) {
    final tokens = context.pgTokens;
    final isConnectedClient =
        lanStatus.mode == AppMode.client && lanStatus.isOnline;
    if (isConnectedClient) {
      final maskedEndpoint = lanStatus.displayEndpoint(isAdminOrManager: false);
      return Container(
        key: const Key('login_host_connected_banner'),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: tokens.neonCyan.withValues(alpha: 0.12),
          borderRadius: AppRadius.controlBorder,
          border: Border.all(
            color: tokens.neonCyan.withValues(alpha: 0.45),
          ),
        ),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.wifi,
                  size: 16,
                  color: tokens.neonCyan,
                ),
                const SizedBox(width: AppSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PgBadge(
                        label: 'Connected to Counter Host',
                        tone: PgBadgeTone.success,
                        showDot: true,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        maskedEndpoint,
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.neonCyan,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            TextButton.icon(
              key: const Key('login_switch_host_btn'),
              onPressed: _isBusy ? null : _openConnectHostDialog,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, AppSpacing.minTouchTarget),
                foregroundColor: tokens.neonCyan,
              ),
              icon: const Icon(LucideIcons.qrCode, size: 15),
              label: const Text('Switch Host'),
            ),
          ],
        ),
      );
    }

    return PgButton(
      key: const Key('login_connect_host_btn'),
      label: 'Connect to Counter Host (Scan QR / IP)',
      icon: LucideIcons.qrCode,
      variant: PgButtonVariant.outline,
      expand: true,
      onPressed: _isBusy ? null : _openConnectHostDialog,
    );
  }

  Widget _buildPinSection(
    List<UserAccount> activeAccounts, {
    required bool isLockedOut,
  }) {
    final tokens = context.pgTokens;
    final selected = _selectedAccountId == null
        ? null
        : activeAccounts.where((a) => a.id == _selectedAccountId).firstOrNull;

    return Focus(
      focusNode: _pinFocusNode,
      autofocus: _authMode == _AuthMode.pin,
      onKeyEvent: _handlePinKeyEvent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Active Staff',
                style: AppTextStyles.label.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              if (selected != null)
                TextButton(
                  onPressed: () => _selectAccount(null),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, AppSpacing.minTouchTarget),
                    foregroundColor: tokens.electricApricot,
                  ),
                  child: const Text('Use Quick PIN'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (activeAccounts.isEmpty)
            const PgBadge(
              label: 'No active staff accounts available',
              tone: PgBadgeTone.danger,
              icon: LucideIcons.userX,
            )
          else
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _QuickMatchChip(
                  isSelected: _selectedAccountId == null,
                  onTap: () => _selectAccount(null),
                ),
                for (final account in activeAccounts)
                  _StaffAvatarChip(
                    account: account,
                    isSelected: account.id == _selectedAccountId,
                    onTap: () => _selectAccount(
                      account.id == _selectedAccountId ? null : account,
                    ),
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.lg),
          _PinDisplayBox(
            pinLength: _pin.length,
            hasError: _errorMessage != null || isLockedOut,
            subtitle: selected != null
                ? 'Enter PIN for ${selected.displayName}'
                : 'Enter your 4–6 digit staff PIN',
          ),
          const SizedBox(height: AppSpacing.md),
          _PinKeypad(
            disabled: _isBusy || isLockedOut,
            onDigit: _appendDigit,
            onClear: _clearPin,
            onBackspace: _backspace,
          ),
          const SizedBox(height: AppSpacing.lg),
          PgButton(
            key: const Key('login_pin_submit_btn'),
            label: _isUnlockSuccess
                ? 'Signed In'
                : (selected != null
                      ? 'Sign In as ${selected.displayName.split(' ').first}'
                      : 'Sign In with PIN'),
            icon: LucideIcons.logIn,
            isLoading: _isBusy,
            isSuccess: _isUnlockSuccess,
            expand: true,
            onPressed: (_pin.isEmpty || isLockedOut) ? null : _submitPin,
          ),
        ],
      ),
    );
  }

  Widget _buildPasswordSection({required bool isLockedOut}) {
    final tokens = context.pgTokens;
    return Form(
      key: _passwordFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            key: const Key('login_username_field'),
            controller: _usernameCtrl,
            enabled: !isLockedOut,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            onChanged: (_) {
              if (_errorMessage != null) setState(() => _errorMessage = null);
            },
            style: AppTextStyles.body.copyWith(
              color: tokens.textPrimary,
            ),
            decoration: const InputDecoration(
              labelText: 'Username',
              hintText: 'e.g. staff.username',
              prefixIcon: Icon(LucideIcons.user, size: 18),
            ),
            validator: PgValidators.username,
          ),
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            key: const Key('login_password_field'),
            controller: _passwordCtrl,
            enabled: !isLockedOut,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              if (_errorMessage != null) setState(() => _errorMessage = null);
            },
            style: AppTextStyles.body.copyWith(
              color: tokens.textPrimary,
            ),
            decoration: InputDecoration(
              labelText: 'Password',
              hintText: 'Enter staff password',
              prefixIcon: const Icon(LucideIcons.lock, size: 18),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.minTouchTarget,
                  minHeight: AppSpacing.minTouchTarget,
                ),
                icon: Icon(
                  _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 18,
                ),
                onPressed: () {
                  setState(() => _obscurePassword = !_obscurePassword);
                },
              ),
            ),
            validator: (v) => PgValidators.required(v, label: 'Password'),
            onFieldSubmitted: (_) => isLockedOut ? null : _submitPassword(),
          ),
          const SizedBox(height: AppSpacing.xl),
          PgButton(
            key: const Key('login_password_submit_btn'),
            label: _isUnlockSuccess ? 'Signed In' : 'Sign In',
            icon: LucideIcons.logIn,
            isLoading: _isBusy,
            isSuccess: _isUnlockSuccess,
            expand: true,
            onPressed: isLockedOut ? null : _submitPassword,
          ),
        ],
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({
    required this.config,
    required this.lanStatus,
    required this.activeStaffCount,
    required this.onLanTap,
  });

  final RestaurantConfig config;
  final LanStatus lanStatus;
  final int activeStaffCount;
  final VoidCallback onLanTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(right: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = constraints.maxHeight < 640
                ? AppSpacing.xl
                : AppSpacing.xxl;
            return SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - pad * 2).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: tokens.electricApricot,
                                borderRadius: AppRadius.controlBorder,
                                boxShadow: tokens.glowShadow(
                                  tokens.electricApricot,
                                  intensity: 0.45,
                                  reducedMotion: PgMotion.reduced(context),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                LucideIcons.grid2x2,
                                color: AppColors.carbonInk,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'PlateGrid Local',
                                    style: AppTextStyles.h2.copyWith(
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'LOCAL WI-FI POS HUB',
                                    style: AppTextStyles.label.copyWith(
                                      color: tokens.electricApricot,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          config.name,
                          style: AppTextStyles.display.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        if (config.address.trim().isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            config.address,
                            style: AppTextStyles.body.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                        const _HighlightLine(
                          icon: LucideIcons.wifiOff,
                          text: '100% offline local-network operation · Zero cloud',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        const _HighlightLine(
                          icon: LucideIcons.shieldCheck,
                          text: 'Salted SHA-256 credentials & role-based access',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _HighlightLine(
                          icon: LucideIcons.users,
                          text:
                              '$activeStaffCount active staff profiles on this terminal',
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LanStatusPill(
                            status: lanStatus,
                            maskHostIp: true,
                            endpointOverride: lanStatus.mode == AppMode.offline
                                ? 'Local JSON only'
                                : lanStatus.displayEndpoint(
                                    isAdminOrManager: false,
                                  ),
                            onTap: onLanTap,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  lanStatus.mode == AppMode.offline
                                      ? 'Offline Standalone'
                                      : lanStatus.displayEndpoint(
                                          isAdminOrManager: false,
                                        ),
                                  style: AppTextStyles.monoSmall.copyWith(
                                    color: tokens.textSecondary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                PgFormatters.date(DateTime.now()),
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CompactMobileBrandHeader extends StatelessWidget {
  const _CompactMobileBrandHeader({
    required this.config,
    required this.lanStatus,
    required this.onLanTap,
  });

  final RestaurantConfig config;
  final LanStatus lanStatus;
  final VoidCallback onLanTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final pillColor = lanStatus.isOnline
        ? tokens.neonCyan
        : (lanStatus.mode == AppMode.offline
              ? tokens.amberWarn
              : tokens.dangerRed);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceLow,
        border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tokens.electricApricot,
                borderRadius: AppRadius.controlBorder,
              ),
              alignment: Alignment.center,
              child: const Icon(
                LucideIcons.grid2x2,
                color: AppColors.carbonInk,
                size: 20,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    config.name,
                    style: AppTextStyles.h3.copyWith(
                      color: tokens.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'PlateGrid Local',
                    style: AppTextStyles.caption.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            InkWell(
              onTap: onLanTap,
              borderRadius: AppRadius.pillBorder,
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AppSpacing.minTouchTarget,
                ),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                alignment: Alignment.center,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm + 2,
                    vertical: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceDefault,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(color: pillColor.withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: pillColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs + 2),
                      Text(
                        lanStatus.isOnline ? 'LAN' : 'OFF',
                        style: AppTextStyles.monoSmall.copyWith(
                          color: tokens.textPrimary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightLine extends StatelessWidget {
  const _HighlightLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: tokens.surfaceDefault,
            borderRadius: AppRadius.controlBorder,
            border: Border.all(color: tokens.hairlineBorder),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: tokens.electricApricot),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.body.copyWith(
              color: tokens.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _AuthWorkspace extends StatelessWidget {
  const _AuthWorkspace({required this.maxWidth, required this.child});

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      ),
    );
  }
}

class _ModeSwitcher extends StatelessWidget {
  const _ModeSwitcher({required this.selected, required this.onSelect});

  final _AuthMode selected;
  final ValueChanged<_AuthMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeTab(
              key: const Key('login_tab_pin'),
              label: 'Quick PIN',
              icon: LucideIcons.keyRound,
              active: selected == _AuthMode.pin,
              onTap: () => onSelect(_AuthMode.pin),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: _ModeTab(
              key: const Key('login_tab_password'),
              label: 'Password',
              icon: LucideIcons.lock,
              active: selected == _AuthMode.password,
              onTap: () => onSelect(_AuthMode.password),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: active ? tokens.electricApricot : Colors.transparent,
      borderRadius: AppRadius.controlBorder,
      child: InkWell(
        borderRadius: AppRadius.controlBorder,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? AppColors.carbonInk : tokens.textSecondary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: active ? AppColors.carbonInk : tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickMatchChip extends StatelessWidget {
  const _QuickMatchChip({required this.isSelected, required this.onTap});

  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: isSelected ? tokens.electricApricot : tokens.surfaceDefault,
      borderRadius: AppRadius.pillBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: isSelected
                  ? tokens.electricApricot
                  : tokens.hairlineBorder,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.hash,
                size: 14,
                color: isSelected ? AppColors.carbonInk : tokens.textMuted,
              ),
              const SizedBox(width: AppSpacing.xs + 2),
              Text(
                'Any Staff PIN',
                style: AppTextStyles.caption.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isSelected
                      ? AppColors.carbonInk
                      : tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaffAvatarChip extends StatelessWidget {
  const _StaffAvatarChip({
    required this.account,
    required this.isSelected,
    required this.onTap,
  });

  final UserAccount account;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final roleColor = staffRoleColor(account.role, tokens);
    final roleInk = staffRoleInkColor(account.role);
    return PgPressable(
      passThroughPointers: true,
      borderRadius: AppRadius.pillBorder,
      pressedScale: 0.96,
      child: Material(
        color: Colors.transparent,
        borderRadius: AppRadius.pillBorder,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.pillBorder,
          child: AnimatedContainer(
            duration: PgMotion.duration(context, PgMotion.fast),
            curve: PgMotion.standardEasing,
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
              maxWidth: 260,
            ),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs + 2,
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: isSelected
                  ? tokens.electricApricot.withValues(alpha: 0.16)
                  : tokens.surfaceDefault,
              borderRadius: AppRadius.pillBorder,
              border: Border.all(
                color: isSelected
                    ? tokens.electricApricot
                    : tokens.hairlineBorder,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: roleColor,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    staffInitials(account.displayName),
                    style: AppTextStyles.label.copyWith(
                      color: roleInk,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.displayName,
                        style: AppTextStyles.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: tokens.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        shortRoleLabel(account.role),
                        style: AppTextStyles.label.copyWith(
                          fontSize: 10,
                          color: roleColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PinDisplayBox extends StatelessWidget {
  const _PinDisplayBox({
    required this.pinLength,
    required this.hasError,
    required this.subtitle,
  });

  final int pinLength;
  final bool hasError;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final slotCount = pinLength > 4 ? pinLength : 4;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: AppRadius.controlBorder,
        border: Border.all(
          color: hasError ? tokens.dangerRed : tokens.hairlineBorder,
          width: hasError ? 1.5 : 1,
        ),
      ),
      child: Column(
        children: [
          Text(
            subtitle,
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(slotCount, (index) {
              final filled = index < pinLength;
              return AnimatedScale(
                scale: filled ? 1.12 : 1.0,
                duration: PgMotion.duration(context, PgMotion.instant),
                curve: PgMotion.emphasizedDecelerate,
                child: AnimatedContainer(
                  duration: PgMotion.duration(context, PgMotion.fast),
                  margin: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs + 2,
                  ),
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: filled
                        ? tokens.electricApricot
                        : tokens.surfaceHigh,
                    border: Border.all(
                      color: filled
                          ? tokens.electricApricot
                          : tokens.focusBorder,
                      width: 1.5,
                    ),
                    boxShadow: filled
                        ? tokens.glowShadow(
                            tokens.electricApricot,
                            intensity: 0.45,
                            reducedMotion: PgMotion.reduced(context),
                          )
                        : null,
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$pinLength digits entered',
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textMuted,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({
    required this.disabled,
    required this.onDigit,
    required this.onClear,
    required this.onBackspace,
  });

  final bool disabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final keyHeight = constraints.maxWidth < 320 ? 50.0 : 56.0;
        Widget keyButton(
          String label, {
          VoidCallback? onTap,
          Widget? child,
          bool isDanger = false,
        }) {
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: _PinKeyTile(
                keyName: label,
                height: keyHeight,
                disabled: disabled,
                isDanger: isDanger,
                onTap: onTap,
                label: label,
                child: child,
              ),
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                keyButton('1', onTap: () => onDigit('1')),
                keyButton('2', onTap: () => onDigit('2')),
                keyButton('3', onTap: () => onDigit('3')),
              ],
            ),
            Row(
              children: [
                keyButton('4', onTap: () => onDigit('4')),
                keyButton('5', onTap: () => onDigit('5')),
                keyButton('6', onTap: () => onDigit('6')),
              ],
            ),
            Row(
              children: [
                keyButton('7', onTap: () => onDigit('7')),
                keyButton('8', onTap: () => onDigit('8')),
                keyButton('9', onTap: () => onDigit('9')),
              ],
            ),
            Row(
              children: [
                keyButton(
                  'clear',
                  onTap: onClear,
                  isDanger: true,
                  child: const Text('C'),
                ),
                keyButton('0', onTap: () => onDigit('0')),
                keyButton(
                  'backspace',
                  onTap: onBackspace,
                  child: const Icon(LucideIcons.delete, size: 20),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _PinKeyTile extends StatefulWidget {
  const _PinKeyTile({
    required this.keyName,
    required this.height,
    required this.disabled,
    required this.isDanger,
    required this.onTap,
    required this.label,
    this.child,
  });

  final String keyName;
  final double height;
  final bool disabled;
  final bool isDanger;
  final VoidCallback? onTap;
  final String label;
  final Widget? child;

  @override
  State<_PinKeyTile> createState() => _PinKeyTileState();
}

class _PinKeyTileState extends State<_PinKeyTile> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final active = _pressed && !widget.disabled;
    final bg = active
        ? tokens.electricApricot
        : (_hovered && !widget.disabled
              ? tokens.surfaceHigh
              : tokens.surfaceDefault);
    final border = active
        ? tokens.electricApricot
        : (_hovered && !widget.disabled
              ? tokens.focusBorder
              : tokens.hairlineBorder);
    final fg = active
        ? AppColors.carbonInk
        : (widget.disabled
              ? tokens.textMuted
              : (widget.isDanger ? tokens.dangerRed : tokens.textPrimary));

    return MouseRegion(
      onEnter: widget.disabled ? null : (_) => setState(() => _hovered = true),
      onExit: widget.disabled ? null : (_) => setState(() => _hovered = false),
      child: PgPressable(
        enabled: !widget.disabled && widget.onTap != null,
        passThroughPointers: true,
        enableHoverTint: false,
        pressedScale: 0.94,
        borderRadius: AppRadius.controlBorder,
        child: Material(
          color: bg,
          borderRadius: AppRadius.controlBorder,
          child: InkWell(
            key: Key('pin_key_${widget.keyName}'),
            borderRadius: AppRadius.controlBorder,
            highlightColor: tokens.electricApricot,
            splashColor: tokens.electricApricot.withValues(alpha: 0.24),
            onHighlightChanged: (v) {
              if (_pressed != v && mounted) setState(() => _pressed = v);
            },
            onTap: widget.disabled ? null : widget.onTap,
            child: Container(
              height: widget.height,
              decoration: BoxDecoration(
                borderRadius: AppRadius.controlBorder,
                border: Border.all(color: border),
              ),
              alignment: Alignment.center,
              child: IconTheme(
                data: IconThemeData(
                  color: active ? AppColors.carbonInk : tokens.textSecondary,
                ),
                child: DefaultTextStyle(
                  style: AppTextStyles.monoMedium.copyWith(
                    fontSize: widget.child != null ? 18 : 20,
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                  child: widget.child ?? Text(widget.label),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectHostDialog extends ConsumerStatefulWidget {
  const _ConnectHostDialog();

  @override
  ConsumerState<_ConnectHostDialog> createState() => _ConnectHostDialogState();
}

class _ConnectHostDialogState extends ConsumerState<_ConnectHostDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _hostCtrl = TextEditingController();
  final TextEditingController _portCtrl = TextEditingController(text: '8080');
  bool _isConnecting = false;
  String? _error;

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanHostQr() async {
    if (_isConnecting) return;
    final payload = await showDialog<String>(
      context: context,
      builder: (_) => const HostQrScannerDialog(),
    );
    if (!mounted || payload == null || payload.trim().isEmpty) return;

    setState(() {
      _isConnecting = true;
      _error = null;
    });
    final ok = await ref
        .read(lanControllerProvider.notifier)
        .connectClientFromQr(payload.trim());
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _isConnecting = false;
      _error =
          ref.read(lanControllerProvider).errorMessage ??
          'Could not connect using that QR code. Verify both devices share the same Wi-Fi.';
    });
  }

  Future<void> _connectManual() async {
    if (_isConnecting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 8080;

    setState(() {
      _isConnecting = true;
      _error = null;
    });
    final ok = await ref
        .read(lanControllerProvider.notifier)
        .connectClient(host: host, port: port);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _isConnecting = false;
      _error =
          ref.read(lanControllerProvider).errorMessage ??
          'Unable to reach Counter Host. Verify local Wi-Fi, IP address, and port.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = screenWidth < 500 ? screenWidth - 24 : 460.0;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: screenWidth < 400 ? AppSpacing.md : AppSpacing.lg,
        vertical: AppSpacing.xl,
      ),
      backgroundColor: tokens.surfaceHigh,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      child: SizedBox(
        width: dialogWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xl,
                  vertical: AppSpacing.lg,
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
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: tokens.neonCyan,
                        borderRadius: AppRadius.controlBorder,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        LucideIcons.wifi,
                        size: 18,
                        color: AppColors.carbonInk,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Connect to Counter Host',
                            style: AppTextStyles.h2.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          Text(
                            'Pair this terminal over local Wi-Fi before sign-in',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      constraints: const BoxConstraints(
                        minWidth: AppSpacing.minTouchTarget,
                        minHeight: AppSpacing.minTouchTarget,
                      ),
                      onPressed: _isConnecting
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: Icon(
                        LucideIcons.x,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),

              // Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null) ...[
                          _ErrorBanner(message: _error!),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        PgButton(
                          key: const Key('connect_host_scan_qr_btn'),
                          label: 'Scan Host Connect QR',
                          icon: LucideIcons.scanLine,
                          isLoading: _isConnecting,
                          expand: true,
                          onPressed: _scanHostQr,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Ask an Admin or Manager to open LAN & Backups on the Counter PC and show the Staff Connect QR.',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Row(
                          children: [
                            Expanded(
                              child: Divider(color: tokens.hairlineBorder),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                              ),
                              child: Text(
                                'OR ENTER LOCAL LAN IP',
                                style: AppTextStyles.label.copyWith(
                                  color: tokens.textMuted,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Divider(color: tokens.hairlineBorder),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final hostField = TextFormField(
                              key: const Key('connect_host_ip_field'),
                              controller: _hostCtrl,
                              enabled: !_isConnecting,
                              autocorrect: false,
                              style: AppTextStyles.mono.copyWith(
                                color: tokens.textPrimary,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'LAN IP or .local Alias',
                                hintText: '192.168.1.10 or plategrid.local',
                                prefixIcon: Icon(LucideIcons.server, size: 17),
                              ),
                              validator: PgValidators.lanHost,
                            );
                            final portField = TextFormField(
                              key: const Key('connect_host_port_field'),
                              controller: _portCtrl,
                              enabled: !_isConnecting,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(5),
                              ],
                              style: AppTextStyles.mono.copyWith(
                                color: tokens.textPrimary,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Port',
                                hintText: '8080',
                              ),
                              validator: PgValidators.port,
                              onFieldSubmitted: (_) => _connectManual(),
                            );
                            if (constraints.maxWidth < 360) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  hostField,
                                  const SizedBox(height: AppSpacing.md),
                                  portField,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: hostField),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(flex: 2, child: portField),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Private LAN IPs (192.168.x.x, 10.x.x.x, 172.16–31.x.x), localhost, or *.local aliases only.',
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Footer
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xl,
                  vertical: AppSpacing.lg,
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
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  children: [
                    PgButton(
                      label: 'Cancel',
                      variant: PgButtonVariant.outline,
                      onPressed: _isConnecting
                          ? null
                          : () => Navigator.of(context).pop(false),
                    ),
                    PgButton(
                      key: const Key('connect_host_submit_btn'),
                      label: 'Connect',
                      variant: PgButtonVariant.secondary,
                      icon: LucideIcons.plugZap,
                      isLoading: _isConnecting,
                      onPressed: _connectManual,
                    ),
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

class _LockoutBanner extends StatelessWidget {
  const _LockoutBanner({required this.secondsRemaining});

  final int secondsRemaining;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      key: const Key('login_lockout_banner'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.amberWarn.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.amberWarn.withValues(alpha: 0.65)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.shieldAlert,
            size: 18,
            color: tokens.amberWarn,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sign-in temporarily locked',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.amberWarn,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Too many failed attempts. Please wait ${secondsRemaining}s before trying again.',
                  style: AppTextStyles.monoSmall.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: tokens.dangerRed.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(color: tokens.dangerRed.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.circleAlert,
            size: 18,
            color: tokens.dangerRed,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.caption.copyWith(
                color: tokens.dangerRed,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: tokens.textSecondary,
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Flexible(
          child: Text(
            value,
            style: (mono ? AppTextStyles.monoSmall : AppTextStyles.bodyMedium)
                .copyWith(color: tokens.textPrimary),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Shared role badge color helper adhering strictly to Theme 04 tokens.
Color staffRoleColor(UserRole role, [PgDesignTokens? tokens]) {
  final t = tokens ?? PgDesignTokens.dark;
  return switch (role) {
    UserRole.admin => t.electricApricot,
    UserRole.manager => t.neonCyan,
    UserRole.cashier => t.amberWarn,
    UserRole.waiter => t.textSecondary,
    UserRole.kitchen => t.cyberViolet,
  };
}

/// High-contrast foreground ink for badges/avatars using [staffRoleColor].
Color staffRoleInkColor(UserRole role) {
  return switch (role) {
    UserRole.kitchen => const Color(0xFFFFFFFF),
    _ => AppColors.carbonInk,
  };
}

/// Shared compact role badge tone helper.
PgBadgeTone staffRoleBadgeTone(UserRole role) {
  return switch (role) {
    UserRole.admin => PgBadgeTone.brand,
    UserRole.manager => PgBadgeTone.success,
    UserRole.cashier => PgBadgeTone.warning,
    UserRole.waiter => PgBadgeTone.neutral,
    UserRole.kitchen => PgBadgeTone.rush,
  };
}

/// Concise role label for compact chips.
String shortRoleLabel(UserRole role) {
  return switch (role) {
    UserRole.admin => 'Admin',
    UserRole.manager => 'Manager',
    UserRole.waiter => 'Waiter',
    UserRole.kitchen => 'Kitchen',
    UserRole.cashier => 'Cashier',
  };
}

/// Returns up to 2 uppercase initials from a display name.
String staffInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'PG';
  if (parts.length == 1) {
    return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
  }
  return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
}
