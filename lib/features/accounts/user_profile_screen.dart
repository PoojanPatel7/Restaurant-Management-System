import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';

/// Personal Account & Preferences screen (`/my-profile`) accessible to every
/// authenticated staff role directly from the PC header Profile pill or Mobile
/// More sheet.
class UserProfileScreen extends ConsumerStatefulWidget {
  const UserProfileScreen({super.key});

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen> {
  final TextEditingController _displayNameCtrl = TextEditingController();
  final TextEditingController _newPinCtrl = TextEditingController();
  final TextEditingController _newPasswordCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _savingProfile = false;
  bool _savingCredentials = false;
  String? _seededUserId;

  @override
  void dispose() {
    _displayNameCtrl.dispose();
    _newPinCtrl.dispose();
    _newPasswordCtrl.dispose();
    super.dispose();
  }

  void _syncInitialFields(UserAccount? user) {
    if (user == null || _seededUserId == user.id) return;
    _seededUserId = user.id;
    _displayNameCtrl.text = user.displayName;
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _saveDisplayName(UserAccount user) async {
    final trimmed = _displayNameCtrl.text.trim();
    if (trimmed.isEmpty) {
      PgToast.warning(context, 'Display name cannot be empty.');
      return;
    }
    if (trimmed == user.displayName) {
      PgToast.info(context, 'No profile name changes to save.');
      return;
    }
    setState(() => _savingProfile = true);
    try {
      await ref
          .read(appDataProvider.notifier)
          .upsertAccount(user.copyWith(displayName: trimmed));
      if (!mounted) return;
      PgToast.success(
        context,
        'Profile Updated',
        subtitle: 'Display name saved as $trimmed',
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } catch (e) {
      if (mounted) PgToast.error(context, e.toString());
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _saveCredentials(UserAccount user) async {
    final pin = _newPinCtrl.text.trim();
    final password = _newPasswordCtrl.text;
    if (pin.isEmpty && password.isEmpty) {
      PgToast.warning(
        context,
        'Enter a new 4–6 digit PIN or password to update.',
      );
      return;
    }
    if (pin.isNotEmpty) {
      final err = PgValidators.pin(pin);
      if (err != null) {
        PgToast.warning(context, err);
        return;
      }
    }
    if (password.isNotEmpty) {
      final err = PgValidators.password(password);
      if (err != null) {
        PgToast.warning(context, err);
        return;
      }
    }

    setState(() => _savingCredentials = true);
    try {
      var next = user;
      if (pin.isNotEmpty) {
        final salt = SecurityUtils.generateSalt();
        next = next.copyWith(
          pinSalt: salt,
          pinHash: SecurityUtils.hashSecret(pin, salt),
        );
      }
      if (password.isNotEmpty) {
        final salt = SecurityUtils.generateSalt();
        next = next.copyWith(
          passwordSalt: salt,
          passwordHash: SecurityUtils.hashSecret(password, salt),
        );
      }
      await ref
          .read(appDataProvider.notifier)
          .upsertAccount(
            next,
            plainPin: pin.isNotEmpty ? pin : null,
            plainPassword: password.isNotEmpty ? password : null,
          );
      if (!mounted) return;
      _newPinCtrl.clear();
      _newPasswordCtrl.clear();
      PgToast.success(
        context,
        'Security Credentials Updated',
        subtitle: pin.isNotEmpty && password.isNotEmpty
            ? 'PIN and password saved securely'
            : (pin.isNotEmpty ? 'Quick PIN updated' : 'Password updated'),
      );
    } on SyncMutationException catch (e) {
      if (mounted) PgToast.error(context, e.message);
    } catch (e) {
      if (mounted) PgToast.error(context, e.toString());
    } finally {
      if (mounted) setState(() => _savingCredentials = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final themeMode = ref.watch(themeModeProvider);
    final cloud = state.cloudStatus;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);

    _syncInitialFields(user);

    if (user == null) {
      return Center(
        child: Text(
          'Sign in to manage profile settings.',
          style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
        ),
      );
    }

    final canEditOwnAccount =
        user.role == UserRole.admin || user.permissions.canManageAccounts;
    final canOpenRestoProfile = canAccessRoute(user, AppRoutes.profile);
    final canOpenCloud = canAccessRoute(user, AppRoutes.cloud);

    final statusColor = cloud.isOnline
        ? tokens.lanOnlineColor
        : (cloud.isPaired ? tokens.lanWarningColor : tokens.lanOfflineColor);
    final cloudTitle = switch (cloud.mode) {
      AppMode.cloudOnline => 'Cloud Sync Live',
      AppMode.offlineCounter =>
        cloud.isPaired ? 'Offline Counter Outbox' : 'Local Standalone Mode',
      AppMode.unpaired => 'Local Standalone Mode',
    };

    final permissionItems = <(String label, bool enabled)>[
      ('Direct Counter Billing', user.role == UserRole.admin || user.permissions.canMakeDirectBill),
      ('Apply Discounts', user.role == UserRole.admin || user.permissions.canApplyDiscount),
      ('Void Order Items', user.role == UserRole.admin || user.permissions.canVoidItem),
      ('Edit Menu & Pricing', user.role == UserRole.admin || user.permissions.canEditMenu),
      ('Manage Floor Tables', user.role == UserRole.admin || user.permissions.canManageTables),
      ('Verify Guest QR Orders', user.role == UserRole.admin || user.permissions.canVerifyCustomerSession),
      ('Close Table Sessions', user.role == UserRole.admin || user.permissions.canCloseSession),
      ('Reports & P&L', user.role == UserRole.admin || user.permissions.canAccessReports),
      ('Staff & RBAC Admin', user.role == UserRole.admin || user.permissions.canManageAccounts),
      ('Backups & Cloud Ops', user.role == UserRole.admin || user.permissions.canManageWebMenuAndBackups),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);

        final identityCard = _ProfileSurfaceCard(
          child: Row(
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      agave.withValues(alpha: tokens.isDark ? 0.28 : 0.18),
                      brass.withValues(alpha: tokens.isDark ? 0.22 : 0.14),
                    ],
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: agave.withValues(alpha: 0.45),
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  _initials(user.displayName),
                  style: AppTextStyles.display.copyWith(
                    fontSize: 24,
                    color: agave,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          user.displayName,
                          style: AppTextStyles.h1.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        PgBadge(
                          label: user.role.label,
                          tone: PgBadgeTone.brand,
                        ),
                        PgBadge(
                          label: user.isActive ? 'Active Session' : 'Inactive',
                          tone: user.isActive
                              ? PgBadgeTone.success
                              : PgBadgeTone.danger,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '@${user.username} · ${state.config.name} · Member since ${PgFormatters.date(user.createdAt)}',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

        final appearanceCard = _ProfileSurfaceCard(
          title: 'Appearance & Theme',
          subtitle:
              'Switch smoothly between Light, Dark, and System mode with the Agave Teal & Antique Brass liquid reveal.',
          icon: LucideIcons.sparkles,
          iconColor: brass,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ProfileThemeModeSelector(
                key: const Key('profile_theme_mode_selector'),
                currentMode: themeMode,
                onSelect: (mode) {
                  ref.read(themeModeProvider.notifier).setThemeMode(mode);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Icon(LucideIcons.monitor, size: 14, color: tokens.textMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Saved locally on this terminal · Active palette: ${tokens.isDark ? 'Dark Obsidian' : 'Light Alabaster'}',
                      style: AppTextStyles.caption.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

        final accountSettingsCard = _ProfileSurfaceCard(
          title: 'Account & Security Settings',
          subtitle: canEditOwnAccount
              ? 'Update your display name, quick-unlock PIN, or account password.'
              : 'Account identity & credentials are managed by your restaurant Admin.',
          icon: LucideIcons.shieldCheck,
          iconColor: agave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Display Name',
                style: AppTextStyles.label.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('profile_display_name_field'),
                      controller: _displayNameCtrl,
                      enabled: canEditOwnAccount && !_savingProfile,
                      decoration: const InputDecoration(
                        hintText: 'Your display name',
                      ),
                    ),
                  ),
                  if (canEditOwnAccount) ...[
                    const SizedBox(width: AppSpacing.sm),
                    PgButton(
                      label: 'Save Name',
                      icon: LucideIcons.check,
                      isLoading: _savingProfile,
                      onPressed: () => _saveDisplayName(user),
                    ),
                  ],
                ],
              ),
              if (canEditOwnAccount) ...[
                const SizedBox(height: AppSpacing.lg),
                Divider(color: tokens.hairlineBorder),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Rotate Quick PIN or Password',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('profile_new_pin_field'),
                        controller: _newPinCtrl,
                        enabled: !_savingCredentials,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          labelText: 'New PIN (4–6 digits)',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: TextField(
                        key: const Key('profile_new_password_field'),
                        controller: _newPasswordCtrl,
                        enabled: !_savingCredentials,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'New Password (optional)',
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? LucideIcons.eye
                                  : LucideIcons.eyeOff,
                              size: 16,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Align(
                  alignment: Alignment.centerRight,
                  child: PgButton(
                    label: 'Update Credentials',
                    icon: LucideIcons.keyRound,
                    variant: PgButtonVariant.outline,
                    isLoading: _savingCredentials,
                    onPressed: () => _saveCredentials(user),
                  ),
                ),
              ],
            ],
          ),
        );

        final permissionsCard = _ProfileSurfaceCard(
          title: 'Role Access & Permissions',
          subtitle: 'Effective capabilities for ${user.role.label} on this terminal.',
          icon: LucideIcons.badgeCheck,
          iconColor: tokens.primary,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final perm in permissionItems)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: perm.$2
                        ? tokens.successTint
                        : tokens.surfaceLowest,
                    borderRadius: AppRadius.pillBorder,
                    border: Border.all(
                      color: perm.$2
                          ? tokens.success.withValues(alpha: 0.35)
                          : tokens.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        perm.$2 ? LucideIcons.checkCircle2 : LucideIcons.minusCircle,
                        size: 13,
                        color: perm.$2 ? tokens.success : tokens.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        perm.$1,
                        style: AppTextStyles.caption.copyWith(
                          color: perm.$2
                              ? tokens.textPrimary
                              : tokens.textMuted,
                          fontWeight:
                              perm.$2 ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );

        final terminalSessionCard = _ProfileSurfaceCard(
          title: 'Terminal, Cloud & Session',
          subtitle: 'Live connectivity and quick session actions.',
          icon: LucideIcons.cloud,
          iconColor: statusColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surfaceLowest,
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(color: tokens.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cloudTitle,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: tokens.textPrimary,
                            ),
                          ),
                          Text(
                            cloud.displayEndpoint,
                            style: AppTextStyles.monoSmall.copyWith(
                              color: tokens.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (canOpenCloud)
                      PgButton(
                        label: 'Cloud Hub',
                        variant: PgButtonVariant.outline,
                        onPressed: () => context.go(AppRoutes.cloud),
                      ),
                  ],
                ),
              ),
              if (canOpenRestoProfile) ...[
                const SizedBox(height: AppSpacing.md),
                PgButton(
                  label: 'Open Restaurant Profile & Branding',
                  icon: LucideIcons.store,
                  variant: PgButtonVariant.outline,
                  onPressed: () => context.go(AppRoutes.profile),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: PgButton(
                      key: const Key('profile_lock_terminal_btn'),
                      label: 'Lock Terminal',
                      icon: LucideIcons.lock,
                      variant: PgButtonVariant.outline,
                      onPressed: () async {
                        final confirmed =
                            await PgConfirmDialog.confirmLockTerminal(
                              context,
                              userName: user.displayName,
                            );
                        if (!confirmed || !context.mounted) return;
                        await ref.read(appDataProvider.notifier).lockSession();
                        if (context.mounted) {
                          context.go(AppRoutes.login);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: PgButton(
                      key: const Key('profile_sign_out_btn'),
                      label: 'Sign Out',
                      icon: LucideIcons.logOut,
                      variant: PgButtonVariant.danger,
                      onPressed: () async {
                        final confirmed = await PgConfirmDialog.confirmLogout(
                          context,
                          userName: user.displayName,
                        );
                        if (!confirmed || !context.mounted) return;
                        await ref.read(appDataProvider.notifier).logout();
                        if (context.mounted) {
                          context.go(AppRoutes.login);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

        return SingleChildScrollView(
          padding: pad.copyWith(bottom: pad.bottom + 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  identityCard,
                  const SizedBox(height: AppSpacing.lg),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            children: [
                              accountSettingsCard,
                              const SizedBox(height: AppSpacing.lg),
                              permissionsCard,
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          flex: 5,
                          child: Column(
                            children: [
                              appearanceCard,
                              const SizedBox(height: AppSpacing.lg),
                              terminalSessionCard,
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    appearanceCard,
                    const SizedBox(height: AppSpacing.lg),
                    accountSettingsCard,
                    const SizedBox(height: AppSpacing.lg),
                    permissionsCard,
                    const SizedBox(height: AppSpacing.lg),
                    terminalSessionCard,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProfileSurfaceCard extends StatelessWidget {
  const _ProfileSurfaceCard({
    required this.child,
    this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border),
        boxShadow: tokens.cardShadow(reducedMotion: PgMotion.reduced(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (icon != null) ...[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: (iconColor ?? tokens.primary).withValues(
                        alpha: tokens.isDark ? 0.18 : 0.11,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      icon,
                      size: 17,
                      color: iconColor ?? tokens.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title!,
                        style: AppTextStyles.h3.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: AppTextStyles.caption.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          child,
        ],
      ),
    );
  }
}

class _ProfileThemeModeSelector extends StatelessWidget {
  const _ProfileThemeModeSelector({
    super.key,
    required this.currentMode,
    required this.onSelect,
  });

  final ThemeMode currentMode;
  final ValueChanged<ThemeMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    const options = <(ThemeMode mode, String label, IconData icon)>[
      (ThemeMode.light, 'Light', LucideIcons.sun),
      (ThemeMode.dark, 'Dark', LucideIcons.moon),
      (ThemeMode.system, 'Auto', LucideIcons.laptop),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          for (final opt in options)
            Expanded(
              child: Builder(
                builder: (segCtx) {
                  final selected = currentMode == opt.$1;
                  final accent = opt.$1 == ThemeMode.light
                      ? PgThemeRevealPalette.brassFor(isDark: tokens.isDark)
                      : PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
                  return PgAsyncInkWell(
                    onTap: () {
                      final targetBrightness = switch (opt.$1) {
                        ThemeMode.dark => Brightness.dark,
                        ThemeMode.light => Brightness.light,
                        ThemeMode.system =>
                          MediaQuery.platformBrightnessOf(segCtx),
                      };
                      if (Theme.of(segCtx).brightness == targetBrightness) {
                        onSelect(opt.$1);
                        return;
                      }
                      PgThemeReveal.trigger(
                        segCtx,
                        targetBrightness: targetBrightness,
                        onSwitchTheme: () => onSelect(opt.$1),
                      );
                    },
                    debounceCooldown: Duration.zero,
                    borderRadius: BorderRadius.circular(10),
                    showProgressBar: false,
                    child: AnimatedContainer(
                      duration: PgMotion.duration(context, PgMotion.fast),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? (tokens.isDark
                                  ? tokens.surfaceElevated
                                  : tokens.surfaceCard)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: selected
                            ? Border.all(
                                color: accent.withValues(
                                  alpha: tokens.isDark ? 0.45 : 0.34,
                                ),
                              )
                            : null,
                        boxShadow: selected
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: tokens.isDark ? 0.32 : 0.08,
                                  ),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            opt.$3,
                            size: 15,
                            color: selected ? accent : tokens.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            opt.$2,
                            style: AppTextStyles.caption.copyWith(
                              color: selected
                                  ? tokens.textPrimary
                                  : tokens.textSecondary,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
