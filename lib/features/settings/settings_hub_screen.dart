import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/widgets/widgets.dart';
import '../web_menu_backups/backup_utils.dart';
import 'widgets/apple_settings_kit.dart';

/// Unified Apple-style Settings Home (`/settings`) presenting clean, grouped
/// links where tapping any row opens its dedicated full page separately.
///
/// Highlights unmarked Legal documents (Privacy Policy & Terms & Conditions)
/// whenever the signed-in user has not yet recorded acceptance.
class SettingsHubScreen extends ConsumerStatefulWidget {
  const SettingsHubScreen({
    super.key,
    this.initialTab,
    this.onNavigate,
  });

  /// Legacy query parameter preserved for deep-link compatibility.
  final String? initialTab;

  /// Optional navigation override (used in unit/widget tests without GoRouter).
  final ValueChanged<String>? onNavigate;

  @override
  ConsumerState<SettingsHubScreen> createState() => _SettingsHubScreenState();
}

enum _SettingsGroupKind {
  restaurant,
  teamAndSecurity,
  account,
  legal,
}

class _SettingsLinkEntry {
  const _SettingsLinkEntry({
    required this.id,
    required this.route,
    required this.group,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconBg,
    required this.keywords,
    this.trailingValue,
    this.trailingBadge,
    this.showAttentionDot = false,
  });

  final String id;
  final String route;
  final _SettingsGroupKind group;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconBg;
  final List<String> keywords;
  final String? trailingValue;
  final Widget? trailingBadge;
  final bool showAttentionDot;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (title.toLowerCase().contains(q)) return true;
    if (subtitle.toLowerCase().contains(q)) return true;
    return keywords.any((k) => k.contains(q));
  }
}

