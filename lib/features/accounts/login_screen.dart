import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/branding/branding.dart';
import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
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

enum _AuthMode { pin, password }

/// Executive split-screen POS authentication & shift-change console.
///
/// Supports Quick Staff PIN, PIN auto-match, Username/Password, brute-force
/// lockout timer, local audit logging, Live Web Menu telemetry, and Light/Dark
/// theme switching.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.onLoginSuccess,
    this.onOpenWebMenuSettings,
  });

  /// Optional callback invoked after sign-in succeeds.
  /// Defaults to `context.go(defaultRouteForUser(user))`.
  final ValueChanged<UserAccount>? onLoginSuccess;

  /// Optional callback when tapping the Live Web Menu status control.
  final VoidCallback? onOpenWebMenuSettings;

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
      duration: const Duration(milliseconds: 300),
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

  KeyEventResult _handlePinKeyEvent(FocusNode node, KeyEvent event) {
    final isTopRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (_authMode != _AuthMode.pin ||
        !isTopRoute ||
        _hasEditableFocus ||
        event is! KeyDownEvent) {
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
      return;
    }

    final accounts = ref.read(accountsProvider);
    final selected = _selectedAccountId == null
        ? null
        : accounts.where((a) => a.id == _selectedAccountId).firstOrNull;

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    final repo = ref.read(appDataProvider.notifier);
    final authed = selected != null
        ? await repo.loginWithPin(username: selected.username, pin: _pin)
        : await repo.loginByPinOnly(_pin);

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
            : 'Invalid credentials or account unavailable.';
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
          subtitle: 'Verify your PIN and staff profile',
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

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    final authed = await ref
        .read(appDataProvider.notifier)
        .loginWithPassword(username: username, password: password);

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
            : 'Invalid credentials or account unavailable.';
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
          subtitle: 'Invalid username or password',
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

  void _toggleTheme({BuildContext? originContext}) {
    final toggleCtx = originContext ?? context;
    final platformBrightness = MediaQuery.platformBrightnessOf(toggleCtx);
    void performToggle() {
      ref
          .read(themeModeProvider.notifier)
          .toggle(platformBrightness: platformBrightness);
    }

    PgThemeReveal.trigger(toggleCtx, onSwitchTheme: performToggle);
  }

  void _handleStatusTap(RestaurantConfig config) {
    if (widget.onOpenWebMenuSettings != null) {
      widget.onOpenWebMenuSettings!();
      return;
    }
    final tokens = context.pgTokens;
    final pendingCount = config.pendingMenuChanges.length;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              LucideIcons.globe,
              size: 20,
              color: pendingCount > 0 ? tokens.secondary : tokens.success,
            ),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(child: Text('Live Hosted Web Menu')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoRow(
                label: 'Terminal',
                value: config.terminalName,
              ),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                label: 'Hosted URL',
                value: config.normalizedHostedMenuUrl.isEmpty
                    ? 'Not configured'
                    : config.normalizedHostedMenuUrl,
                mono: true,
              ),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                label: 'Menu Version',
                value: config.liveMenuVersion > 0
                    ? 'v${config.liveMenuVersion}'
                    : 'Not pushed yet',
              ),
              const SizedBox(height: AppSpacing.sm),
              _InfoRow(
                label: 'Pending Changes',
                value: pendingCount == 0
                    ? 'All changes synced'
                    : '$pendingCount waiting to push',
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Guests scan any table QR to browse the live hosted web menu and build their cart, then show their Order QR for your waiter to confirm into KOT.',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(restaurantConfigProvider);
    final allAccounts = ref.watch(accountsProvider);
    final tables = ref.watch(tablesProvider);
    final kots = ref.watch(kotsProvider);
    final lockoutUntil = ref.watch(authLockoutUntilProvider);

    final activeAccounts = allAccounts.where((a) => a.isActive).toList();
    final lockoutRemaining = _remainingLockout(lockoutUntil);
    _syncLockoutTicker(lockoutUntil);

    if (_selectedAccountId != null &&
        !activeAccounts.any((a) => a.id == _selectedAccountId)) {
      _selectedAccountId = null;
    }

    final liveMenuStatus = LiveWebMenuStatus(
      hostedUrl: config.normalizedHostedMenuUrl,
      pendingChangesCount: config.pendingMenuChanges.length,
      liveVersion: config.liveMenuVersion,
    );

    final activeTablesCount = tables
        .where(
          (t) =>
              t.status != TableStatus.free ||
              (t.currentSessionId != null && t.currentSessionId!.isNotEmpty),
        )
        .length;
    final openKotsCount = kots.where((k) => k.isActiveOnKds).length;
    final baseTheme = Theme.of(context);
    final brandTokens = _brandTokens(context.pgTokens);
    final brandTheme = baseTheme.copyWith(
      colorScheme: baseTheme.colorScheme.copyWith(
        primary: brandTokens.primary,
        onPrimary: brandTokens.onPrimary,
        secondary: brandTokens.secondary,
      ),
      extensions: <ThemeExtension<dynamic>>[brandTokens],
    );

    return Theme(
      data: brandTheme,
      child: Builder(
        builder: (themeCtx) {
          final tokens = themeCtx.pgTokens;
          return Scaffold(
            backgroundColor: tokens.canvas,
            body: LoginBackdrop(
              child: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktopSplit = constraints.maxWidth >= 960;

                    final themePill = Builder(
                      builder: (btnCtx) => _ThemeTogglePill(
                        key: const Key('login_theme_toggle_btn'),
                        isDark: tokens.isDark,
                        compact: false,
                        shortLabel: !isDesktopSplit,
                        onTap: () => _toggleTheme(originContext: btnCtx),
                      ),
                    );

                    final replayIntroPill = _ReplayIntroPill(
                      compact: !isDesktopSplit,
                      onTap: () => DawatosIntroGate.replay(themeCtx),
                    );

                    if (isDesktopSplit) {
                      return Stack(
                        children: [
                          Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xxl,
                                vertical: AppSpacing.xl,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1120,
                                ),
                                child: IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        flex: 46,
                                        child: PgFadeSlideIn(
                                          beginOffset: const Offset(-26, 0),
                                          duration: const Duration(
                                            milliseconds: 620,
                                          ),
                                          child: LoginTerminalPanel(
                                            restaurantName: config.name,
                                            restaurantLogoBase64:
                                                config.logoBase64,
                                            stationName: config.terminalName,
                                            liveMenuStatus: liveMenuStatus,
                                            activeTablesCount:
                                                activeTablesCount,
                                            totalTablesCount: tables.length,
                                            openKotsCount: openKotsCount,
                                            onStatusTap: () =>
                                                _handleStatusTap(config),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 28),
                                      Expanded(
                                        flex: 54,
                                        child: PgFadeSlideIn(
                                          beginOffset: const Offset(26, 0),
                                          delay: const Duration(
                                            milliseconds: 120,
                                          ),
                                          duration: const Duration(
                                            milliseconds: 620,
                                          ),
                                          child: _buildAuthConsoleCard(
                                            themeCtx,
                                            activeAccounts: activeAccounts,
                                            lockoutRemaining: lockoutRemaining,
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
                            top: AppSpacing.lg,
                            right: AppSpacing.xl,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                replayIntroPill,
                                const SizedBox(width: AppSpacing.sm),
                                themePill,
                              ],
                            ),
                          ),
                        ],
                      );
                    }

                    final pagePad = PgScreenMetrics.pagePaddingFor(
                      constraints.maxWidth,
                    );
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        pagePad.left,
                        AppSpacing.sm,
                        pagePad.right,
                        pagePad.bottom,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  replayIntroPill,
                                  const Spacer(),
                                  themePill,
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              PgFadeSlideIn(
                                beginOffset: const Offset(0, -14),
                                duration: const Duration(milliseconds: 560),
                                child: LoginCompactTerminalHeader(
                                  restaurantName: config.name,
                                  restaurantLogoBase64: config.logoBase64,
                                  liveMenuStatus: liveMenuStatus,
                                  activeTablesCount: activeTablesCount,
                                  totalTablesCount: tables.length,
                                  openKotsCount: openKotsCount,
                                  onStatusTap: () => _handleStatusTap(config),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              PgFadeSlideIn(
                                beginOffset: const Offset(0, 22),
                                delay: const Duration(milliseconds: 140),
                                duration: const Duration(milliseconds: 600),
                                child: _buildAuthConsoleCard(
                                  themeCtx,
                                  activeAccounts: activeAccounts,
                                  lockoutRemaining: lockoutRemaining,
                                ),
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
        },
      ),
    );
  }

  /// Dawatos brand accents (navy / indigo on light, periwinkle on dark) layered
  /// over the shared Apple-HIG tokens so the console matches the logo.
  PgDesignTokens _brandTokens(PgDesignTokens base) {
    if (base.isDark) {
      return base.copyWith(
        primary: const Color(0xFF7C9BEA),
        onPrimary: const Color(0xFF0B1A36),
        primaryPressed: const Color(0xFF9DB4F2),
        primaryTint: const Color(0xFF16264A),
        secondary: DawatosColors.amberLight,
        secondaryTint: const Color(0xFF3A2A14),
      );
    }
    return base.copyWith(
      primary: DawatosColors.indigo,
      onPrimary: Colors.white,
      primaryPressed: DawatosColors.navy,
      primaryTint: const Color(0xFFE9EEFB),
      secondary: DawatosColors.amber,
      secondaryTint: const Color(0xFFFFF1DE),
    );
  }

  Widget _buildAuthConsoleCard(
    BuildContext context, {
    required List<UserAccount> activeAccounts,
    required Duration? lockoutRemaining,
  }) {
    final tokens = context.pgTokens;
    final selectedUser = _selectedAccountId == null
        ? null
        : activeAccounts.where((a) => a.id == _selectedAccountId).firstOrNull;
    final lockoutSecondsLeft = lockoutRemaining == null
        ? 0
        : lockoutRemaining.inSeconds.clamp(1, 3600);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      decoration: BoxDecoration(
        color: tokens.surfaceCard.withValues(alpha: tokens.isDark ? 0.84 : 0.92),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: tokens.isDark
              ? tokens.border
              : tokens.border.withValues(alpha: 0.7),
        ),
        boxShadow: tokens.cardShadow(
          elevated: true,
          reducedMotion: PgMotion.reduced(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Brand accent (navy -> indigo -> amber), echoing the logo palette.
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 56,
              height: 4,
              margin: const EdgeInsets.only(bottom: AppSpacing.md),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: const LinearGradient(
                  colors: [
                    DawatosColors.indigo,
                    DawatosColors.amber,
                  ],
                ),
              ),
            ),
          ),
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Staff Sign In',
                      style: AppTextStyles.h2.copyWith(
                        color: tokens.textPrimary,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Select staff profile or enter your quick access PIN',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isUnlockSuccess)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primaryTint,
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.check,
                        size: 14,
                        color: tokens.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Unlocked',
                        style: AppTextStyles.caption.copyWith(
                          color: tokens.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),

          const SizedBox(height: AppSpacing.lg),

          // Authentic iOS / macOS segmented control
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: tokens.surfaceLowest,
              borderRadius: BorderRadius.circular(11),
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
              ],
            ),
          ),

          const SizedBox(height: AppSpacing.lg),

          AnimatedSwitcher(
            duration: PgMotion.duration(
              context,
              const Duration(milliseconds: 220),
            ),
            switchInCurve: PgMotion.standardEasing,
            switchOutCurve: PgMotion.standardEasing,
            child: _authMode == _AuthMode.pin
                ? Column(
                    key: const ValueKey('auth_mode_pin_pane'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LoginStaffSelector(
                        accounts: activeAccounts,
                        selectedAccountId: _selectedAccountId,
                        onSelectAccount: _selectAccountId,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Focus(
                        focusNode: _pinFocusNode,
                        onKeyEvent: _handlePinKeyEvent,
                        child: AnimatedBuilder(
                          animation: _errorShakeCtrl,
                          builder: (context, child) => child!,
                          child: LoginPinPad(
                            pin: _pin,
                            selectedUser: selectedUser,
                            isBusy: _isBusy,
                            hasError: _errorMessage != null,
                            errorMessage: _errorMessage,
                            lockoutSecondsLeft: lockoutSecondsLeft,
                            shakeAnimation: _errorShakeCtrl,
                            onDigitPressed: _appendDigit,
                            onClear: _clearPin,
                            onBackspace: _backspace,
                            onSubmit: _submitPin,
                          ),
                        ),
                      ),
                    ],
                  )
                : KeyedSubtree(
                    key: const ValueKey('auth_mode_password_pane'),
                    child: LoginPasswordForm(
                      formKey: _passwordFormKey,
                      usernameController: _usernameCtrl,
                      passwordController: _passwordCtrl,
                      obscurePassword: _obscurePassword,
                      isBusy: _isBusy,
                      lockoutSecondsLeft: lockoutSecondsLeft,
                      errorMessage: _errorMessage,
                      onToggleObscure: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      onSubmit: _submitPassword,
                    ),
                  ),
          ),

          const SizedBox(height: AppSpacing.lg),
          Text(
            'Auto-lock active (15m) • Keyboard 0-9 supported',
            style: AppTextStyles.caption.copyWith(
              color: tokens.textMuted,
              fontSize: 11.5,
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
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        decoration: BoxDecoration(
          color: selected
              ? (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceCard)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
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
                size: 14,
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
    this.compact = false,
    this.shortLabel = false,
  });

  final bool isDark;
  final VoidCallback onTap;

  /// Icon-only variant when desired.
  final bool compact;

  /// Uses concise `'Light'` / `'Dark'` label on narrow viewports.
  final bool shortLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final label = shortLabel
        ? (isDark ? 'Light' : 'Dark')
        : (isDark ? 'Light Mode' : 'Dark Mode');
    final icon = AnimatedSwitcher(
      duration: PgMotion.duration(context, const Duration(milliseconds: 380)),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, anim) => RotationTransition(
        turns: Tween<double>(begin: 0.5, end: 1.0).animate(anim),
        child: ScaleTransition(
          scale: anim,
          child: FadeTransition(opacity: anim, child: child),
        ),
      ),
      child: Icon(
        isDark ? LucideIcons.sun : LucideIcons.moon,
        key: ValueKey<bool>(isDark),
        size: compact ? 18 : 15,
        color: isDark ? tokens.secondary : tokens.primary,
      ),
    );
    return Tooltip(
      message: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
      child: PgAsyncInkWell(
        onTap: onTap,
        debounceCooldown: Duration.zero,
        borderRadius: AppRadius.pillBorder,
        showProgressBar: false,
        child: Container(
          padding: compact
              ? const EdgeInsets.all(11)
              : const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: 8,
                ),
          decoration: BoxDecoration(
            color: tokens.surfaceCard.withValues(alpha: 0.92),
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: tokens.isDark
                  ? tokens.border
                  : tokens.border.withValues(alpha: 0.6),
            ),
            boxShadow: tokens.cardShadow(
              elevated: false,
              reducedMotion: PgMotion.reduced(context),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              if (!compact) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReplayIntroPill extends StatelessWidget {
  const _ReplayIntroPill({required this.onTap, this.compact = false});

  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Tooltip(
      message: 'Play Dawatos intro animation',
      child: PgAsyncInkWell(
        onTap: onTap,
        debounceCooldown: Duration.zero,
        borderRadius: AppRadius.pillBorder,
        showProgressBar: false,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : AppSpacing.md,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: tokens.surfaceCard.withValues(alpha: 0.88),
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: tokens.isDark
                  ? tokens.border
                  : tokens.border.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DawatosAppIcon(size: 18, shadow: false),
              const SizedBox(width: 6),
              Text(
                compact ? 'Dawatos' : 'Replay Intro',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                LucideIcons.sparkles,
                size: 12,
                color: DawatosColors.amber,
              ),
            ],
          ),
        ),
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
