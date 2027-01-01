/// Staff roles governing RBAC permissions and navigation filtering.
enum UserRole {
  admin('admin', 'Admin / Owner'),
  manager('manager', 'Manager'),
  waiter('waiter', 'Waiter'),
  kitchen('kitchen', 'Kitchen Staff'),
  cashier('cashier', 'Cashier');

  const UserRole(this.wireValue, this.label);

  final String wireValue;
  final String label;

  static UserRole fromWire(String? value) {
    return UserRole.values.firstWhere(
      (e) => e.wireValue == value || e.name == value,
      orElse: () => UserRole.waiter,
    );
  }
}

/// Fine-grained RBAC flags stored inside each [UserAccount].
class UserPermissions {
  const UserPermissions({
    this.canMakeDirectBill = false,
    this.canApplyDiscount = false,
    this.maxDiscountPercent = 0.0,
    this.canVoidItem = false,
    this.canEditMenu = false,
    this.canManageTables = false,
    this.canVerifyCustomerSession = false,
    this.canCloseSession = false,
    this.canAccessReports = false,
    this.canManageWebMenuAndBackups = false,
    this.canManageAccounts = false,
  });

  final bool canMakeDirectBill;
  final bool canApplyDiscount;
  final double maxDiscountPercent;
  final bool canVoidItem;
  final bool canEditMenu;
  final bool canManageTables;
  final bool canVerifyCustomerSession;
  final bool canCloseSession;
  final bool canAccessReports;
  final bool canManageWebMenuAndBackups;
  final bool canManageAccounts;

  bool get canManageLanAndBackups => canManageWebMenuAndBackups;

  factory UserPermissions.defaultsForRole(UserRole role) {
    switch (role) {
      case UserRole.admin:
        return const UserPermissions(
          canMakeDirectBill: true,
          canApplyDiscount: true,
          maxDiscountPercent: 100,
          canVoidItem: true,
          canEditMenu: true,
          canManageTables: true,
          canVerifyCustomerSession: true,
          canCloseSession: true,
          canAccessReports: true,
          canManageWebMenuAndBackups: true,
          canManageAccounts: true,
        );
      case UserRole.manager:
        return const UserPermissions(
          canMakeDirectBill: true,
          canApplyDiscount: true,
          maxDiscountPercent: 25,
          canVoidItem: true,
          canEditMenu: true,
          canManageTables: true,
          canVerifyCustomerSession: true,
          canCloseSession: true,
          canAccessReports: true,
          canManageWebMenuAndBackups: true,
          canManageAccounts: false,
        );
      case UserRole.cashier:
        return const UserPermissions(
          canMakeDirectBill: true,
          canApplyDiscount: true,
          maxDiscountPercent: 10,
          canVoidItem: false,
          canEditMenu: false,
          canManageTables: false,
          canVerifyCustomerSession: true,
          canCloseSession: true,
          canAccessReports: false,
          canManageWebMenuAndBackups: false,
          canManageAccounts: false,
        );
      case UserRole.waiter:
        return const UserPermissions(
          canMakeDirectBill: false,
          canApplyDiscount: false,
          maxDiscountPercent: 0,
          canVoidItem: false,
          canEditMenu: false,
          canManageTables: false,
          canVerifyCustomerSession: true,
          canCloseSession: false,
          canAccessReports: false,
          canManageWebMenuAndBackups: false,
          canManageAccounts: false,
        );
      case UserRole.kitchen:
        return const UserPermissions();
    }
  }

  UserPermissions copyWith({
    bool? canMakeDirectBill,
    bool? canApplyDiscount,
    double? maxDiscountPercent,
    bool? canVoidItem,
    bool? canEditMenu,
    bool? canManageTables,
    bool? canVerifyCustomerSession,
    bool? canCloseSession,
    bool? canAccessReports,
    bool? canManageWebMenuAndBackups,
    bool? canManageLanAndBackups,
    bool? canManageAccounts,
  }) {
    return UserPermissions(
      canMakeDirectBill: canMakeDirectBill ?? this.canMakeDirectBill,
      canApplyDiscount: canApplyDiscount ?? this.canApplyDiscount,
      maxDiscountPercent: maxDiscountPercent ?? this.maxDiscountPercent,
      canVoidItem: canVoidItem ?? this.canVoidItem,
      canEditMenu: canEditMenu ?? this.canEditMenu,
      canManageTables: canManageTables ?? this.canManageTables,
      canVerifyCustomerSession:
          canVerifyCustomerSession ?? this.canVerifyCustomerSession,
      canCloseSession: canCloseSession ?? this.canCloseSession,
      canAccessReports: canAccessReports ?? this.canAccessReports,
      canManageWebMenuAndBackups:
          canManageWebMenuAndBackups ??
          canManageLanAndBackups ??
          this.canManageWebMenuAndBackups,
      canManageAccounts: canManageAccounts ?? this.canManageAccounts,
    );
  }

