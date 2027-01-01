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
import 'widgets/apple_settings_kit.dart';

class _LegalSectionData {
  const _LegalSectionData({
    required this.number,
    required this.title,
    required this.icon,
    required this.summary,
    required this.bullets,
  });

  final String number;
  final String title;
  final IconData icon;
  final String summary;
  final List<String> bullets;
}

/// Dedicated Apple-style Privacy Policy page (`/privacy`) with full POS,
/// offline storage, cloud sync, camera, printer, and guest QR disclosures plus
/// per-user acknowledgment marking.
class PrivacyPolicyScreen extends ConsumerStatefulWidget {
  const PrivacyPolicyScreen({super.key, this.onNavigate});

  final ValueChanged<String>? onNavigate;

  @override
  ConsumerState<PrivacyPolicyScreen> createState() =>
      _PrivacyPolicyScreenState();
}

class _PrivacyPolicyScreenState extends ConsumerState<PrivacyPolicyScreen> {
  bool _checked = false;
  bool _submitting = false;

  static const List<_LegalSectionData> _sections = <_LegalSectionData>[
    _LegalSectionData(
      number: '01',
      title: 'Information We Collect & Process',
      icon: LucideIcons.database,
      summary:
          'Dawatos operates on a local-first architecture designed to collect only the operational data required to run your restaurant safely and accurately.',
      bullets: [
        'Outlet & Billing Identity: Restaurant name, brand logo, address, phone number, business email, GSTIN, FSSAI license number, currency, and invoice footer.',
        'Staff Accounts & Authentication: Staff display names, usernames, role/RBAC permissions, and salted cryptographic SHA-256 hashes of login PINs and passwords. Plaintext PINs and passwords are never stored in the database.',
        'Operational POS Records: Dining tables, menu items, variants/add-ons, Kitchen Order Tickets (KOTs), customer bills, discounts, payment modes, shift expenses, and tamper-evident audit logs.',
        'Guest QR Carts: Temporary order items, table code, and optional kitchen notes submitted when guests scan table QR codes — without requiring guest phone login unless explicitly collected by your outlet.',
      ],
    ),
    _LegalSectionData(
      number: '02',
      title: 'Local-First & Encrypted Storage',
      icon: LucideIcons.hardDrive,
      summary:
          'Your restaurant data lives first on your Counter PC / POS terminal so billing never stops if internet connectivity drops.',
      bullets: [
        'Primary records are stored locally in an encrypted SQLCipher WAL / structured JSON database on your device.',
        'Manual and scheduled backup snapshots are checksummed with SHA-256 and support optional HMAC-SHA256 integrity passphrases.',
        'All sensitive credentials (sync keys, JWT tokens, signing secrets) are redacted automatically from public menus, CSV exports, and audit log displays.',
      ],
    ),
    _LegalSectionData(
      number: '03',
      title: 'Cloud Sync, Web Menu & Multi-Terminal Relay',
      icon: LucideIcons.cloud,
      summary:
          'When you pair a terminal with Dawatos Cloud, operational deltas sync over encrypted HTTPS and WSS channels solely to coordinate your outlet devices.',
      bullets: [
        'Synchronized payloads include live table status, KOT routing, bill settlement records, and menu availability across your authorized terminals.',
        'Offline counter transactions queue securely in a local outbox and reconcile automatically once connectivity returns.',
        'Hosted Guest Web Menu endpoints expose only sanitized public menu & branding fields — never staff credentials, financial reports, or audit trails.',
      ],
    ),
    _LegalSectionData(
      number: '04',
      title: 'Device Permissions (Camera, Printers & Local Storage)',
      icon: LucideIcons.smartphone,
      summary:
          'Hardware permissions are requested strictly on demand for active restaurant workflows.',
      bullets: [
        'Camera Access: Used exclusively while scanning Table QR codes, Guest Cart Order QRs, or Terminal Pairing QRs. No video or photos are recorded or uploaded.',
        'Printer & PDF Dispatch: Connects to local USB, Bluetooth, or network thermal/A4 printers solely to render KOTs, bills, and table QR standees.',
        'File Picker & Exports: Accessed only when you explicitly upload a restaurant logo, export CSV reports, save a backup file, or restore a snapshot.',
      ],
    ),
    _LegalSectionData(
      number: '05',
      title: 'Audit Trail, Retention & Security Controls',
      icon: LucideIcons.shieldCheck,
      summary:
          'Built-in audit logging protects restaurant owners from unauthorized voids, discounts, and inventory discrepancies.',
      bullets: [
        'Sensitive POS events (bill voids, discounts, price overrides, PIN failures, backup restores, and legal policy acceptances) are appended to a hash-verified ledger.',
        'Rolling local backups retain up to 14 recent snapshots automatically; older snapshots rotate cleanly to save disk space.',
        'Administrators can revoke lost terminals, rotate Table QR signing keys, or invalidate all staff sessions in one tap from Cloud & Sync.',
      ],
    ),
    _LegalSectionData(
      number: '06',
      title: 'Your Rights, Data Portability & Contact',
      icon: LucideIcons.userCheck,
      summary:
          'You own 100% of your restaurant data and may export, audit, or delete it at any time.',
      bullets: [
        'Export your complete database anytime in open JSON format from Backups & Data Safety, or export audit logs and sales reports in RFC 4180 CSV format.',
        'To request cloud workspace deletion or raise a data protection inquiry, contact your outlet administrator or Dawatos Support via your registered owner email.',
        'Material updates to this Privacy Policy bump the policy version and prompt staff accounts to review and re-confirm acceptance.',
      ],
    ),
  ];

