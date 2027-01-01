import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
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
import 'widgets/login_apple_theme.dart';
import 'widgets/login_staff_selector.dart';

export 'widgets/login_apple_theme.dart';
export 'widgets/login_staff_selector.dart'
    show
        shortRoleLabel,
        staffInitials,
        staffRoleBadgeTone,
        staffRoleColor,
        staffRoleInkColor;

enum _AuthMode { pin, password, owner }

/// Apple-inspired, calm Staff Sign In console for Dawatos.
///
/// - PC (`>= 1024px`): two-column layout (32px padding, 24px gap) with live
///   hero clock, restaurant identity, single status card, Tables live / Open
///   KOTs, bottom Connection & Theme controls on the left, and a 560px centered
///   sign-in panel on the right — zero page scroll at 1366x768 & 1920x1080.
/// - Tablet (`768-1023px`): single centered column (compact header, status,
///   then sign-in panel).
/// - Mobile (`< 768px`): full-viewport (`100dvh`) safe-area layout with top
///   bar, tappable status bar (opens Connection bottom sheet), segmented tab
///   control, 6 PIN dots, and thumb-reachable keypad + Sign in button.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.onLoginSuccess,
    this.onOpenCloudSettings,
    this.onOpenLanSettings,
    this.onOpenLanding,
  });

  /// Optional callback invoked after sign-in succeeds.
  /// Defaults to `context.go(defaultRouteForUser(user))`.
  final ValueChanged<UserAccount>? onLoginSuccess;

  /// Optional callback when tapping the Connection button / status bar.
  final VoidCallback? onOpenCloudSettings;

  /// Deprecated alias retained for routing backwards compatibility.
  final VoidCallback? onOpenLanSettings;

  /// Optional callback to return to the Apple-style Dawatos landing page.
  final VoidCallback? onOpenLanding;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  static const int _minPinLength = 4;
  static const int _maxPinLength = 6;

  final GlobalKey<FormState> _passwordFormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _ownerFormKey = GlobalKey<FormState>();
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _ownerApiUrlCtrl = TextEditingController();
  final TextEditingController _ownerEmailCtrl = TextEditingController();
  final TextEditingController _ownerPasswordCtrl = TextEditingController();
  final FocusNode _pinFocusNode = FocusNode(debugLabel: 'login_pin_keypad');
  final FocusNode _passwordFocusNode = FocusNode(
    debugLabel: 'login_password_input',
  );
  late final AnimationController _errorShakeCtrl;

  _AuthMode _authMode = _AuthMode.pin;
  _AuthMode _previousAuthMode = _AuthMode.pin;
  String _pin = '';
  bool _obscurePassword = true;
  bool _ownerObscurePassword = true;
  bool _isBusy = false;
  String? _errorMessage;
  String? _activeHardwareKey;
  Timer? _hwFlashTimer;
  Timer? _lockoutTicker;

  @override
  void initState() {
    super.initState();
    _errorShakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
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
    _hwFlashTimer?.cancel();
    _lockoutTicker?.cancel();
    _errorShakeCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _ownerApiUrlCtrl.dispose();
    _ownerEmailCtrl.dispose();
    _ownerPasswordCtrl.dispose();
    _pinFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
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
      _previousAuthMode = _authMode;
      _authMode = mode;
      _errorMessage = null;
    });
    if (mode == _AuthMode.pin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pinFocusNode.requestFocus();
      });
    }
  }

  Widget _buildAuthModeSwitcher(
    BuildContext context, {
    required Widget child,
    bool animateSize = false,
  }) {
    final reduced = PgMotion.reduced(context);
    final dir = _authMode.index >= _previousAuthMode.index ? 1.0 : -1.0;

    final switcher = AnimatedSwitcher(
      duration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 260),
      reverseDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          children: [
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (widget, animation) {
        if (reduced) return widget;
        final isIncoming = widget.key == child.key;
        final beginOffset = Offset(isIncoming ? 0.08 * dir : -0.08 * dir, 0);
        final slide = Tween<Offset>(
          begin: beginOffset,
          end: Offset.zero,
        ).animate(animation);
        final scale = Tween<double>(begin: 0.975, end: 1.0).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: slide,
            child: ScaleTransition(scale: scale, child: widget),
          ),
        );
      },
      child: child,
    );

    if (!animateSize || reduced) return switcher;
    return AnimatedSize(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: switcher,
    );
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
      if (_pin.length >= _minPinLength) {
        _submitPin();
      } else if (_pin.isNotEmpty) {
        _triggerErrorShake();
      }
      return true;
    }

    if (key == LogicalKeyboardKey.enter) {
      if (_pin.length >= _minPinLength) {
        _submitPin();
        return true;
      }
      if (_pinFocusNode.hasFocus || _pin.isNotEmpty) {
        _triggerErrorShake();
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

  Future<void> _completeSignIn(UserAccount user) async {
    PgToast.success(
      context,
      'Welcome back, ${user.displayName}',
      subtitle: '${shortRoleLabel(user.role)} • Terminal Unlocked',
      dedupeKey: 'auth_welcome_${user.id}',
    );
    if (!PgMotion.reduced(context) && !PgMotion.isTestEnvironment) {
      HapticFeedback.mediumImpact();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted) return;
    }
    setState(() => _isBusy = false);
    final callback = widget.onLoginSuccess;
    if (callback != null) {
      callback(user);
      return;
    }
    context.go(defaultRouteForUser(user));
  }

  Future<void> _submitPin() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) {
      setState(() => _pin = '');
      _triggerErrorShake();
      return;
    }
    if (_pin.length < _minPinLength || PgValidators.pin(_pin) != null) {
      setState(() => _errorMessage = 'Enter a 4–6 digit PIN.');
      _triggerErrorShake();
      return;
    }

    final cloudStatus = ref.read(cloudStatusProvider);
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    final isLocalRestore = ref.read(appDataProvider).isLocalRestoreMode;
    UserAccount? authed;
    String? cloudError;
    if (cloudStatus.isPaired && !isLocalRestore) {
      try {
        authed = await ref.read(cloudSyncServiceProvider).signIn(pin: _pin);
      } on SyncMutationException catch (e) {
        if (e.statusCode == 429) {
          final retrySecs = (e.retryAfterSeconds ?? 60).clamp(1, 3600);
          ref
              .read(appDataProvider.notifier)
              .applyExternalAuthLockout(Duration(seconds: retrySecs));
        } else if (e.statusCode == 401 || e.statusCode == 403) {
          cloudError = 'Wrong PIN. Try again.';
        } else {
          cloudError = e.message;
        }
      } catch (_) {
        cloudError = 'Unable to reach server. Check your connection.';
      }
    } else if (isLocalRestore && cloudStatus.isPaired) {
      authed = await ref.read(appDataProvider.notifier).loginByPinOnly(_pin);
      if (authed == null) {
        try {
          authed = await ref.read(cloudSyncServiceProvider).signIn(pin: _pin);
        } catch (_) {}
      }
    } else {
      authed = await ref.read(appDataProvider.notifier).loginByPinOnly(_pin);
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
            ? 'Sign-in temporarily locked. Try again in ${lockoutSecs}s.'
            : (cloudError ?? 'Wrong PIN. Try again.');
      });
      _triggerErrorShake();
      _pinFocusNode.requestFocus();
      return;
    }

    await _completeSignIn(authed);
  }

  Future<void> _submitPassword() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) return;
    if (!(_passwordFormKey.currentState?.validate() ?? false)) return;

    final username = _usernameCtrl.text.trim();
    final password = _passwordCtrl.text;
    final cloudStatus = ref.read(cloudStatusProvider);

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    final isLocalRestore = ref.read(appDataProvider).isLocalRestoreMode;
    UserAccount? authed;
    String? cloudError;
    if (cloudStatus.isPaired && !isLocalRestore) {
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
        cloudError = 'Unable to reach server. Check your connection.';
      }
    } else if (isLocalRestore && cloudStatus.isPaired) {
      authed = await ref
          .read(appDataProvider.notifier)
          .loginWithPassword(username: username, password: password);
      if (authed == null) {
        try {
          authed = await ref.read(cloudSyncServiceProvider).signIn(
                username: username,
                password: password,
              );
        } catch (_) {}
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
            ? 'Sign-in temporarily locked. Try again in ${lockoutSecs}s.'
            : (cloudError ?? 'Invalid credentials or account unavailable.');
      });
      _triggerErrorShake();
      return;
    }

    await _completeSignIn(authed);
  }

  Future<void> _submitOwnerLogin() async {
    if (_isBusy) return;
    final lockout = _remainingLockout(ref.read(authLockoutUntilProvider));
    if (lockout != null) return;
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
      cloudError = 'Unable to reach server. Check your connection.';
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
            ? 'Sign-in temporarily locked. Try again in ${lockoutSecs}s.'
            : (cloudError ?? 'Invalid owner email or password.');
      });
      _triggerErrorShake();
      return;
    }

    await _completeSignIn(authed);
  }

  Future<void> _confirmAndRePair(CloudSyncStatus status) async {
    if (status.isPaired) {
      final confirmed = await PgConfirmDialog.show(
        context,
        title: 'Re-Pair Terminal?',
        message:
            'Re-pairing replaces the current cloud connection for this terminal and requires a new pairing QR or code. Continue?',
        confirmLabel: 'Re-Pair',
        cancelLabel: 'Cancel',
        isDestructive: false,
        icon: LucideIcons.link2,
      );
      if (!confirmed || !mounted) return;
    }
    await _openPairTerminalDialog();
  }

  Future<void> _openPairTerminalDialog() async {
    final paired = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _PairTerminalDialog(),
    );
    if (!mounted || paired != true) return;
    setState(() {
      _pin = '';
      _errorMessage = null;
    });
    PgToast.success(
      context,
      'Terminal paired successfully. Enter your PIN to sign in.',
      dedupeKey: 'cloud_terminal_paired',
    );
    if (_authMode == _AuthMode.pin) {
      _pinFocusNode.requestFocus();
    }
  }

  Future<void> _confirmAndUnpair() async {
    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Unpair Terminal?',
      message:
          'This device will disconnect from cloud sync and switch to local offline mode until paired again.',
      confirmLabel: 'Unpair',
      cancelLabel: 'Cancel',
      isDestructive: true,
      icon: LucideIcons.unlink,
    );
    if (!confirmed || !mounted) return;
    await ref.read(cloudSyncServiceProvider).unpairTerminal();
    if (!mounted) return;
    setState(() {
      _pin = '';
      _errorMessage = null;
    });
  }

  void _toggleTheme({BuildContext? originContext}) {
    final toggleCtx = originContext ?? context;
    final platformBrightness = MediaQuery.platformBrightnessOf(toggleCtx);
    final targetBrightness = Theme.of(toggleCtx).brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    void performToggle() {
      ref
          .read(themeModeProvider.notifier)
          .toggle(platformBrightness: platformBrightness);
    }

    if (originContext != null) {
      PgThemeReveal.trigger(
        originContext,
        targetBrightness: targetBrightness,
        onSwitchTheme: performToggle,
      );
    } else {
      performToggle();
    }
  }

  void _openConnectionModal(
    CloudSyncStatus status,
    String restaurantName, {
    required bool asBottomSheet,
  }) {
    final callback = widget.onOpenCloudSettings ?? widget.onOpenLanSettings;
    if (callback != null) {
      callback();
      return;
    }

    if (asBottomSheet) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => LoginAppleConnectionModal(
          cloudStatus: status,
          restaurantName: restaurantName,
          isBottomSheet: true,
          onRePair: () {
            Navigator.of(sheetCtx).pop();
            unawaited(_confirmAndRePair(status));
          },
          onUnpair: status.isPaired
              ? () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(_confirmAndUnpair());
                }
              : null,
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => LoginAppleConnectionModal(
        cloudStatus: status,
        restaurantName: restaurantName,
        isBottomSheet: false,
        onRePair: () {
          Navigator.of(dialogCtx).pop();
          unawaited(_confirmAndRePair(status));
        },
        onUnpair: status.isPaired
            ? () {
                Navigator.of(dialogCtx).pop();
                unawaited(_confirmAndUnpair());
              }
            : null,
      ),
    );
  }

  String _resolvedStationLabel(RestaurantConfig config) {
    final raw = config.hostDeviceName.trim();
    if (raw.isEmpty || raw.toLowerCase() == 'dawatos counter pc') {
      return 'Counter PC';
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CloudSyncStatus>(cloudStatusProvider, (prev, next) {
      if (prev != null && !prev.isOnline && next.isOnline) {
        PgToast.success(
          context,
          'Connection restored • Online',
          dedupeKey: 'cloud_login_status',
        );
      }
    });

    final config = ref.watch(restaurantConfigProvider);
    final cloudStatus = ref.watch(cloudStatusProvider);
    final tables = ref.watch(tablesProvider);
    final kots = ref.watch(kotsProvider);
    final lockoutUntil = ref.watch(authLockoutUntilProvider);
    final lockoutRemaining = _remainingLockout(lockoutUntil);
    _syncLockoutTicker(lockoutUntil);

    final activeTablesCount = tables
        .where(
          (t) =>
              t.status != TableStatus.free ||
              (t.currentSessionId != null && t.currentSessionId!.isNotEmpty),
        )
        .length;
    final openKotsCount = kots.where((k) => k.isActiveOnKds).length;
    final lockoutSecondsLeft = lockoutRemaining == null
        ? 0
        : lockoutRemaining.inSeconds.clamp(1, 3600);

    final t = LoginAppleTokens.of(context);
    final stationLabel = _resolvedStationLabel(config);

    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final h = constraints.maxHeight;

            if (w >= 1024) {
              return _buildPcLayout(
                context,
                width: w,
                height: h,
                restaurantName: config.name,
                logoBase64: config.logoBase64,
                stationLabel: stationLabel,
                cloudStatus: cloudStatus,
                activeTablesCount: activeTablesCount,
                totalTablesCount: tables.length,
                openKotsCount: openKotsCount,
                lockoutSecondsLeft: lockoutSecondsLeft,
              );
            }

            if (w >= 768) {
              return _buildTabletLayout(
                context,
                width: w,
                height: h,
                restaurantName: config.name,
                logoBase64: config.logoBase64,
                stationLabel: stationLabel,
                cloudStatus: cloudStatus,
                activeTablesCount: activeTablesCount,
                totalTablesCount: tables.length,
                openKotsCount: openKotsCount,
                lockoutSecondsLeft: lockoutSecondsLeft,
              );
            }

            return _buildMobileLayout(
              context,
              width: w,
              height: h,
              restaurantName: config.name,
              logoBase64: config.logoBase64,
              cloudStatus: cloudStatus,
              lockoutSecondsLeft: lockoutSecondsLeft,
            );
          },
        ),
      ),
    );
  }

  /// PC Layout (`>= 1024px`): Two columns, 32px page padding, 24px gap,
  /// zero page scroll at 1366x768 and 1920x1080.
  Widget _buildPcLayout(
    BuildContext context, {
    required double width,
    required double height,
    required String restaurantName,
    String? logoBase64,
    required String stationLabel,
    required CloudSyncStatus cloudStatus,
    required int activeTablesCount,
    required int totalTablesCount,
    required int openKotsCount,
    required int lockoutSecondsLeft,
  }) {
    final t = LoginAppleTokens.of(context);
    final isRoomy = height >= 960 && width >= 1480;
    final isCompactHeight = height < 820;
    final padV = isCompactHeight ? 24.0 : 32.0;
    const padH = 32.0;
    const colGap = 24.0;
    final panelWidth = width >= 1200 ? 560.0 : math.min(520.0, width * 0.48);

    // Fluid clock sizing: 152px on roomy 1920x1080, gracefully scales down on
    // 1366x768 and 1024x768 so nothing ever scrolls or clips.
    final double clockSize;
    if (isRoomy) {
      clockSize = 152.0;
    } else if (width >= 1280 && height >= 740) {
      clockSize = 112.0;
    } else {
      clockSize = 88.0;
    }

    final double logoSize = isRoomy ? 128.0 : (isCompactHeight ? 84.0 : 108.0);
    final double brandFontSize = isRoomy ? 36.0 : (isCompactHeight ? 26.0 : 32.0);
    final double keyHeight = isRoomy
        ? 70.0
        : (isCompactHeight ? 52.0 : 62.0);
    final double keyGap = isCompactHeight ? 8.0 : 11.0;
    final double buttonHeight = isCompactHeight ? 48.0 : 54.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left flexible column: Identity, Large Live Clock, Status, Metrics, Utilities
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Top: Prominent transparent Dawatos logo & Station
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MouseRegion(
                      cursor: widget.onOpenLanding != null
                          ? SystemMouseCursors.click
                          : SystemMouseCursors.basic,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onOpenLanding,
                        child: LoginAppleBrandLockup(
                          key: const Key('login_brand_lockup'),
                          emblemWidth: isRoomy
                              ? 96
                              : (isCompactHeight ? 72 : 84),
                          wordmarkHeight: isRoomy
                              ? 52
                              : (isCompactHeight ? 38 : 44),
                          gap: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      stationLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.style(
                        size: 15,
                        weight: FontWeight.w500,
                        color: t.textSecondary,
                      ),
                    ),
                  ],
                ),

                // Middle: Hero Clock + Date/Service + Single Status Card + Live Metrics
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LoginAppleClock(
                        builder: (context, timeText, dateText, servicePeriod) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  timeText,
                                  style: t.style(
                                    size: clockSize,
                                    weight: FontWeight.w300,
                                    height: 0.96,
                                    letterSpacing: -4.0,
                                    tabular: true,
                                  ),
                                ),
                              ),
                              SizedBox(height: isCompactHeight ? 8 : 16),
                              Text(
                                '$dateText  ·  $servicePeriod',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.style(
                                  size: isCompactHeight ? 16 : 19,
                                  weight: FontWeight.w500,
                                  color: t.textSecondary,
                                  tabular: true,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      SizedBox(height: isCompactHeight ? 16 : 24),
                      LoginAppleStatusCard(cloudStatus: cloudStatus),
                      SizedBox(height: isCompactHeight ? 12 : 16),
                      Row(
                        children: [
                          Expanded(
                            child: LoginAppleMetricCard(
                              label: 'Tables live',
                              value: '$activeTablesCount / $totalTablesCount',
                              compact: isCompactHeight,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: LoginAppleMetricCard(
                              label: 'Open KOTs',
                              value: '$openKotsCount',
                              compact: isCompactHeight,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Bottom: Connection button & Theme toggle
                Row(
                  children: [
                    LoginAppleUtilityButton(
                      key: const Key('login_connection_btn'),
                      icon: cloudStatus.isOnline
                          ? LucideIcons.wifi
                          : LucideIcons.wifiOff,
                      label: 'Connection',
                      onTap: () => _openConnectionModal(
                        cloudStatus,
                        restaurantName,
                        asBottomSheet: false,
                      ),
                    ),
                    const SizedBox(width: 12),
                    LoginAppleThemeToggleButton(
                      key: const Key('login_theme_toggle_btn'),
                      showLabel: true,
                      onToggle: _toggleTheme,
                    ),
                    if (widget.onOpenLanding != null) ...[
                      const SizedBox(width: 12),
                      LoginAppleUtilityButton(
                        key: const Key('login_open_landing_btn'),
                        icon: LucideIcons.sparkles,
                        label: 'Overview',
                        onTap: widget.onOpenLanding!,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(width: colGap),

          // Right panel (560px), everything centered cleanly inside a flat 32px card
          SizedBox(
            width: panelWidth,
            child: Container(
              key: const Key('login_right_panel'),
              padding: EdgeInsets.symmetric(
                horizontal: 32,
                vertical: isCompactHeight ? 20 : 32,
              ),
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(
                  LoginAppleTokens.radiusPanel,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: _buildCenteredAuthPanelContent(
                    context,
                    restaurantName: restaurantName,
                    logoBase64: logoBase64,
                    logoSize: logoSize,
                    brandFontSize: brandFontSize,
                    keyHeight: keyHeight,
                    keyGap: keyGap,
                    buttonHeight: buttonHeight,
                    verticalGap: isRoomy
                        ? 20.0
                        : (isCompactHeight ? 12.0 : 16.0),
                    lockoutSecondsLeft: lockoutSecondsLeft,
                    scrollableForm: isCompactHeight,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Tablet Layout (`768-1023px`): Single centered column (compact header,
  /// status, then the sign-in panel).
  Widget _buildTabletLayout(
    BuildContext context, {
    required double width,
    required double height,
    required String restaurantName,
    String? logoBase64,
    required String stationLabel,
    required CloudSyncStatus cloudStatus,
    required int activeTablesCount,
    required int totalTablesCount,
    required int openKotsCount,
    required int lockoutSecondsLeft,
  }) {
    final t = LoginAppleTokens.of(context);
    final isShort = height < 900;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Compact header with transparent Dawatos logo
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: LoginAppleClock(
                      builder: (context, timeText, dateText, servicePeriod) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const LoginAppleBrandLockup(
                              key: Key('login_brand_lockup'),
                              emblemWidth: 62,
                              wordmarkHeight: 33,
                              gap: 11,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$stationLabel · $timeText · $dateText',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.style(
                                size: 13.5,
                                weight: FontWeight.w500,
                                color: t.textSecondary,
                                tabular: true,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  LoginAppleUtilityButton(
                    key: const Key('login_connection_btn'),
                    icon: cloudStatus.isOnline
                        ? LucideIcons.wifi
                        : LucideIcons.wifiOff,
                    label: 'Connection',
                    onTap: () => _openConnectionModal(
                      cloudStatus,
                      restaurantName,
                      asBottomSheet: false,
                    ),
                  ),
                  const SizedBox(width: 8),
                  LoginAppleThemeToggleButton(
                    key: const Key('login_theme_toggle_btn'),
                    showLabel: false,
                    onToggle: _toggleTheme,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Status + live metrics row
              LoginAppleStatusCard(cloudStatus: cloudStatus),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: LoginAppleMetricCard(
                      label: 'Tables live',
                      value: '$activeTablesCount / $totalTablesCount',
                      compact: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LoginAppleMetricCard(
                      label: 'Open KOTs',
                      value: '$openKotsCount',
                      compact: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Centered sign-in panel
              Container(
                key: const Key('login_tablet_panel'),
                padding: EdgeInsets.symmetric(
                  horizontal: 32,
                  vertical: isShort ? 24 : 32,
                ),
                decoration: BoxDecoration(
                  color: t.card,
                  borderRadius: BorderRadius.circular(
                    LoginAppleTokens.radiusPanel,
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: _buildCenteredAuthPanelContent(
                      context,
                      restaurantName: restaurantName,
                      logoBase64: logoBase64,
                      logoSize: isShort ? 92 : 112,
                      brandFontSize: isShort ? 28 : 32,
                      keyHeight: isShort ? 60 : 68,
                      keyGap: 10,
                      buttonHeight: 52,
                      verticalGap: isShort ? 16 : 20,
                      lockoutSecondsLeft: lockoutSecondsLeft,
                      scrollableForm: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Mobile Layout (`< 768px`): `100dvh` safe-area layout, top bar with 48px
  /// logo, tappable status bar -> Connection sheet, segmented control, "Enter
  /// your PIN" + 6 dots, large thumb-reachable keypad (68px keys, scales on
  /// short phones) & full-width Sign in button.
  Widget _buildMobileLayout(
    BuildContext context, {
    required double width,
    required double height,
    required String restaurantName,
    String? logoBase64,
    required CloudSyncStatus cloudStatus,
    required int lockoutSecondsLeft,
  }) {
    final t = LoginAppleTokens.of(context);
    final isShortPhone = height < 720;
    final isTinyPhone = height < 620;
    final double padH = width < 360 ? 16.0 : 20.0;
    final double padV = isTinyPhone ? 8.0 : 12.0;

    // Dynamically size keypad keys so 68px is used on standard phones (390x844)
    // and smoothly reduces on short phones so nothing is ever cut off.
    final double keyHeight;
    if (height >= 790) {
      keyHeight = 66.0;
    } else if (height >= 700) {
      keyHeight = 58.0;
    } else if (height >= 620) {
      keyHeight = 50.0;
    } else {
      keyHeight = 45.0;
    }
    final double keyGap = isShortPhone ? 8.0 : 10.0;
    final hasCustomLogo = logoBase64 != null && logoBase64.trim().isNotEmpty;

    return SizedBox(
      width: width,
      height: height,
      child: Padding(
        padding: EdgeInsets.fromLTRB(padH, padV, padH, padV),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Mobile Top Bar: Prominent transparent Dawatos logo, time & date, theme button
            Row(
              children: [
                Expanded(
                  child: LoginAppleClock(
                    builder: (context, timeText, dateText, _) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LoginAppleBrandLockup(
                            key: const Key('login_brand_lockup'),
                            emblemWidth: isTinyPhone ? 42 : 52,
                            wordmarkHeight: isTinyPhone ? 22 : 28,
                            gap: 9,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$timeText · $dateText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.style(
                              size: 12,
                              weight: FontWeight.w500,
                              color: t.textSecondary,
                              tabular: true,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                LoginAppleThemeToggleButton(
                  key: const Key('login_theme_toggle_btn'),
                  showLabel: false,
                  onToggle: _toggleTheme,
                ),
              ],
            ),
            SizedBox(height: isTinyPhone ? 8 : 12),

            // 2. Status bar (tap to open Connection bottom sheet)
            LoginAppleStatusCard(
              key: const Key('login_connection_btn'),
              cloudStatus: cloudStatus,
              compact: true,
              onTap: () => _openConnectionModal(
                cloudStatus,
                restaurantName,
                asBottomSheet: true,
              ),
            ),
            SizedBox(height: isTinyPhone ? 10 : 14),

            // 3. Magnetic slider segmented control (PIN / Password / Owner)
            LoginAppleSegmentedControl(
              selectedIndex: _authMode.index,
              onSelect: (i) => _switchMode(_AuthMode.values[i]),
            ),
            SizedBox(height: isTinyPhone ? 8 : 14),

            // 4. Auth Body (fills remaining 100dvh, keypad anchored for thumb reach)
            Expanded(
              child: _buildAuthModeSwitcher(
                context,
                child: _authMode == _AuthMode.pin
                    ? Focus(
                        key: const ValueKey('mobile_pin_tab'),
                        focusNode: _pinFocusNode,
                        autofocus: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Spacer(),
                            if (hasCustomLogo)
                              LoginAppleRestaurantHeader(
                                key: const Key('login_restaurant_header'),
                                restaurantName: restaurantName,
                                logoBase64: logoBase64,
                                badgeSize: isTinyPhone ? 34 : 46,
                                titleFontSize: isTinyPhone ? 18 : 22,
                                gap: isTinyPhone ? 8 : 10,
                                horizontal: isTinyPhone,
                              )
                            else
                              Text(
                                restaurantName,
                                key: const Key('login_restaurant_header'),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.style(
                                  size: isTinyPhone ? 18 : 22,
                                  weight: FontWeight.w700,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            SizedBox(height: isTinyPhone ? 2 : 4),
                            Text(
                              'Enter your PIN',
                              textAlign: TextAlign.center,
                              style: t.style(
                                size: isTinyPhone ? 13 : 14.5,
                                weight: FontWeight.w500,
                                color: t.textSecondary,
                              ),
                            ),
                            SizedBox(height: isTinyPhone ? 12 : 16),
                            Center(
                              child: LoginApplePinDots(
                                length: _pin.length,
                                hasError:
                                    _errorMessage != null ||
                                    lockoutSecondsLeft > 0,
                                shakeAnimation: _errorShakeCtrl,
                                onTap: () => _pinFocusNode.requestFocus(),
                              ),
                            ),
                            SizedBox(height: isTinyPhone ? 8 : 12),
                            _buildInlineStatusMessage(
                              context,
                              lockoutSecondsLeft: lockoutSecondsLeft,
                              compact: true,
                            ),
                            const Spacer(),
                            LoginAppleKeypad(
                              keyHeight: keyHeight,
                              gap: keyGap,
                              enabled: !_isBusy && lockoutSecondsLeft == 0,
                              canClearOrDelete: _pin.isNotEmpty,
                              activeHardwareKey: _activeHardwareKey,
                              onDigit: (d) {
                                _pinFocusNode.requestFocus();
                                _appendDigit(d);
                              },
                              onClear: () {
                                _pinFocusNode.requestFocus();
                                _clearPin();
                              },
                              onDelete: () {
                                _pinFocusNode.requestFocus();
                                _backspace();
                              },
                            ),
                            SizedBox(height: isTinyPhone ? 10 : 14),
                            LoginApplePrimaryButton(
                              key: const Key('login_pin_submit_btn'),
                              label: lockoutSecondsLeft > 0
                                  ? 'Locked (${lockoutSecondsLeft}s)'
                                  : 'Sign in',
                              height: isTinyPhone ? 48 : 54,
                              isLoading: _isBusy,
                              onPressed:
                                  (_pin.length >= _minPinLength &&
                                      !_isBusy &&
                                      lockoutSecondsLeft == 0)
                                  ? _submitPin
                                  : null,
                            ),
                          ],
                        ),
                      )
                    : SingleChildScrollView(
                        key: ValueKey('mobile_form_${_authMode.name}'),
                        padding: const EdgeInsets.only(top: 8, bottom: 16),
                        child: _authMode == _AuthMode.password
                            ? _buildPasswordTab(
                                context,
                                lockoutSecondsLeft: lockoutSecondsLeft,
                                buttonHeight: 52,
                              )
                            : _buildOwnerTab(
                                context,
                                lockoutSecondsLeft: lockoutSecondsLeft,
                                buttonHeight: 52,
                              ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Centered Sign-in Panel contents shared by PC and Tablet layouts.
  Widget _buildCenteredAuthPanelContent(
    BuildContext context, {
    required String restaurantName,
    String? logoBase64,
    required double logoSize,
    required double brandFontSize,
    required double keyHeight,
    required double keyGap,
    required double buttonHeight,
    required double verticalGap,
    required int lockoutSecondsLeft,
    required bool scrollableForm,
  }) {
    final t = LoginAppleTokens.of(context);

    final Widget authBody;
    if (_authMode == _AuthMode.pin) {
      authBody = Focus(
        key: const ValueKey('auth_mode_pin_pane'),
        focusNode: _pinFocusNode,
        autofocus: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: LoginApplePinDots(
                length: _pin.length,
                hasError: _errorMessage != null || lockoutSecondsLeft > 0,
                shakeAnimation: _errorShakeCtrl,
                onTap: () => _pinFocusNode.requestFocus(),
              ),
            ),
            SizedBox(height: verticalGap * 0.5),
            _buildInlineStatusMessage(
              context,
              lockoutSecondsLeft: lockoutSecondsLeft,
              compact: verticalGap < 16,
            ),
            SizedBox(height: verticalGap * 0.6),
            LoginAppleKeypad(
              keyHeight: keyHeight,
              gap: keyGap,
              enabled: !_isBusy && lockoutSecondsLeft == 0,
              canClearOrDelete: _pin.isNotEmpty,
              activeHardwareKey: _activeHardwareKey,
              onDigit: (d) {
                _pinFocusNode.requestFocus();
                _appendDigit(d);
              },
              onClear: () {
                _pinFocusNode.requestFocus();
                _clearPin();
              },
              onDelete: () {
                _pinFocusNode.requestFocus();
                _backspace();
              },
            ),
            SizedBox(height: verticalGap),
            LoginApplePrimaryButton(
              key: const Key('login_pin_submit_btn'),
              label: lockoutSecondsLeft > 0
                  ? 'Locked (${lockoutSecondsLeft}s)'
                  : 'Sign in',
              height: buttonHeight,
              isLoading: _isBusy,
              onPressed:
                  (_pin.length >= _minPinLength &&
                      !_isBusy &&
                      lockoutSecondsLeft == 0)
                  ? _submitPin
                  : null,
            ),
          ],
        ),
      );
    } else {
      final form = _authMode == _AuthMode.password
          ? _buildPasswordTab(
              context,
              lockoutSecondsLeft: lockoutSecondsLeft,
              buttonHeight: buttonHeight,
            )
          : _buildOwnerTab(
              context,
              lockoutSecondsLeft: lockoutSecondsLeft,
              buttonHeight: buttonHeight,
            );
      authBody = KeyedSubtree(
        key: ValueKey('auth_mode_${_authMode.name}_pane'),
        child: scrollableForm
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: SingleChildScrollView(child: form),
              )
            : form,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        LoginAppleRestaurantHeader(
          key: const Key('login_restaurant_header'),
          restaurantName: restaurantName,
          logoBase64: logoBase64,
          badgeSize: logoSize,
          titleFontSize: brandFontSize,
          gap: verticalGap * 0.5,
        ),
        SizedBox(height: verticalGap),
        LoginAppleSegmentedControl(
          selectedIndex: _authMode.index,
          onSelect: (i) => _switchMode(_AuthMode.values[i]),
        ),
        SizedBox(height: verticalGap),
        _buildAuthModeSwitcher(
          context,
          animateSize: true,
          child: authBody,
        ),
        SizedBox(height: verticalGap * 0.85),
        Text(
          'Locks after 15 minutes of inactivity',
          textAlign: TextAlign.center,
          style: t.style(
            size: 12.5,
            weight: FontWeight.w400,
            color: t.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildInlineStatusMessage(
    BuildContext context, {
    required int lockoutSecondsLeft,
    required bool compact,
  }) {
    final t = LoginAppleTokens.of(context);
    final Widget child;
    if (lockoutSecondsLeft > 0) {
      child = LoginAppleMessageBanner(
        key: ValueKey('lockout_$lockoutSecondsLeft'),
        message: 'Sign-in temporarily locked (${lockoutSecondsLeft}s)',
        isLockout: true,
      );
    } else if (_errorMessage != null && _errorMessage!.trim().isNotEmpty) {
      child = Semantics(
        key: ValueKey('err_$_errorMessage'),
        liveRegion: true,
        label: _errorMessage!,
        child: Text(
          _errorMessage!,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.style(
            size: 13.5,
            weight: FontWeight.w500,
            color: t.errorFg,
          ),
        ),
      );
    } else {
      child = SizedBox(
        key: const ValueKey('pin_msg_empty'),
        height: compact ? 18 : 20,
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: compact ? 20 : 24),
      child: Center(
        child: AnimatedSwitcher(
          duration: PgMotion.duration(context, LoginAppleTokens.fastDuration),
          child: child,
        ),
      ),
    );
  }

  Widget _buildPasswordTab(
    BuildContext context, {
    required int lockoutSecondsLeft,
    required double buttonHeight,
  }) {
    final t = LoginAppleTokens.of(context);
    final disabled = _isBusy || lockoutSecondsLeft > 0;

    return Form(
      key: _passwordFormKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            key: const Key('login_username_field'),
            controller: _usernameCtrl,
            enabled: !disabled,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) => _passwordFocusNode.requestFocus(),
            style: t.style(size: 15),
            decoration: t.inputDecoration(
              labelText: 'Username',
              hintText: 'Enter staff username',
            ),
            validator: PgValidators.username,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('login_password_field'),
            focusNode: _passwordFocusNode,
            controller: _passwordCtrl,
            enabled: !disabled,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) {
              if (!disabled) _submitPassword();
            },
            style: t.style(size: 15),
            decoration: t.inputDecoration(
              labelText: 'Password',
              hintText: 'Enter password',
              suffixIcon: IconButton(
                constraints: const BoxConstraints(
                  minWidth: LoginAppleTokens.minTouch,
                  minHeight: LoginAppleTokens.minTouch,
                ),
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 18,
                  color: t.textSecondary,
                ),
              ),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Password is required.';
              }
              return null;
            },
          ),
          if (lockoutSecondsLeft > 0) ...[
            const SizedBox(height: 12),
            LoginAppleMessageBanner(
              message: 'Sign-in temporarily locked (${lockoutSecondsLeft}s)',
              isLockout: true,
            ),
          ] else if (_errorMessage != null &&
              _errorMessage!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            LoginAppleMessageBanner(message: _errorMessage!),
          ],
          const SizedBox(height: 20),
          LoginApplePrimaryButton(
            key: const Key('login_password_submit_btn'),
            label: lockoutSecondsLeft > 0
                ? 'Locked (${lockoutSecondsLeft}s)'
                : 'Sign in',
            height: buttonHeight,
            isLoading: _isBusy,
            onPressed: disabled ? null : _submitPassword,
          ),
        ],
      ),
    );
  }

  Widget _buildOwnerTab(
    BuildContext context, {
    required int lockoutSecondsLeft,
    required double buttonHeight,
  }) {
    final t = LoginAppleTokens.of(context);
    final disabled = _isBusy || lockoutSecondsLeft > 0;

    return Form(
      key: _ownerFormKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            key: const Key('owner_api_url_field'),
            controller: _ownerApiUrlCtrl,
            enabled: !disabled,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            style: t.style(size: 14, tabular: true),
            decoration: t.inputDecoration(
              labelText: 'Cloud API URL',
              hintText: 'https://api.yourrestaurant.in',
            ),
            validator: (value) => PgValidators.cloudUrl(value),
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('owner_email_field'),
            controller: _ownerEmailCtrl,
            enabled: !disabled,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            style: t.style(size: 15),
            decoration: t.inputDecoration(
              labelText: 'Owner Email',
              hintText: 'owner@yourrestaurant.in',
            ),
            validator: (value) {
              final trimmed = (value ?? '').trim();
              if (trimmed.isEmpty || !trimmed.contains('@')) {
                return 'Enter your registered owner email address';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('owner_password_field'),
            controller: _ownerPasswordCtrl,
            enabled: !disabled,
            obscureText: _ownerObscurePassword,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) {
              if (!disabled) _submitOwnerLogin();
            },
            style: t.style(size: 15),
            decoration: t.inputDecoration(
              labelText: 'Owner Password',
              hintText: 'Enter your website account password',
              suffixIcon: IconButton(
                constraints: const BoxConstraints(
                  minWidth: LoginAppleTokens.minTouch,
                  minHeight: LoginAppleTokens.minTouch,
                ),
                tooltip: _ownerObscurePassword
                    ? 'Show password'
                    : 'Hide password',
                onPressed: () => setState(
                  () => _ownerObscurePassword = !_ownerObscurePassword,
                ),
                icon: Icon(
                  _ownerObscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 18,
                  color: t.textSecondary,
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
          if (lockoutSecondsLeft > 0) ...[
            const SizedBox(height: 12),
            LoginAppleMessageBanner(
              message: 'Sign-in temporarily locked (${lockoutSecondsLeft}s)',
              isLockout: true,
            ),
          ] else if (_errorMessage != null &&
              _errorMessage!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            LoginAppleMessageBanner(message: _errorMessage!),
          ],
          const SizedBox(height: 20),
          LoginApplePrimaryButton(
            key: const Key('owner_login_submit_btn'),
            label: lockoutSecondsLeft > 0
                ? 'Locked (${lockoutSecondsLeft}s)'
                : 'Sign In & Pair Device',
            height: buttonHeight,
            isLoading: _isBusy,
            onPressed: disabled ? null : _submitOwnerLogin,
          ),
        ],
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
    final t = LoginAppleTokens.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = screenWidth < 500 ? screenWidth - 24 : 460.0;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: screenWidth < 400 ? 12 : 24,
        vertical: 24,
      ),
      backgroundColor: t.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LoginAppleTokens.radiusPanel),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 20, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pair Terminal with Cloud',
                            style: t.style(
                              size: 20,
                              weight: FontWeight.w700,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Scan the admin Pairing QR or enter your restaurant code.',
                            style: t.style(size: 13, color: t.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    LoginAppleUtilityButton(
                      icon: LucideIcons.x,
                      semanticsLabel: 'Close pairing dialog',
                      useCardSurface: false,
                      onTap: _isConnecting
                          ? () {}
                          : () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: t.hairline),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null) ...[
                          LoginAppleMessageBanner(message: _error!),
                          const SizedBox(height: 16),
                        ],
                        LoginApplePrimaryButton(
                          key: const Key('login_pair_scan_qr_btn'),
                          label: 'Scan Pair Staff Device QR',
                          isLoading: _isConnecting,
                          onPressed: _isConnecting ? null : _scanPairingQr,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(child: Divider(color: t.hairline)),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                'OR PAIR WITH CODE',
                                style: t.style(
                                  size: 11,
                                  weight: FontWeight.w600,
                                  color: t.textSecondary,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                            Expanded(child: Divider(color: t.hairline)),
                          ],
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          key: const Key('pair_cloud_url_field'),
                          controller: _apiUrlCtrl,
                          enabled: !_isConnecting,
                          autocorrect: false,
                          style: t.style(size: 14, tabular: true),
                          decoration: t.inputDecoration(
                            labelText: 'Cloud API Base URL',
                            hintText: 'https://api.yourrestaurant.com',
                          ),
                          validator: (v) => PgValidators.cloudUrl(v),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('pair_code_field'),
                          controller: _pairingCodeCtrl,
                          enabled: !_isConnecting,
                          autocorrect: false,
                          textCapitalization: TextCapitalization.characters,
                          style: t.style(
                            size: 15,
                            weight: FontWeight.w600,
                            tabular: true,
                          ),
                          decoration: t.inputDecoration(
                            labelText: 'Restaurant Pairing Code',
                            hintText: 'DAWAT-2026',
                          ),
                          validator: PgValidators.pairingCode,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const Key('pair_device_name_field'),
                          controller: _deviceNameCtrl,
                          enabled: !_isConnecting,
                          style: t.style(size: 15),
                          decoration: t.inputDecoration(
                            labelText: 'Terminal Name (Optional)',
                            hintText: 'Counter PC / Waiter Phone',
                          ),
                          onFieldSubmitted: (_) => _pairManual(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: t.hairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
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
                      variant: PgButtonVariant.primary,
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
  MobileScannerController? _scannerController;
  final TextEditingController _pasteCtrl = TextEditingController();
  bool _handled = false;

  bool get _supportsNativeCamera =>
      !PgMotion.isTestEnvironment &&
      (kIsWeb ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void initState() {
    super.initState();
    if (_supportsNativeCamera) {
      _scannerController = MobileScannerController();
    }
  }

  @override
  void dispose() {
    _scannerController?.dispose();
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
    final t = LoginAppleTokens.of(context);
    return AlertDialog(
      backgroundColor: t.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LoginAppleTokens.radiusPanel),
      ),
      title: Text(
        'Scan Pair Staff Device QR',
        style: t.style(size: 19, weight: FontWeight.w700),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(LoginAppleTokens.radiusCard),
              child: SizedBox(
                height: 220,
                child: _supportsNativeCamera
                    ? MobileScanner(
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
                        errorBuilder: (context, error) =>
                            _cameraFallbackBox(t),
                      )
                    : _cameraFallbackBox(t),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _pasteCtrl,
              style: t.style(size: 13.5, tabular: true),
              decoration: t.inputDecoration(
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

  Widget _cameraFallbackBox(LoginAppleTokens t) {
    return Container(
      color: t.fill,
      padding: const EdgeInsets.all(20),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.cameraOff, size: 28, color: t.textSecondary),
          const SizedBox(height: 12),
          Text(
            'Camera scanner unavailable on this device.',
            textAlign: TextAlign.center,
            style: t.style(size: 14, weight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Paste the Dawatos pairing link or JSON payload below.',
            textAlign: TextAlign.center,
            style: t.style(size: 12.5, color: t.textSecondary),
          ),
        ],
      ),
    );
  }
}
