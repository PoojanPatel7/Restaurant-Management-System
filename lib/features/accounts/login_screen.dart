import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../cloud_sync/cloud_sync.dart';
import 'widgets/login_backdrop.dart';
import 'widgets/login_password_form.dart';
import 'widgets/login_pin_pad.dart';
import 'widgets/login_staff_selector.dart';
import 'widgets/login_terminal_panel.dart';

export 'widgets/login_staff_selector.dart'
    show
        shortRoleLabel,
        staffInitials,
        staffRoleBadgeTone,
        staffRoleColor,
        staffRoleInkColor;

enum _AuthMode { pin, password, owner }

/// Executive split-screen POS authentication & shift-change console.
///
/// Features role-filtered staff cards across every role (`Admin`, `Manager`,
/// `Waiter`, `Kitchen`, `Cashier`), a side-docked PIN pad with animated digit
/// entry, and full hardware keyboard + side numpad support (including NumLock-off
/// physical numpad digits and Numpad Enter).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.onLoginSuccess,
    this.onOpenCloudSettings,
    this.onOpenLanSettings,
  });

  /// Optional callback invoked after sign-in succeeds.
  /// Defaults to `context.go(defaultRouteForUser(user))`.
  final ValueChanged<UserAccount>? onLoginSuccess;

  /// Optional callback when tapping the Cloud Status / Settings control.
  final VoidCallback? onOpenCloudSettings;

  /// Deprecated alias retained for routing backwards compatibility.
  final VoidCallback? onOpenLanSettings;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  static const int _maxPinLength = 6;

  final GlobalKey<FormState> _passwordFormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _ownerFormKey = GlobalKey<FormState>();
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _ownerApiUrlCtrl = TextEditingController();
  final TextEditingController _ownerEmailCtrl = TextEditingController();
  final TextEditingController _ownerPasswordCtrl = TextEditingController();
  final FocusNode _pinFocusNode = FocusNode(debugLabel: 'login_pin_keypad');
  late final AnimationController _errorShakeCtrl;

  _AuthMode _authMode = _AuthMode.pin;
  String? _selectedAccountId;
  String _pin = '';
  bool _obscurePassword = true;
  bool _ownerObscurePassword = true;
  bool _isBusy = false;
  bool _isUnlockSuccess = false;
  bool _isPinFocused = true;
  String? _errorMessage;
  String? _activeHardwareKey;
  Timer? _hwFlashTimer;
  Timer? _lockoutTicker;

  @override
  void initState() {
    super.initState();
    _errorShakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _pinFocusNode.addListener(_handlePinFocusChanged);
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cloudStatus = ref.read(cloudStatusProvider);
      final config = ref.read(restaurantConfigProvider);
      if (_ownerApiUrlCtrl.text.isEmpty &&
          cloudStatus.cloudApiBaseUrl.trim().isNotEmpty) {
        _ownerApiUrlCtrl.text = cloudStatus.cloudApiBaseUrl.trim();
      } else if (_ownerApiUrlCtrl.text.isEmpty &&
          config.cloudApiBaseUrl.trim().isNotEmpty) {
        _ownerApiUrlCtrl.text = config.cloudApiBaseUrl.trim();
      } else if (_ownerApiUrlCtrl.text.isEmpty) {
        _ownerApiUrlCtrl.text = const String.fromEnvironment(
          'CLOUD_API_BASE_URL',
          defaultValue: 'https://api.plategrid.in',
        );
      }
      if (_ownerEmailCtrl.text.isEmpty &&
          (config.ownerEmail?.trim().isNotEmpty ?? false)) {
        _ownerEmailCtrl.text = config.ownerEmail!.trim();
      }
      final isTopRoute = ModalRoute.of(context)?.isCurrent ?? true;
      if (_authMode == _AuthMode.pin && isTopRoute && !_hasEditableFocus) {
        _pinFocusNode.requestFocus();
      }
      if (cloudStatus.isPaired) {
        unawaited(ref.read(cloudSyncServiceProvider).refreshLoginDirectory());
      }
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _pinFocusNode.removeListener(_handlePinFocusChanged);
    _hwFlashTimer?.cancel();
    _lockoutTicker?.cancel();
    _errorShakeCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _ownerApiUrlCtrl.dispose();
    _ownerEmailCtrl.dispose();
    _ownerPasswordCtrl.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  void _handlePinFocusChanged() {
    if (!mounted) return;
    setState(() => _isPinFocused = _pinFocusNode.hasFocus);
  }

  void _flashHardwareKey(String keyId) {
    if (!mounted || PgMotion.reduced(context) || PgMotion.isTestEnvironment) {
      return;
    }
    _hwFlashTimer?.cancel();
    setState(() => _activeHardwareKey = keyId);
    _hwFlashTimer = Timer(const Duration(milliseconds: 140), () {
      if (mounted) {
        setState(() => _activeHardwareKey = null);
      }
    });
  }

  void _triggerErrorShake() {
    HapticFeedback.heavyImpact();
    if (!mounted || PgMotion.reduced(context)) return;
    _errorShakeCtrl.forward(from: 0.0);
  }

  Future<void> _completeSignInWithFeedback(UserAccount user) async {
    PgToast.success(
      context,
      'Welcome back, ${user.displayName}',
      subtitle: '${shortRoleLabel(user.role)} • Terminal Unlocked',
      dedupeKey: 'auth_welcome_${user.id}',
    );
    if (!PgMotion.reduced(context) && !PgMotion.isTestEnvironment) {
      setState(() {
        _isBusy = false;
        _isUnlockSuccess = true;
      });
      HapticFeedback.mediumImpact();
      await Future<void>.delayed(const Duration(milliseconds: 160));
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

  void _selectAccountId(String? accountId) {
    setState(() {
      _selectedAccountId = accountId;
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

  bool get _hasEditableFocus {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final isTopRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (_authMode != _AuthMode.pin ||
        !isTopRoute ||
        _hasEditableFocus ||
        event is! KeyDownEvent) {
      return false;
    }

    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) {
      return false;
    }

    final key = event.logicalKey;
    final physical = event.physicalKey;

    if (key == LogicalKeyboardKey.numpadEnter ||
        physical == PhysicalKeyboardKey.numpadEnter) {
      _pinFocusNode.requestFocus();
      _submitPin();
      return true;
    }

    if (key == LogicalKeyboardKey.enter) {
      if (_pinFocusNode.hasFocus || _pin.isNotEmpty) {
        _submitPin();
        return true;
      }
      return false;
    }

    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      _pinFocusNode.requestFocus();
      _flashHardwareKey('backspace');
      _backspace();
      return true;
    }

    if (key == LogicalKeyboardKey.escape) {
      _pinFocusNode.requestFocus();
      _flashHardwareKey('clear');
      _clearPin();
      return true;
    }

    final digit = _extractDigitFromKeyEvent(event);
    if (digit != null) {
      _pinFocusNode.requestFocus();
      _flashHardwareKey(digit);
      _appendDigit(digit);
      return true;
    }

    return false;
  }

  String? _extractDigitFromKeyEvent(KeyEvent event) {
    final logicalDigit = _digitFromLogicalKey(event.logicalKey);
    if (logicalDigit != null) return logicalDigit;

    final char = event.character;
    if (char != null && char.length == 1 && RegExp(r'^\d$').hasMatch(char)) {
      return char;
    }

    return _digitFromPhysicalNumpadKey(event.physicalKey);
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

  /// Ensures side numpad keys work on Windows even if NumLock is toggled off.
  String? _digitFromPhysicalNumpadKey(PhysicalKeyboardKey key) {
    if (key == PhysicalKeyboardKey.numpad0) return '0';
    if (key == PhysicalKeyboardKey.numpad1) return '1';
    if (key == PhysicalKeyboardKey.numpad2) return '2';
    if (key == PhysicalKeyboardKey.numpad3) return '3';
    if (key == PhysicalKeyboardKey.numpad4) return '4';
    if (key == PhysicalKeyboardKey.numpad5) return '5';
    if (key == PhysicalKeyboardKey.numpad6) return '6';
    if (key == PhysicalKeyboardKey.numpad7) return '7';
    if (key == PhysicalKeyboardKey.numpad8) return '8';
    if (key == PhysicalKeyboardKey.numpad9) return '9';
    return null;
  }

  Future<void> _submitPin() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) {
      final secs = lockout.inSeconds.clamp(1, 3600);
      setState(() {
        _pin = '';
        _errorMessage = 'Too many failed attempts. Try again in ${secs}s.';
      });
      PgToast.warning(
        context,
        'Terminal Temporarily Locked',
        subtitle: 'Try again in ${secs}s',
        dedupeKey: 'auth_lockout',
      );
      return;
    }
    final validationError = PgValidators.pin(_pin);
    if (validationError != null) {
      setState(() => _errorMessage = validationError);
      _triggerErrorShake();
      return;
    }

    final accounts = ref.read(accountsProvider);
    final selected = _selectedAccountId == null
        ? null
        : accounts.where((a) => a.id == _selectedAccountId).firstOrNull;
    final cloudStatus = ref.read(cloudStatusProvider);

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    UserAccount? authed;
    String? cloudError;
    if (cloudStatus.isPaired) {
      try {
        authed = await ref.read(cloudSyncServiceProvider).signIn(
              username: selected?.username,
              pin: _pin,
            );
      } on SyncMutationException catch (e) {
        if (e.statusCode == 429) {
          final retrySecs = (e.retryAfterSeconds ?? 60).clamp(1, 3600);
          ref
              .read(appDataProvider.notifier)
              .applyExternalAuthLockout(Duration(seconds: retrySecs));
        } else {
          cloudError = e.message;
        }
      } catch (_) {
        cloudError = 'Unable to reach Cloud Backend. Check internet connection.';
      }
    } else {
      final repo = ref.read(appDataProvider.notifier);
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
      final lockoutSecs = nextLockout?.inSeconds.clamp(1, 3600);
      setState(() {
        _isBusy = false;
        _pin = '';
        _errorMessage = lockoutSecs != null
            ? 'Too many failed attempts. Try again in ${lockoutSecs}s.'
            : (cloudError ?? 'Invalid credentials or account unavailable.');
      });
      if (lockoutSecs != null) {
        PgToast.warning(
          context,
          'Terminal Temporarily Locked',
          subtitle: 'Try again in ${lockoutSecs}s',
          dedupeKey: 'auth_lockout',
        );
      } else {
        PgToast.error(
          context,
          'Invalid PIN',
          subtitle: cloudError ?? 'Verify your PIN and staff profile',
          dedupeKey: 'auth_error',
        );
      }
      _triggerErrorShake();
      _pinFocusNode.requestFocus();
      return;
    }

    await _completeSignInWithFeedback(authed);
  }

  Future<void> _submitPassword() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) {
      final secs = lockout.inSeconds.clamp(1, 3600);
      setState(() {
        _errorMessage = 'Too many failed attempts. Try again in ${secs}s.';
      });
      PgToast.warning(
        context,
        'Terminal Temporarily Locked',
        subtitle: 'Try again in ${secs}s',
        dedupeKey: 'auth_lockout',
      );
      return;
    }
    if (!(_passwordFormKey.currentState?.validate() ?? false)) return;

    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;
    final cloudStatus = ref.read(cloudStatusProvider);

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    UserAccount? authed;
    String? cloudError;
    if (cloudStatus.isPaired) {
      try {
        authed = await ref.read(cloudSyncServiceProvider).signIn(
              username: username,
              password: password,
            );
      } on SyncMutationException catch (e) {
        if (e.statusCode == 429) {
          final retrySecs = (e.retryAfterSeconds ?? 60).clamp(1, 3600);
          ref
              .read(appDataProvider.notifier)
              .applyExternalAuthLockout(Duration(seconds: retrySecs));
        } else {
          cloudError = e.message;
        }
      } catch (_) {
        cloudError = 'Unable to reach Cloud Backend. Check internet connection.';
      }
    } else {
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
      final lockoutSecs = nextLockout?.inSeconds.clamp(1, 3600);
      setState(() {
        _isBusy = false;
        _errorMessage = lockoutSecs != null
            ? 'Too many failed attempts. Try again in ${lockoutSecs}s.'
            : (cloudError ?? 'Invalid credentials or account unavailable.');
      });
      if (lockoutSecs != null) {
        PgToast.warning(
          context,
          'Terminal Temporarily Locked',
          subtitle: 'Try again in ${lockoutSecs}s',
          dedupeKey: 'auth_lockout',
        );
      } else {
        PgToast.error(
          context,
          'Sign-In Failed',
          subtitle: cloudError ?? 'Invalid username or password',
          dedupeKey: 'auth_error',
        );
      }
      _triggerErrorShake();
      return;
    }

    await _completeSignInWithFeedback(authed);
  }

  Future<void> _submitOwnerLogin() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) {
      final secs = lockout.inSeconds.clamp(1, 3600);
      setState(() {
        _errorMessage = 'Too many failed attempts. Try again in ${secs}s.';
      });
      PgToast.warning(
        context,
        'Terminal Temporarily Locked',
        subtitle: 'Try again in ${secs}s',
        dedupeKey: 'auth_lockout',
      );
      return;
    }
    if (!(_ownerFormKey.currentState?.validate() ?? false)) return;

    final apiUrl = _ownerApiUrlCtrl.text.trim();
    final email = _ownerEmailCtrl.text.trim();
    final password = _ownerPasswordCtrl.text;

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    UserAccount? authed;
    String? cloudError;
    try {
      authed = await ref.read(cloudSyncServiceProvider).ownerLogin(
            cloudApiBaseUrl: apiUrl,
            email: email,
            password: password,
          );
    } on SyncMutationException catch (e) {
      if (e.statusCode == 429) {
        final retrySecs = (e.retryAfterSeconds ?? 60).clamp(1, 3600);
        ref
            .read(appDataProvider.notifier)
            .applyExternalAuthLockout(Duration(seconds: retrySecs));
      } else {
        cloudError = e.message;
      }
    } catch (_) {
      cloudError = 'Unable to reach Cloud Backend. Check internet connection.';
    }

    if (!mounted) return;

    if (authed == null || !authed.isActive) {
      if (authed != null && !authed.isActive) {
        ref.read(appDataProvider.notifier).setCurrentUser(null);
      }
      final nextLockout = _remainingLockout(ref.read(authLockoutUntilProvider));
      final lockoutSecs = nextLockout?.inSeconds.clamp(1, 3600);
      setState(() {
        _isBusy = false;
        _errorMessage = lockoutSecs != null
            ? 'Too many failed attempts. Try again in ${lockoutSecs}s.'
            : (cloudError ?? 'Invalid owner email or password.');
      });
      if (lockoutSecs != null) {
        PgToast.warning(
          context,
          'Terminal Temporarily Locked',
          subtitle: 'Try again in ${lockoutSecs}s',
          dedupeKey: 'auth_lockout',
        );
      } else {
        PgToast.error(
          context,
          'Owner Sign-In Failed',
          subtitle: cloudError ?? 'Invalid owner email or password',
          dedupeKey: 'auth_error',
        );
      }
      _triggerErrorShake();
      return;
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

  Future<void> _openPairTerminalDialog() async {
    final paired = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _PairTerminalDialog(),
    );
    if (!mounted || paired != true) return;
    setState(() {
      _selectedAccountId = null;
      _pin = '';
      _errorMessage = null;
    });
    PgToast.success(
      context,
      'Terminal paired with cloud backend. Select your staff profile or enter your PIN.',
      dedupeKey: 'cloud_terminal_paired',
    );
    if (_authMode == _AuthMode.pin) {
      _pinFocusNode.requestFocus();
    }
  }

  Future<void> _unpairTerminal() async {
    await ref.read(cloudSyncServiceProvider).unpairTerminal();
    if (!mounted) return;
    setState(() {
      _selectedAccountId = null;
      _pin = '';
      _errorMessage = null;
    });
  }

  void _toggleTheme({BuildContext? originContext}) {
    final toggleCtx = originContext ?? context;
    final platformBrightness = MediaQuery.platformBrightnessOf(toggleCtx);
    void performToggle() {
      ref
          .read(themeModeProvider.notifier)
          .toggle(platformBrightness: platformBrightness);
    }

    if (originContext != null) {
      PgThemeReveal.trigger(originContext, onSwitchTheme: performToggle);
    } else {
      performToggle();
    }
  }

  void _handleCloudPillTap(CloudSyncStatus status) {
    final callback = widget.onOpenCloudSettings ?? widget.onOpenLanSettings;
    if (callback != null) {
      callback();
      return;
    }
    final tokens = context.pgTokens;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              status.isOnline ? LucideIcons.cloud : LucideIcons.cloudOff,
              size: 20,
              color: status.isOnline
                  ? tokens.lanOnlineColor
                  : (status.isPaired
                        ? tokens.lanWarningColor
                        : tokens.lanOfflineColor),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(child: Text('Cloud & Terminal Status')),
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
                value: status.isOnline
                    ? 'Cloud Live'
                    : (status.isPaired ? 'Offline Outbox' : 'Local Standalone'),
              ),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                label: 'Endpoint',
                value: status.isPaired
                    ? status.displayEndpoint
                    : 'Local SQLite only',
                mono: true,
              ),
              if (status.isPaired && status.restaurantSlug.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                _InfoRow(
                  label: 'Restaurant',
                  value: status.restaurantName.isNotEmpty
                      ? '${status.restaurantName} (${status.restaurantSlug})'
                      : status.restaurantSlug,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Text(
                status.isPaired
                    ? 'This terminal is paired via encrypted vault storage. Re-pair or unpair below.'
                    : 'Scan the admin "Pair Staff Device" QR or enter the cloud URL and restaurant pairing code.',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (status.isPaired)
            PgButton(
              label: 'Unpair',
              variant: PgButtonVariant.outline,
              onPressed: () {
                Navigator.of(ctx).pop();
                unawaited(_unpairTerminal());
              },
            ),
          PgButton(
            key: const Key('cloud_dialog_pair_btn'),
            label: status.isPaired ? 'Re-Pair Terminal' : 'Pair Terminal',
            icon: LucideIcons.qrCode,
            onPressed: () {
              Navigator.of(ctx).pop();
              unawaited(_openPairTerminalDialog());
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
    CloudSyncStatus cloudStatus,
  ) {
    if (!cloudStatus.isPaired) return localActive;
    final dir = ref.read(cloudSyncServiceProvider).loginStaffDirectory;
    if (dir.isEmpty) return localActive;
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    return dir
        .map((entry) {
          return UserAccount(
            id: entry.id,
            username: entry.username,
            displayName: entry.displayName.isEmpty
                ? entry.username
                : entry.displayName,
            role: entry.role,
            pinSalt: '',
            pinHash: '',
            passwordSalt: '',
            passwordHash: '',
            isActive: true,
            permissions: UserPermissions.defaultsForRole(entry.role),
            createdAt: epoch,
            updatedAt: epoch,
          );
        })
        .where((a) => a.id.isNotEmpty && a.username.isNotEmpty)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CloudSyncStatus>(cloudStatusProvider, (prev, next) {
      if (prev != null && !prev.isOnline && next.isOnline) {
        PgToast.success(
          context,
          'Cloud Sync Live • Ready for Staff Login',
          dedupeKey: 'cloud_login_status',
        );
      }
    });

    final config = ref.watch(restaurantConfigProvider);
    final cloudStatus = ref.watch(cloudStatusProvider);
    final allAccounts = ref.watch(accountsProvider);
    final tables = ref.watch(tablesProvider);
    final kots = ref.watch(kotsProvider);
    final lockoutUntil = ref.watch(authLockoutUntilProvider);

    final localActive = allAccounts.where((a) => a.isActive).toList();
    final activeAccounts = _resolveDirectoryStaff(localActive, cloudStatus);
    final lockoutRemaining = _remainingLockout(lockoutUntil);
    _syncLockoutTicker(lockoutUntil);

    if (_selectedAccountId != null &&
        !activeAccounts.any((a) => a.id == _selectedAccountId)) {
      _selectedAccountId = null;
    }

    final activeTablesCount = tables
        .where(
          (t) =>
              t.status != TableStatus.free ||
              (t.currentSessionId != null && t.currentSessionId!.isNotEmpty),
        )
        .length;
    final openKotsCount = kots.where((k) => k.isActiveOnKds).length;
    final tokens = context.pgTokens;

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: LoginBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktopSplit = constraints.maxWidth >= 960;

              if (isDesktopSplit) {
                final widePadding = constraints.maxWidth >= 1180
                    ? AppSpacing.xxl
                    : AppSpacing.lg;
                final gap = constraints.maxWidth >= 1180 ? 24.0 : 18.0;
                final consoleWidth = math.min(
                  1180.0,
                  constraints.maxWidth - widePadding * 2,
                );
                final rightCardWidth = (consoleWidth - gap) * (65 / 100);
                return Stack(
                  children: [
                    Center(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          widePadding,
                          56,
                          widePadding,
                          AppSpacing.xl,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1180),
                          child: IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 35,
                                  child: PgFadeSlideIn(
                                    index: 0,
                                    beginOffset: const Offset(-10, 0),
                                    child: LoginTerminalPanel(
                                      restaurantName: config.name,
                                      stationName: config.hostDeviceName,
                                      cloudStatus: cloudStatus,
                                      activeTablesCount: activeTablesCount,
                                      totalTablesCount: tables.length,
                                      openKotsCount: openKotsCount,
                                      onCloudPillTap: () =>
                                          _handleCloudPillTap(cloudStatus),
                                      onPairTerminalTap:
                                          _openPairTerminalDialog,
                                      onRePairTap: _openPairTerminalDialog,
                                    ),
                                  ),
                                ),
                                SizedBox(width: gap),
                                Expanded(
                                  flex: 65,
                                  child: PgFadeSlideIn(
                                    index: 1,
                                    beginOffset: const Offset(10, 0),
                                    child: _buildAuthConsoleCard(
                                      context,
                                      cardWidth: rightCardWidth,
                                      activeAccounts: activeAccounts,
                                      cloudStatus: cloudStatus,
                                      lockoutRemaining: lockoutRemaining,
                                      showCompactPairingFooter: false,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: AppSpacing.md,
                      right: widePadding,
                      child: Builder(
                        builder: (btnCtx) => _ThemeTogglePill(
                          key: const Key('login_theme_toggle_btn'),
                          isDark: tokens.isDark,
                          onTap: () => _toggleTheme(originContext: btnCtx),
                        ),
                      ),
                    ),
                  ],
                );
              }

              final pagePad = PgScreenMetrics.pagePaddingFor(
                constraints.maxWidth,
              );
              final compactCardWidth = math.min(
                760.0,
                constraints.maxWidth - pagePad.horizontal,
              );
              return SingleChildScrollView(
                padding: pagePad,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LoginCompactTerminalHeader(
                          restaurantName: config.name,
                          cloudStatus: cloudStatus,
                          activeTablesCount: activeTablesCount,
                          totalTablesCount: tables.length,
                          openKotsCount: openKotsCount,
                          onCloudPillTap: () => _handleCloudPillTap(cloudStatus),
                          onToggleTheme: _toggleTheme,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _buildAuthConsoleCard(
                          context,
                          cardWidth: compactCardWidth,
                          activeAccounts: activeAccounts,
                          cloudStatus: cloudStatus,
                          lockoutRemaining: lockoutRemaining,
                          showCompactPairingFooter: true,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAuthConsoleCard(
    BuildContext context, {
    required double cardWidth,
    required List<UserAccount> activeAccounts,
    required CloudSyncStatus cloudStatus,
    required Duration? lockoutRemaining,
    required bool showCompactPairingFooter,
  }) {
    final tokens = context.pgTokens;
    final reduced = PgMotion.reduced(context);
    final selectedUser = _selectedAccountId == null
        ? null
        : activeAccounts.where((a) => a.id == _selectedAccountId).firstOrNull;
    final lockoutSecondsLeft = lockoutRemaining == null
        ? 0
        : lockoutRemaining.inSeconds.clamp(1, 3600);

    final innerWidth = math.max(0.0, cardWidth - AppSpacing.xl * 2);
    final useInlineHeaderSwitcher = innerWidth >= 640;
    final useSideBySideNumpad = innerWidth >= 520;
    final staffCols = useSideBySideNumpad
        ? 2
        : (innerWidth >= 250 ? 2 : 1);

    final segmentedControl = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeTabButton(
              key: const Key('login_tab_pin'),
              label: 'Quick PIN',
              icon: LucideIcons.grid3x3,
              selected: _authMode == _AuthMode.pin,
              onTap: () => _switchMode(_AuthMode.pin),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: _ModeTabButton(
              key: const Key('login_tab_password'),
              label: 'Password',
              icon: LucideIcons.keyRound,
              selected: _authMode == _AuthMode.password,
              onTap: () => _switchMode(_AuthMode.password),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: _ModeTabButton(
              key: const Key('login_tab_owner'),
              label: 'Owner',
              icon: LucideIcons.shieldCheck,
              selected: _authMode == _AuthMode.owner,
              onTap: () => _switchMode(_AuthMode.owner),
            ),
          ),
        ],
      ),
    );

    final headerText = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _authMode == _AuthMode.owner
                    ? 'Owner Sign In'
                    : 'Staff Sign In',
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.h2.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (_isUnlockSuccess) ...[
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.successTint,
                  borderRadius: AppRadius.pillBorder,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.check,
                      size: 13,
                      color: tokens.success,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Unlocked',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        AnimatedSwitcher(
          duration: PgMotion.duration(context, PgMotion.fast),
          child: Text(
            _authMode == _AuthMode.pin
                ? 'Choose any role profile or type your PIN directly'
                : _authMode == _AuthMode.password
                ? 'Sign in with your assigned staff username and password'
                : 'Sign in with your website Owner email to connect this PC or phone',
            key: ValueKey(_authMode),
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
            ),
          ),
        ),
      ],
    );

    final pinPadWidget = Focus(
      focusNode: _pinFocusNode,
      autofocus: true,
      child: AnimatedBuilder(
        animation: _errorShakeCtrl,
        builder: (context, child) => child!,
        child: LoginPinPad(
          pin: _pin,
          selectedUser: selectedUser,
          isBusy: _isBusy,
          isPinFocused: _isPinFocused,
          hasError: _errorMessage != null,
          errorMessage: _errorMessage,
          lockoutSecondsLeft: lockoutSecondsLeft,
          shakeAnimation: _errorShakeCtrl,
          activeHardwareKey: _activeHardwareKey,
          onDigitPressed: (d) {
            _pinFocusNode.requestFocus();
            _appendDigit(d);
          },
          onClear: () {
            _pinFocusNode.requestFocus();
            _clearPin();
          },
          onBackspace: () {
            _pinFocusNode.requestFocus();
            _backspace();
          },
          onSubmit: _submitPin,
          onTapPinWell: () => _pinFocusNode.requestFocus(),
        ),
      ),
    );

    final pinPane = useSideBySideNumpad
        ? Row(
            key: const ValueKey('auth_mode_pin_pane'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 53,
                child: LoginStaffSelector(
                  accounts: activeAccounts,
                  selectedAccountId: _selectedAccountId,
                  onSelectAccount: _selectAccountId,
                  columns: staffCols,
                  maxListHeight: 332,
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                flex: 47,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md + 2),
                  decoration: BoxDecoration(
                    color: tokens.isDark
                        ? tokens.surfaceLow.withValues(alpha: 0.65)
                        : tokens.surfaceLow,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: tokens.hairlineBorder),
                  ),
                  child: pinPadWidget,
                ),
              ),
            ],
          )
        : Column(
            key: const ValueKey('auth_mode_pin_pane'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LoginStaffSelector(
                accounts: activeAccounts,
                selectedAccountId: _selectedAccountId,
                onSelectAccount: _selectAccountId,
                columns: staffCols,
                maxListHeight: 240,
              ),
              const SizedBox(height: AppSpacing.lg),
              pinPadWidget,
            ],
          );

    final passwordPane = KeyedSubtree(
      key: const ValueKey('auth_mode_password_pane'),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: LoginPasswordForm(
              formKey: _passwordFormKey,
              usernameController: _usernameCtrl,
              passwordController: _passwordCtrl,
              obscurePassword: _obscurePassword,
              isBusy: _isBusy,
              lockoutSecondsLeft: lockoutSecondsLeft,
              errorMessage: _errorMessage,
              accounts: activeAccounts,
              onToggleObscure: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              onSubmit: _submitPassword,
            ),
          ),
        ),
      ),
    );

    final ownerPane = KeyedSubtree(
      key: const ValueKey('auth_mode_owner_pane'),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Form(
              key: _ownerFormKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    key: const Key('owner_api_url_field'),
                    controller: _ownerApiUrlCtrl,
                    enabled: !_isBusy,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Cloud API URL',
                      hintText: 'https://api.yourrestaurant.in',
                      prefixIcon: Icon(LucideIcons.server),
                    ),
                    validator: (value) => PgValidators.cloudUrl(value),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    key: const Key('owner_email_field'),
                    controller: _ownerEmailCtrl,
                    enabled: !_isBusy,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Owner Email',
                      hintText: 'owner@yourrestaurant.in',
                      prefixIcon: Icon(LucideIcons.mail),
                    ),
                    validator: (value) {
                      final trimmed = (value ?? '').trim();
                      if (trimmed.isEmpty || !trimmed.contains('@')) {
                        return 'Enter your registered owner email address';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    key: const Key('owner_password_field'),
                    controller: _ownerPasswordCtrl,
                    enabled: !_isBusy,
                    obscureText: _ownerObscurePassword,
                    onFieldSubmitted: (_) => _submitOwnerLogin(),
                    decoration: InputDecoration(
                      labelText: 'Owner Password',
                      hintText: 'Enter your website account password',
                      prefixIcon: const Icon(LucideIcons.lock),
                      suffixIcon: IconButton(
                        tooltip: _ownerObscurePassword
                            ? 'Show password'
                            : 'Hide password',
                        icon: Icon(
                          _ownerObscurePassword
                              ? LucideIcons.eye
                              : LucideIcons.eyeOff,
                        ),
                        onPressed: () => setState(
                          () => _ownerObscurePassword = !_ownerObscurePassword,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if ((value ?? '').isEmpty) {
                        return 'Enter your password';
                      }
                      return null;
                    },
                  ),
                  if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.danger.withValues(
                          alpha: tokens.isDark ? 0.16 : 0.10,
                        ),
                        borderRadius: AppRadius.controlBorder,
                        border: Border.all(
                          color: tokens.danger.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        _errorMessage!,
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  PgButton(
                    key: const Key('owner_login_submit_btn'),
                    label: lockoutSecondsLeft > 0
                        ? 'Locked (${lockoutSecondsLeft}s)'
                        : 'Sign In & Pair Device',
                    icon: LucideIcons.logIn,
                    variant: PgButtonVariant.primary,
                    expand: true,
                    isLoading: _isBusy,
                    onPressed: (_isBusy || lockoutSecondsLeft > 0)
                        ? null
                        : _submitOwnerLogin,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: tokens.isDark
              ? tokens.border
              : tokens.border.withValues(alpha: 0.75),
        ),
        boxShadow: tokens.cardShadow(
          elevated: true,
          reducedMotion: reduced,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (useInlineHeaderSwitcher)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: headerText),
                const SizedBox(width: AppSpacing.md),
                SizedBox(width: 318, child: segmentedControl),
              ],
            )
          else ...[
            headerText,
            const SizedBox(height: AppSpacing.md),
            segmentedControl,
          ],

          const SizedBox(height: AppSpacing.md),
          Divider(color: tokens.hairlineBorder, height: 1),
          const SizedBox(height: AppSpacing.lg),

          AnimatedSwitcher(
            duration: PgMotion.duration(
              context,
              const Duration(milliseconds: 220),
            ),
            switchInCurve: PgMotion.emphasizedDecelerate,
            switchOutCurve: PgMotion.emphasizedAccelerate,
            transitionBuilder: (child, animation) {
              if (reduced) return child;
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.02, 0),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: _authMode == _AuthMode.pin
                ? pinPane
                : _authMode == _AuthMode.password
                ? passwordPane
                : ownerPane,
          ),

          if (showCompactPairingFooter) ...[
            const SizedBox(height: AppSpacing.lg),
            if (cloudStatus.isPaired)
              LoginPairedCloudBanner(
                endpoint: cloudStatus.displayEndpoint,
                restaurantSlug: cloudStatus.restaurantSlug,
                onRePair: _openPairTerminalDialog,
              )
            else
              OutlinedButton.icon(
                key: const Key('login_pair_terminal_btn'),
                onPressed: _openPairTerminalDialog,
                icon: const Icon(LucideIcons.link2, size: 15),
                label: const Text('Pair Terminal'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.textPrimary,
                  side: BorderSide(color: tokens.hairlineBorder),
                  minimumSize: const Size(double.infinity, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: AppRadius.controlBorder,
                  ),
                ),
              ),
          ],

          const SizedBox(height: AppSpacing.md),
          Text(
            'Auto-lock active (15m) • Keyboard & Numpad 0–9 supported',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textMuted,
              fontSize: 11,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final fg = selected ? tokens.textPrimary : tokens.textSecondary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: selected
              ? (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceCard)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: tokens.isDark ? 0.35 : 0.08,
                    ),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 13.5,
                color: selected ? tokens.primary : tokens.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTextStyles.label.copyWith(
                  color: fg,
                  fontSize: 12,
                  letterSpacing: 0,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeTogglePill extends StatelessWidget {
  const _ThemeTogglePill({
    super.key,
    required this.isDark,
    required this.onTap,
  });

  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Tooltip(
      message: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
      child: PgAsyncInkWell(
        onTap: onTap,
        debounceCooldown: Duration.zero,
        borderRadius: AppRadius.pillBorder,
        showProgressBar: false,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: tokens.isDark ? tokens.border : tokens.hairlineBorder,
            ),
            boxShadow: tokens.cardShadow(
              elevated: false,
              reducedMotion: PgMotion.reduced(context),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isDark ? LucideIcons.sun : LucideIcons.moon,
                size: 15,
                color: isDark ? tokens.secondary : tokens.primary,
              ),
              const SizedBox(width: 6),
              Text(
                isDark ? 'Light Mode' : 'Dark Mode',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textPrimary,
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

class _PairTerminalDialog extends ConsumerStatefulWidget {
  const _PairTerminalDialog();

  @override
  ConsumerState<_PairTerminalDialog> createState() =>
      _PairTerminalDialogState();
}

class _PairTerminalDialogState extends ConsumerState<_PairTerminalDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _apiUrlCtrl = TextEditingController(
    text: const String.fromEnvironment(
      'CLOUD_API_BASE_URL',
      defaultValue: 'https://api.plategrid.in',
    ),
  );
  final TextEditingController _pairingCodeCtrl = TextEditingController();
  final TextEditingController _deviceNameCtrl = TextEditingController();
  bool _isConnecting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final state = ref.read(appDataProvider);
    if (state.cloudStatus.cloudApiBaseUrl.isNotEmpty) {
      _apiUrlCtrl.text = state.cloudStatus.cloudApiBaseUrl;
    } else if (state.config.cloudApiBaseUrl.isNotEmpty) {
      _apiUrlCtrl.text = state.config.cloudApiBaseUrl;
    }
    _deviceNameCtrl.text = state.cloudStatus.deviceName.isNotEmpty
        ? state.cloudStatus.deviceName
        : state.config.hostDeviceName;
  }

  @override
  void dispose() {
    _apiUrlCtrl.dispose();
    _pairingCodeCtrl.dispose();
    _deviceNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanPairingQr() async {
    if (_isConnecting) return;
    final payload = await showDialog<String>(
      context: context,
      builder: (_) => const _PairingQrScannerDialog(),
    );
    if (!mounted || payload == null || payload.trim().isEmpty) return;

    final parsed = CloudSyncService.parsePairingQr(payload.trim());
    if (parsed == null) {
      setState(() {
        _error =
            'QR code is not a valid Dawatos pairing QR or plategrid://pair link.';
      });
      return;
    }
    _apiUrlCtrl.text = parsed.cloudApiBaseUrl;
    _pairingCodeCtrl.text = parsed.pairingCode;

    setState(() {
      _isConnecting = true;
      _error = null;
    });
    try {
      await ref.read(cloudSyncServiceProvider).pairTerminal(
            cloudApiBaseUrl: parsed.cloudApiBaseUrl,
            pairingCode: parsed.pairingCode,
            deviceName: _deviceNameCtrl.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(true);
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _error = 'Unable to reach Cloud Backend. Check internet connection.';
      });
    }
  }

  Future<void> _pairManual() async {
    if (_isConnecting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isConnecting = true;
      _error = null;
    });
    try {
      await ref.read(cloudSyncServiceProvider).pairTerminal(
            cloudApiBaseUrl: _apiUrlCtrl.text.trim(),
            pairingCode: _pairingCodeCtrl.text.trim(),
            deviceName: _deviceNameCtrl.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(true);
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _error = 'Unable to reach Cloud Backend. Verify API URL and pairing code.';
      });
    }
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
                        color: tokens.primary,
                        borderRadius: AppRadius.controlBorder,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        LucideIcons.cloud,
                        size: 18,
                        color: tokens.onPrimary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pair Terminal with Cloud',
                            style: AppTextStyles.h2.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          Text(
                            'One-time setup via Pairing QR or Restaurant Code',
                            style: AppTextStyles.caption.copyWith(
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PgAsyncIconButton(
                      tooltip: 'Close',
                      showSuccessFeedback: false,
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
                          LoginErrorBanner(message: _error!),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        PgButton(
                          key: const Key('login_pair_scan_qr_btn'),
                          label: 'Scan Pair Staff Device QR',
                          icon: LucideIcons.scanLine,
                          isLoading: _isConnecting,
                          expand: true,
                          onPressed: _scanPairingQr,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Ask an Admin or Manager to open Cloud & Devices and show the Pair Staff Device QR.',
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
                                'OR PAIR WITH CODE',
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
                        TextFormField(
                          key: const Key('pair_cloud_url_field'),
                          controller: _apiUrlCtrl,
                          enabled: !_isConnecting,
                          autocorrect: false,
                          style: AppTextStyles.monoSmall.copyWith(
                            color: tokens.textPrimary,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Cloud API Base URL',
                            hintText: 'https://api.yourrestaurant.com',
                            prefixIcon: Icon(LucideIcons.globe, size: 17),
                          ),
                          validator: (v) => PgValidators.cloudUrl(v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('pair_code_field'),
                          controller: _pairingCodeCtrl,
                          enabled: !_isConnecting,
                          autocorrect: false,
                          textCapitalization: TextCapitalization.characters,
                          style: AppTextStyles.mono.copyWith(
                            color: tokens.textPrimary,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Restaurant Pairing Code',
                            hintText: 'DAWAT-2026',
                            prefixIcon: Icon(LucideIcons.keyRound, size: 17),
                          ),
                          validator: PgValidators.pairingCode,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('pair_device_name_field'),
                          controller: _deviceNameCtrl,
                          enabled: !_isConnecting,
                          style: AppTextStyles.body.copyWith(
                            color: tokens.textPrimary,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Terminal Name (Optional)',
                            hintText: 'Counter PC / Waiter Phone',
                            prefixIcon: Icon(LucideIcons.monitor, size: 17),
                          ),
                          onFieldSubmitted: (_) => _pairManual(),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Credentials are persisted encrypted on this device; only HTTPS endpoints (or loopback HTTP in dev) are permitted.',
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
                      key: const Key('pair_terminal_submit_btn'),
                      label: 'Pair Terminal',
                      variant: PgButtonVariant.secondary,
                      icon: LucideIcons.plugZap,
                      isLoading: _isConnecting,
                      onPressed: _pairManual,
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

class _PairingQrScannerDialog extends StatefulWidget {
  const _PairingQrScannerDialog();

  @override
  State<_PairingQrScannerDialog> createState() =>
      _PairingQrScannerDialogState();
}

class _PairingQrScannerDialogState extends State<_PairingQrScannerDialog> {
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
        'Scan Pair Staff Device QR',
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
                            'Paste the Dawatos pairing link or JSON payload below.',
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
                labelText: 'Or paste plategrid://pair?... / QR JSON',
                hintText: 'plategrid://pair?url=https://...&code=DAWAT-01',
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
          label: 'Use Payload',
          onPressed: () => _acceptPayload(_pasteCtrl.text),
        ),
      ],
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
