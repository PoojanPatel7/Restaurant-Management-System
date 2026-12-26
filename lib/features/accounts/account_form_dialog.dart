import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import 'login_screen.dart';

/// Returns `true` when [target] is the only active Admin account in [accounts].
///
/// Used to strictly block disabling, demoting, or deleting the last active Admin.
bool isLastActiveAdmin(List<UserAccount> accounts, UserAccount target) {
  if (!target.isActive || target.role != UserRole.admin) return false;
  final activeAdmins = accounts
      .where((a) => a.isActive && a.role == UserRole.admin)
      .length;
  return activeAdmins <= 1;
}

/// Modal dialog for creating or editing a staff [UserAccount] and all 11 RBAC flags.
class AccountFormDialog extends ConsumerStatefulWidget {
  const AccountFormDialog({super.key, this.existing});

  final UserAccount? existing;

  static Future<UserAccount?> show(
    BuildContext context, {
    UserAccount? existing,
  }) {
    return showDialog<UserAccount>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AccountFormDialog(existing: existing),
    );
  }

  @override
  ConsumerState<AccountFormDialog> createState() => _AccountFormDialogState();
}

class _AccountFormDialogState extends ConsumerState<AccountFormDialog> {
  static const Uuid _uuid = Uuid();

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _pinCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _maxDiscountCtrl;

  late UserRole _role;
  late bool _isActive;
  late UserPermissions _permissions;

  bool _obscurePin = true;
  bool _obscurePassword = true;
  bool _isSaving = false;
  String? _formError;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameCtrl = TextEditingController(text: existing?.displayName ?? '');
    _usernameCtrl = TextEditingController(text: existing?.username ?? '');
    _pinCtrl = TextEditingController();
    _passwordCtrl = TextEditingController();
    _role = existing?.role ?? UserRole.waiter;
    _isActive = existing?.isActive ?? true;
    _permissions = existing?.permissions ?? UserPermissions.defaultsForRole(_role);
    _maxDiscountCtrl = TextEditingController(
      text: _formatDiscount(_permissions.maxDiscountPercent),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _pinCtrl.dispose();
    _passwordCtrl.dispose();
    _maxDiscountCtrl.dispose();
    super.dispose();
  }

  String _formatDiscount(double value) {
    final clamped = value.clamp(0, 100);
    return clamped % 1 == 0
        ? clamped.toInt().toString()
        : clamped.toStringAsFixed(1);
  }

  void _applyRoleDefaults(UserRole role) {
    final defaults = UserPermissions.defaultsForRole(role);
    setState(() {
      _role = role;
      _permissions = defaults;
      _maxDiscountCtrl.text = _formatDiscount(defaults.maxDiscountPercent);
      _formError = null;
    });
  }

  void _resetPermissionsToRole() {
    final defaults = UserPermissions.defaultsForRole(_role);
    setState(() {
      _permissions = defaults;
      _maxDiscountCtrl.text = _formatDiscount(defaults.maxDiscountPercent);
    });
  }