  Future<void> _accept({required bool both}) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(appDataProvider.notifier)
          .acceptLegalPolicy(privacy: true, terms: both);
      if (!mounted) return;
      PgToast.success(
        context,
        both
            ? 'Privacy Policy & Terms marked accepted'
            : 'Privacy Policy marked accepted',
        subtitle: 'Recorded with timestamp for your staff account.',
      );
    } catch (e) {
      if (mounted) PgToast.error(context, 'Could not record acceptance: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _navigate(String route) {
    if (widget.onNavigate != null) {
      widget.onNavigate!(route);
      return;
    }
    GoRouter.maybeOf(context)?.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final accepted = user?.hasAcceptedPrivacy ?? false;
    final acceptedAt = user?.acceptedPrivacyAt;

    return _LegalDocumentScaffold(
      screenKey: const Key('privacy_policy_screen'),
      breadcrumbTitle: 'Privacy Policy',
      heroIcon: LucideIcons.shieldCheck,
      accentColor: const Color(0xFF008771),
      title: 'Privacy Policy',
      subtitle:
          'How Dawatos collects, encrypts, synchronizes, and protects your restaurant, staff, and guest order data.',
      version: LegalPolicyVersions.privacyVersion,
      effectiveDate: LegalPolicyVersions.effectiveDateLabel,
      glanceTitle: 'Privacy at a Glance',
      glanceItems: const [
        'Local-first encrypted SQLCipher / JSON database on your POS terminal',
        'Salted SHA-256 PIN & password hashing — plaintext secrets are never stored',
        'Camera is used strictly for live QR scanning; zero background capture',
        'Full JSON backup & CSV export ownership belongs 100% to your restaurant',
      ],
      sections: _sections,
      user: user,
      isAccepted: accepted,
      acceptedAt: acceptedAt,
      otherDocumentLabel: 'Terms & Conditions',
      otherDocumentAccepted: user?.hasAcceptedTerms ?? false,
      onOpenOtherDocument: () => _navigate(AppRoutes.terms),
      checked: _checked,
      submitting: _submitting,
      checkboxKey: const Key('privacy_accept_checkbox'),
      acceptBtnKey: const Key('privacy_accept_btn'),
      acceptBothBtnKey: const Key('privacy_accept_both_btn'),
      checkboxLabel:
          'I (${user?.displayName ?? 'Staff Member'}) have read and agree to the Dawatos Privacy Policy (v${LegalPolicyVersions.privacyVersion}).',
      onToggleChecked: (v) => setState(() => _checked = v),
      onAcceptSingle: () => _accept(both: false),
      onAcceptBoth: () => _accept(both: true),
      restaurantName: state.config.name,
    );
  }
}