  Map<String, dynamic> toJson() => {
    'canMakeDirectBill': canMakeDirectBill,
    'canApplyDiscount': canApplyDiscount,
    'maxDiscountPercent': maxDiscountPercent,
    'canVoidItem': canVoidItem,
    'canEditMenu': canEditMenu,
    'canManageTables': canManageTables,
    'canVerifyCustomerSession': canVerifyCustomerSession,
    'canCloseSession': canCloseSession,
    'canAccessReports': canAccessReports,
    'canManageWebMenuAndBackups': canManageWebMenuAndBackups,
    'canManageAccounts': canManageAccounts,
  };

  factory UserPermissions.fromJson(Map<String, dynamic> json) {
    return UserPermissions(
      canMakeDirectBill: json['canMakeDirectBill'] as bool? ?? false,
      canApplyDiscount: json['canApplyDiscount'] as bool? ?? false,
      maxDiscountPercent: (json['maxDiscountPercent'] as num?)?.toDouble() ?? 0,
      canVoidItem: json['canVoidItem'] as bool? ?? false,
      canEditMenu: json['canEditMenu'] as bool? ?? false,
      canManageTables: json['canManageTables'] as bool? ?? false,
      canVerifyCustomerSession:
          json['canVerifyCustomerSession'] as bool? ?? false,
      canCloseSession: json['canCloseSession'] as bool? ?? false,
      canAccessReports: json['canAccessReports'] as bool? ?? false,
      canManageWebMenuAndBackups:
          (json['canManageWebMenuAndBackups'] ??
                  json['canManageLanAndBackups'])
              as bool? ??
          false,
      canManageAccounts: json['canManageAccounts'] as bool? ?? false,
    );
  }
}

/// Canonical versions for Dawatos Privacy Policy & Terms and Conditions.
abstract final class LegalPolicyVersions {
  static const String privacyVersion = '1.3.0';
  static const String termsVersion = '1.3.0';
  static const String effectiveDateLabel = 'January 1, 2027';
}