  void _updateDiscount(double value) {
    final clamped = value.clamp(0.0, 100.0);
    setState(() {
      _permissions = _permissions.copyWith(maxDiscountPercent: clamped);
      final formatted = _formatDiscount(clamped);
      if (_maxDiscountCtrl.text != formatted) {
        _maxDiscountCtrl.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      }
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _formError = null);

    if (!(_formKey.currentState?.validate() ?? false)) return;

    final currentUser = ref.read(currentUserProvider);
    final canManage =
        currentUser != null &&
        (currentUser.role == UserRole.admin ||
            currentUser.permissions.canManageAccounts);
    if (!canManage) {
      setState(() {
        _formError = 'You do not have permission to manage staff accounts.';
      });
      return;
    }

    final accounts = ref.read(accountsProvider);
    final existing = widget.existing;
    if (currentUser.role != UserRole.admin &&
        (_role == UserRole.admin || existing?.role == UserRole.admin)) {
      setState(() {
        _formError =
            'Only an Admin can create, promote, or edit Admin accounts.';
      });
      return;
    }

    final lockedLastAdmin =
        existing != null && isLastActiveAdmin(accounts, existing);

    if (lockedLastAdmin && (!_isActive || _role != UserRole.admin)) {
      setState(() {
        _formError =
            'Cannot disable or demote the last active Admin account.';
      });
      return;
    }

    final normalizedUsername = _usernameCtrl.text.trim().toLowerCase();
    final duplicate = accounts.any(
      (a) =>
          a.id != existing?.id &&
          a.username.toLowerCase() == normalizedUsername,
    );
    if (duplicate) {
      setState(() {
        _formError = 'Username "$normalizedUsername" is already in use.';
      });
      return;
    }

    final pinRaw = _pinCtrl.text.trim();
    if (pinRaw.isNotEmpty) {
      final pinCollision = accounts.any(
        (a) =>
            a.id != existing?.id &&
            a.pinSalt.isNotEmpty &&
            a.pinHash.isNotEmpty &&
            SecurityUtils.verifySecret(pinRaw, a.pinSalt, a.pinHash),
      );
      if (pinCollision) {
        setState(() {
          _formError =
              'This PIN is already assigned to another staff account. Choose a unique PIN.';
        });
        return;
      }
    }

    final parsedDiscount = double.tryParse(_maxDiscountCtrl.text.trim());
    final effectiveDiscount = _permissions.canApplyDiscount
        ? (parsedDiscount ?? _permissions.maxDiscountPercent).clamp(0.0, 100.0)
        : 0.0;
    final finalPermissions = _permissions.copyWith(
      maxDiscountPercent: effectiveDiscount,
    );

    final passwordRaw = _passwordCtrl.text;

    String pinSalt = existing?.pinSalt ?? '';
    String pinHash = existing?.pinHash ?? '';
    if (pinRaw.isNotEmpty) {
      pinSalt = SecurityUtils.generateSalt();
      pinHash = SecurityUtils.hashSecret(pinRaw, pinSalt);
    }

    String passwordSalt = existing?.passwordSalt ?? '';
    String passwordHash = existing?.passwordHash ?? '';
    if (passwordRaw.isNotEmpty) {
      passwordSalt = SecurityUtils.generateSalt();
      passwordHash = SecurityUtils.hashSecret(passwordRaw, passwordSalt);
    }

    final now = DateTime.now().toUtc();
    final saved = UserAccount(
      id: existing?.id ?? 'usr-${_uuid.v4().substring(0, 8)}',
      username: _usernameCtrl.text.trim(),
      displayName: _nameCtrl.text.trim(),
      role: _role,
      pinSalt: pinSalt,
      pinHash: pinHash,
      passwordSalt: passwordSalt,
      passwordHash: passwordHash,
      isActive: _isActive,
      permissions: finalPermissions,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertAccount(
        saved,
        plainPin: pinRaw.isNotEmpty ? pinRaw : null,
        plainPassword: passwordRaw.isNotEmpty ? passwordRaw : null,
      );
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.accounts,
          severity: lockedLastAdmin || !saved.isActive
              ? AuditSeverity.warning
              : AuditSeverity.info,
          action: _isEditing ? 'ACCOUNT_UPDATED' : 'ACCOUNT_CREATED',
          message: _isEditing
              ? 'Updated staff account ${saved.displayName} (@${saved.username}, ${saved.role.label}).'
              : 'Created staff account ${saved.displayName} (@${saved.username}, ${saved.role.label}).',
          metadata: {
            'accountId': saved.id,
            'username': saved.username,
            'role': saved.role.wireValue,
            'isActive': saved.isActive,
            'maxDiscountPercent': saved.permissions.maxDiscountPercent,
            'pinChanged': pinRaw.isNotEmpty,
            'passwordChanged': passwordRaw.isNotEmpty,
          },
        );
      }
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _formError = 'Could not save account: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final currentUser = ref.watch(currentUserProvider);
    final isActorAdmin = currentUser?.role == UserRole.admin;
    final accounts = ref.watch(accountsProvider);
    final lockedLastAdmin =
        widget.existing != null && isLastActiveAdmin(accounts, widget.existing!);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompact = screenWidth < 600;
    final dialogWidth = screenWidth < 680 ? screenWidth - 24 : 660.0;
    final bodyPad = isCompact ? AppSpacing.lg : AppSpacing.xl;

    return PopScope(
      canPop: !_isSaving,
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: isCompact ? AppSpacing.md : AppSpacing.lg,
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
                PgLinearProcessingBar(
                  isProcessing: _isSaving,
                  color: tokens.primary,
                ),
                // Header
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: bodyPad,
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
                          _isEditing
                              ? LucideIcons.userPen
                              : LucideIcons.userPlus,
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
                              _isEditing
                                  ? 'Edit Staff Account'
                                  : 'New Staff Account',
                              style: AppTextStyles.h2.copyWith(
                                color: tokens.textPrimary,
                              ),
                            ),
                            Text(
                              _isEditing
                                  ? '@${widget.existing!.username}'
                                  : 'Configure credentials & granular RBAC permissions',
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
                        icon: Icon(
                          LucideIcons.x,
                          color: tokens.textSecondary,
                        ),
                        onPressed: _isSaving
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),

              // Scrollable body
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(bodyPad),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_formError != null) ...[
                          _DialogBanner(
                            message: _formError!,
                            isWarning: false,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        if (lockedLastAdmin) ...[
                          const _DialogBanner(
                            message:
                                'Last active Admin account: disabling or changing its role is strictly locked to prevent lockout.',
                            isWarning: true,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        const _SectionHeader(
                          title: 'Profile & Role',
                          icon: LucideIcons.idCard,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final twoCol = constraints.maxWidth >= 460;
                            final nameField = TextFormField(
                              key: const Key('account_name_field'),
                              controller: _nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Full Name',
                                hintText: 'e.g. Meera Iyer',
                              ),
                              validator: (v) =>
                                  PgValidators.required(
                                    v,
                                    label: 'Full name',
                                  ) ??
                                  PgValidators.maxLength(
                                    v,
                                    80,
                                    label: 'Full name',
                                  ),
                            );
                            final usernameField = TextFormField(
                              key: const Key('account_username_field'),
                              controller: _usernameCtrl,
                              autocorrect: false,
                              decoration: const InputDecoration(
                                labelText: 'Username',
                                hintText: 'e.g. meera.cashier',
                              ),
                              validator: PgValidators.username,
                            );
                            if (!twoCol) {
                              return Column(
                                children: [
                                  nameField,
                                  const SizedBox(height: AppSpacing.md),
                                  usernameField,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: nameField),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(child: usernameField),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            Text(
                              'Role Preset',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            PgAsyncInkWell(
                              key: const Key('account_reset_role_defaults_btn'),
                              onTap: _resetPermissionsToRole,
                              borderRadius: AppRadius.controlBorder,
                              showProgressBar: false,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                  vertical: AppSpacing.xs,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.rotateCcw,
                                      size: 14,
                                      color: tokens.primary,
                                    ),
                                    const SizedBox(width: AppSpacing.xs + 2),
                                    Text(
                                      'Reset to role defaults',
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        color: tokens.primary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final role in UserRole.values)
                              _RoleSelectChip(
                                role: role,
                                selected: _role == role,
                                disabled:
                                    (lockedLastAdmin && role != UserRole.admin) ||
                                    (!isActorAdmin && role == UserRole.admin),
                                onTap: () {
                                  if (lockedLastAdmin && role != UserRole.admin) {
                                    setState(() {
                                      _formError =
                                          'Cannot change the role of the last active Admin.';
                                    });
                                    return;
                                  }
                                  if (!isActorAdmin && role == UserRole.admin) {
                                    setState(() {
                                      _formError =
                                          'Only an Admin can assign the Admin role.';
                                    });
                                    return;
                                  }
                                  _applyRoleDefaults(role);
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.lg),

                        // Active toggle
                        Material(
                          color: tokens.surfaceDefault,
                          shape: RoundedRectangleBorder(
                            borderRadius: AppRadius.controlBorder,
                            side: BorderSide(color: tokens.hairlineBorder),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: SwitchListTile(
                            key: const Key('account_active_switch'),
                            title: Text(
                              'Account Active',
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: tokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              _isActive
                                  ? 'Staff can sign in and access permitted stations.'
                                  : 'Disabled accounts are blocked from signing in.',
                              style: AppTextStyles.caption.copyWith(
                                color: tokens.textSecondary,
                              ),
                            ),
                            activeThumbColor: tokens.onPrimary,
                            activeTrackColor: tokens.primary,
                            value: _isActive,
                            onChanged: (next) {
                              if (lockedLastAdmin && !next) {
                                setState(() {
                                  _formError =
                                      'Cannot disable the last active Admin account.';
                                });
                                return;
                              }
                              setState(() {
                                _isActive = next;
                                _formError = null;
                              });
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),

                        // Credentials section
                        _SectionHeader(
                          title: _isEditing
                              ? 'Credentials (optional — leave blank to keep)'
                              : 'Credentials (Salted SHA-256)',
                          icon: LucideIcons.keyRound,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final twoCol = constraints.maxWidth >= 460;
                            final pinField = TextFormField(
                              key: const Key('account_pin_field'),
                              controller: _pinCtrl,
                              obscureText: _obscurePin,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(6),
                              ],
                              style: AppTextStyles.mono,
                              decoration: InputDecoration(
                                labelText: _isEditing
                                    ? 'New PIN (4–6 digits)'
                                    : 'Quick PIN (4–6 digits)',
                                hintText: _isEditing
                                    ? 'Leave blank to keep'
                                    : 'e.g. 6789',
                                suffixIcon: PgAsyncIconButton(
                                  showSuccessFeedback: false,
                                  icon: Icon(
                                    _obscurePin
                                        ? LucideIcons.eye
                                        : LucideIcons.eyeOff,
                                    size: 16,
                                  ),
                                  onPressed: () =>
                                      setState(() => _obscurePin = !_obscurePin),
                                ),
                              ),
                              validator: (v) {
                                if (_isEditing &&
                                    (v == null || v.trim().isEmpty)) {
                                  return null;
                                }
                                return PgValidators.pin(v);
                              },
                            );
                            final passwordField = TextFormField(
                              key: const Key('account_password_field'),
                              controller: _passwordCtrl,
                              obscureText: _obscurePassword,
                              decoration: InputDecoration(
                                labelText: _isEditing
                                    ? 'New Password (min 6 chars)'
                                    : 'Password (min 6 chars)',
                                hintText: _isEditing
                                    ? 'Leave blank to keep'
                                    : 'Minimum 6 characters',
                                suffixIcon: PgAsyncIconButton(
                                  showSuccessFeedback: false,
                                  icon: Icon(
                                    _obscurePassword
                                        ? LucideIcons.eye
                                        : LucideIcons.eyeOff,
                                    size: 16,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                ),
                              ),
                              validator: (v) {
                                if (_isEditing && (v == null || v.isEmpty)) {
                                  return null;
                                }
                                if (v != null && v.trim().isEmpty) {
                                  return 'Password cannot be only spaces';
                                }
                                return PgValidators.password(v);
                              },
                            );
                            if (!twoCol) {
                              return Column(
                                children: [
                                  pinField,
                                  const SizedBox(height: AppSpacing.md),
                                  passwordField,
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: pinField),
                                const SizedBox(width: AppSpacing.md),
                                Expanded(child: passwordField),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.xl),

                        // All 11 granular permission controls
                        const _SectionHeader(
                          title: 'Granular Permissions (11 Controls)',
                          icon: LucideIcons.slidersHorizontal,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _PermissionTile(
                          tileKey: const Key('perm_canMakeDirectBill'),
                          title: 'Make Direct Bill',
                          subtitle: 'Create takeaway/counter GST bills (F2)',
                          value: _permissions.canMakeDirectBill,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canMakeDirectBill: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canApplyDiscount'),
                          title: 'Apply Discount',
                          subtitle: 'Allow percentage or flat discounts on bills',
                          value: _permissions.canApplyDiscount,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canApplyDiscount: v,
                            ),
                          ),
                        ),
                        // Control #3: maxDiscountPercent (0-100%)
                        Container(
                          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                          padding: const EdgeInsets.all(AppSpacing.md),
                          decoration: BoxDecoration(
                            color: _permissions.canApplyDiscount
                                ? tokens.primaryTint
                                : tokens.surfaceDefault,
                            borderRadius: AppRadius.controlBorder,
                            border: Border.all(
                              color: _permissions.canApplyDiscount
                                  ? tokens.primary.withValues(alpha: 0.42)
                                  : tokens.hairlineBorder,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Max Discount %',
                                          style: AppTextStyles.bodyMedium
                                              .copyWith(
                                                color: _permissions
                                                        .canApplyDiscount
                                                    ? tokens.textPrimary
                                                    : tokens.textMuted,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                        Text(
                                          _permissions.canApplyDiscount
                                              ? 'Maximum percentage discount this user may grant (0–100%)'
                                              : 'Enable "Apply Discount" above to activate cap',
                                          style: AppTextStyles.caption.copyWith(
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  SizedBox(
                                    width: 92,
                                    child: TextFormField(
                                      key: const Key('perm_maxDiscountPercent'),
                                      controller: _maxDiscountCtrl,
                                      enabled: _permissions.canApplyDiscount,
                                      textAlign: TextAlign.right,
                                      style: AppTextStyles.mono.copyWith(
                                        color: tokens.textPrimary,
                                      ),
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      decoration: const InputDecoration(
                                        suffixText: '%',
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: AppSpacing.md,
                                          vertical: AppSpacing.sm,
                                        ),
                                      ),
                                      onChanged: (raw) {
                                        final val = double.tryParse(raw.trim());
                                        if (val != null) {
                                          setState(() {
                                            _permissions = _permissions.copyWith(
                                              maxDiscountPercent: val.clamp(
                                                0.0,
                                                100.0,
                                              ),
                                            );
                                          });
                                        }
                                      },
                                      validator: (v) {
                                        if (!_permissions.canApplyDiscount) {
                                          return null;
                                        }
                                        return PgValidators.percent(
                                          v,
                                          label: 'Max discount',
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: tokens.primary,
                                  thumbColor: tokens.primary,
                                  inactiveTrackColor: tokens.surfaceHighest,
                                ),
                                child: Slider(
                                  key: const Key(
                                    'perm_maxDiscountPercent_slider',
                                  ),
                                  min: 0,
                                  max: 100,
                                  divisions: 20,
                                  value: _permissions.maxDiscountPercent.clamp(
                                    0.0,
                                    100.0,
                                  ),
                                  label:
                                      '${_formatDiscount(_permissions.maxDiscountPercent)}%',
                                  onChanged: _permissions.canApplyDiscount
                                      ? _updateDiscount
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canVoidItem'),
                          title: 'Void Items / Bills',
                          subtitle: 'Cancel KOT items or void settled invoices',
                          value: _permissions.canVoidItem,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canVoidItem: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canEditMenu'),
                          title: 'Edit Menu',
                          subtitle:
                              'Add, price, toggle availability & manage categories',
                          value: _permissions.canEditMenu,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canEditMenu: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canManageTables'),
                          title: 'Manage Tables & QR Studio',
                          subtitle: 'Create tables, zones & print table QRs',
                          value: _permissions.canManageTables,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canManageTables: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canVerifyCustomerSession'),
                          title: 'Verify Customer Session',
                          subtitle:
                              'Scan & approve customer self-order QR drafts',
                          value: _permissions.canVerifyCustomerSession,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canVerifyCustomerSession: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canCloseSession'),
                          title: 'Close Session',
                          subtitle: 'Settle table sessions & revoke QR tokens',
                          value: _permissions.canCloseSession,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canCloseSession: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canAccessReports'),
                          title: 'Access Reports & P&L',
                          subtitle:
                              'View sales analytics, expenses & export reports',
                          value: _permissions.canAccessReports,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canAccessReports: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canManageLanAndBackups'),
                          title: 'Manage LAN & Backups',
                          subtitle:
                              'Start/stop Host hub, kick devices & restore data',
                          value: _permissions.canManageLanAndBackups,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canManageLanAndBackups: v,
                            ),
                          ),
                        ),
                        _PermissionTile(
                          tileKey: const Key('perm_canManageAccounts'),
                          title: 'Manage Accounts & RBAC',
                          subtitle:
                              'Create, edit, reset credentials & disable staff',
                          value: _permissions.canManageAccounts,
                          onChanged: (v) => setState(
                            () => _permissions = _permissions.copyWith(
                              canManageAccounts: v,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Footer actions
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: bodyPad,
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
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.of(context).pop(),
                    ),
                    PgButton(
                      key: const Key('account_save_btn'),
                      label: _isEditing ? 'Save Changes' : 'Create Account',
                      icon: LucideIcons.check,
                      isLoading: _isSaving,
                      onPressed: _save,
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

/// Dedicated modal to reset a staff member's PIN and/or Password without altering permissions.
class ResetCredentialsDialog extends ConsumerStatefulWidget {
  const ResetCredentialsDialog({super.key, required this.account});

  final UserAccount account;

  static Future<UserAccount?> show(BuildContext context, UserAccount account) {
    return showDialog<UserAccount>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ResetCredentialsDialog(account: account),
    );
  }

  @override
  ConsumerState<ResetCredentialsDialog> createState() =>
      _ResetCredentialsDialogState();
}

class _ResetCredentialsDialogState
    extends ConsumerState<ResetCredentialsDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _pinCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _obscurePin = true;
  bool _obscurePassword = true;
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _pinCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    setState(() => _error = null);
    final pinRaw = _pinCtrl.text.trim();
    final passwordRaw = _passwordCtrl.text;
    if (pinRaw.isEmpty && passwordRaw.isEmpty) {
      setState(
        () => _error = 'Enter a new PIN, a new password, or both to reset.',
      );
      return;
    }
    final currentUser = ref.read(currentUserProvider);
    final canManage =
        currentUser != null &&
        (currentUser.role == UserRole.admin ||
            currentUser.permissions.canManageAccounts);
    if (!canManage) {
      setState(() => _error = 'You do not have permission to reset credentials.');
      return;
    }
    if (widget.account.role == UserRole.admin &&
        currentUser.role != UserRole.admin) {
      setState(
        () => _error = 'Only an Admin can reset credentials for an Admin account.',
      );
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (pinRaw.isNotEmpty) {
      final accounts = ref.read(accountsProvider);
      final pinCollision = accounts.any(
        (a) =>
            a.id != widget.account.id &&
            a.pinSalt.isNotEmpty &&
            a.pinHash.isNotEmpty &&
            SecurityUtils.verifySecret(pinRaw, a.pinSalt, a.pinHash),
      );
      if (pinCollision) {
        setState(
          () => _error =
              'This PIN is already assigned to another staff account. Choose a unique PIN.',
        );
        return;
      }
    }

    var updated = widget.account;
    if (pinRaw.isNotEmpty) {
      final salt = SecurityUtils.generateSalt();
      updated = updated.copyWith(
        pinSalt: salt,
        pinHash: SecurityUtils.hashSecret(pinRaw, salt),
      );
    }
    if (passwordRaw.isNotEmpty) {
      final salt = SecurityUtils.generateSalt();
      updated = updated.copyWith(
        passwordSalt: salt,
        passwordHash: SecurityUtils.hashSecret(passwordRaw, salt),
      );
    }

    setState(() => _isSaving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      await repo.upsertAccount(
        updated,
        plainPin: pinRaw.isNotEmpty ? pinRaw : null,
        plainPassword: passwordRaw.isNotEmpty ? passwordRaw : null,
      );
      if (!repo.isCloudPaired) {
        await repo.logEvent(
          category: AuditCategory.accounts,
          severity: AuditSeverity.warning,
          action: 'ACCOUNT_CREDENTIALS_RESET',
          message:
              'Reset credentials for ${updated.displayName} (@${updated.username}).',
          metadata: {
            'accountId': updated.id,
            'username': updated.username,
            'pinReset': pinRaw.isNotEmpty,
            'passwordReset': passwordRaw.isNotEmpty,
          },
        );
      }
      if (mounted) Navigator.of(context).pop(updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _error = 'Failed to reset credentials: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: tokens.secondaryTint,
                borderRadius: AppRadius.controlBorder,
              ),
              alignment: Alignment.center,
              child: Icon(
                LucideIcons.keyRound,
                size: 18,
                color: tokens.secondary,
              ),
            ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reset Credentials',
                  style: AppTextStyles.h2.copyWith(
                    color: tokens.textPrimary,
                  ),
                ),
                Text(
                  '${widget.account.displayName} (@${widget.account.username})',
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                _DialogBanner(message: _error!, isWarning: false),
                const SizedBox(height: AppSpacing.md),
              ],
              TextFormField(
                key: const Key('reset_pin_field'),
                controller: _pinCtrl,
                obscureText: _obscurePin,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                style: AppTextStyles.mono,
                decoration: InputDecoration(
                  labelText: 'New PIN (4–6 digits, optional)',
                  hintText: 'Leave blank to keep current PIN',
                  suffixIcon: PgAsyncIconButton(
                    showSuccessFeedback: false,
                    icon: Icon(
                      _obscurePin ? LucideIcons.eye : LucideIcons.eyeOff,
                      size: 16,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePin = !_obscurePin),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  return PgValidators.pin(v);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                key: const Key('reset_password_field'),
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'New Password (min 6 chars, optional)',
                  hintText: 'Leave blank to keep current password',
                  suffixIcon: PgAsyncIconButton(
                    showSuccessFeedback: false,
                    icon: Icon(
                      _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                      size: 16,
                    ),
                    onPressed: () => setState(
                      () => _obscurePassword = !_obscurePassword,
                    ),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return null;
                  return PgValidators.password(v);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Credentials are salted and hashed with SHA-256 locally before saving.',
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.lg,
      ),
      actions: [
        PgButton(
          label: 'Cancel',
          variant: PgButtonVariant.outline,
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
        ),
        PgButton(
          key: const Key('reset_credentials_submit_btn'),
          label: 'Update Credentials',
          icon: LucideIcons.shieldCheck,
          isLoading: _isSaving,
          onPressed: _submit,
        ),
      ],
    ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      children: [
        Icon(icon, size: 16, color: tokens.primary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            title,
            style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
          ),
        ),
      ],
    );
  }
}

class _DialogBanner extends StatelessWidget {
  const _DialogBanner({required this.message, required this.isWarning});

  final String message;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final fg = isWarning ? tokens.secondary : tokens.danger;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.14),
        borderRadius: AppRadius.controlBorder,
        border: Border.all(
          color: fg.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isWarning ? LucideIcons.shieldAlert : LucideIcons.circleAlert,
            size: 16,
            color: fg,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.caption.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleSelectChip extends StatelessWidget {
  const _RoleSelectChip({
    required this.role,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final UserRole role;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final color = staffRoleColor(role, tokens);
    final ink = staffRoleInkColor(role, tokens);
    return Material(
      color: selected ? color : tokens.surfaceDefault,
      borderRadius: AppRadius.pillBorder,
      child: PgAsyncInkWell(
        key: Key('role_chip_${role.wireValue}'),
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
              color: selected ? color : tokens.hairlineBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(
                  LucideIcons.check,
                  size: 14,
                  color: ink,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Text(
                shortRoleLabel(role),
                style: AppTextStyles.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? ink
                      : (disabled ? tokens.textMuted : tokens.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
    this.tileKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final Key? tileKey;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: tokens.surfaceDefault,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.controlBorder,
          side: BorderSide(
            color: value
                ? tokens.primary.withValues(alpha: 0.45)
                : tokens.hairlineBorder,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          key: tileKey,
          dense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          title: Text(
            title,
            style: AppTextStyles.bodyMedium.copyWith(
              color: tokens.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: AppTextStyles.caption.copyWith(
              color: tokens.textSecondary,
            ),
          ),
          activeThumbColor: tokens.onPrimary,
          activeTrackColor: tokens.primary,
          value: value,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
