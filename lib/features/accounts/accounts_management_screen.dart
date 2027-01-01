import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../settings/widgets/apple_settings_kit.dart';
import 'account_form_dialog.dart';
import 'login_screen.dart';

enum _StaffViewMode {
  table('Table'),
  cards('Cards');

  const _StaffViewMode(this.label);
  final String label;
}

/// Admin-guarded staff account & granular RBAC management console styled in
/// clean Apple HIG Light & Dark aesthetics with Table View as the default.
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
  _StaffViewMode _viewMode = _StaffViewMode.table;

  bool get _hasActiveFilters =>
      _searchQuery.trim().isNotEmpty || _roleFilter != null;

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

  void _resetFilters() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _roleFilter = null;
    });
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
              Icon(LucideIcons.shieldAlert, size: 20, color: tokens.danger),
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
      if (!repo.isCloudPaired) {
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
              Icon(LucideIcons.shieldAlert, size: 20, color: tokens.danger),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('Cannot Delete Last Admin')),
            ],
          ),
          content: const Text(
            'Dawat OS requires at least one active Admin account. Create another active Admin before deleting this account.',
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
      if (!repo.isCloudPaired) {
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
                borderColor: tokens.danger.withValues(alpha: 0.45),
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
          maxWidth: 1280,
          child: LayoutBuilder(
            builder: (context, outerConstraints) {
              final gap = PgScreenMetrics.gridGapFor(outerConstraints.maxWidth);
              final isCompactHeader = outerConstraints.maxWidth < 600;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppleSettingsBackBar(
                    currentTitle: 'Staff & Permissions',
                  ),
                  const SizedBox(height: 14),
                  // 1. Calm borderless Apple header
                  if (isCompactHeader)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeaderTitle(
                          tokens,
                          total: accounts.length,
                          active: activeCount,
                          admins: adminCount,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _buildAddButton(),
                      ],
                    )
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: _buildHeaderTitle(
                            tokens,
                            total: accounts.length,
                            active: activeCount,
                            admins: adminCount,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        _buildAddButton(),
                      ],
                    ),
                  const SizedBox(height: AppSpacing.lg),

                  // 2. Compact equal-height summary strip
                  _StaffSummaryStrip(
                    totalCount: accounts.length,
                    activeCount: activeCount,
                    adminCount: adminCount,
                    inactiveCount: inactiveCount,
                    gap: gap,
                    wide: outerConstraints.maxWidth >= 700,
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // 3. Borderless Search + View Mode Toggle + Role Pills
                  if (outerConstraints.maxWidth >= 720)
                    Row(
                      children: [
                        Expanded(
                          child: PgSearchField(
                            key: const Key('accounts_search_field'),
                            controller: _searchCtrl,
                            focusNode: _searchFocusNode,
                            hintText:
                                'Search staff by name, @username, or role... (F4)',
                            onChanged: (v) => setState(() => _searchQuery = v),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        _StaffViewModeToggle(
                          selected: _viewMode,
                          onChanged: (m) => setState(() => _viewMode = m),
                        ),
                      ],
                    )
                  else ...[
                    PgSearchField(
                      key: const Key('accounts_search_field'),
                      controller: _searchCtrl,
                      focusNode: _searchFocusNode,
                      hintText: 'Search staff by name, @username, or role...',
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                    const SizedBox(height: AppSpacing.sm + 2),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _StaffViewModeToggle(
                        selected: _viewMode,
                        onChanged: (m) => setState(() => _viewMode = m),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm + 4),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _RoleFilterPill(
                        label: 'All (${accounts.length})',
                        selected: _roleFilter == null,
                        onTap: () => setState(() => _roleFilter = null),
                      ),
                      for (final role in UserRole.values)
                        _RoleFilterPill(
                          label:
                              '${shortRoleLabel(role)} (${accounts.where((a) => a.role == role).length})',
                          selected: _roleFilter == role,
                          onTap: () => setState(
                            () => _roleFilter = _roleFilter == role
                                ? null
                                : role,
                          ),
                        ),
                      if (_hasActiveFilters)
                        InkWell(
                          borderRadius: AppRadius.pillBorder,
                          onTap: _resetFilters,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            child: Text(
                              'Reset',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md + 2),

                  // 4. Empty state / Default Table View / Optional Card View
                  if (filtered.isEmpty)
                    PgCard(
                      child: PgEmptyState(
                        icon: LucideIcons.users,
                        title: 'No matching staff accounts',
                        message:
                            'Try clearing your search or selecting a different role filter.',
                        actionLabel: 'Clear Filters',
                        onAction: _resetFilters,
                      ),
                    )
                  else if (_viewMode == _StaffViewMode.table)
                    _StaffTableCard(
                      accounts: filtered,
                      allAccounts: accounts,
                      currentUserId: currentUser.id,
                      onEdit: _openEditDialog,
                      onResetCredentials: _openResetDialog,
                      onToggleActive: _toggleActive,
                      onDelete: _deleteAccount,
                    )
                  else
                    _buildCardsGrid(
                      filtered: filtered,
                      allAccounts: accounts,
                      currentUserId: currentUser.id,
                      availableWidth: outerConstraints.maxWidth,
                      gap: gap,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderTitle(
    PgDesignTokens tokens, {
    required int total,
    required int active,
    required int admins,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Staff Accounts & RBAC',
          style: AppTextStyles.display.copyWith(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            color: tokens.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '$total account${total == 1 ? '' : 's'} · $active active · $admins admin${admins == 1 ? '' : 's'}',
          style: AppTextStyles.caption.copyWith(
            fontSize: 13,
            color: tokens.textSecondary,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ],
    );
  }

  Widget _buildAddButton() {
    return PgButton(
      key: const Key('accounts_new_btn'),
      label: 'New Staff Account',
      icon: LucideIcons.userPlus,
      antiDoubleClick: false,
      showSuccessFeedback: false,
      onPressed: () {
        _openCreateDialog();
      },
    );
  }

  Widget _buildCardsGrid({
    required List<UserAccount> filtered,
    required List<UserAccount> allAccounts,
    required String currentUserId,
    required double availableWidth,
    required double gap,
  }) {
    final cols = PgScreenMetrics.columnsFor(
      availableWidth,
      minTileWidth: 300,
      minCols: 1,
      maxCols: 3,
      spacing: gap,
    );

    if (cols == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < filtered.length; i++) ...[
            _AccountCard(
              account: filtered[i],
              isProtectedLastAdmin: isLastActiveAdmin(allAccounts, filtered[i]),
              isSelf: currentUserId == filtered[i].id,
              onEdit: () => _openEditDialog(filtered[i]),
              onResetCredentials: () => _openResetDialog(filtered[i]),
              onToggleActive: () => _toggleActive(filtered[i]),
              onDelete: () => _deleteAccount(filtered[i]),
            ),
            if (i < filtered.length - 1) SizedBox(height: gap),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < filtered.length; i += cols) {
      final end = (i + cols < filtered.length) ? i + cols : filtered.length;
      final slice = filtered.sublist(i, end);
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var c = 0; c < cols; c++) ...[
                Expanded(
                  child: c < slice.length
                      ? _AccountCard(
                          account: slice[c],
                          isProtectedLastAdmin: isLastActiveAdmin(
                            allAccounts,
                            slice[c],
                          ),
                          isSelf: currentUserId == slice[c].id,
                          onEdit: () => _openEditDialog(slice[c]),
                          onResetCredentials: () => _openResetDialog(slice[c]),
                          onToggleActive: () => _toggleActive(slice[c]),
                          onDelete: () => _deleteAccount(slice[c]),
                        )
                      : const SizedBox.shrink(),
                ),
                if (c < cols - 1) SizedBox(width: gap),
              ],
            ],
          ),
        ),
      );
      if (i + cols < filtered.length) {
        rows.add(SizedBox(height: gap));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

List<String> _staffPermissionLabels(UserAccount account) {
  final p = account.permissions;
  final chips = <String>[];
  if (p.canMakeDirectBill) chips.add('Direct Bill');
  if (p.canApplyDiscount) {
    final d = p.maxDiscountPercent % 1 == 0
        ? p.maxDiscountPercent.toInt().toString()
        : p.maxDiscountPercent.toStringAsFixed(1);
    chips.add('Disc ≤$d%');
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

class _StaffSummaryStrip extends StatelessWidget {
  const _StaffSummaryStrip({
    required this.totalCount,
    required this.activeCount,
    required this.adminCount,
    required this.inactiveCount,
    required this.gap,
    required this.wide,
  });

  final int totalCount;
  final int activeCount;
  final int adminCount;
  final int inactiveCount;
  final double gap;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final cards = [
      _CompactStaffStat(
        label: 'Total Staff',
        value: '$totalCount',
        icon: LucideIcons.users,
        accent: tokens.primary,
      ),
      _CompactStaffStat(
        label: 'Active',
        value: '$activeCount',
        icon: LucideIcons.userCheck,
        accent: tokens.success,
      ),
      _CompactStaffStat(
        label: 'Admins',
        value: '$adminCount',
        icon: LucideIcons.shieldCheck,
        accent: tokens.secondary,
      ),
      _CompactStaffStat(
        label: 'Disabled',
        value: '$inactiveCount',
        icon: LucideIcons.userX,
        accent: inactiveCount > 0 ? tokens.danger : tokens.textMuted,
      ),
    ];

    if (wide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              Expanded(child: cards[i]),
              if (i < cards.length - 1) SizedBox(width: gap),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[0]),
              SizedBox(width: gap),
              Expanded(child: cards[1]),
            ],
          ),
        ),
        SizedBox(height: gap),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[2]),
              SizedBox(width: gap),
              Expanded(child: cards[3]),
            ],
          ),
        ),
      ],
    );
  }
}

