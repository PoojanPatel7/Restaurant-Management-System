import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../tables/qr_pdf_service.dart';
import '../web_menu_backups/web_menu_backups.dart';

/// Dedicated Restaurant / Cafe Profile Page for managing business logo,
/// brand identity, owner/contact details, GST settings, and bill footer.
class RestaurantProfileScreen extends ConsumerStatefulWidget {
  const RestaurantProfileScreen({super.key});

  @override
  ConsumerState<RestaurantProfileScreen> createState() =>
      _RestaurantProfileScreenState();
}

class _RestaurantProfileScreenState
    extends ConsumerState<RestaurantProfileScreen> {
  static const int _maxLogoBytes = 300 * 1024; // 300 KB (keeps web menu loading fast)

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _taglineCtrl = TextEditingController();
  final _ownerCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  final _gstPercentCtrl = TextEditingController();
  final _currencyCtrl = TextEditingController();
  final _footerNoteCtrl = TextEditingController();
  final _terminalNameCtrl = TextEditingController();
  final _customMenuUrlCtrl = TextEditingController();

  bool _hydrated = false;
  bool _gstEnabled = true;
  bool _useCustomMenuUrl = false;
  bool _verifyingMenuUrl = false;
  bool _savingMenuUrl = false;
  bool _menuUrlCheckOk = false;
  String? _menuUrlCheckMessage;
  PrinterPaperSize _paperSize = PrinterPaperSize.mm80;
  String? _logoBase64;
  Uint8List? _logoBytes;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taglineCtrl.dispose();
    _ownerCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _websiteCtrl.dispose();
    _addressCtrl.dispose();
    _gstinCtrl.dispose();
    _gstPercentCtrl.dispose();
    _currencyCtrl.dispose();
    _footerNoteCtrl.dispose();
    _terminalNameCtrl.dispose();
    _customMenuUrlCtrl.dispose();
    super.dispose();
  }

  void _hydrateFromConfig(RestaurantConfig config) {
    if (_hydrated) return;
    _hydrated = true;
    _nameCtrl.text = config.name;
    _taglineCtrl.text = config.tagline;
    _ownerCtrl.text = config.ownerName;
    _phoneCtrl.text = config.phone;
    _emailCtrl.text = config.email;
    _websiteCtrl.text = config.website;
    _addressCtrl.text = config.address;
    _gstinCtrl.text = config.gstin;
    _gstPercentCtrl.text = config.defaultGstPercent.toStringAsFixed(
      config.defaultGstPercent % 1 == 0 ? 0 : 1,
    );
    _currencyCtrl.text = config.currencySymbol;
    _footerNoteCtrl.text = config.billFooterNote;
    _terminalNameCtrl.text = config.terminalName;
    _customMenuUrlCtrl.text = config.customMenuUrl ?? '';
    _useCustomMenuUrl =
        config.menuUrlMode == 'custom_cloudflare' &&
        (config.customMenuUrl?.trim().isNotEmpty ?? false);
    _gstEnabled = config.gstEnabledByDefault;
    _paperSize = config.printerPaperSize;
    _logoBase64 = config.logoBase64;
    _logoBytes = QrPdfService.decodeLogoBytes(config.logoBase64);
  }

  String? _validateHttpsMenuUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Enter your Cloudflare menu HTTPS URL first.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.trim().isEmpty) {
      return 'Hosted menu URL must start with https:// and include a valid domain.';
    }
    if (uri.hasQuery || uri.hasFragment) {
      return 'Enter only the base menu URL without query parameters (?...) or fragments (#...).';
    }
    final host = uri.host.toLowerCase();
    if (host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '0.0.0.0' ||
        host == '::1') {
      return 'Custom hosted menu URL must be a public HTTPS domain.';
    }
    if (!PgValidators.isValidCloudBaseUrl(trimmed)) {
      return 'Invalid menu URL format.';
    }
    return null;
  }

  Future<void> _verifyCustomMenuUrl() async {
    final raw = _customMenuUrlCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    final err = _validateHttpsMenuUrl(raw);
    if (err != null) {
      setState(() {
        _menuUrlCheckOk = false;
        _menuUrlCheckMessage = err;
      });
      return;
    }
    setState(() {
      _verifyingMenuUrl = true;
      _menuUrlCheckMessage = null;
    });
    try {
      final uri = Uri.parse(raw);
      var resp = await http.head(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 405 || resp.statusCode == 501) {
        resp = await http.get(uri).timeout(const Duration(seconds: 6));
      }
      if (!mounted) return;
      final ok = resp.statusCode >= 200 && resp.statusCode < 400;
      setState(() {
        _verifyingMenuUrl = false;
        _menuUrlCheckOk = ok;
        _menuUrlCheckMessage = ok
            ? 'Verified live HTTPS menu (HTTP ${resp.statusCode}). Ready to save.'
            : 'Reached server with HTTP ${resp.statusCode}. Verify the Cloudflare Pages URL before saving.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _verifyingMenuUrl = false;
        _menuUrlCheckOk = false;
        _menuUrlCheckMessage =
            'Could not reach that URL right now. If DNS is still propagating you can still save it.';
      });
    }
  }

  Future<void> _saveCustomMenuUrl() async {
    final raw = _customMenuUrlCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    if (_useCustomMenuUrl) {
      final err = _validateHttpsMenuUrl(raw);
      if (err != null) {
        setState(() {
          _menuUrlCheckOk = false;
          _menuUrlCheckMessage = err;
        });
        PgToast.error(context, err);
        return;
      }
    }

    setState(() => _savingMenuUrl = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      final current = ref.read(restaurantConfigProvider);
      final next = current.copyWith(
        customMenuUrl: _useCustomMenuUrl ? raw : null,
        clearCustomMenuUrl: !_useCustomMenuUrl,
        menuUrlMode: _useCustomMenuUrl ? 'custom_cloudflare' : 'platform_default',
      );
      await repo.updateConfig(
        next,
        markMenuPendingIfWebFacingChanged: !ref.read(cloudStatusProvider).isPaired &&
            next.cloudApiBaseUrl.trim().isEmpty,
      );
      await repo.logEvent(
        category: AuditCategory.webMenu,
        action: 'RESTAURANT_MENU_URL_UPDATED',
        message: _useCustomMenuUrl
            ? 'Updated custom Cloudflare menu URL to $raw.'
            : 'Switched guest menu URL mode to platform default.',
        metadata: {
          'menuUrlMode': next.menuUrlMode,
          'hasCustomMenuUrl': next.customMenuUrl != null,
        },
      );
      if (!mounted) return;
      setState(() {
        _menuUrlCheckOk = true;
        _menuUrlCheckMessage = _useCustomMenuUrl
            ? 'Saved. Table QR codes & PDF standees now point to $raw.'
            : 'Saved. Switched back to default hosted menu URLs.';
      });
      PgToast.success(
        context,
        _useCustomMenuUrl
            ? 'Hosted Menu URL saved. QR Studio & PDFs updated.'
            : 'Reverted to platform default guest menu URL.',
      );
    } on SyncMutationException catch (e) {
      if (!mounted) return;
      setState(() {
        _menuUrlCheckOk = false;
        _menuUrlCheckMessage = e.message;
      });
      PgToast.error(context, e.message);
    } catch (e) {
      if (!mounted) return;
      PgToast.error(context, 'Failed to update menu URL: $e');
    } finally {
      if (mounted) setState(() => _savingMenuUrl = false);
    }
  }

  Future<void> _pickLogo() async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Select Restaurant Logo (PNG or JPG, max 300 KB)',
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg'],
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > _maxLogoBytes) {
        PgToast.warning(
          context,
          'Logo image must be under 300 KB for fast web menu loading.',
          dedupeKey: 'profile_logo_size',
        );
        return;
      }
      final encoded = base64Encode(bytes);
      final validated = QrPdfService.decodeLogoBytes(encoded);
      if (validated == null) {
        PgToast.error(
          context,
          'Unsupported image file. Please select a valid PNG or JPEG logo.',
          dedupeKey: 'profile_logo_invalid',
        );
        return;
      }
      setState(() {
        _logoBase64 = encoded;
        _logoBytes = validated;
      });
      PgToast.success(
        context,
        'Logo selected. Tap "Save Profile" to apply.',
        dedupeKey: 'profile_logo_ok',
      );
    } catch (e) {
      if (!mounted) return;
      PgToast.error(context, 'Could not pick logo: $e');
    }
  }

  void _removeLogo() {
    setState(() {
      _logoBase64 = null;
      _logoBytes = null;
    });
  }

  Future<void> _saveProfile({required bool pushLive}) async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? true)) return;

    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      PgToast.warning(context, 'Restaurant or Cafe name is required.');
      return;
    }

    final gstPct = double.tryParse(_gstPercentCtrl.text.trim()) ?? 5.0;
    if (gstPct < 0 || gstPct > 40) {
      PgToast.warning(context, 'Default GST % must be between 0 and 40.');
      return;
    }

    setState(() => _saving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      final current = ref.read(restaurantConfigProvider);
      final next = current.copyWith(
        name: name,
        tagline: _taglineCtrl.text.trim(),
        ownerName: _ownerCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        website: _websiteCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        gstin: _gstinCtrl.text.trim().toUpperCase(),
        gstEnabledByDefault: _gstEnabled,
        defaultGstPercent: gstPct,
        currencySymbol: _currencyCtrl.text.trim().isEmpty
            ? '₹'
            : _currencyCtrl.text.trim(),
        printerPaperSize: _paperSize,
        billFooterNote: _footerNoteCtrl.text.trim().isEmpty
            ? 'Thank you for dining with us!'
            : _footerNoteCtrl.text.trim(),
        terminalName: _terminalNameCtrl.text.trim().isEmpty
            ? 'Dawatos Counter PC'
            : _terminalNameCtrl.text.trim(),
        logoBase64: _logoBase64,
        clearLogoBase64: _logoBase64 == null || _logoBase64!.trim().isEmpty,
      );

      await repo.updateConfig(
        next,
        markMenuPendingIfWebFacingChanged: !ref.read(cloudStatusProvider).isPaired &&
            next.cloudApiBaseUrl.trim().isEmpty,
      );
      await repo.logEvent(
        category: AuditCategory.webMenu,
        action: 'RESTAURANT_PROFILE_UPDATED',
        message: 'Updated restaurant profile for "${next.name}".',
        metadata: {
          'restaurantName': next.name,
          'hasLogo': next.hasLogo,
          'gstEnabled': next.gstEnabledByDefault,
          'defaultGstPercent': next.defaultGstPercent,
        },
      );

      if (pushLive) {
        final res = await ref
            .read(webMenuBackupsControllerProvider.notifier)
            .pushMenuToLiveWeb();
        if (!mounted) return;
        if (res != null) {
          PgToast.success(
            context,
            'Profile saved & published to Live Web (v${res.menuVersion})',
            subtitle: next.name,
            dedupeKey: 'profile_saved_pushed',
          );
        } else {
          PgToast.warning(
            context,
            'Profile saved locally, but live push failed. Check internet & push from Menu or Web Menu.',
            dedupeKey: 'profile_saved_offline',
          );
        }
      } else {
        if (!mounted) return;
        final isCloudHybrid =
            ref.read(cloudStatusProvider).isPaired ||
            next.cloudApiBaseUrl.trim().isNotEmpty;
        PgToast.success(
          context,
          'Restaurant profile saved.',
          subtitle: isCloudHybrid
              ? 'Changes synced to cloud POS and live menu.'
              : 'Push changes to update your Live Hosted Web Menu.',
          dedupeKey: 'profile_saved',
        );
      }
    } catch (e) {
      if (mounted) {
        PgToast.error(context, 'Failed to save profile: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final config = ref.watch(restaurantConfigProvider);
    final cloudStatus = ref.watch(cloudStatusProvider);
    final isCloudHybrid =
        cloudStatus.isPaired || config.cloudApiBaseUrl.trim().isNotEmpty;
    final webState = ref.watch(webMenuBackupsControllerProvider);
    final user = ref.watch(currentUserProvider);
    _hydrateFromConfig(config);

    final canEdit =
        user != null &&
        user.isActive &&
        (user.role == UserRole.admin || user.role == UserRole.manager);

    if (!canEdit) {
      return Scaffold(
        backgroundColor: tokens.canvas,
        body: const Center(
          child: PgContentContainer(
            maxWidth: 520,
            child: PgCard(
              child: PgEmptyState(
                icon: LucideIcons.shieldAlert,
                title: 'Admin or Manager Access Required',
                message:
                    'Only Admin or Manager accounts can edit the restaurant profile, logo, and GST details.',
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: PgContentContainer(
          maxWidth: 1120,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 720;
              final busy = _saving || (!isCloudHybrid && webState.isPushingMenu);

              return Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: AppSpacing.xxl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Page Header
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.sm,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Restaurant Profile',
                                style: AppTextStyles.display.copyWith(
                                  fontSize: isCompact ? 22 : 26,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.6,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Manage your logo, restaurant info, GST details & live web branding in Dawatos.',
                                style: AppTextStyles.caption.copyWith(
                                  color: tokens.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              PgButton(
                                key: const Key('profile_save_btn'),
                                label: 'Save Profile',
                                icon: LucideIcons.save,
                                variant: isCloudHybrid
                                    ? PgButtonVariant.primary
                                    : PgButtonVariant.outline,
                                isLoading:
                                    _saving &&
                                    (isCloudHybrid || !webState.isPushingMenu),
                                onPressed: busy
                                    ? null
                                    : () => _saveProfile(pushLive: false),
                              ),
                              if (!isCloudHybrid)
                                PgButton(
                                  key: const Key('profile_save_push_btn'),
                                  label: 'Save & Push Live',
                                  icon: LucideIcons.cloudUpload,
                                  isLoading: webState.isPushingMenu,
                                  onPressed: busy
                                      ? null
                                      : () => _saveProfile(pushLive: true),
                                ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Brand Identity & Logo Card
                      PgCard(
                        padding: EdgeInsets.all(
                          isCompact ? AppSpacing.lg : AppSpacing.xl,
                        ),
                        child: isCompact
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildLogoSection(tokens),
                                  const SizedBox(height: AppSpacing.lg),
                                  _buildIdentityPreview(tokens),
                                ],
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  _buildLogoSection(tokens),
                                  const SizedBox(width: AppSpacing.xl),
                                  Expanded(
                                    child: _buildIdentityPreview(tokens),
                                  ),
                                ],
                              ),
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Business & Personal Info Card
                      PgCard(
                        padding: EdgeInsets.all(
                          isCompact ? AppSpacing.lg : AppSpacing.xl,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SectionHeading(
                              icon: LucideIcons.store,
                              title: 'Business & Contact Information',
                              subtitle:
                                  'Displayed on your Live Hosted Web Menu, Table QR standees, and customer receipts.',
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            _ResponsiveFieldGrid(
                              isCompact: isCompact,
                              children: [
                                TextFormField(
                                  key: const Key('profile_name_field'),
                                  controller: _nameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Restaurant / Cafe Name *',
                                    hintText: 'e.g., Dawatos Bistro & Cafe',
                                    prefixIcon: Icon(LucideIcons.store, size: 16),
                                  ),
                                  validator: (v) =>
                                      (v == null || v.trim().isEmpty)
                                          ? 'Enter restaurant or cafe name'
                                          : null,
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_tagline_field'),
                                  controller: _taglineCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Tagline / Cuisine Subtitle',
                                    hintText: 'e.g., Specialty Coffee & Fine Dining',
                                    prefixIcon: Icon(
                                      LucideIcons.sparkles,
                                      size: 16,
                                    ),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_owner_field'),
                                  controller: _ownerCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Owner / Manager Name',
                                    hintText: 'e.g., Poojan Panchasara',
                                    prefixIcon: Icon(LucideIcons.user, size: 16),
                                  ),
                                ),
                                TextFormField(
                                  key: const Key('profile_phone_field'),
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: const InputDecoration(
                                    labelText: 'Mobile / Phone Number',
                                    hintText: '+91 98765 43210',
                                    prefixIcon: Icon(LucideIcons.phone, size: 16),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_email_field'),
                                  controller: _emailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  decoration: const InputDecoration(
                                    labelText: 'Business Email',
                                    hintText: 'hello@yourcafe.com',
                                    prefixIcon: Icon(LucideIcons.mail, size: 16),
                                  ),
                                ),
                                TextFormField(
                                  key: const Key('profile_website_field'),
                                  controller: _websiteCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Website / Instagram',
                                    hintText: '@dawatos.cafe',
                                    prefixIcon: Icon(LucideIcons.globe, size: 16),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: const Key('profile_address_field'),
                              controller: _addressCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Full Restaurant Address',
                                hintText:
                                    'Shop / Street, Landmark, City, PIN Code',
                                prefixIcon: Icon(LucideIcons.mapPin, size: 16),
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),

                      // Tax, GST & Billing Preferences Card
                      PgCard(
                        padding: EdgeInsets.all(
                          isCompact ? AppSpacing.lg : AppSpacing.xl,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SectionHeading(
                              icon: LucideIcons.receipt,
                              title: 'GST, Tax & Receipt Settings',
                              subtitle:
                                  'Applied automatically across Bills, Direct Billing, and Web Menu estimates.',
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            _ResponsiveFieldGrid(
                              isCompact: isCompact,
                              children: [
                                TextFormField(
                                  key: const Key('profile_gstin_field'),
                                  controller: _gstinCtrl,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  decoration: const InputDecoration(
                                    labelText: 'GST Number (GSTIN)',
                                    hintText: '24AABCU9603R1ZM',
                                    prefixIcon: Icon(
                                      LucideIcons.fileCheck2,
                                      size: 16,
                                    ),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_gst_percent_field'),
                                  controller: _gstPercentCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Default GST %',
                                    hintText: '5',
                                    prefixIcon: Icon(
                                      LucideIcons.percent,
                                      size: 16,
                                    ),
                                  ),
                                ),
                                TextFormField(
                                  key: const Key('profile_currency_field'),
                                  controller: _currencyCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Currency Symbol',
                                    hintText: '₹',
                                    prefixIcon: Icon(
                                      LucideIcons.indianRupee,
                                      size: 16,
                                    ),
                                  ),
                                ),
                                DropdownButtonFormField<PrinterPaperSize>(
                                  initialValue: _paperSize,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Default Receipt Paper Size',
                                    prefixIcon: Icon(
                                      LucideIcons.printer,
                                      size: 16,
                                    ),
                                  ),
                                  items: PrinterPaperSize.values
                                      .map(
                                        (p) => DropdownMenuItem(
                                          value: p,
                                          child: Text(p.label),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _paperSize = v);
                                    }
                                  },
                                ),
                                TextFormField(
                                  controller: _terminalNameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'POS Terminal Label',
                                    hintText: 'Dawatos Counter PC',
                                    prefixIcon: Icon(
                                      LucideIcons.monitor,
                                      size: 16,
                                    ),
                                  ),
                                ),
                                TextFormField(
                                  controller: _footerNoteCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Bill Footer Thank-You Note',
                                    hintText:
                                        'Thank you for dining with us! Visit again.',
                                    prefixIcon: Icon(
                                      LucideIcons.messageSquareHeart,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Container(
                              decoration: BoxDecoration(
                                color: tokens.surfaceLow,
                                borderRadius: AppRadius.controlBorder,
                                border: Border.all(color: tokens.hairlineBorder),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Material(
                                type: MaterialType.transparency,
                                child: SwitchListTile.adaptive(
                                  value: _gstEnabled,
                                  activeThumbColor: tokens.primary,
                                  title: Text(
                                    'Enable GST Calculation by Default',
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: tokens.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Automatically applies GST on dine-in settlements, takeaway bills, and live web cart estimates.',
                                    style: AppTextStyles.caption.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                  onChanged: (v) =>
                                      setState(() => _gstEnabled = v),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: AppSpacing.lg),

                      // Hosted Menu URL (Cloudflare) Card
                      PgCard(
                        padding: EdgeInsets.all(
                          isCompact ? AppSpacing.lg : AppSpacing.xl,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SectionHeading(
                              icon: LucideIcons.globe,
                              title: 'Hosted Menu URL (Cloudflare)',
                              subtitle:
                                  'Point your Table QRs and printed PDFs to your dedicated Cloudflare Pages menu URL.',
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Container(
                              decoration: BoxDecoration(
                                color: tokens.surfaceElevated.withValues(
                                  alpha: 0.6,
                                ),
                                borderRadius: AppRadius.controlBorder,
                                border: Border.all(
                                  color: tokens.hairlineBorder,
                                ),
                              ),
                              child: Material(
                                type: MaterialType.transparency,
                                child: SwitchListTile.adaptive(
                                  key: const Key('profile_custom_menu_toggle'),
                                  value: _useCustomMenuUrl,
                                  activeThumbColor: tokens.primary,
                                  title: Text(
                                    'Use Custom Cloudflare Menu URL',
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: tokens.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'When enabled, QR Studio & PDF standees generate signed links to your custom hosted menu.',
                                    style: AppTextStyles.caption.copyWith(
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                  onChanged: (v) => setState(() {
                                    _useCustomMenuUrl = v;
                                    _menuUrlCheckMessage = null;
                                  }),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextFormField(
                              key: const Key('profile_custom_menu_url_field'),
                              controller: _customMenuUrlCtrl,
                              enabled: _useCustomMenuUrl && !_savingMenuUrl,
                              keyboardType: TextInputType.url,
                              decoration: InputDecoration(
                                labelText: 'Custom Menu HTTPS URL',
                                hintText: 'https://menu.yourrestaurant.in',
                                prefixIcon: const Icon(LucideIcons.link),
                                helperText:
                                    'Paste the HTTPS domain provided by Dawatos (no query parameters).',
                              ),
                              onChanged: (_) {
                                if (_menuUrlCheckMessage != null) {
                                  setState(() => _menuUrlCheckMessage = null);
                                }
                              },
                            ),
                            if (_menuUrlCheckMessage != null) ...[
                              const SizedBox(height: AppSpacing.sm),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.sm,
                                ),
                                decoration: BoxDecoration(
                                  color: _menuUrlCheckOk
                                      ? tokens.successTint
                                      : tokens.danger.withValues(
                                          alpha: tokens.isDark ? 0.16 : 0.10,
                                        ),
                                  borderRadius: AppRadius.controlBorder,
                                  border: Border.all(
                                    color: _menuUrlCheckOk
                                        ? tokens.success.withValues(alpha: 0.4)
                                        : tokens.danger.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _menuUrlCheckOk
                                          ? LucideIcons.circleCheck
                                          : LucideIcons.triangleAlert,
                                      size: 16,
                                      color: _menuUrlCheckOk
                                          ? tokens.success
                                          : tokens.danger,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        _menuUrlCheckMessage!,
                                        style: AppTextStyles.caption.copyWith(
                                          color: _menuUrlCheckOk
                                              ? tokens.success
                                              : tokens.danger,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.sm,
                              alignment: WrapAlignment.end,
                              children: [
                                PgButton(
                                  key: const Key(
                                    'profile_verify_menu_url_btn',
                                  ),
                                  label: 'Verify URL',
                                  icon: LucideIcons.shieldCheck,
                                  variant: PgButtonVariant.secondary,
                                  isLoading: _verifyingMenuUrl,
                                  onPressed:
                                      (!_useCustomMenuUrl ||
                                          _verifyingMenuUrl ||
                                          _savingMenuUrl)
                                      ? null
                                      : _verifyCustomMenuUrl,
                                ),
                                PgButton(
                                  key: const Key('profile_save_menu_url_btn'),
                                  label: 'Save Menu URL',
                                  icon: LucideIcons.save,
                                  variant: PgButtonVariant.primary,
                                  isLoading: _savingMenuUrl,
                                  onPressed: _savingMenuUrl
                                      ? null
                                      : _saveCustomMenuUrl,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLogoSection(PgDesignTokens tokens) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            color: _logoBytes != null ? Colors.white : tokens.primaryTint,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _logoBytes != null
                  ? tokens.borderStrong
                  : tokens.primary.withValues(alpha: 0.35),
              width: 1.5,
            ),
            boxShadow: tokens.cardShadow(
              elevated: false,
              reducedMotion: PgMotion.reduced(context),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: _logoBytes != null
              ? Image.memory(
                  _logoBytes!,
                  width: 112,
                  height: 112,
                  fit: BoxFit.cover,
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.utensilsCrossed,
                      size: 34,
                      color: tokens.primary,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'NO LOGO',
                      style: AppTextStyles.label.copyWith(
                        fontSize: 9.5,
                        color: tokens.primary,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          alignment: WrapAlignment.center,
          children: [
            PgButton(
              key: const Key('profile_upload_logo_btn'),
              label: _logoBytes == null ? 'Set Logo' : 'Change Logo',
              icon: LucideIcons.imagePlus,
              variant: PgButtonVariant.outline,
              compact: true,
              onPressed: _pickLogo,
            ),
            if (_logoBytes != null)
              PgButton(
                key: const Key('profile_remove_logo_btn'),
                label: 'Remove',
                icon: LucideIcons.trash2,
                variant: PgButtonVariant.outline,
                compact: true,
                onPressed: _removeLogo,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildIdentityPreview(PgDesignTokens tokens) {
    final displayName = _nameCtrl.text.trim().isEmpty
        ? 'Your Restaurant Name'
        : _nameCtrl.text.trim();
    final displayTagline = _taglineCtrl.text.trim().isEmpty
        ? 'Powered by Dawatos • Live QR Menu & POS'
        : _taglineCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final gstin = _gstinCtrl.text.trim().toUpperCase();
    final address = _addressCtrl.text.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PgBadge(
          label: 'DAWATOS BRAND PREVIEW',
          tone: PgBadgeTone.brand,
          icon: LucideIcons.sparkles,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          displayName,
          style: AppTextStyles.h1.copyWith(
            color: tokens.textPrimary,
            fontSize: 22,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          displayTagline,
          style: AppTextStyles.body.copyWith(color: tokens.textSecondary),
        ),
        if (address.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  LucideIcons.mapPin,
                  size: 14,
                  color: tokens.textMuted,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  address,
                  style: AppTextStyles.caption.copyWith(
                    color: tokens.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            if (phone.isNotEmpty)
              PgBadge(
                label: phone,
                tone: PgBadgeTone.neutral,
                icon: LucideIcons.phone,
              ),
            if (gstin.isNotEmpty)
              PgBadge(
                label: 'GSTIN: $gstin',
                tone: PgBadgeTone.info,
                monospace: true,
              ),
            PgBadge(
              label: _logoBytes != null ? 'Logo Ready' : 'Default Icon',
              tone: _logoBytes != null
                  ? PgBadgeTone.success
                  : PgBadgeTone.neutral,
            ),
          ],
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: tokens.primaryTint,
            borderRadius: AppRadius.controlBorder,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: tokens.primary),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.h3.copyWith(color: tokens.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppTextStyles.caption.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResponsiveFieldGrid extends StatelessWidget {
  const _ResponsiveFieldGrid({
    required this.isCompact,
    required this.children,
  });

  final bool isCompact;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1) const SizedBox(height: AppSpacing.md),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      final left = children[i];
      final right = i + 1 < children.length ? children[i + 1] : null;
      if (rows.isNotEmpty) rows.add(const SizedBox(height: AppSpacing.md));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: right ?? const SizedBox.shrink()),
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}