class _SettingsHubScreenState extends ConsumerState<SettingsHubScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String? _cachedLogoRaw;
  Uint8List? _cachedLogoBytes;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Uint8List? _decodeLogoCached(String? raw) {
    if (raw == _cachedLogoRaw) return _cachedLogoBytes;
    _cachedLogoRaw = raw;
    if (raw == null || raw.trim().isEmpty) {
      _cachedLogoBytes = null;
      return null;
    }
    try {
      final clean = raw.contains(',') ? raw.split(',').last.trim() : raw.trim();
      _cachedLogoBytes = base64Decode(clean);
    } catch (_) {
      _cachedLogoBytes = null;
    }
    return _cachedLogoBytes;
  }

  void _openPage(String route) {
    if (widget.onNavigate != null) {
      widget.onNavigate!(route);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(route);
    }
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

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final config = state.config;
    final cloud = state.cloudStatus;
    final logoBytes = _decodeLogoCached(config.logoBase64);

    if (user == null) {
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: Center(
          child: Text(
            'Sign in to manage Dawatos settings.',
            style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
          ),
        ),
      );
    }

    const amber = Color(0xFFD97706);
    final activeAccounts = state.accounts.where((a) => a.isActive).length;
    final cloudSummary = cloud.isOnline
        ? 'Cloud Live'
        : (cloud.isPaired ? 'Offline Outbox' : 'Local Mode');
    final printerSummary =
        '${config.printerPaperSize.label}${cloud.autoPrintKots || cloud.autoPrintBills ? ' · Auto' : ''}';
    final backupSummary =
        'Auto ${AutoBackupScheduler.labelForInterval(config.autoBackupIntervalMinutes)}';

    final allEntries = <_SettingsLinkEntry>[
      if (canAccessRoute(user, AppRoutes.profile))
        _SettingsLinkEntry(
          id: 'general',
          route: AppRoutes.profile,
          group: _SettingsGroupKind.restaurant,
          title: 'Restaurant & Billing',
          subtitle: 'Logo, outlet identity, GSTIN, FSSAI, tax defaults & bill footer',
          icon: LucideIcons.store,
          iconBg: const Color(0xFF008771),
          trailingValue:
              '${config.currencySymbol} · ${config.defaultGstPercent.toStringAsFixed(config.defaultGstPercent % 1 == 0 ? 0 : 1)}% GST',
          keywords: const [
            'restaurant',
            'profile',
            'logo',
            'name',
            'gst',
            'gstin',
            'fssai',
            'tax',
            'billing',
            'currency',
            'receipt',
            'footer',
            'address',
            'menu url',
          ],
        ),
      if (canAccessRoute(user, AppRoutes.printers))
        _SettingsLinkEntry(
          id: 'printers',
          route: AppRoutes.printers,
          group: _SettingsGroupKind.restaurant,
          title: 'Printers & Receipt Setup',
          subtitle: 'Thermal 58mm/80mm paper, auto-print KOT & bills, copies & test slip',
          icon: LucideIcons.printer,
          iconBg: const Color(0xFF5856D6),
          trailingValue: printerSummary,
          keywords: const [
            'printer',
            'print',
            'thermal',
            'receipt',
            'kot',
            '58mm',
            '80mm',
            'a4',
            'paper',
            'copies',
            'test slip',
          ],
        ),
      if (canAccessRoute(user, AppRoutes.cloud))
        _SettingsLinkEntry(
          id: 'cloud',
          route: AppRoutes.cloud,
          group: _SettingsGroupKind.restaurant,
          title: 'Cloud & Sync',
          subtitle: 'Terminal pairing, live WSS sync, offline outbox & connected devices',
          icon: LucideIcons.cloud,
          iconBg: const Color(0xFF007AFF),
          trailingBadge: AppleStatusPill(
            label: cloudSummary,
            color: cloud.isOnline
                ? tokens.success
                : (cloud.isPaired ? amber : tokens.textSecondary),
            showDot: true,
          ),
          keywords: const [
            'cloud',
            'sync',
            'pair',
            'pairing',
            'outbox',
            'offline',
            'online',
            'terminals',
            'devices',
            'server',
            'ping',
          ],
        ),
      if (canAccessRoute(user, AppRoutes.webMenu))
        _SettingsLinkEntry(
          id: 'backups',
          route: AppRoutes.webMenu,
          group: _SettingsGroupKind.restaurant,
          title: 'Backups & Data Safety',
          subtitle: 'Instant JSON snapshots, passphrase export, restore & schedule',
          icon: LucideIcons.databaseBackup,
          iconBg: const Color(0xFF34C759),
          trailingValue: backupSummary,
          keywords: const [
            'backup',
            'backups',
            'restore',
            'snapshot',
            'json',
            'export',
            'recovery',
            'schedule',
            'web menu',
          ],
        ),
      if (canAccessRoute(user, AppRoutes.accounts))
        _SettingsLinkEntry(
          id: 'staff',
          route: AppRoutes.accounts,
          group: _SettingsGroupKind.teamAndSecurity,
          title: 'Staff & Permissions',
          subtitle: 'Waiters, cashiers, kitchen logins, PINs & granular RBAC',
          icon: LucideIcons.users,
          iconBg: const Color(0xFF6366F1),
          trailingValue: '$activeAccounts active',
          keywords: const [
            'staff',
            'team',
            'users',
            'accounts',
            'roles',
            'rbac',
            'permissions',
            'waiter',
            'cashier',
            'kitchen',
            'pin',
          ],
        ),
      if (canAccessRoute(user, AppRoutes.logs))
        _SettingsLinkEntry(
          id: 'logs',
          route: AppRoutes.logs,
          group: _SettingsGroupKind.teamAndSecurity,
          title: 'Audit & Security Logs',
          subtitle: 'Tamper-evident ledger, void/discount diffs, hash check & CSV export',
          icon: LucideIcons.shieldCheck,
          iconBg: const Color(0xFFFF9500),
          trailingValue: '${state.logs.length} events',
          keywords: const [
            'audit',
            'logs',
            'security',
            'history',
            'activity',
            'void',
            'discount',
            'csv',
            'integrity',
            'ledger',
          ],
        ),
      _SettingsLinkEntry(
        id: 'account',
        route: AppRoutes.userProfile,
        group: _SettingsGroupKind.account,
        title: 'My Account & Session',
        subtitle: 'Display name, personal PIN/password, shift stats & lock terminal',
        icon: LucideIcons.userCog,
        iconBg: const Color(0xFF8E8E93),
        trailingValue: user.role.label,
        keywords: const [
          'account',
          'my profile',
          'profile',
          'me',
          'pin',
          'password',
          'session',
          'lock',
          'logout',
          'sign out',
        ],
      ),
      _SettingsLinkEntry(
        id: 'privacy',
        route: AppRoutes.privacy,
        group: _SettingsGroupKind.legal,
        title: 'Privacy Policy',
        subtitle:
            'Local-first encryption, cloud sync, camera & guest QR data protection',
        icon: LucideIcons.shield,
        iconBg: const Color(0xFF008771),
        showAttentionDot: !user.hasAcceptedPrivacy,
        trailingBadge: AppleStatusPill(
          label: user.hasAcceptedPrivacy ? 'Accepted' : 'Not Accepted',
          color: user.hasAcceptedPrivacy ? tokens.success : amber,
          icon: user.hasAcceptedPrivacy
              ? LucideIcons.check
              : LucideIcons.alertCircle,
        ),
        keywords: const [
          'privacy',
          'policy',
          'data',
          'gdpr',
          'encryption',
          'legal',
          'security',
          'accept',
          'consent',
        ],
      ),
      _SettingsLinkEntry(
        id: 'terms',
        route: AppRoutes.terms,
        group: _SettingsGroupKind.legal,
        title: 'Terms & Conditions',
        subtitle:
            'Software license, GST compliance, offline rules & staff responsibilities',
        icon: LucideIcons.fileCheck2,
        iconBg: const Color(0xFF0A84FF),
        showAttentionDot: !user.hasAcceptedTerms,
        trailingBadge: AppleStatusPill(
          label: user.hasAcceptedTerms ? 'Accepted' : 'Not Accepted',
          color: user.hasAcceptedTerms ? tokens.success : amber,
          icon: user.hasAcceptedTerms
              ? LucideIcons.check
              : LucideIcons.alertCircle,
        ),
        keywords: const [
          'terms',
          'conditions',
          'legal',
          'agreement',
          'license',
          'compliance',
          'policy',
          'accept',
        ],
      ),
    ];

    final filtered =
        allEntries.where((e) => e.matches(_searchQuery)).toList();

    List<_SettingsLinkEntry> entriesFor(_SettingsGroupKind g) =>
        filtered.where((e) => e.group == g).toList();

    final restaurantGroup = entriesFor(_SettingsGroupKind.restaurant);
    final teamGroup = entriesFor(_SettingsGroupKind.teamAndSecurity);
    final accountGroup = entriesFor(_SettingsGroupKind.account);
    final legalGroup = entriesFor(_SettingsGroupKind.legal);

    return Scaffold(
      key: const Key('settings_hub_screen'),
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 720;
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);

            return SingleChildScrollView(
              padding: pad.copyWith(top: 16, bottom: 44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Page Heading + Search Row
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        runSpacing: 12,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Settings',
                                style: AppTextStyles.display.copyWith(
                                  fontSize: isCompact ? 26 : 30,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.7,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Open any setting below to configure ${config.name} in its dedicated workspace.',
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 13,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(
                            width: isCompact ? double.infinity : 300,
                            child: PgSearchField(
                              key: const Key('settings_search_input'),
                              controller: _searchCtrl,
                              hintText: 'Search settings, printers, privacy...',
                              showShortcutBadge: false,
                              onChanged: (v) =>
                                  setState(() => _searchQuery = v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Apple ID / Outlet Quick Identity Banner
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: tokens.surfaceCard,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: tokens.hairlineBorder),
                        ),
                        child: isCompact
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildUserBannerRow(tokens, user),
                                  if (canAccessRoute(user, AppRoutes.profile)) ...[
                                    Divider(
                                      height: 24,
                                      color: tokens.hairlineBorder,
                                    ),
                                    _buildOutletBannerRow(
                                      tokens,
                                      config,
                                      logoBytes,
                                    ),
                                  ],
                                ],
                              )
                            : Row(
                                children: [
                                  Expanded(
                                    child: _buildUserBannerRow(tokens, user),
                                  ),
                                  if (canAccessRoute(user, AppRoutes.profile)) ...[
                                    Container(
                                      width: 1,
                                      height: 44,
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                      ),
                                      color: tokens.hairlineBorder,
                                    ),
                                    Expanded(
                                      child: _buildOutletBannerRow(
                                        tokens,
                                        config,
                                        logoBytes,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),

                      // Unmarked Legal Acceptance Banner (marks user if not accepted)
                      if (!user.hasAcceptedAllLegal) ...[
                        const SizedBox(height: 16),
                        Container(
                          key: const Key('settings_legal_pending_banner'),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: amber.withValues(
                              alpha: tokens.isDark ? 0.16 : 0.09,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: amber.withValues(alpha: 0.42),
                            ),
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 14,
                            runSpacing: 12,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: amber.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Icon(
                                      LucideIcons.alertCircle,
                                      size: 19,
                                      color: amber,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: isCompact ? 260 : 470,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${user.pendingLegalCount} Policy Review${user.pendingLegalCount == 1 ? '' : 's'} Pending for ${user.displayName}',
                                          style: AppTextStyles.bodyMedium
                                              .copyWith(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: tokens.textPrimary,
                                              ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Please review and mark ${!user.hasAcceptedPrivacy && !user.hasAcceptedTerms ? 'Privacy Policy & Terms and Conditions' : (!user.hasAcceptedPrivacy ? 'Privacy Policy' : 'Terms & Conditions')} as accepted.',
                                          style: AppTextStyles.caption.copyWith(
                                            fontSize: 12.2,
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (!user.hasAcceptedPrivacy)
                                    PgButton(
                                      key: const Key(
                                        'settings_banner_privacy_btn',
                                      ),
                                      label: 'Review Privacy',
                                      icon: LucideIcons.shield,
                                      compact: true,
                                      onPressed: () =>
                                          _openPage(AppRoutes.privacy),
                                    ),
                                  if (!user.hasAcceptedTerms)
                                    PgButton(
                                      key: const Key(
                                        'settings_banner_terms_btn',
                                      ),
                                      label: 'Review Terms',
                                      icon: LucideIcons.fileCheck2,
                                      variant: user.hasAcceptedPrivacy
                                          ? PgButtonVariant.primary
                                          : PgButtonVariant.outline,
                                      compact: true,
                                      onPressed: () =>
                                          _openPage(AppRoutes.terms),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],

                      const SizedBox(height: 22),

                      if (filtered.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(36),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: PgEmptyState(
                            icon: LucideIcons.searchX,
                            title: 'No matching settings',
                            message:
                                'Try searching for "printers", "cloud", "backups", "audit", "privacy", or "terms".',
                            actionLabel: 'Clear Search',
                            onAction: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                        )
                      else ...[
                        if (restaurantGroup.isNotEmpty) ...[
                          AppleSettingsGroup(
                            title: 'Restaurant, Printers & Cloud',
                            children: [
                              for (final item in restaurantGroup)
                                _buildLinkRow(item),
                            ],
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (teamGroup.isNotEmpty) ...[
                          AppleSettingsGroup(
                            title: 'Team, Audit & Security',
                            children: [
                              for (final item in teamGroup) _buildLinkRow(item),
                            ],
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (accountGroup.isNotEmpty) ...[
                          AppleSettingsGroup(
                            title: 'Personal Account',
                            children: [
                              for (final item in accountGroup)
                                _buildLinkRow(item),
                            ],
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (legalGroup.isNotEmpty) ...[
                          AppleSettingsGroup(
                            title: 'Legal & Policies',
                            footer: user.hasAcceptedAllLegal
                                ? 'All legal policies (v${LegalPolicyVersions.privacyVersion}) are accepted and verified for ${user.displayName}.'
                                : 'Items marked "Not Accepted" require review and acknowledgment by ${user.displayName}.',
                            children: [
                              for (final item in legalGroup)
                                _buildLinkRow(item),
                            ],
                          ),
                        ],
                      ],

                      const SizedBox(height: 26),
                      Center(
                        child: Text(
                          'Dawatos POS · v1.3.0 · Local-First Encrypted Engine',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            color: tokens.textMuted,
                          ),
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
    );
  }

  Widget _buildLinkRow(_SettingsLinkEntry item) {
    return AppleSettingsLinkTile(
      key: Key('settings_link_${item.id}'),
      icon: item.icon,
      iconBg: item.iconBg,
      title: item.title,
      subtitle: item.subtitle,
      trailingValue: item.trailingValue,
      trailingBadge: item.trailingBadge,
      showAttentionDot: item.showAttentionDot,
      onTap: () => _openPage(item.route),
    );
  }

  Widget _buildUserBannerRow(PgDesignTokens tokens, UserAccount user) {
    final agave = PgThemeRevealPalette.agaveFor(isDark: tokens.isDark);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openPage(AppRoutes.userProfile),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: agave.withValues(alpha: tokens.isDark ? 0.24 : 0.14),
                shape: BoxShape.circle,
                border: Border.all(color: agave.withValues(alpha: 0.42)),
              ),
              alignment: Alignment.center,
              child: Text(
                _initials(user.displayName),
                style: AppTextStyles.h3.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: agave,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${user.role.label} · @${user.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: tokens.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOutletBannerRow(
    PgDesignTokens tokens,
    RestaurantConfig config,
    Uint8List? logoBytes,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openPage(AppRoutes.profile),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: tokens.primaryTint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tokens.hairlineBorder),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: logoBytes != null
                  ? Image.memory(
                      logoBytes,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    )
                  : Icon(
                      LucideIcons.store,
                      size: 22,
                      color: tokens.primary,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    config.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    config.gstin.trim().isNotEmpty
                        ? 'GSTIN ${config.gstin}'
                        : (config.tagline.trim().isNotEmpty
                              ? config.tagline
                              : 'Restaurant & Billing Profile'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: tokens.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
