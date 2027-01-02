import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/models.dart';
import '../../core/navigation/app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/plategrid_theme.dart';
import '../../core/utils/utils.dart';
import '../../core/widgets/widgets.dart';
import '../settings/widgets/apple_settings_kit.dart';
import '../tables/qr_pdf_service.dart';

/// Apple-style Restaurant & Billing Profile page (`/profile`) managing brand
/// logo, outlet identity, GSTIN/FSSAI/tax preferences, Guest QR rules, and
/// live Cloudflare hosted menu URL.
class RestaurantProfileScreen extends ConsumerStatefulWidget {
  const RestaurantProfileScreen({super.key});

  @override
  ConsumerState<RestaurantProfileScreen> createState() =>
      _RestaurantProfileScreenState();
}

class _RestaurantProfileScreenState
    extends ConsumerState<RestaurantProfileScreen> {
  static const int _maxLogoBytes = 300 * 1024;

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _taglineCtrl = TextEditingController();
  final _ownerCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  final _fssaiCtrl = TextEditingController();
  final _billPrefixCtrl = TextEditingController();
  final _gstPercentCtrl = TextEditingController();
  final _currencyCtrl = TextEditingController();
  final _footerNoteCtrl = TextEditingController();
  final _terminalNameCtrl = TextEditingController();
  final _customMenuUrlCtrl = TextEditingController();

  bool _hydrated = false;
  bool _gstEnabled = true;
  bool _roundOffTotal = true;
  bool _enableSelfOrder = true;
  bool _requireWaiterApproval = false;
  bool _hideUnavailableOnWeb = false;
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
    _cityCtrl.dispose();
    _gstinCtrl.dispose();
    _fssaiCtrl.dispose();
    _billPrefixCtrl.dispose();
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
    _cityCtrl.text = config.city;
    _gstinCtrl.text = config.gstin;
    _fssaiCtrl.text = config.fssaiNumber;
    _billPrefixCtrl.text = config.billPrefix;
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
    _roundOffTotal = config.roundOffBillTotal;
    _enableSelfOrder = config.enableCustomerSelfOrder;
    _requireWaiterApproval = config.requireWaiterQrApproval;
    _hideUnavailableOnWeb = config.hideUnavailableOnWebMenu;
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
        menuUrlMode:
            _useCustomMenuUrl ? 'custom_cloudflare' : 'platform_default',
      );
      await repo.updateConfig(
        next,
        markMenuPendingIfWebFacingChanged:
            !ref.read(cloudStatusProvider).isPaired &&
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

  Future<void> _saveProfile() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? true)) return;

    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      PgToast.warning(context, 'Restaurant or Cafe name is required.');
      return;
    }

    final gstPct = double.tryParse(_gstPercentCtrl.text.trim());
    if (gstPct == null || gstPct.isNaN || gstPct < 0 || gstPct > 40) {
      PgToast.warning(context, 'Default GST % must be a number between 0 and 40.');
      return;
    }

    setState(() => _saving = true);
    try {
      final repo = ref.read(appDataProvider.notifier);
      final current = ref.read(restaurantConfigProvider);
      final cleanPrefix = _billPrefixCtrl.text
          .trim()
          .toUpperCase()
          .replaceAll(RegExp(r'[^A-Z0-9-]'), '');
      final next = current.copyWith(
        name: name,
        tagline: _taglineCtrl.text.trim(),
        ownerName: _ownerCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        website: _websiteCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        city: _cityCtrl.text.trim().isEmpty
            ? current.city
            : _cityCtrl.text.trim(),
        gstin: _gstinCtrl.text.trim().toUpperCase(),
        fssaiNumber: _fssaiCtrl.text.trim(),
        billPrefix: cleanPrefix.isEmpty ? 'INV' : cleanPrefix,
        roundOffBillTotal: _roundOffTotal,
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
        enableCustomerSelfOrder: _enableSelfOrder,
        requireWaiterQrApproval: _requireWaiterApproval,
        hideUnavailableOnWebMenu: _hideUnavailableOnWeb,
        logoBase64: _logoBase64,
        clearLogoBase64: _logoBase64 == null || _logoBase64!.trim().isEmpty,
      );

      await repo.updateConfig(
        next,
        markMenuPendingIfWebFacingChanged: false,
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
          'fssaiNumber': next.fssaiNumber,
          'billPrefix': next.billPrefix,
        },
      );

      if (!mounted) return;
      final isCloudHybrid =
          ref.read(cloudStatusProvider).isPaired ||
          next.cloudApiBaseUrl.trim().isNotEmpty;
      PgToast.success(
        context,
        'Restaurant profile saved.',
        subtitle: isCloudHybrid
            ? 'Changes synced to Dawatos Cloud POS & live web menu.'
            : 'Saved locally on this terminal.',
        dedupeKey: 'profile_saved',
      );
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
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 740;
            final pad = PgScreenMetrics.pagePaddingFor(constraints.maxWidth);
            final busy = _saving;

            return Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(pad.left, 14, pad.right, 10),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: AppleSettingsBackBar(
                          currentTitle: 'Restaurant & Billing',
                          trailing: PgButton(
                            key: const Key('profile_save_btn'),
                            label: 'Save Profile',
                            icon: LucideIcons.save,
                            compact: true,
                            isLoading: _saving,
                            onPressed: busy ? null : _saveProfile,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: pad.copyWith(top: 4, bottom: 44),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1080),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [

                        // Brand Studio Hero Card (preserves 'Restaurant Profile' heading)
                        Container(
                          padding: EdgeInsets.all(isCompact ? 18 : 24),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: tokens.hairlineBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                        const SizedBox(height: 3),
                                        Text(
                                          'Customize your brand mark, outlet details, GST/FSSAI billing rules & live guest QR menu.',
                                          style: AppTextStyles.caption.copyWith(
                                            fontSize: 13,
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: tokens.surfaceLowest,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: tokens.hairlineBorder,
                                  ),
                                ),
                                child: isCompact
                                    ? Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _buildLogoSection(tokens),
                                          const SizedBox(height: 18),
                                          _buildIdentityPreview(tokens),
                                        ],
                                      )
                                    : Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          _buildLogoSection(tokens),
                                          const SizedBox(width: 24),
                                          Expanded(
                                            child: _buildIdentityPreview(
                                              tokens,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),

                        // Business & Contact Group
                        AppleSettingsGroup(
                          title: 'Business & Contact Information',
                          footer:
                              'Shown on customer bills, Table QR standees, Sign-In screen, and your Live Web Menu.',
                          showDividers: false,
                          padding: const EdgeInsets.all(18),
                          children: [
                            _ResponsiveFieldGrid(
                              isCompact: isCompact,
                              children: [
                                TextFormField(
                                  key: const Key('profile_name_field'),
                                  controller: _nameCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Restaurant / Cafe Name *',
                                    hintText: 'e.g., Gulmohar Bistro',
                                    prefixIcon: Icon(
                                      LucideIcons.store,
                                      size: 16,
                                    ),
                                  ),
                                  validator: (v) =>
                                      PgValidators.required(
                                        v,
                                        label: 'Restaurant or cafe name',
                                      ) ??
                                      PgValidators.maxLength(
                                        v,
                                        160,
                                        label: 'Restaurant name',
                                      ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_tagline_field'),
                                  controller: _taglineCtrl,
                                  maxLength: 160,
                                  decoration: const InputDecoration(
                                    labelText: 'Tagline / Cuisine Subtitle',
                                    hintText:
                                        'e.g., Specialty Coffee & Fine Dining',
                                    prefixIcon: Icon(
                                      LucideIcons.sparkles,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) => PgValidators.maxLength(
                                    v,
                                    160,
                                    label: 'Tagline',
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_owner_field'),
                                  controller: _ownerCtrl,
                                  maxLength: 120,
                                  decoration: const InputDecoration(
                                    labelText: 'Owner / Manager Name',
                                    hintText: 'e.g., Poojan Panchasara',
                                    prefixIcon: Icon(
                                      LucideIcons.user,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) =>
                                      PgValidators.personNameOptional(
                                        v,
                                        max: 120,
                                      ),
                                ),
                                TextFormField(
                                  key: const Key('profile_phone_field'),
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: const InputDecoration(
                                    labelText: 'Mobile / Phone Number',
                                    hintText: '+91 98765 43210',
                                    prefixIcon: Icon(
                                      LucideIcons.phone,
                                      size: 16,
                                    ),
                                  ),
                                  validator: (v) =>
                                      PgValidators.phoneOptional(v),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_email_field'),
                                  controller: _emailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  maxLength: 160,
                                  decoration: const InputDecoration(
                                    labelText: 'Business Email',
                                    hintText: 'hello@yourcafe.com',
                                    prefixIcon: Icon(
                                      LucideIcons.mail,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) {
                                    final t = (v ?? '').trim();
                                    if (t.isEmpty) return null;
                                    if (t.length > 160) {
                                      return 'Email must be at most 160 characters';
                                    }
                                    if (!RegExp(
                                      r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                    ).hasMatch(t)) {
                                      return 'Enter a valid email address';
                                    }
                                    return null;
                                  },
                                ),
                                TextFormField(
                                  key: const Key('profile_website_field'),
                                  controller: _websiteCtrl,
                                  maxLength: 200,
                                  decoration: const InputDecoration(
                                    labelText: 'Website / Instagram',
                                    hintText: '@dawatos.cafe',
                                    prefixIcon: Icon(
                                      LucideIcons.globe,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) => PgValidators.maxLength(
                                    v,
                                    200,
                                    label: 'Website / Instagram',
                                  ),
                                ),
                                TextFormField(
                                  key: const Key('profile_city_field'),
                                  controller: _cityCtrl,
                                  maxLength: 80,
                                  decoration: const InputDecoration(
                                    labelText: 'City',
                                    hintText: 'Ahmedabad',
                                    prefixIcon: Icon(
                                      LucideIcons.building2,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) => PgValidators.maxLength(
                                    v,
                                    80,
                                    label: 'City',
                                  ),
                                ),
                                TextFormField(
                                  controller: _terminalNameCtrl,
                                  maxLength: 80,
                                  decoration: const InputDecoration(
                                    labelText: 'POS Terminal Label',
                                    hintText: 'Dawatos Counter PC',
                                    prefixIcon: Icon(
                                      LucideIcons.monitor,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) => PgValidators.maxLength(
                                    v,
                                    80,
                                    label: 'POS Terminal Label',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const Key('profile_address_field'),
                              controller: _addressCtrl,
                              maxLines: 2,
                              maxLength: 240,
                              decoration: const InputDecoration(
                                labelText: 'Full Restaurant Address',
                                hintText:
                                    'Shop / Street, Landmark, City, PIN Code',
                                prefixIcon: Icon(LucideIcons.mapPin, size: 16),
                                counterText: '',
                              ),
                              validator: (v) => PgValidators.notesOptional(
                                v,
                                max: 240,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),

                        // GST, FSSAI & Billing Rules Group
                        AppleSettingsGroup(
                          title: 'GST, FSSAI & Billing Rules',
                          footer:
                              'Next invoice will format as ${_billPrefixCtrl.text.trim().isEmpty ? 'INV' : _billPrefixCtrl.text.trim().toUpperCase()}-${config.nextBillSeq.toString().padLeft(4, '0')}.',
                          showDividers: false,
                          padding: const EdgeInsets.all(18),
                          children: [
                            _ResponsiveFieldGrid(
                              isCompact: isCompact,
                              children: [
                                TextFormField(
                                  key: const Key('profile_gstin_field'),
                                  controller: _gstinCtrl,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  maxLength: 15,
                                  decoration: const InputDecoration(
                                    labelText: 'GST Number (GSTIN)',
                                    hintText: '24AABCU9603R1ZM',
                                    prefixIcon: Icon(
                                      LucideIcons.fileCheck2,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) =>
                                      PgValidators.gstinOptional(v),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  key: const Key('profile_fssai_field'),
                                  controller: _fssaiCtrl,
                                  keyboardType: TextInputType.number,
                                  maxLength: 14,
                                  decoration: const InputDecoration(
                                    labelText: 'FSSAI License Number',
                                    hintText: '10724001000123',
                                    prefixIcon: Icon(
                                      LucideIcons.shieldCheck,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) {
                                    final t = (v ?? '').trim();
                                    if (t.isEmpty) return null;
                                    if (!RegExp(r'^\d{14}$').hasMatch(t)) {
                                      return 'FSSAI license must be 14 digits';
                                    }
                                    return null;
                                  },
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
                                  validator: (v) {
                                    final base = PgValidators.percent(
                                      v,
                                      label: 'Default GST %',
                                    );
                                    if (base != null) return base;
                                    if (double.parse(v!.trim()) > 40) {
                                      return 'Default GST % cannot exceed 40%';
                                    }
                                    return null;
                                  },
                                ),
                                TextFormField(
                                  key: const Key('profile_currency_field'),
                                  controller: _currencyCtrl,
                                  maxLength: 8,
                                  decoration: const InputDecoration(
                                    labelText: 'Currency Symbol',
                                    hintText: '₹',
                                    prefixIcon: Icon(
                                      LucideIcons.indianRupee,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) => PgValidators.maxLength(
                                    v,
                                    8,
                                    label: 'Currency symbol',
                                  ),
                                ),
                                TextFormField(
                                  key: const Key('profile_bill_prefix_field'),
                                  controller: _billPrefixCtrl,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  maxLength: 12,
                                  decoration: const InputDecoration(
                                    labelText: 'Invoice Number Prefix',
                                    hintText: 'INV',
                                    prefixIcon: Icon(
                                      LucideIcons.hash,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) => PgValidators.maxLength(
                                    v,
                                    12,
                                    label: 'Invoice prefix',
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                TextFormField(
                                  controller: _footerNoteCtrl,
                                  maxLength: 240,
                                  decoration: const InputDecoration(
                                    labelText: 'Receipt Footer Note',
                                    hintText:
                                        'Thank you for dining with us! Visit again.',
                                    prefixIcon: Icon(
                                      LucideIcons.messageSquareHeart,
                                      size: 16,
                                    ),
                                    counterText: '',
                                  ),
                                  validator: (v) => PgValidators.notesOptional(
                                    v,
                                    max: 240,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Container(
                              decoration: BoxDecoration(
                                color: tokens.surfaceLowest,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: tokens.hairlineBorder,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  AppleSettingsSwitchRow(
                                    icon: LucideIcons.percent,
                                    iconColor: const Color(0xFF008771),
                                    title: 'Enable GST Calculation by Default',
                                    subtitle:
                                        'Apply default GST on dine-in settlements, direct bills & guest QR totals.',
                                    value: _gstEnabled,
                                    onChanged: (v) =>
                                        setState(() => _gstEnabled = v),
                                  ),
                                  Divider(
                                    height: 1,
                                    indent: 58,
                                    color: tokens.hairlineBorder,
                                  ),
                                  AppleSettingsSwitchRow(
                                    icon: LucideIcons.calculator,
                                    iconColor: const Color(0xFF007AFF),
                                    title: 'Auto Round-Off Grand Totals',
                                    subtitle:
                                        'Round fractional paise to nearest whole rupee on final settlement.',
                                    value: _roundOffTotal,
                                    onChanged: (v) =>
                                        setState(() => _roundOffTotal = v),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              decoration: BoxDecoration(
                                color: tokens.surfaceLowest,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: tokens.hairlineBorder,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: AppleSettingsLinkTile(
                                icon: LucideIcons.printer,
                                iconBg: const Color(0xFF5856D6),
                                title: 'Thermal Printer & Paper Setup',
                                subtitle:
                                    'Change 58mm/80mm/A4 layout, auto-print KOTs & print test slip',
                                trailingValue: _paperSize.label,
                                onTap: () => GoRouter.maybeOf(context)
                                    ?.go(AppRoutes.printers),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),

                        // Guest QR & Live Menu Controls
                        AppleSettingsGroup(
                          title: 'Guest QR Ordering Preferences',
                          children: [
                            AppleSettingsSwitchRow(
                              icon: LucideIcons.qrCode,
                              iconColor: const Color(0xFF34C759),
                              title: 'Enable Guest Table QR Self-Ordering',
                              subtitle:
                                  'Allow diners to browse your live menu and build carts from their table QR.',
                              value: _enableSelfOrder,
                              onChanged: (v) =>
                                  setState(() => _enableSelfOrder = v),
                            ),
                            AppleSettingsSwitchRow(
                              icon: LucideIcons.userCheck,
                              iconColor: const Color(0xFFFF9500),
                              title: 'Require Waiter Verification for QR Orders',
                              subtitle:
                                  'Waiter reviews and confirms guest carts before tickets fire to Kitchen KDS.',
                              value: _requireWaiterApproval,
                              onChanged: (v) =>
                                  setState(() => _requireWaiterApproval = v),
                            ),
                            AppleSettingsSwitchRow(
                              icon: LucideIcons.eyeOff,
                              iconColor: const Color(0xFF8E8E93),
                              title: 'Hide Out-of-Stock Dishes on Web Menu',
                              subtitle:
                                  'Automatically conceal unavailable items when guests scan table QRs.',
                              value: _hideUnavailableOnWeb,
                              onChanged: (v) =>
                                  setState(() => _hideUnavailableOnWeb = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),

                        // Hosted Menu URL (Cloudflare) Group
                        AppleSettingsGroup(
                          title: 'Hosted Menu URL (Cloudflare)',
                          footer:
                              'Point Table QR codes and printed standees to your custom HTTPS Cloudflare Pages menu domain.',
                          showDividers: false,
                          padding: const EdgeInsets.all(18),
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: tokens.surfaceLowest,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: tokens.hairlineBorder,
                                ),
                              ),
                              child: Material(
                                type: MaterialType.transparency,
                                child: SwitchListTile.adaptive(
                                  key: const Key('profile_custom_menu_toggle'),
                                  value: _useCustomMenuUrl,
                                  activeTrackColor: tokens.primary,
                                  title: Text(
                                    'Use Custom Cloudflare Menu URL',
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: tokens.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'When enabled, QR Studio & PDF standees generate signed links to your custom domain.',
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
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const Key('profile_custom_menu_url_field'),
                              controller: _customMenuUrlCtrl,
                              enabled: _useCustomMenuUrl && !_savingMenuUrl,
                              keyboardType: TextInputType.url,
                              decoration: const InputDecoration(
                                labelText: 'Custom Menu HTTPS URL',
                                hintText: 'https://menu.yourrestaurant.in',
                                prefixIcon: Icon(LucideIcons.link, size: 16),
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
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: _menuUrlCheckOk
                                      ? tokens.successTint
                                      : tokens.danger.withValues(
                                          alpha: tokens.isDark ? 0.16 : 0.10,
                                        ),
                                  borderRadius: BorderRadius.circular(14),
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
                                    const SizedBox(width: 10),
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
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              alignment: WrapAlignment.end,
                              children: [
                                PgButton(
                                  key: const Key(
                                    'profile_verify_menu_url_btn',
                                  ),
                                  label: 'Verify URL',
                                  icon: LucideIcons.shieldCheck,
                                  variant: PgButtonVariant.outline,
                                  compact: true,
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
                                  compact: true,
                                  isLoading: _savingMenuUrl,
                                  onPressed: _savingMenuUrl
                                      ? null
                                      : _saveCustomMenuUrl,
                                ),
                              ],
                            ),
                          ],
                        ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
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
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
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
        ? 'Powered by Dawatos · Live QR Menu & POS'
        : _taglineCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final gstin = _gstinCtrl.text.trim().toUpperCase();
    final fssai = _fssaiCtrl.text.trim();
    final address = _addressCtrl.text.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppleStatusPill(
          label: 'Live Brand Preview',
          color: tokens.primary,
          icon: LucideIcons.sparkles,
        ),
        const SizedBox(height: 10),
        Text(
          displayName,
          style: AppTextStyles.h1.copyWith(
            color: tokens.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          displayTagline,
          style: AppTextStyles.body.copyWith(
            fontSize: 13.5,
            color: tokens.textSecondary,
          ),
        ),
        if (address.isNotEmpty) ...[
          const SizedBox(height: 8),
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
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (phone.isNotEmpty)
              AppleStatusPill(
                label: phone,
                color: tokens.textSecondary,
                icon: LucideIcons.phone,
              ),
            if (gstin.isNotEmpty)
              AppleStatusPill(
                label: 'GSTIN: $gstin',
                color: const Color(0xFF007AFF),
              ),
            if (fssai.isNotEmpty)
              AppleStatusPill(
                label: 'FSSAI: $fssai',
                color: const Color(0xFF34C759),
              ),
            AppleStatusPill(
              label: _logoBytes != null ? 'Logo Active' : 'Default Mark',
              color: _logoBytes != null ? tokens.success : tokens.textMuted,
            ),
          ],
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
            if (i < children.length - 1) const SizedBox(height: 14),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      final left = children[i];
      final right = i + 1 < children.length ? children[i + 1] : null;
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 14));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 14),
            Expanded(child: right ?? const SizedBox.shrink()),
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}