/// Dedicated Apple-style Terms & Conditions page (`/terms`) covering licensing,
/// GST/tax responsibility, offline sync, staff RBAC, liability, and user marking.
class TermsConditionsScreen extends ConsumerStatefulWidget {
  const TermsConditionsScreen({super.key, this.onNavigate});

  final ValueChanged<String>? onNavigate;

  @override
  ConsumerState<TermsConditionsScreen> createState() =>
      _TermsConditionsScreenState();
}

class _TermsConditionsScreenState extends ConsumerState<TermsConditionsScreen> {
  bool _checked = false;
  bool _submitting = false;

  static const List<_LegalSectionData> _sections = <_LegalSectionData>[
    _LegalSectionData(
      number: '01',
      title: 'Acceptance & Authorized Terminal Use',
      icon: LucideIcons.fileCheck2,
      summary:
          'By signing into Dawatos POS and marking acceptance, you and your restaurant outlet agree to operate this software responsibly under these Terms.',
      bullets: [
        'Dawatos grants your outlet a revocable, non-exclusive license to run Dawatos POS on authorized counter PCs, kitchen displays, and waiter handheld devices.',
        'Each staff member must sign in with their own unique PIN or password so audit logs accurately attribute every order, discount, void, and settlement.',
        'Sharing Admin/Owner credentials or bypassing role-based access controls (RBAC) is prohibited.',
      ],
    ),
    _LegalSectionData(
      number: '02',
      title: 'Restaurant Compliance (GST, FSSAI & Local Tax Laws)',
      icon: LucideIcons.scale,
      summary:
          'Your outlet remains solely responsible for the accuracy of menu prices, tax rates, statutory registrations, and financial filings.',
      bullets: [
        'Verify your configured GSTIN, FSSAI license number, CGST/SGST tax percentages, and invoice numbering before issuing customer bills.',
        'Discounts, complementary items, and voided KOTs/bills must follow your restaurant accounting policies and applicable tax regulations.',
        'Dawatos provides calculation and reporting tools for operational convenience and does not provide formal tax, legal, or chartered accounting advice.',
      ],
    ),
    _LegalSectionData(
      number: '03',
      title: 'Offline Billing, Cloud Sync & Conflict Reconciliation',
      icon: LucideIcons.wifiOff,
      summary:
          'Dawatos is engineered to continue billing offline, while cloud features depend on network availability and valid terminal pairing.',
      bullets: [
        'Transactions created while offline are queued locally and synced once internet connectivity is restored.',
        'If two disconnected terminals modify the same table or bill simultaneously, the Reconciliation Banner flags the conflict for Manager/Admin review.',
        'Unpaired terminals store data strictly on the local device; regular local backups are strongly recommended before OS updates or hardware swaps.',
      ],
    ),
    _LegalSectionData(
      number: '04',
      title: 'Guest QR Ordering & Kitchen Verification',
      icon: LucideIcons.qrCode,
      summary:
          'Table QR self-ordering accelerates service while keeping final kitchen control with your staff.',
      bullets: [
        'Outlets are responsible for maintaining accurate allergen notes, dietary tags (Veg / Non-Veg / Egg), and item availability on the live menu.',
        'When Waiter QR Verification or High-Ticket Approval is enabled, staff should verbally confirm order items with guests before firing KOTs to the kitchen.',
        'Rotating the Table QR signing key invalidates previously printed QR standees; reprint standees from QR Studio after rotation.',
      ],
    ),
    _LegalSectionData(
      number: '05',
      title: 'Backups, Hardware & Service Availability',
      icon: LucideIcons.archive,
      summary:
          'Maintain periodic off-device exports of your local snapshots to protect against physical hardware failure or accidental OS resets.',
      bullets: [
        'Dawatos includes automated rolling snapshots and pre-restore safety backups, but cannot recover data if a physical disk fails without an external backup.',
        'Third-party hardware (thermal printers, barcode/QR scanners, Wi-Fi routers, and cash drawers) are governed by their respective manufacturer warranties.',
        'Scheduled maintenance or cloud upgrades may temporarily pause real-time multi-device sync while local counter billing stays uninterrupted.',
      ],
    ),
    _LegalSectionData(
      number: '06',
      title: 'Intellectual Property, Limitation of Liability & Updates',
      icon: LucideIcons.award,
      summary:
          'Clear boundaries on software ownership, fair usage, and governing law.',
      bullets: [
        'The Dawatos name, emblem, interface design, and software code remain the intellectual property of Dawatos; your outlet retains full ownership of its brand logo, menu, and sales data.',
        'To the maximum extent permitted by law, Dawatos is provided "as is" and is not liable for indirect, incidental, or consequential loss arising from misconfigured tax rates, unbacked-up hardware loss, or third-party outages.',
        'Continued use after a published Terms version update requires reviewing and re-marking acceptance inside Settings -> Terms & Conditions.',
      ],
    ),
  ];

