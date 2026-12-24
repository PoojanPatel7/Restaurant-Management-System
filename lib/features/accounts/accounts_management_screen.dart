import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'account_form_dialog.dart';
import 'login_screen.dart';

/// Admin-guarded staff account & granular RBAC management console.
class AccountsManagementScreen extends ConsumerStatefulWidget {
  const AccountsManagementScreen({super.key});

  @override
  ConsumerState<AccountsManagementScreen> createState() =>
      _AccountsManagementScreenState();
}

class _AccountsManagementScreenState
    extends ConsumerState<AccountsManagementScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'accounts_search');
  VoidCallback? _unregisterSearchShortcut;
  String _searchQuery = '';
  UserRole? _roleFilter;

  @override
  void initState() {
    super.initState();
    _unregisterSearchShortcut = PlateGridShortcutBus.registerSearch(() {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _unregisterSearchShortcut?.call();
    _searchFocusNode.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _showNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    if (isError) {
      PgToast.error(context, message);
    } else {
      PgToast.success(context, message);
    }
  }

  Future<void> _openCreateDialog() async {
    final created = await AccountFormDialog.show(context);
    if (created != null) {
      _showNotice('Created account for ${created.displayName}.');
    }
  }

  bool _canModifyTarget(UserAccount target) {
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null) return false;
    if (target.role == UserRole.admin && currentUser.role != UserRole.admin) {
      _showNotice(
        'Only an Admin can modify or reset another Admin account.',
        isError: true,
      );
      return false;
    }
    return true;
  }

  Future<void> _openEditDialog(UserAccount account) async {
    if (!_canModifyTarget(account)) return;
    final updated = await AccountFormDialog.show(context, existing: account);
    if (updated != null) {
      _showNotice('Updated account for ${updated.displayName}.');
    }
  }

  Future<void> _openResetDialog(UserAccount account) async {
    if (!_canModifyTarget(account)) return;
    final updated = await ResetCredentialsDialog.show(context, account);
    if (updated != null) {
      _showNotice('Updated credentials for ${updated.displayName}.');
    }
  }

  Future<void> _toggleActive(UserAccount account) async {
    if (!_canModifyTarget(account)) return;
    final tokens = context.pgTokens;
    final accounts = ref.read(accountsProvider);
    if (account.isActive && isLastActiveAdmin(accounts, account)) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                LucideIcons.shieldAlert,
                size: 20,
                color: tokens.danger,
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('Action Blocked')),
            ],
          ),
          content: const Text(
            'Cannot disable the last active Admin account. Promote or create another active Admin first.',
          ),
          actions: [
            PgButton(
              label: 'Understood',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      );
      return;
    }

    final nextActive = !account.isActive;
    if (!nextActive) {
      final confirmed = await PgConfirmDialog.show(
        context,
        title: 'Disable Staff Account?',
        message:
            '${account.displayName} (@${account.username}) will immediately be unable to sign in on any LAN terminal.',
        confirmLabel: 'Disable Account',
        isDestructive: true,
      );
      if (!confirmed) return;
    }

    final updated = account.copyWith(isActive: nextActive);
    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.upsertAccount(updated);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.accounts,
          severity: nextActive ? AuditSeverity.info : AuditSeverity.warning,
          action: nextActive ? 'ACCOUNT_ENABLED' : 'ACCOUNT_DISABLED',
          message: nextActive
              ? 'Re-enabled staff account ${updated.displayName} (@${updated.username}).'
              : 'Disabled staff account ${updated.displayName} (@${updated.username}).',
          metadata: {
            'accountId': updated.id,
            'username': updated.username,
            'isActive': updated.isActive,
          },
        );
      }
      _showNotice(
        nextActive
            ? '${updated.displayName} is now active.'
            : '${updated.displayName} has been disabled.',
      );
    } catch (e) {
      _showNotice('Could not update account: $e', isError: true);
    }
  }

  Future<void> _deleteAccount(UserAccount account) async {
    if (!_canModifyTarget(account)) return;
    final tokens = context.pgTokens;
    final accounts = ref.read(accountsProvider);
    if (isLastActiveAdmin(accounts, account)) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                LucideIcons.shieldAlert,
                size: 20,
                color: tokens.danger,
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('Cannot Delete Last Admin')),
            ],
          ),
          content: const Text(
            'PlateGrid requires at least one active Admin account. Create another active Admin before deleting this account.',
          ),
          actions: [
            PgButton(
              label: 'Understood',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await PgConfirmDialog.show(
      context,
      title: 'Delete Staff Account?',
      message:
          'Permanently remove ${account.displayName} (@${account.username})? Existing bills and audit logs remain preserved.',
      confirmLabel: 'Delete Account',
      isDestructive: true,
    );
    if (!confirmed) return;

    final repo = ref.read(appDataProvider.notifier);
    try {
      await repo.deleteAccount(account.id);
      if (!repo.isClientMode) {
        await repo.logEvent(
          category: AuditCategory.accounts,
          severity: AuditSeverity.warning,
          action: 'ACCOUNT_DELETED',
          message:
              'Deleted staff account ${account.displayName} (@${account.username}).',
          metadata: {
            'deletedAccountId': account.id,
            'username': account.username,
            'role': account.role.wireValue,
          },
        );
      }
      _showNotice('Deleted ${account.displayName}.');
    } catch (e) {
      _showNotice('Could not delete account: $e', isError: true);
    }
  }

  List<UserAccount> _filterAccounts(List<UserAccount> accounts) {
    final query = _searchQuery.trim().toLowerCase();
    return accounts.where((a) {
      if (_roleFilter != null && a.role != _roleFilter) return false;
      if (query.isEmpty) return true;
      return a.displayName.toLowerCase().contains(query) ||
          a.username.toLowerCase().contains(query) ||
          a.role.label.toLowerCase().contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final currentUser = ref.watch(currentUserProvider);
    final canManage =
        currentUser != null &&
        (currentUser.role == UserRole.admin ||
            currentUser.permissions.canManageAccounts);

    if (!canManage) {
      return ColoredBox(
        color: tokens.canvas,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: PgCard(
                borderColor: tokens.danger.withValues(alpha: 0.55),
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: const PgEmptyState(
                  icon: LucideIcons.shieldAlert,
                  title: 'Admin Access Required',
                  message:
                      'You do not have permission to manage staff accounts or RBAC settings. Ask an Admin to grant "Manage Accounts".',
                ),
              ),
            ),
          ),
        ),
      );
    }

    final accounts = ref.watch(accountsProvider);
    final filtered = _filterAccounts(accounts);
    final activeCount = accounts.where((a) => a.isActive).length;
    final adminCount = accounts
        .where((a) => a.isActive && a.role == UserRole.admin)
        .length;
    final inactiveCount = accounts.length - activeCount;

    return ColoredBox(
      color: tokens.canvas,
      child: SingleChildScrollView(
        child: PgContentContainer(
          maxWidth: 1200,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 560;
                  final titleCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Staff Accounts & RBAC',
                        style: AppTextStyles.h1.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Manage local credentials, role presets, and all 11 granular staff permissions.',
                        style: AppTextStyles.body.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  );
                  final addBtn = PgButton(
                    key: const Key('accounts_new_btn'),
                    label: 'New Staff Account',
                    icon: LucideIcons.userPlus,
                    onPressed: () {
                      _openCreateDialog();
                    },
                  );
                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        titleCol,
                        const SizedBox(height: AppSpacing.md),
                        addBtn,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: titleCol),
                      const SizedBox(width: AppSpacing.md),
                      addBtn,
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.xl),

              // KPI Strip
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = PgScreenMetrics.kpiColumnsFor(
                    constraints.maxWidth,
                  );
                  final gap = PgScreenMetrics.gridGapFor(constraints.maxWidth);
                  final tileWidth =
                      (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      SizedBox(
                        width: tileWidth,
                        child: PgStatTile(
                          label: 'Total Accounts',
                          value: '${accounts.length}',
                          subtitle: 'Stored in accounts.json',
                          icon: LucideIcons.users,
                          accentColor: tokens.textPrimary,
                        ),
                      ),
                      SizedBox(
                        width: tileWidth,
                        child: PgStatTile(
                          label: 'Active Staff',
                          value: '$activeCount',
                          subtitle: 'Can sign in now',
                          icon: LucideIcons.userCheck,
                          accentColor: tokens.primary,
                        ),
                      ),
                      SizedBox(
                        width: tileWidth,
                        child: PgStatTile(
                          label: 'Active Admins',
                          value: '$adminCount',
                          subtitle: 'Min 1 required',
                          icon: LucideIcons.shieldCheck,
                          accentColor: tokens.secondary,
                        ),
                      ),
                      SizedBox(
                        width: tileWidth,
                        child: PgStatTile(
                          label: 'Inactive / Locked',
                          value: '$inactiveCount',
                          subtitle: inactiveCount == 0
                              ? 'All staff active'
                              : 'Sign-in blocked',
                          icon: LucideIcons.userX,
                          accentColor: tokens.danger,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.lg),

              // Search & Role Filters
              PgCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PgSearchField(
                      key: const Key('accounts_search_field'),
                      controller: _searchCtrl,
                      focusNode: _searchFocusNode,
                      hintText:
                          'Search staff by name, @username, or role... (F4)',
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _FilterPill(
                          label: 'All (${accounts.length})',
                          selected: _roleFilter == null,
                          accentColor: tokens.primary,
                          selectedInkColor: tokens.onPrimary,
                          onTap: () => setState(() => _roleFilter = null),
                        ),
                        for (final role in UserRole.values)
                          _FilterPill(
                            label:
                                '${shortRoleLabel(role)} (${accounts.where((a) => a.role == role).length})',
                            selected: _roleFilter == role,
                            accentColor: staffRoleColor(role, tokens),
                            selectedInkColor: staffRoleInkColor(role, tokens),
                            onTap: () => setState(
                              () => _roleFilter = _roleFilter == role
                                  ? null
                                  : role,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Responsive staff cards
              if (filtered.isEmpty)
                PgCard(
                  child: PgEmptyState(
                    icon: LucideIcons.users,
                    title: 'No matching staff accounts',
                    message:
                        'Try clearing your search or selecting a different role filter.',
                    actionLabel: 'Clear Filters',
                    onAction: () {
                      _searchCtrl.clear();
                      setState(() {
                        _searchQuery = '';
                        _roleFilter = null;
                      });
                    },
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final gap = PgScreenMetrics.gridGapFor(
                      constraints.maxWidth,
                    );
                    final cols = PgScreenMetrics.columnsFor(
                      constraints.maxWidth,
                      minTileWidth: 320,
                      minCols: 1,
                      maxCols: 3,
                      spacing: gap,
                    );
                    final cardWidth =
                        (constraints.maxWidth - gap * (cols - 1)) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final account in filtered)
                          SizedBox(
                            width: cardWidth,
                            child: _AccountCard(
                              account: account,
                              isProtectedLastAdmin: isLastActiveAdmin(
                                accounts,
                                account,
                              ),
                              isSelf: currentUser.id == account.id,
                              onEdit: () {
                                _openEditDialog(account);
                              },
                              onResetCredentials: () {
                                _openResetDialog(account);
                              },
                              onToggleActive: () {
                                _toggleActive(account);
                              },
                              onDelete: () {
                                _deleteAccount(account);
                              },
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.isProtectedLastAdmin,
    required this.isSelf,
    required this.onEdit,
    required this.onResetCredentials,
    required this.onToggleActive,
    required this.onDelete,
  });

  final UserAccount account;
  final bool isProtectedLastAdmin;
  final bool isSelf;
  final FutureOr<void> Function() onEdit;
  final FutureOr<void> Function() onResetCredentials;
  final FutureOr<void> Function() onToggleActive;
  final FutureOr<void> Function() onDelete;

  List<String> _permissionChips() {
    final p = account.permissions;
    final chips = <String>[];
    if (p.canMakeDirectBill) chips.add('Direct Bill');
    if (p.canApplyDiscount) {
      final d = p.maxDiscountPercent % 1 == 0
          ? p.maxDiscountPercent.toInt().toString()
          : p.maxDiscountPercent.toStringAsFixed(1);
      chips.add('Disc <=$d%');
    }
    if (p.canVoidItem) chips.add('Void');
    if (p.canEditMenu) chips.add('Menu');
    if (p.canManageTables) chips.add('Tables');
    if (p.canVerifyCustomerSession) chips.add('Verify QR');
    if (p.canCloseSession) chips.add('Close Sess');
    if (p.canAccessReports) chips.add('Reports');
    if (p.canManageLanAndBackups) chips.add('LAN');
    if (p.canManageAccounts) chips.add('RBAC');
    return chips;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final roleColor = staffRoleColor(account.role, tokens);
    final roleInk = staffRoleInkColor(account.role, tokens);
    final chips = _permissionChips();
    final visibleChips = chips.take(5).toList();
    final extraCount = chips.length - visibleChips.length;

    return PgCard(
      borderColor: !account.isActive
          ? tokens.danger.withValues(alpha: 0.4)
          : (isProtectedLastAdmin
                ? tokens.secondary.withValues(alpha: 0.45)
                : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top identity row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: account.isActive ? roleColor : tokens.surfaceHighest,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  staffInitials(account.displayName),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: account.isActive ? roleInk : tokens.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            account.displayName,
                            style: AppTextStyles.h3.copyWith(
                              color: tokens.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isSelf) ...[
                          const SizedBox(width: AppSpacing.xs),
                          const PgBadge(
                            label: 'YOU',
                            tone: PgBadgeTone.neutral,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@${account.username}',
                      style: AppTextStyles.monoSmall.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              PgBadge(
                label: account.isActive ? 'Active' : 'Disabled',
                tone: account.isActive
                    ? PgBadgeTone.success
                    : PgBadgeTone.danger,
                showDot: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Role & Protection Badges
          Wrap(
            spacing: AppSpacing.xs + 2,
            runSpacing: AppSpacing.xs,
            children: [
              PgBadge(
                label: account.role.label,
                tone: staffRoleBadgeTone(account.role),
                icon: LucideIcons.shield,
              ),
              if (isProtectedLastAdmin)
                const PgBadge(
                  label: 'Protected · Last Admin',
                  tone: PgBadgeTone.warning,
                  icon: LucideIcons.lock,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Permission summary chips
          if (chips.isEmpty)
            Text(
              'KDS view only · No POS overrides granted',
              style: AppTextStyles.caption.copyWith(
                color: tokens.textMuted,
              ),
            )
          else
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final chip in visibleChips)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceHigh,
                      borderRadius: AppRadius.pillBorder,
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Text(
                      chip,
                      style: chip.startsWith('Disc')
                          ? AppTextStyles.monoSmall.copyWith(
                              fontSize: 11,
                              color: tokens.textPrimary,
                            )
                          : AppTextStyles.label.copyWith(
                              color: tokens.textSecondary,
                            ),
                    ),
                  ),
                if (extraCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.secondary.withValues(alpha: 0.16),
                      borderRadius: AppRadius.pillBorder,
                    ),
                    child: Text(
                      '+$extraCount more',
                      style: AppTextStyles.monoSmall.copyWith(
                        fontSize: 11,
                        color: tokens.secondary,
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.md),

          // Updated timestamp
          Text(
            'Updated ${PgFormatters.dateTime(account.updatedAt)}',
            style: AppTextStyles.monoSmall.copyWith(
              color: tokens.textMuted,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Divider(color: tokens.hairlineBorder),
          const SizedBox(height: AppSpacing.xs),

          // Actions row (min 48dp touch targets + anti-double-click guards)
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            children: [
              _CardActionButton(
                key: Key('account_edit_${account.id}'),
                icon: LucideIcons.pencil,
                label: 'Edit',
                color: tokens.textPrimary,
                onTap: onEdit,
              ),
              _CardActionButton(
                key: Key('account_reset_${account.id}'),
                icon: LucideIcons.keyRound,
                label: 'PIN/Pwd',
                color: tokens.secondary,
                onTap: onResetCredentials,
              ),
              _CardActionButton(
                key: Key('account_toggle_${account.id}'),
                icon: account.isActive
                    ? LucideIcons.userX
                    : LucideIcons.userCheck,
                label: account.isActive ? 'Disable' : 'Enable',
                color: account.isActive ? tokens.textSecondary : tokens.primary,
                onTap: onToggleActive,
              ),
              PgAsyncIconButton(
                key: Key('account_delete_${account.id}'),
                tooltip: isProtectedLastAdmin
                    ? 'Cannot delete last active Admin'
                    : 'Delete account',
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.minTouchTarget,
                  minHeight: AppSpacing.minTouchTarget,
                ),
                onPressed: onDelete,
                icon: Icon(
                  LucideIcons.trash2,
                  size: 17,
                  color: isProtectedLastAdmin
                      ? tokens.textMuted
                      : tokens.danger,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return PgAsyncInkWell(
      onTap: onTap,
      borderRadius: AppRadius.controlBorder,
      progressColor: color,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: AppSpacing.xs + 2),
              Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: color,
                  fontSize: 13,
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

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.accentColor,
    required this.selectedInkColor,
  });

  final String label;
  final bool selected;
  final FutureOr<void> Function() onTap;
  final Color accentColor;
  final Color selectedInkColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Material(
      color: selected ? accentColor : tokens.surfaceDefault,
      borderRadius: AppRadius.pillBorder,
      child: PgAsyncInkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillBorder,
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
            borderRadius: AppRadius.pillBorder,
            border: Border.all(
              color: selected ? accentColor : tokens.hairlineBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: selected ? selectedInkColor : tokens.textSecondary,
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
