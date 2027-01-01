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
import '../settings/widgets/apple_settings_kit.dart';

/// Apple ID-style Personal Account, Credentials, Permissions & Session page
/// (`/my-profile`), accessible to every authenticated staff role.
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
    final cloud = state.cloudStatus;
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    final brass = PgThemeRevealPalette.brassFor(isDark: tokens.isDark);
    const amber = Color(0xFFD97706);

    _syncInitialFields(user);

    if (user == null) {
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: Center(
          child: Text(
            'Sign in to manage account settings.',
            style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
          ),
        ),
      );
    }

    final canEditOwnAccount =
        user.role == UserRole.admin || user.permissions.canManageAccounts;
    final canOpenRestoProfile = canAccessRoute(user, AppRoutes.profile);
    final canOpenCloud = canAccessRoute(user, AppRoutes.cloud);

    final todayStart = DateTime.now();
    final startOfDay = DateTime(todayStart.year, todayStart.month, todayStart.day);
    final myBillsToday = state.bills.where((b) {
      return b.createdByUserId == user.id &&
          !b.isVoided &&
          !b.createdAt.toLocal().isBefore(startOfDay);
    }).length;
    final myKotsToday = state.kots.where((k) {
      return k.createdByUserId == user.id &&
          k.status != KotStatus.voided &&
          !k.createdAt.toLocal().isBefore(startOfDay);
    }).length;

    final statusColor = cloud.isOnline
        ? tokens.success
        : (cloud.isPaired ? amber : tokens.textSecondary);
    final cloudTitle = switch (cloud.mode) {
      AppMode.cloudOnline => 'Cloud Live',
      AppMode.offlineCounter =>
        cloud.isPaired ? 'Offline Outbox' : 'Local Standalone',
      AppMode.unpaired => 'Local Standalone',
    };

    final opsPerms = <(String label, bool enabled)>[
      ('Manage Floor Tables', user.role == UserRole.admin || user.permissions.canManageTables),
      ('Verify Guest QR Orders', user.role == UserRole.admin || user.permissions.canVerifyCustomerSession),
      ('Close Table Sessions', user.role == UserRole.admin || user.permissions.canCloseSession),
      ('Void Order Items', user.role == UserRole.admin || user.permissions.canVoidItem),
    ];
    final billingPerms = <(String label, bool enabled)>[
      ('Direct Counter Billing', user.role == UserRole.admin || user.permissions.canMakeDirectBill),
      ('Apply Discounts', user.role == UserRole.admin || user.permissions.canApplyDiscount),
      ('Edit Menu & Pricing', user.role == UserRole.admin || user.permissions.canEditMenu),
      ('Reports & P&L', user.role == UserRole.admin || user.permissions.canAccessReports),
    ];
    final adminPerms = <(String label, bool enabled)>[
      ('Staff & RBAC Admin', user.role == UserRole.admin || user.permissions.canManageAccounts),
      ('Backups & Cloud Ops', user.role == UserRole.admin || user.permissions.canManageWebMenuAndBackups),
    ];

    return Scaffold(
      key: const Key('user_profile_screen'),
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 920;
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);

            final identityHero = AppleSettingsHeroCard(
              icon: LucideIcons.user,
              accentColor: agave,
              customLeading: Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      agave.withValues(alpha: tokens.isDark ? 0.30 : 0.18),
                      brass.withValues(alpha: tokens.isDark ? 0.22 : 0.12),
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
                    fontSize: 23,
                    color: agave,
                  ),
                ),
              ),
              title: user.displayName,
              subtitle:
                  '@${user.username} · ${state.config.name} · ${state.config.terminalName}',
              badges: [
                AppleStatusPill(
                  label: user.role.label,
                  color: agave,
                ),
                AppleStatusPill(
                  label: 'Active',
                  color: tokens.success,
                  showDot: true,
                ),
                AppleStatusPill(
                  label: user.hasAcceptedAllLegal
                      ? 'Policies Accepted'
                      : '${user.pendingLegalCount} Policy Pending',
                  color: user.hasAcceptedAllLegal ? tokens.success : amber,
                  icon: user.hasAcceptedAllLegal
                      ? LucideIcons.checkCircle2
                      : LucideIcons.alertCircle,
                ),
              ],
            );

            final shiftMetricsStrip = LayoutBuilder(
              builder: (ctx, c) {
                final cols = c.maxWidth >= 700 ? 4 : 2;
                final tileW = (c.maxWidth - (12 * (cols - 1))) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: tileW,
                      child: AppleSettingsMetricTile(
                        label: 'Bills Today',
                        value: '$myBillsToday',
                        icon: LucideIcons.receipt,
                        accentColor: const Color(0xFF007AFF),
                        subtitle: 'Settled by you',
                      ),
                    ),
                    SizedBox(
                      width: tileW,
                      child: AppleSettingsMetricTile(
                        label: 'KOTs Today',
                        value: '$myKotsToday',
                        icon: LucideIcons.chefHat,
                        accentColor: const Color(0xFFFF9500),
                        subtitle: 'Fired to kitchen',
                      ),
                    ),
                    SizedBox(
                      width: tileW,
                      child: AppleSettingsMetricTile(
                        label: 'Terminal Mode',
                        value: cloudTitle,
                        icon: LucideIcons.cloud,
                        accentColor: statusColor,
                        subtitle: 'Auto-lock 15m',
                      ),
                    ),
                    SizedBox(
                      width: tileW,
                      child: AppleSettingsMetricTile(
                        label: 'Legal Status',
                        value: user.hasAcceptedAllLegal ? 'Verified' : 'Action',
                        icon: LucideIcons.shieldCheck,
                        accentColor:
                            user.hasAcceptedAllLegal ? tokens.success : amber,
                        subtitle: user.hasAcceptedAllLegal
                            ? 'Privacy & Terms OK'
                            : '${user.pendingLegalCount} unmarked',
                      ),
                    ),
                  ],
                );
              },
            );

            final credentialsGroup = AppleSettingsGroup(
              title: 'Account Identity & Security',
              footer: canEditOwnAccount
                  ? 'PINs and passwords are stored as salted SHA-256 hashes — plaintext credentials are never persisted.'
                  : 'Contact an Admin to update your display name or reset your login credentials.',
              showDividers: false,
              padding: const EdgeInsets.all(18),
              children: [
                TextField(
                  key: const Key('profile_display_name_field'),
                  controller: _displayNameCtrl,
                  enabled: canEditOwnAccount,
                  decoration: const InputDecoration(
                    labelText: 'Display Name',
                    prefixIcon: Icon(LucideIcons.user, size: 16),
                  ),
                ),
                if (canEditOwnAccount) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PgButton(
                      label: 'Save Display Name',
                      icon: LucideIcons.check,
                      compact: true,
                      isLoading: _savingProfile,
                      onPressed: () => _saveDisplayName(user),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Divider(height: 1, color: tokens.hairlineBorder),
                  ),
                  Text(
                    'Update Quick PIN or Password',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('profile_new_pin_field'),
                    controller: _newPinCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New Quick PIN (4–6 digits)',
                      counterText: '',
                      prefixIcon: Icon(LucideIcons.keyRound, size: 16),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('profile_new_password_field'),
                    controller: _newPasswordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'New Account Password',
                      prefixIcon: const Icon(LucideIcons.lock, size: 16),
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? 'Show password'
                            : 'Hide password',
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
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PgButton(
                      label: 'Update Credentials',
                      icon: LucideIcons.shieldCheck,
                      variant: PgButtonVariant.outline,
                      compact: true,
                      isLoading: _savingCredentials,
                      onPressed: () => _saveCredentials(user),
                    ),
                  ),
                ],
              ],
            );

            final legalComplianceGroup = AppleSettingsGroup(
              title: 'Legal & Compliance Status',
              footer: user.hasAcceptedAllLegal
                  ? 'Thank you — both Privacy Policy and Terms & Conditions (v${LegalPolicyVersions.privacyVersion}) are marked accepted.'
                  : 'Tap any pending document below to read and mark your acknowledgment.',
              children: [
                AppleSettingsLinkTile(
                  key: const Key('account_privacy_link'),
                  icon: LucideIcons.shield,
                  iconBg: const Color(0xFF008771),
                  title: 'Privacy Policy',
                  subtitle: user.hasAcceptedPrivacy &&
                          user.acceptedPrivacyAt != null
                      ? 'Accepted on ${PgFormatters.dateTime(user.acceptedPrivacyAt!)}'
                      : 'Not yet marked accepted by ${user.displayName}',
                  showAttentionDot: !user.hasAcceptedPrivacy,
                  trailingBadge: AppleStatusPill(
                    label: user.hasAcceptedPrivacy ? 'Accepted' : 'Not Accepted',
                    color: user.hasAcceptedPrivacy ? tokens.success : amber,
                    icon: user.hasAcceptedPrivacy
                        ? LucideIcons.check
                        : LucideIcons.alertCircle,
                  ),
                  onTap: () => GoRouter.maybeOf(context)?.go(AppRoutes.privacy),
                ),
                AppleSettingsLinkTile(
                  key: const Key('account_terms_link'),
                  icon: LucideIcons.fileCheck2,
                  iconBg: const Color(0xFF0A84FF),
                  title: 'Terms & Conditions',
                  subtitle:
                      user.hasAcceptedTerms && user.acceptedTermsAt != null
                          ? 'Accepted on ${PgFormatters.dateTime(user.acceptedTermsAt!)}'
                          : 'Not yet marked accepted by ${user.displayName}',
                  showAttentionDot: !user.hasAcceptedTerms,
                  trailingBadge: AppleStatusPill(
                    label: user.hasAcceptedTerms ? 'Accepted' : 'Not Accepted',
                    color: user.hasAcceptedTerms ? tokens.success : amber,
                    icon: user.hasAcceptedTerms
                        ? LucideIcons.check
                        : LucideIcons.alertCircle,
                  ),
                  onTap: () => GoRouter.maybeOf(context)?.go(AppRoutes.terms),
                ),
              ],
            );

            final sessionGroup = AppleSettingsGroup(
              title: 'Terminal & Session Controls',
              children: [
                if (canOpenRestoProfile)
                  AppleSettingsLinkTile(
                    icon: LucideIcons.store,
                    iconBg: const Color(0xFF008771),
                    title: 'Restaurant & Billing',
                    subtitle: 'Manage logo, GSTIN, FSSAI & receipt footer',
                    onTap: () =>
                        GoRouter.maybeOf(context)?.go(AppRoutes.profile),
                  ),
                if (canOpenCloud)
                  AppleSettingsLinkTile(
                    icon: LucideIcons.cloud,
                    iconBg: const Color(0xFF007AFF),
                    title: 'Cloud & Sync',
                    subtitle: cloud.displayEndpoint,
                    trailingBadge: AppleStatusPill(
                      label: cloudTitle,
                      color: statusColor,
                      showDot: true,
                    ),
                    onTap: () => GoRouter.maybeOf(context)?.go(AppRoutes.cloud),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: PgButton(
                          key: const Key('profile_lock_terminal_btn'),
                          label: 'Lock Terminal',
                          icon: LucideIcons.lock,
                          variant: PgButtonVariant.outline,
                          onPressed: () async {
                            final confirmed = await PgConfirmDialog.show(
                              context,
                              title: 'Lock Terminal?',
                              message:
                                  'Lock this terminal and return to the quick PIN screen? Active tables and KOTs stay preserved.',
                              confirmLabel: 'Lock Terminal',
                            );
                            if (!confirmed || !context.mounted) return;
                            await ref
                                .read(appDataProvider.notifier)
                                .lockSession();
                            if (context.mounted) {
                              GoRouter.maybeOf(context)?.go(AppRoutes.login);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: PgButton(
                          key: const Key('profile_sign_out_btn'),
                          label: 'Sign Out',
                          icon: LucideIcons.logOut,
                          variant: PgButtonVariant.danger,
                          onPressed: () async {
                            final confirmed = await PgConfirmDialog.show(
                              context,
                              title: 'Sign Out of Dawatos?',
                              message:
                                  'End your current session as ${user.displayName}? You will need to sign in again to continue.',
                              confirmLabel: 'Sign Out',
                              isDestructive: true,
                            );
                            if (!confirmed || !context.mounted) return;
                            await ref.read(appDataProvider.notifier).logout();
                            if (context.mounted) {
                              GoRouter.maybeOf(context)?.go(AppRoutes.login);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final permissionsGroup = AppleSettingsGroup(
              title: 'My Role & Access Permissions',
              showDividers: false,
              padding: const EdgeInsets.all(18),
              children: [
                _PermissionCategorySection(
                  title: 'Floor & Orders',
                  items: opsPerms,
                ),
                const SizedBox(height: 14),
                _PermissionCategorySection(
                  title: 'Billing, Menu & Reports',
                  items: billingPerms,
                ),
                const SizedBox(height: 14),
                _PermissionCategorySection(
                  title: 'Administration',
                  items: adminPerms,
                ),
              ],
            );

            return SingleChildScrollView(
              padding: pad.copyWith(top: 14, bottom: 44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AppleSettingsBackBar(
                        currentTitle: 'My Account & Session',
                      ),
                      const SizedBox(height: 14),
                      identityHero,
                      const SizedBox(height: 18),
                      shiftMetricsStrip,
                      const SizedBox(height: 22),
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  credentialsGroup,
                                  const SizedBox(height: 20),
                                  legalComplianceGroup,
                                ],
                              ),
                            ),
                            const SizedBox(width: 22),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  sessionGroup,
                                  const SizedBox(height: 20),
                                  permissionsGroup,
                                ],
                              ),
                            ),
                          ],
                        )
                      else ...[
                        legalComplianceGroup,
                        const SizedBox(height: 20),
                        credentialsGroup,
                        const SizedBox(height: 20),
                        sessionGroup,
                        const SizedBox(height: 20),
                        permissionsGroup,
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

class _PermissionCategorySection extends StatelessWidget {
  const _PermissionCategorySection({
    required this.title,
    required this.items,
  });

  final String title;
  final List<(String label, bool enabled)> items;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: tokens.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final perm in items)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: perm.$2
                      ? tokens.primary.withValues(
                          alpha: tokens.isDark ? 0.16 : 0.09,
                        )
                      : tokens.surfaceLowest,
                  borderRadius: AppRadius.pillBorder,
                  border: Border.all(
                    color: perm.$2
                        ? tokens.primary.withValues(alpha: 0.32)
                        : tokens.hairlineBorder,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      perm.$2 ? LucideIcons.check : LucideIcons.lock,
                      size: 12.5,
                      color: perm.$2 ? tokens.primary : tokens.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      perm.$1,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: perm.$2
                            ? tokens.textPrimary
                            : tokens.textMuted,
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
}