/// Local staff account with salted SHA-256 PIN and password hashes.
class UserAccount {
  const UserAccount({
    required this.id,
    required this.username,
    required this.displayName,
    required this.role,
    required this.pinSalt,
    required this.pinHash,
    required this.passwordSalt,
    required this.passwordHash,
    this.isActive = true,
    required this.permissions,
    this.acceptedPrivacyVersion,
    this.acceptedPrivacyAt,
    this.acceptedTermsVersion,
    this.acceptedTermsAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String username;
  final String displayName;
  final UserRole role;
  final String pinSalt;
  final String pinHash;
  final String passwordSalt;
  final String passwordHash;
  final bool isActive;
  final UserPermissions permissions;
  final String? acceptedPrivacyVersion;
  final DateTime? acceptedPrivacyAt;
  final String? acceptedTermsVersion;
  final DateTime? acceptedTermsAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasAcceptedPrivacy =>
      acceptedPrivacyVersion == LegalPolicyVersions.privacyVersion &&
      acceptedPrivacyAt != null;

  bool get hasAcceptedTerms =>
      acceptedTermsVersion == LegalPolicyVersions.termsVersion &&
      acceptedTermsAt != null;

  bool get hasAcceptedAllLegal => hasAcceptedPrivacy && hasAcceptedTerms;

  int get pendingLegalCount =>
      (hasAcceptedPrivacy ? 0 : 1) + (hasAcceptedTerms ? 0 : 1);

  /// Returns a safe copy with credential hashes redacted for logs or UI payloads.
  Map<String, dynamic> toPublicJson() => {
    'id': id,
    'username': username,
    'displayName': displayName,
    'role': role.wireValue,
    'isActive': isActive,
    'permissions': permissions.toJson(),
    if (acceptedPrivacyVersion != null)
      'acceptedPrivacyVersion': acceptedPrivacyVersion,
    if (acceptedPrivacyAt != null)
      'acceptedPrivacyAt': acceptedPrivacyAt!.toIso8601String(),
    if (acceptedTermsVersion != null)
      'acceptedTermsVersion': acceptedTermsVersion,
    if (acceptedTermsAt != null)
      'acceptedTermsAt': acceptedTermsAt!.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  UserAccount copyWith({
    String? id,
    String? username,
    String? displayName,
    UserRole? role,
    String? pinSalt,
    String? pinHash,
    String? passwordSalt,
    String? passwordHash,
    bool? isActive,
    UserPermissions? permissions,
    String? acceptedPrivacyVersion,
    DateTime? acceptedPrivacyAt,
    String? acceptedTermsVersion,
    DateTime? acceptedTermsAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserAccount(
      id: id ?? this.id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      pinSalt: pinSalt ?? this.pinSalt,
      pinHash: pinHash ?? this.pinHash,
      passwordSalt: passwordSalt ?? this.passwordSalt,
      passwordHash: passwordHash ?? this.passwordHash,
      isActive: isActive ?? this.isActive,
      permissions: permissions ?? this.permissions,
      acceptedPrivacyVersion:
          acceptedPrivacyVersion ?? this.acceptedPrivacyVersion,
      acceptedPrivacyAt: acceptedPrivacyAt ?? this.acceptedPrivacyAt,
      acceptedTermsVersion: acceptedTermsVersion ?? this.acceptedTermsVersion,
      acceptedTermsAt: acceptedTermsAt ?? this.acceptedTermsAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'displayName': displayName,
    'role': role.wireValue,
    'pinSalt': pinSalt,
    'pinHash': pinHash,
    'passwordSalt': passwordSalt,
    'passwordHash': passwordHash,
    'isActive': isActive,
    'permissions': permissions.toJson(),
    if (acceptedPrivacyVersion != null)
      'acceptedPrivacyVersion': acceptedPrivacyVersion,
    if (acceptedPrivacyAt != null)
      'acceptedPrivacyAt': acceptedPrivacyAt!.toIso8601String(),
    if (acceptedTermsVersion != null)
      'acceptedTermsVersion': acceptedTermsVersion,
    if (acceptedTermsAt != null)
      'acceptedTermsAt': acceptedTermsAt!.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory UserAccount.fromJson(Map<String, dynamic> json) {
    final role = UserRole.fromWire(json['role']?.toString());
    final permsRaw = json['permissions'];
    final rawPrivVer =
        (json['acceptedPrivacyVersion'] ?? json['accepted_privacy_version'])
            ?.toString()
            .trim();
    final rawTermsVer =
        (json['acceptedTermsVersion'] ?? json['accepted_terms_version'])
            ?.toString()
            .trim();
    return UserAccount(
      id: (json['id'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      displayName:
          (json['displayName'] ?? json['display_name'] ?? '').toString(),
      role: role,
      pinSalt: (json['pinSalt'] ?? json['pin_salt'] ?? '').toString(),
      pinHash: (json['pinHash'] ?? json['pin_hash'] ?? '').toString(),
      passwordSalt:
          (json['passwordSalt'] ?? json['password_salt'] ?? '').toString(),
      passwordHash:
          (json['passwordHash'] ?? json['password_hash'] ?? '').toString(),
      isActive: (json['isActive'] ?? json['is_active']) as bool? ?? true,
      permissions: permsRaw is Map
          ? UserPermissions.fromJson(Map<String, dynamic>.from(permsRaw))
          : UserPermissions.defaultsForRole(role),
      acceptedPrivacyVersion:
          rawPrivVer != null && rawPrivVer.isNotEmpty ? rawPrivVer : null,
      acceptedPrivacyAt: DateTime.tryParse(
        (json['acceptedPrivacyAt'] ?? json['accepted_privacy_at'] ?? '')
            .toString(),
      ),
      acceptedTermsVersion:
          rawTermsVer != null && rawTermsVer.isNotEmpty ? rawTermsVer : null,
      acceptedTermsAt: DateTime.tryParse(
        (json['acceptedTermsAt'] ?? json['accepted_terms_at'] ?? '').toString(),
      ),
      createdAt:
          DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt:
          DateTime.tryParse(
            (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
          ) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}
