import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Semantic role accent color for staff profile cards and avatars.
Color staffRoleColor(UserRole role, PgDesignTokens tokens) {
  return switch (role) {
    UserRole.admin || UserRole.manager => tokens.electricApricot,
    UserRole.waiter => tokens.neonCyan,
    UserRole.cashier => tokens.amberWarn,
    UserRole.kitchen => tokens.cyberViolet,
  };
}

/// High-contrast foreground color inside filled role badges.
Color staffRoleInkColor(UserRole role, [PgDesignTokens? tokens]) {
  if (tokens != null && !tokens.isDark) return Colors.white;
  return switch (role) {
    UserRole.kitchen => Colors.white,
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

/// Short role label rendered inside staff cards.
String shortRoleLabel(UserRole role) {
  return switch (role) {
    UserRole.admin => 'Admin',
    UserRole.manager => 'Manager',
    UserRole.waiter => 'Waiter',
    UserRole.cashier => 'Cashier',
    UserRole.kitchen => 'Kitchen',
  };
}

/// Returns uppercase 1–2 character initials for a staff display name.
String staffInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    return parts.first.substring(0, 1).toUpperCase();
  }
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

/// Enterprise role-coded staff selector shown in Quick PIN mode.
class LoginStaffSelector extends StatelessWidget {
  const LoginStaffSelector({
    super.key,
    required this.accounts,
    required this.selectedAccountId,
    required this.onSelectAccount,
  });

  final List<UserAccount> accounts;
  final String? selectedAccountId;
  final ValueChanged<String?> onSelectAccount;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'SELECT STAFF PROFILE',
          style: AppTextStyles.label.copyWith(
            color: tokens.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: _QuickMatchChip(
                  selected: selectedAccountId == null,
                  onTap: () => onSelectAccount(null),
                ),
              ),
              for (final account in accounts)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: _StaffProfileCard(
                    account: account,
                    selected: selectedAccountId == account.id,
                    onTap: () => onSelectAccount(
                      selectedAccountId == account.id ? null : account.id,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuickMatchChip extends StatelessWidget {
  const _QuickMatchChip({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);

    return PgPressable(
      onTap: onTap,
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        width: 112,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        decoration: BoxDecoration(
          color: selected
              ? tokens.electricApricot.withValues(alpha: 0.12)
              : tokens.surfaceLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? tokens.electricApricot : tokens.hairlineBorder,
            width: selected ? 1.5 : 1,
          ),
          boxShadow: selected
              ? tokens.glowShadow(
                  tokens.electricApricot,
                  intensity: 0.35,
                  reducedMotion: reducedMotion,
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: selected
                    ? tokens.electricApricot.withValues(alpha: 0.20)
                    : tokens.surfaceHigh,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                LucideIcons.keyRound,
                size: 15,
                color: selected ? tokens.electricApricot : tokens.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Any Staff',
              style: AppTextStyles.bodyMedium.copyWith(
                color: tokens.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'PIN Auto-Match',
              style: AppTextStyles.caption.copyWith(
                color: selected ? tokens.electricApricot : tokens.textSecondary,
                fontSize: 10.5,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _StaffProfileCard extends StatelessWidget {
  const _StaffProfileCard({
    required this.account,
    required this.selected,
    required this.onTap,
  });

  final UserAccount account;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final reducedMotion = PgMotion.reduced(context);
    final roleAccent = staffRoleColor(account.role, tokens);

    return PgPressable(
      onTap: onTap,
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        constraints: const BoxConstraints(minWidth: 124, maxWidth: 152),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        decoration: BoxDecoration(
          color: selected
              ? tokens.electricApricot.withValues(alpha: 0.12)
              : tokens.surfaceLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? tokens.electricApricot : tokens.hairlineBorder,
            width: selected ? 1.5 : 1,
          ),
          boxShadow: selected
              ? tokens.glowShadow(
                  tokens.electricApricot,
                  intensity: 0.35,
                  reducedMotion: reducedMotion,
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: roleAccent.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: roleAccent.withValues(alpha: 0.45),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    staffInitials(account.displayName),
                    style: AppTextStyles.label.copyWith(
                      color: roleAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: roleAccent.withValues(alpha: 0.14),
                    borderRadius: AppRadius.pillBorder,
                  ),
                  child: Text(
                    shortRoleLabel(account.role),
                    style: AppTextStyles.caption.copyWith(
                      color: roleAccent,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              account.displayName,
              style: AppTextStyles.bodyMedium.copyWith(
                color: tokens.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '@${account.username}',
              style: AppTextStyles.monoSmall.copyWith(
                color: tokens.textMuted,
                fontSize: 10.5,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
