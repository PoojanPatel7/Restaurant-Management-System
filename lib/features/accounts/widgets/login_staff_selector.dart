import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/models.dart';
import '../../../core/theme/plategrid_theme.dart';
import '../../../core/widgets/widgets.dart';

/// Semantic role accent color for staff profile cards and avatars.
Color staffRoleColor(UserRole role, PgDesignTokens tokens) {
  return switch (role) {
    UserRole.admin => tokens.primary,
    UserRole.manager => tokens.success,
    UserRole.waiter => tokens.secondary,
    UserRole.cashier => tokens.info,
    UserRole.kitchen => tokens.danger,
  };
}

/// High-contrast foreground color inside filled role badges.
Color staffRoleInkColor(UserRole role, [PgDesignTokens? tokens]) {
  final t = tokens ?? PgDesignTokens.dark;
  return switch (role) {
    UserRole.admin => t.onPrimary,
    UserRole.manager => t.onSuccess,
    UserRole.waiter => t.onSecondary,
    UserRole.cashier => t.onInfo,
    UserRole.kitchen => t.onDanger,
  };
}

/// Shared compact role badge tone helper.
PgBadgeTone staffRoleBadgeTone(UserRole role) {
  return switch (role) {
    UserRole.admin => PgBadgeTone.brand,
    UserRole.manager => PgBadgeTone.success,
    UserRole.cashier => PgBadgeTone.info,
    UserRole.waiter => PgBadgeTone.warning,
    UserRole.kitchen => PgBadgeTone.danger,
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

/// Role-filterable, multi-column staff profile selector so every active role
/// (`Admin`, `Manager`, `Waiter`, `Kitchen`, `Cashier`) plus `Any Staff` is
/// immediately visible and clickable without horizontal clipping.
class LoginStaffSelector extends StatefulWidget {
  const LoginStaffSelector({
    super.key,
    required this.accounts,
    required this.selectedAccountId,
    required this.onSelectAccount,
    this.columns = 2,
    this.maxListHeight = 292,
  });

  final List<UserAccount> accounts;
  final String? selectedAccountId;
  final ValueChanged<String?> onSelectAccount;
  final int columns;
  final double maxListHeight;

  @override
  State<LoginStaffSelector> createState() => _LoginStaffSelectorState();
}

class _LoginStaffSelectorState extends State<LoginStaffSelector> {
  final ScrollController _scrollCtrl = ScrollController();
  UserRole? _roleFilter;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final accounts = widget.accounts;

    final availableRoles = UserRole.values
        .where((r) => accounts.any((a) => a.role == r))
        .toList();

    if (_roleFilter != null && !availableRoles.contains(_roleFilter)) {
      _roleFilter = null;
    }

    final filteredAccounts = _roleFilter == null
        ? accounts
        : accounts.where((a) => a.role == _roleFilter).toList();

    final showAnyStaffTile = _roleFilter == null;
    final totalTiles = filteredAccounts.length + (showAnyStaffTile ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'STAFF & ROLES',
                style: AppTextStyles.label.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tokens.surfaceLow,
                borderRadius: AppRadius.pillBorder,
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Text(
                '${accounts.length} Active',
                style: AppTextStyles.monoSmall.copyWith(
                  color: tokens.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (availableRoles.length > 1) ...[
          const SizedBox(height: AppSpacing.sm),
          Builder(
            builder: (context) {
              final chips = <Widget>[
                _RoleFilterChip(
                  key: const Key('login_role_filter_all'),
                  label: 'All',
                  selected: _roleFilter == null,
                  accentColor: tokens.primary,
                  onTap: () => setState(() => _roleFilter = null),
                ),
                for (final role in availableRoles)
                  _RoleFilterChip(
                    key: Key('login_role_filter_${role.wireValue}'),
                    label: shortRoleLabel(role),
                    selected: _roleFilter == role,
                    accentColor: staffRoleColor(role, tokens),
                    onTap: () {
                      final nextFilter = _roleFilter == role ? null : role;
                      setState(() => _roleFilter = nextFilter);
                      if (nextFilter != null &&
                          widget.selectedAccountId != null) {
                        final currentSelected = accounts
                            .where((a) => a.id == widget.selectedAccountId)
                            .firstOrNull;
                        if (currentSelected != null &&
                            currentSelected.role != nextFilter) {
                          widget.onSelectAccount(null);
                        }
                      }
                    },
                  ),
              ];
              const perRow = 3;
              final chipRows = <Widget>[];
              for (var i = 0; i < chips.length; i += perRow) {
                final end = (i + perRow).clamp(0, chips.length);
                final chunk = chips.sublist(i, end);
                if (chipRows.isNotEmpty) {
                  chipRows.add(const SizedBox(height: 6));
                }
                chipRows.add(
                  Row(
                    children: [
                      for (var c = 0; c < chunk.length; c++) ...[
                        if (c > 0) const SizedBox(width: 6),
                        Expanded(child: chunk[c]),
                      ],
                      for (var empty = chunk.length; empty < perRow; empty++) ...[
                        const SizedBox(width: 6),
                        const Expanded(child: SizedBox.shrink()),
                      ],
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: chipRows,
              );
            },
          ),
        ],
        const SizedBox(height: AppSpacing.sm + 2),
        Builder(
          builder: (context) {
            final cols = widget.columns.clamp(1, 3);
            const spacing = 8.0;
            final tiles = <Widget>[
              if (showAnyStaffTile)
                _QuickMatchChip(
                  key: const Key('login_staff_any'),
                  selected: widget.selectedAccountId == null,
                  onTap: () => widget.onSelectAccount(null),
                ),
              for (var i = 0; i < filteredAccounts.length; i++)
                PgFadeSlideIn(
                  index: i.clamp(0, 6),
                  beginOffset: const Offset(0, 6),
                  duration: PgMotion.fast,
                  child: _StaffProfileCard(
                    key: Key('login_staff_${filteredAccounts[i].id}'),
                    account: filteredAccounts[i],
                    selected:
                        widget.selectedAccountId == filteredAccounts[i].id,
                    onTap: () => widget.onSelectAccount(
                      widget.selectedAccountId == filteredAccounts[i].id
                          ? null
                          : filteredAccounts[i].id,
                    ),
                  ),
                ),
            ];

            final rows = <Widget>[];
            for (var start = 0; start < tiles.length; start += cols) {
              final end = (start + cols).clamp(0, tiles.length);
              final rowChildren = <Widget>[];
              for (var col = 0; col < cols; col++) {
                if (col > 0) rowChildren.add(const SizedBox(width: spacing));
                final idx = start + col;
                rowChildren.add(
                  Expanded(
                    child: idx < end
                        ? tiles[idx]
                        : const SizedBox.shrink(),
                  ),
                );
              }
              if (rows.isNotEmpty) {
                rows.add(const SizedBox(height: spacing));
              }
              rows.add(
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: rowChildren,
                ),
              );
            }

            final gridContent = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: rows,
            );

            // When more than 8 tiles exist, allow smooth vertical mouse-wheel scrolling.
            if (totalTiles > 8) {
              return ConstrainedBox(
                constraints: BoxConstraints(maxHeight: widget.maxListHeight),
                child: Scrollbar(
                  controller: _scrollCtrl,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.only(right: 4),
                    child: gridContent,
                  ),
                ),
              );
            }

            return gridContent;
          },
        ),
      ],
    );
  }
}

class _RoleFilterChip extends StatefulWidget {
  const _RoleFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  State<_RoleFilterChip> createState() => _RoleFilterChipState();
}

class _RoleFilterChipState extends State<_RoleFilterChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final bg = widget.selected
        ? widget.accentColor.withValues(alpha: tokens.isDark ? 0.22 : 0.14)
        : (_hovered ? tokens.surfaceHover : tokens.surfaceLow);
    final border = widget.selected
        ? widget.accentColor.withValues(alpha: 0.70)
        : tokens.hairlineBorder;
    final fg = widget.selected ? widget.accentColor : tokens.textSecondary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        onTap: widget.onTap,
        pressedScale: 0.96,
        enableHoverTint: false,
        borderRadius: AppRadius.pillBorder,
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: AppRadius.pillBorder,
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: widget.selected
                      ? widget.accentColor
                      : widget.accentColor.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  widget.label,
                  style: AppTextStyles.caption.copyWith(
                    color: fg,
                    fontSize: 11,
                    fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickMatchChip extends StatefulWidget {
  const _QuickMatchChip({
    super.key,
    required this.selected,
    required this.onTap,
  });

  final bool selected;
  final VoidCallback onTap;

  @override
  State<_QuickMatchChip> createState() => _QuickMatchChipState();
}

class _QuickMatchChipState extends State<_QuickMatchChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        onTap: widget.onTap,
        pressedScale: 0.97,
        enableHoverTint: false,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 2,
          ),
          decoration: BoxDecoration(
            color: widget.selected
                ? tokens.primaryTint
                : (_hovered ? tokens.surfaceHover : tokens.surfaceLow),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.selected ? tokens.primary : tokens.hairlineBorder,
              width: widget.selected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: widget.selected
                          ? tokens.primary.withValues(alpha: 0.20)
                          : tokens.surfaceElevated,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.keyRound,
                      size: 14,
                      color: widget.selected
                          ? tokens.primary
                          : tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: _SelectionIndicator(
                          selected: widget.selected,
                          color: tokens.primary,
                          label: 'Auto',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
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
                  color: widget.selected ? tokens.primary : tokens.textSecondary,
                  fontSize: 10.5,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaffProfileCard extends StatefulWidget {
  const _StaffProfileCard({
    super.key,
    required this.account,
    required this.selected,
    required this.onTap,
  });

  final UserAccount account;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_StaffProfileCard> createState() => _StaffProfileCardState();
}

class _StaffProfileCardState extends State<_StaffProfileCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final roleAccent = staffRoleColor(widget.account.role, tokens);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PgPressable(
        onTap: widget.onTap,
        pressedScale: 0.97,
        enableHoverTint: false,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: PgMotion.duration(context, PgMotion.fast),
          curve: PgMotion.standardEasing,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 2,
          ),
          decoration: BoxDecoration(
            color: widget.selected
                ? roleAccent.withValues(alpha: tokens.isDark ? 0.16 : 0.10)
                : (_hovered ? tokens.surfaceHover : tokens.surfaceLow),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.selected ? roleAccent : tokens.hairlineBorder,
              width: widget.selected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: roleAccent.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      staffInitials(widget.account.displayName),
                      style: AppTextStyles.label.copyWith(
                        color: roleAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: _SelectionIndicator(
                          selected: widget.selected,
                          color: roleAccent,
                          label: shortRoleLabel(widget.account.role),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.account.displayName,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: tokens.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '@${widget.account.username}',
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
      ),
    );
  }
}

class _SelectionIndicator extends StatelessWidget {
  const _SelectionIndicator({
    required this.selected,
    required this.color,
    required this.label,
  });

  final bool selected;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return AnimatedContainer(
      duration: PgMotion.duration(context, PgMotion.fast),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: selected ? color : color.withValues(alpha: 0.13),
        borderRadius: AppRadius.pillBorder,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) ...[
            Icon(
              LucideIcons.check,
              size: 10,
              color: tokens.isDark ? Colors.black : Colors.white,
            ),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: selected
                  ? (tokens.isDark ? Colors.black : Colors.white)
                  : color,
              fontSize: 9.8,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