  Future<void> _accept({required bool both}) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(appDataProvider.notifier)
          .acceptLegalPolicy(privacy: both, terms: true);
      if (!mounted) return;
      PgToast.success(
        context,
        both
            ? 'Terms & Privacy Policy marked accepted'
            : 'Terms & Conditions marked accepted',
        subtitle: 'Recorded with timestamp for your staff account.',
      );
    } catch (e) {
      if (mounted) PgToast.error(context, 'Could not record acceptance: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _navigate(String route) {
    if (widget.onNavigate != null) {
      widget.onNavigate!(route);
      return;
    }
    GoRouter.maybeOf(context)?.go(route);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appDataProvider);
    final user = state.currentUser;
    final accepted = user?.hasAcceptedTerms ?? false;
    final acceptedAt = user?.acceptedTermsAt;

    return _LegalDocumentScaffold(
      screenKey: const Key('terms_conditions_screen'),
      breadcrumbTitle: 'Terms & Conditions',
      heroIcon: LucideIcons.fileCheck2,
      accentColor: const Color(0xFF007AFF),
      title: 'Terms & Conditions',
      subtitle:
          'Service terms, staff responsibilities, GST & tax compliance, offline sync rules, and software license for Dawatos POS.',
      version: LegalPolicyVersions.termsVersion,
      effectiveDate: LegalPolicyVersions.effectiveDateLabel,
      glanceTitle: 'Key Terms at a Glance',
      glanceItems: const [
        'Each staff member signs in with a personal PIN for accurate audit trails',
        'Your outlet owns 100% of its menu, logo, customer bills, and reports',
        'Verify GSTIN, tax rates, and FSSAI details before issuing live receipts',
        'Export regular off-device JSON backups alongside automated rolling snapshots',
      ],
      sections: _sections,
      user: user,
      isAccepted: accepted,
      acceptedAt: acceptedAt,
      otherDocumentLabel: 'Privacy Policy',
      otherDocumentAccepted: user?.hasAcceptedPrivacy ?? false,
      onOpenOtherDocument: () => _navigate(AppRoutes.privacy),
      checked: _checked,
      submitting: _submitting,
      checkboxKey: const Key('terms_accept_checkbox'),
      acceptBtnKey: const Key('terms_accept_btn'),
      acceptBothBtnKey: const Key('terms_accept_both_btn'),
      checkboxLabel:
          'I (${user?.displayName ?? 'Staff Member'}) have read and agree to the Dawatos Terms & Conditions (v${LegalPolicyVersions.termsVersion}).',
      onToggleChecked: (v) => setState(() => _checked = v),
      onAcceptSingle: () => _accept(both: false),
      onAcceptBoth: () => _accept(both: true),
      restaurantName: state.config.name,
    );
  }
}