class _CompactStaffStat extends StatelessWidget {
  const _CompactStaffStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md + 2,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: tokens.isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 16, color: accent),
          ),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: AppTextStyles.monoMedium.copyWith(
                    color: tokens.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTextStyles.tabular,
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

class _StaffViewModeToggle extends StatelessWidget {
  const _StaffViewModeToggle({required this.selected, required this.onChanged});

  final _StaffViewMode selected;
  final ValueChanged<_StaffViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceLowest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _segment(
            context,
            mode: _StaffViewMode.table,
            key: const ValueKey('accounts_view_table'),
            icon: LucideIcons.table,
            tokens: tokens,
          ),
          _segment(
            context,
            mode: _StaffViewMode.cards,
            key: const ValueKey('accounts_view_cards'),
            icon: LucideIcons.layoutGrid,
            tokens: tokens,
          ),
        ],
      ),
    );
  }

  Widget _segment(
    BuildContext context, {
    required _StaffViewMode mode,
    required Key key,
    required IconData icon,
    required PgDesignTokens tokens,
  }) {
    final active = selected == mode;
    return PgAsyncInkWell(
      key: key,
      onTap: () => onChanged(mode),
      debounceCooldown: Duration.zero,
      borderRadius: BorderRadius.circular(7),
      showProgressBar: false,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        curve: PgMotion.standardEasing,
        constraints: const BoxConstraints(minHeight: 32),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceCard)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: tokens.isDark ? 0.34 : 0.08,
                    ),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: active ? tokens.textPrimary : tokens.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              mode.label,
              style: AppTextStyles.caption.copyWith(
                color: active ? tokens.textPrimary : tokens.textSecondary,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoleFilterPill extends StatelessWidget {
  const _RoleFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgAsyncInkWell(
      onTap: onTap,
      debounceCooldown: Duration.zero,
      borderRadius: AppRadius.pillBorder,
      showProgressBar: false,
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? tokens.primaryTint : tokens.surfaceCard,
          borderRadius: AppRadius.pillBorder,
          border: Border.all(
            color: selected
                ? tokens.primary.withValues(alpha: 0.35)
                : tokens.border,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? tokens.primary : tokens.textSecondary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            fontFeatures: AppTextStyles.tabular,
          ),
        ),
      ),
    );
  }
}