class _LegalDocumentScaffold extends StatelessWidget {
  const _LegalDocumentScaffold({
    required this.screenKey,
    required this.breadcrumbTitle,
    required this.heroIcon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.version,
    required this.effectiveDate,
    required this.glanceTitle,
    required this.glanceItems,
    required this.sections,
    required this.user,
    required this.isAccepted,
    required this.acceptedAt,
    required this.otherDocumentLabel,
    required this.otherDocumentAccepted,
    required this.onOpenOtherDocument,
    required this.checked,
    required this.submitting,
    required this.checkboxKey,
    required this.acceptBtnKey,
    required this.acceptBothBtnKey,
    required this.checkboxLabel,
    required this.onToggleChecked,
    required this.onAcceptSingle,
    required this.onAcceptBoth,
    required this.restaurantName,
  });

  final Key screenKey;
  final String breadcrumbTitle;
  final IconData heroIcon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final String version;
  final String effectiveDate;
  final String glanceTitle;
  final List<String> glanceItems;
  final List<_LegalSectionData> sections;
  final UserAccount? user;
  final bool isAccepted;
  final DateTime? acceptedAt;
  final String otherDocumentLabel;
  final bool otherDocumentAccepted;
  final VoidCallback onOpenOtherDocument;
  final bool checked;
  final bool submitting;
  final Key checkboxKey;
  final Key acceptBtnKey;
  final Key acceptBothBtnKey;
  final String checkboxLabel;
  final ValueChanged<bool> onToggleChecked;
  final VoidCallback onAcceptSingle;
  final VoidCallback onAcceptBoth;
  final String restaurantName;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    const amber = Color(0xFFD97706);

    return Scaffold(
      key: screenKey,
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
            return SingleChildScrollView(
              padding: pad.copyWith(top: 14, bottom: 44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 940),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppleSettingsBackBar(
                        currentTitle: breadcrumbTitle,
                        trailing: AppleStatusPill(
                          label: isAccepted
                              ? 'Accepted v$version'
                              : 'Not Accepted',
                          color: isAccepted ? tokens.success : amber,
                          icon: isAccepted
                              ? LucideIcons.checkCircle2
                              : LucideIcons.alertCircle,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Hero Card
                      AppleSettingsHeroCard(
                        icon: heroIcon,
                        accentColor: accentColor,
                        title: title,
                        subtitle: subtitle,
                        badges: [
                          AppleStatusPill(
                            label: 'Version $version',
                            color: accentColor,
                          ),
                          AppleStatusPill(
                            label: 'Effective $effectiveDate',
                            color: tokens.textSecondary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Prominent Top Alert if current user has NOT marked acceptance
                      if (user != null && !isAccepted) ...[
                        Container(
                          key: const Key('legal_unmarked_notice'),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: amber.withValues(
                              alpha: tokens.isDark ? 0.16 : 0.10,
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: amber.withValues(alpha: 0.42),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: amber.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  LucideIcons.alertTriangle,
                                  size: 18,
                                  color: amber,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Action Required for ${user!.displayName}',
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'You have not marked this document accepted yet. Please review the sections below and confirm acceptance at the bottom.',
                                      style: AppTextStyles.caption.copyWith(
                                        fontSize: 12.5,
                                        color: tokens.textSecondary,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                      ],

                      // At-a-Glance Summary Card
                      AppleSettingsGroup(
                        title: glanceTitle,
                        showDividers: false,
                        padding: const EdgeInsets.all(18),
                        children: [
                          for (var i = 0; i < glanceItems.length; i++) ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    LucideIcons.checkCircle2,
                                    size: 16,
                                    color: accentColor,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    glanceItems[i],
                                    style: AppTextStyles.body.copyWith(
                                      fontSize: 13.5,
                                      color: tokens.textPrimary,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (i < glanceItems.length - 1)
                              const SizedBox(height: 10),
                          ],
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Numbered Legal Sections
                      for (final sec in sections) ...[
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: accentColor.withValues(
                                        alpha: tokens.isDark ? 0.22 : 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      sec.icon,
                                      size: 16,
                                      color: accentColor,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      '${sec.number}. ${sec.title}',
                                      style: AppTextStyles.h3.copyWith(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                sec.summary,
                                style: AppTextStyles.body.copyWith(
                                  fontSize: 13.5,
                                  color: tokens.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 12),
                              for (final bullet in sec.bullets)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        margin: const EdgeInsets.only(top: 7),
                                        decoration: BoxDecoration(
                                          color: accentColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          bullet,
                                          style: AppTextStyles.body.copyWith(
                                            fontSize: 13,
                                            color: tokens.textPrimary,
                                            height: 1.45,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      const SizedBox(height: 6),

                      // User Acknowledgment & Marking Card
                      if (user != null)
                        Container(
                          key: const Key('legal_acceptance_card'),
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: isAccepted
                                ? tokens.success.withValues(
                                    alpha: tokens.isDark ? 0.14 : 0.08,
                                  )
                                : tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: isAccepted
                                  ? tokens.success.withValues(alpha: 0.45)
                                  : accentColor.withValues(alpha: 0.4),
                              width: 1.4,
                            ),
                          ),
                          child: isAccepted
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: tokens.success,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                          ),
                                          alignment: Alignment.center,
                                          child: const Icon(
                                            LucideIcons.checkCheck,
                                            size: 20,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Accepted & Verified',
                                                style: AppTextStyles.h3
                                                    .copyWith(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: tokens.textPrimary,
                                                    ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Marked agreed by ${user!.displayName} (${user!.role.label})'
                                                '${acceptedAt != null ? ' on ${PgFormatters.dateTime(acceptedAt!)}' : ''} · v$version',
                                                style: AppTextStyles.caption
                                                    .copyWith(
                                                      fontSize: 12.5,
                                                      color:
                                                          tokens.textSecondary,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 8,
                                      children: [
                                        PgButton(
                                          label: otherDocumentAccepted
                                              ? 'View $otherDocumentLabel'
                                              : 'Review $otherDocumentLabel (Pending)',
                                          icon: LucideIcons.arrowRight,
                                          variant: otherDocumentAccepted
                                              ? PgButtonVariant.outline
                                              : PgButtonVariant.primary,
                                          compact: true,
                                          onPressed: onOpenOtherDocument,
                                        ),
                                      ],
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Confirm & Mark Accepted',
                                      style: AppTextStyles.h3.copyWith(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Outlet: $restaurantName · Signed in as ${user!.displayName} (@${user!.username})',
                                      style: AppTextStyles.caption.copyWith(
                                        fontSize: 12.5,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => onToggleChecked(!checked),
                                      child: Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: tokens.surfaceLowest,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color: checked
                                                ? accentColor
                                                : tokens.hairlineBorder,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Checkbox(
                                              key: checkboxKey,
                                              value: checked,
                                              activeColor: accentColor,
                                              onChanged: (v) =>
                                                  onToggleChecked(v ?? false),
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                checkboxLabel,
                                                style: AppTextStyles.bodyMedium
                                                    .copyWith(
                                                      fontSize: 13.5,
                                                      color: tokens.textPrimary,
                                                      height: 1.35,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: [
                                        PgButton(
                                          key: acceptBtnKey,
                                          label: 'Accept & Mark Agreed',
                                          icon: LucideIcons.checkCircle2,
                                          isLoading: submitting,
                                          onPressed: checked
                                              ? onAcceptSingle
                                              : null,
                                        ),
                                        if (!otherDocumentAccepted)
                                          PgButton(
                                            key: acceptBothBtnKey,
                                            label:
                                                'Accept Both Privacy & Terms',
                                            icon: LucideIcons.checkCheck,
                                            variant: PgButtonVariant.outline,
                                            isLoading: submitting,
                                            onPressed: checked
                                                ? onAcceptBoth
                                                : null,
                                          ),
                                      ],
                                    ),
                                  ],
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
}