class _StaffTableCard extends StatelessWidget {
  const _StaffTableCard({
    required this.accounts,
    required this.allAccounts,
    required this.currentUserId,
    required this.onEdit,
    required this.onResetCredentials,
    required this.onToggleActive,
    required this.onDelete,
  });

  final List<UserAccount> accounts;
  final List<UserAccount> allAccounts;
  final String currentUserId;
  final FutureOr<void> Function(UserAccount) onEdit;
  final FutureOr<void> Function(UserAccount) onResetCredentials;
  final FutureOr<void> Function(UserAccount) onToggleActive;
  final FutureOr<void> Function(UserAccount) onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PgCard(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          return ClipRRect(
            borderRadius: BorderRadius.circular(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: tokens.surfaceLow,
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? AppSpacing.lg : AppSpacing.md,
                    vertical: 10,
                  ),
                  child: wide
                      ? Row(
                          children: [
                            Expanded(
                              flex: 26,
                              child: _headerLabel('STAFF MEMBER', tokens),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 15,
                              child: _headerLabel('ROLE', tokens),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 27,
                              child: _headerLabel('PERMISSIONS', tokens),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 14,
                              child: _headerLabel('STATUS', tokens),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            SizedBox(
                              width: 148,
                              child: _headerLabel(
                                'ACTIONS',
                                tokens,
                                align: TextAlign.right,
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: _headerLabel('STAFF', tokens)),
                            _headerLabel(
                              'STATUS',
                              tokens,
                              align: TextAlign.right,
                            ),
                          ],
                        ),
                ),
                Divider(height: 1, color: tokens.border),
                for (var i = 0; i < accounts.length; i++) ...[
                  _StaffTableRow(
                    account: accounts[i],
                    wide: wide,
                    isProtectedLastAdmin: isLastActiveAdmin(
                      allAccounts,
                      accounts[i],
                    ),
                    isSelf: currentUserId == accounts[i].id,
                    onEdit: () => onEdit(accounts[i]),
                    onResetCredentials: () => onResetCredentials(accounts[i]),
                    onToggleActive: () => onToggleActive(accounts[i]),
                    onDelete: () => onDelete(accounts[i]),
                  ),
                  if (i < accounts.length - 1)
                    Divider(height: 1, color: tokens.border),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _headerLabel(
    String text,
    PgDesignTokens tokens, {
    TextAlign align = TextAlign.left,
  }) {
    return Text(
      text,
      textAlign: align,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.label.copyWith(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: tokens.textMuted,
      ),
    );
  }
}

class _StaffTableRow extends StatefulWidget {
  const _StaffTableRow({
    required this.account,
    required this.wide,
    required this.isProtectedLastAdmin,
    required this.isSelf,
    required this.onEdit,
    required this.onResetCredentials,
    required this.onToggleActive,
    required this.onDelete,
  });

  final UserAccount account;
  final bool wide;
  final bool isProtectedLastAdmin;
  final bool isSelf;
  final FutureOr<void> Function() onEdit;
  final FutureOr<void> Function() onResetCredentials;
  final FutureOr<void> Function() onToggleActive;
  final FutureOr<void> Function() onDelete;

  @override
  State<_StaffTableRow> createState() => _StaffTableRowState();
}

class _StaffTableRowState extends State<_StaffTableRow> {
  bool _hovered = false;

  String _permissionSummary(List<String> perms) {
    if (perms.isEmpty) return 'KDS view only';
    if (perms.length >= 10) return 'Full access (all 10 overrides)';
    if (perms.length <= 3) return perms.join(' · ');
    return '${perms.take(3).join(' · ')} +${perms.length - 3}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final account = widget.account;
    final roleColor = staffRoleColor(account.role, tokens);
    final roleInk = staffRoleInkColor(account.role, tokens);
    final perms = _staffPermissionLabels(account);

    final avatar = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: account.isActive
            ? roleColor
            : (tokens.isDark ? tokens.surfaceElevated : tokens.surfaceLowest),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        staffInitials(account.displayName),
        style: AppTextStyles.caption.copyWith(
          color: account.isActive ? roleInk : tokens.textMuted,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );

    final actionButtons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StaffIconAction(
          key: Key('account_edit_${account.id}'),
          tooltip: 'Edit account',
          icon: LucideIcons.pencil,
          color: tokens.textPrimary,
          onTap: widget.onEdit,
        ),
        const SizedBox(width: 2),
        _StaffIconAction(
          key: Key('account_reset_${account.id}'),
          tooltip: 'Reset PIN / Password',
          icon: LucideIcons.keyRound,
          color: tokens.secondary,
          onTap: widget.onResetCredentials,
        ),
        const SizedBox(width: 2),
        _StaffIconAction(
          key: Key('account_toggle_${account.id}'),
          tooltip: account.isActive ? 'Disable account' : 'Enable account',
          icon: account.isActive ? LucideIcons.userX : LucideIcons.userCheck,
          color: account.isActive ? tokens.textSecondary : tokens.success,
          onTap: widget.onToggleActive,
        ),
        const SizedBox(width: 2),
        _StaffIconAction(
          key: Key('account_delete_${account.id}'),
          tooltip: widget.isProtectedLastAdmin
              ? 'Cannot delete last active Admin'
              : 'Delete account',
          icon: LucideIcons.trash2,
          color: widget.isProtectedLastAdmin ? tokens.textMuted : tokens.danger,
          onTap: widget.onDelete,
        ),
      ],
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: PgMotion.duration(context, PgMotion.instant),
        color: _hovered ? tokens.surfaceHover : Colors.transparent,
        padding: EdgeInsets.symmetric(
          horizontal: widget.wide ? AppSpacing.lg : AppSpacing.md,
          vertical: 12,
        ),
        child: widget.wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // STAFF MEMBER
                  Expanded(
                    flex: 26,
                    child: Row(
                      children: [
                        avatar,
                        const SizedBox(width: AppSpacing.sm + 2),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      account.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (widget.isSelf) ...[
                                    const SizedBox(width: 6),
                                    const PgBadge(
                                      label: 'YOU',
                                      tone: PgBadgeTone.neutral,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '@${account.username}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.monoSmall.copyWith(
                                  color: tokens.textSecondary,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // ROLE
                  Expanded(
                    flex: 15,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PgBadge(
                          label: account.role.label,
                          tone: staffRoleBadgeTone(account.role),
                        ),
                        if (widget.isProtectedLastAdmin) ...[
                          const SizedBox(height: 3),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.lock,
                                size: 10.5,
                                color: tokens.secondary,
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  'Last Admin',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.label.copyWith(
                                    fontSize: 10,
                                    color: tokens.secondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // PERMISSIONS
                  Expanded(
                    flex: 27,
                    child: Text(
                      _permissionSummary(perms),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        color: perms.isEmpty
                            ? tokens.textMuted
                            : tokens.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // STATUS
                  Expanded(
                    flex: 14,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PgBadge(
                          label: account.isActive ? 'Active' : 'Disabled',
                          tone: account.isActive
                              ? PgBadgeTone.success
                              : PgBadgeTone.danger,
                          showDot: true,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          PgFormatters.dateShort(account.updatedAt),
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 10.5,
                            color: tokens.textMuted,
                            fontFeatures: AppTextStyles.tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  // ACTIONS
                  SizedBox(
                    width: 148,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: actionButtons,
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      avatar,
                      const SizedBox(width: AppSpacing.sm + 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    account.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                ),
                                if (widget.isSelf) ...[
                                  const SizedBox(width: 5),
                                  const PgBadge(
                                    label: 'YOU',
                                    tone: PgBadgeTone.neutral,
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              '@${account.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.monoSmall.copyWith(
                                fontSize: 11.5,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      PgBadge(
                        label: account.isActive ? 'Active' : 'Disabled',
                        tone: account.isActive
                            ? PgBadgeTone.success
                            : PgBadgeTone.danger,
                        showDot: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              account.role.label +
                                  (widget.isProtectedLastAdmin
                                      ? ' · Last Admin'
                                      : ''),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              _permissionSummary(perms),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      actionButtons,
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class _StaffIconAction extends StatelessWidget {
  const _StaffIconAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final FutureOr<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () {
          onTap();
        },
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(child: Icon(icon, size: 15, color: color)),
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

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final roleColor = staffRoleColor(account.role, tokens);
    final roleInk = staffRoleInkColor(account.role, tokens);
    final chips = _staffPermissionLabels(account);
    final visibleChips = chips.take(5).toList();
    final extraCount = chips.length - visibleChips.length;

    return PgCard(
      borderColor: !account.isActive
          ? tokens.danger.withValues(alpha: 0.35)
          : (isProtectedLastAdmin
                ? tokens.secondary.withValues(alpha: 0.35)
                : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: account.isActive
                          ? roleColor
                          : (tokens.isDark
                                ? tokens.surfaceElevated
                                : tokens.surfaceLowest),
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
                  const SizedBox(width: AppSpacing.sm + 2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                account.displayName,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (isSelf) ...[
                              const SizedBox(width: 6),
                              const PgBadge(
                                label: 'YOU',
                                tone: PgBadgeTone.neutral,
                              ),
                            ],
                          ],
                        ),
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
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  PgBadge(
                    label: account.role.label,
                    tone: staffRoleBadgeTone(account.role),
                  ),
                  if (isProtectedLastAdmin)
                    const PgBadge(
                      label: 'Last Admin',
                      tone: PgBadgeTone.warning,
                      icon: LucideIcons.lock,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (chips.isEmpty)
                Text(
                  'KDS view only · No POS overrides granted',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textMuted,
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final chip in visibleChips)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.isDark
                              ? tokens.surfaceElevated.withValues(alpha: 0.65)
                              : tokens.canvas,
                          borderRadius: AppRadius.pillBorder,
                        ),
                        child: Text(
                          chip,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    if (extraCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.secondaryTint,
                          borderRadius: AppRadius.pillBorder,
                        ),
                        child: Text(
                          '+$extraCount more',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.secondary,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: AppSpacing.md),
              Divider(height: 1, color: tokens.border),
              const SizedBox(height: 6),
              Wrap(
                spacing: 2,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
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
                    color: account.isActive
                        ? tokens.textSecondary
                        : tokens.success,
                    onTap: onToggleActive,
                  ),
                  _StaffIconAction(
                    key: Key('account_delete_${account.id}'),
                    tooltip: isProtectedLastAdmin
                        ? 'Cannot delete last active Admin'
                        : 'Delete account',
                    icon: LucideIcons.trash2,
                    color: isProtectedLastAdmin
                        ? tokens.textMuted
                        : tokens.danger,
                    onTap: onDelete,
                  ),
                ],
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
    return InkWell(
      onTap: () {
        onTap();
      },
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
