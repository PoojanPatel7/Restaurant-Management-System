import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/storage/secure_vault.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/accounts/accounts.dart';
import 'package:plategrid_local/features/cloud_sync/cloud_sync.dart';
import 'package:plategrid_local/features/kds/kds_ticket_card.dart';
import 'package:plategrid_local/features/profile/restaurant_profile_screen.dart';
import 'package:plategrid_local/features/tables/tables.dart';
import 'package:plategrid_local/features/waiter_orders/widgets/waiter_kot_cart_panel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _NoopWebSocketChannel implements WebSocketChannel {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_saas_menu_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        break;
      } on PathAccessException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  group('Phase 4 Models & QR URL Generation', () {
    test('RestaurantConfig supports custom Cloudflare menu fields and clearCustomMenuUrl', () {
      final config = RestaurantConfig.fromJson({
        'name': 'Gulmohar Bistro',
        'slug': 'gulmohar-bistro',
        'city': 'Ahmedabad',
        'state_code': '24',
        'owner_email': 'owner@gulmoharbistro.in',
        'custom_menu_url': 'https://menu.gulmoharbistro.in',
        'menu_url_mode': 'custom_cloudflare',
        'onboarding_step': 'menu_linked',
        'plan_tier': 'starter',
      });

      expect(config.city, 'Ahmedabad');
      expect(config.stateCode, '24');
      expect(config.ownerEmail, 'owner@gulmoharbistro.in');
      expect(config.customMenuUrl, 'https://menu.gulmoharbistro.in');
      expect(config.menuUrlMode, 'custom_cloudflare');
      expect(config.onboardingStep, 'menu_linked');
      expect(config.planTier, 'starter');

      final cleared = config.copyWith(
        menuUrlMode: 'platform_default',
        clearCustomMenuUrl: true,
      );
      expect(cleared.customMenuUrl, isNull);
      expect(cleared.menuUrlMode, 'platform_default');

      final redecoded = RestaurantConfig.fromJson(config.toJson());
      expect(redecoded.customMenuUrl, 'https://menu.gulmoharbistro.in');
      expect(redecoded.menuUrlMode, 'custom_cloudflare');
      expect(PrinterPaperSize.mm58.cloudWireValue, 'mm58');
      expect(PrinterPaperSize.mm80.cloudWireValue, 'mm80');
      expect(PrinterPaperSize.a4.cloudWireValue, 'a4');
    });

    test('OrderLineItem preserves Ahmedabad prepTags across JSON and copyWith', () {
      const base = OrderLineItem(
        menuItemId: 'itm-paneer',
        name: 'Paneer Tikka Masala',
        qty: 1,
        unitPrice: 320,
        gstPercent: 5,
        prepTags: ['Jain', 'No Onion/Garlic'],
      );

      final roundTrip = OrderLineItem.fromJson(base.toJson());
      expect(roundTrip.prepTags, ['Jain', 'No Onion/Garlic']);

      final snake = OrderLineItem.fromJson({
        ...base.toJson(),
        'prepTags': null,
        'prep_tags': ['Swaminarayan', 'Less Spicy'],
      });
      expect(snake.prepTags, ['Swaminarayan', 'Less Spicy']);

      final copied = base.copyWith(qty: 2);
      expect(copied.prepTags, ['Jain', 'No Onion/Garlic']);
    });

    test('QrPdfService switches to custom Cloudflare query URL when active and strips sig from caption', () {
      final table = TableModel(
        id: 'tbl-1',
        code: 'T04',
        name: 'Table 4',
        zone: 'Main Hall',
        qrSig: 'hmac-sig-999',
        updatedAt: DateTime.utc(2026, 12, 29),
      );
      final customConfig = RestaurantConfig(
        name: 'Gulmohar Bistro',
        address: 'CG Road',
        phone: '+91 98250 11111',
        slug: 'gulmohar',
        customMenuUrl: 'https://menu.gulmoharbistro.in',
        menuUrlMode: 'custom_cloudflare',
        publicOrderBaseUrl: 'https://order.plategrid.in',
        requireSignedQrUrls: true,
        updatedAt: DateTime.utc(2026, 12, 29),
      );

      final customUrl = QrPdfService.buildSignedOrderUrl(
        table: table,
        config: customConfig,
      );
      expect(
        customUrl,
        'https://menu.gulmoharbistro.in/?r=gulmohar&t=T04&sig=hmac-sig-999',
      );
      final caption = QrPdfService.buildPrintedCaption(
        table: table,
        orderUrl: customUrl,
      );
      expect(caption, isNot(contains('hmac-sig-999')));
      expect(caption, contains('menu.gulmoharbistro.in'));

      final fallbackConfig = customConfig.copyWith(
        menuUrlMode: 'platform_default',
        clearCustomMenuUrl: true,
      );
      final platformUrl = QrPdfService.buildSignedOrderUrl(
        table: table,
        config: fallbackConfig,
      );
      expect(
        platformUrl,
        'https://order.plategrid.in/r/gulmohar/t/T04?sig=hmac-sig-999',
      );
    });
  });

  group('CloudSyncService.ownerLogin', () {
    test('authenticates owner directly, auto-pairs device, and hydrates custom menu config', () async {
      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      final vault = SecureVault(store: MemorySecureKeyValueStore());
      final ownerActor = db.accounts.firstWhere((a) => a.role == UserRole.admin);

      String? loginUrl;
      Map<String, dynamic>? sentPayload;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/owner-login') {
          loginUrl = request.url.toString();
          sentPayload = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'access_token': 'access-jwt-token',
              'refresh_token': 'refresh-jwt-token',
              'expires_at': '2026-12-30T12:00:00Z',
              'device_id': sentPayload!['device_id'],
              'pairing_code': 'PG-AHM-2041',
              'restaurant': {
                'id': 'rest-ahm-1',
                'slug': 'gulmohar',
                'name': 'Gulmohar Bistro',
                'city': 'Ahmedabad',
                'state_code': '24',
                'owner_email': 'owner@gulmoharbistro.in',
                'custom_menu_url': 'https://menu.gulmoharbistro.in',
                'menu_url_mode': 'custom_cloudflare',
                'onboarding_step': 'menu_linked',
                'plan_tier': 'trial',
              },
              'staff_directory': const [],
              'user': {
                ...ownerActor.toJson(),
                'username': 'owner@gulmoharbistro.in',
                'displayName': 'Aarav Patel',
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/sync/bootstrap') {
          return http.Response(
            jsonEncode({'sync_seq': 1, 'entities': const {}}),
            200,
          );
        }
        return http.Response(jsonEncode({'detail': 'Not found'}), 404);
      });

      final service = CloudSyncService(
        repository: repo,
        secureVault: vault,
        httpClient: mockHttp,
        wsConnector: (uri, {required String accessToken}) async =>
            _NoopWebSocketChannel(),
      );
      addTearDown(service.dispose);

      final user = await service.ownerLogin(
        cloudApiBaseUrl: 'https://api.gulmoharbistro.in/',
        email: 'owner@gulmoharbistro.in',
        password: 'StrongPassword#1',
        deviceName: 'Counter PC',
      );

      expect(loginUrl, 'https://api.gulmoharbistro.in/api/v1/auth/owner-login');
      expect(sentPayload?['email'], 'owner@gulmoharbistro.in');
      expect(user.displayName, 'Aarav Patel');
      expect(await vault.readPairingJson(), contains('gulmohar'));
      expect(
        container.read(restaurantConfigProvider).customMenuUrl,
        'https://menu.gulmoharbistro.in',
      );
      expect(
        container.read(restaurantConfigProvider).menuUrlMode,
        'custom_cloudflare',
      );
      expect(container.read(restaurantConfigProvider).city, 'Ahmedabad');
    });
  });

  group('Phase 4 UI & Responsive Widget Checks', () {
    testWidgets('LoginScreen renders Owner tab cleanly on desktop and mobile without overflow', (tester) async {
      for (final size in [const Size(1440, 900), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final container = ProviderContainer(
          overrides: [jsonDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const Scaffold(body: LoginScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('login_tab_pin')), findsOneWidget);
        expect(find.byKey(const Key('login_tab_password')), findsOneWidget);
        expect(find.byKey(const Key('login_tab_owner')), findsOneWidget);

        await tester.tap(find.byKey(const Key('login_tab_owner')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('owner_api_url_field')), findsOneWidget);
        expect(find.byKey(const Key('owner_email_field')), findsOneWidget);
        expect(find.byKey(const Key('owner_password_field')), findsOneWidget);
        expect(find.byKey(const Key('owner_login_submit_btn')), findsOneWidget);
      }
    });

    testWidgets('RestaurantProfileScreen saves Hosted Menu URL into RestaurantConfig', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
      container.read(appDataProvider.notifier).setCurrentUser(admin);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            home: const Scaffold(body: RestaurantProfileScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const Key('profile_custom_menu_toggle'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      final urlField = find.byKey(const Key('profile_custom_menu_url_field'));
      await tester.enterText(urlField, 'https://menu.gulmoharbistro.in');
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('profile_save_menu_url_btn'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (container.read(restaurantConfigProvider).menuUrlMode ==
            'custom_cloudflare') {
          break;
        }
      }
      await tester.pump(const Duration(seconds: 4));

      final updated = container.read(restaurantConfigProvider);
      expect(updated.menuUrlMode, 'custom_cloudflare');
      expect(updated.customMenuUrl, 'https://menu.gulmoharbistro.in');
    });

    testWidgets('WaiterKotCartPanel shows 1-tap dietary prep chips and KdsTicketCard renders pills', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final table = TableModel(
        id: 'tbl-4',
        code: 'T04',
        name: 'Table 4',
        zone: 'Main Hall',
        updatedAt: DateTime.utc(2026, 12, 29),
      );
      final noteCtrl = TextEditingController();
      addTearDown(noteCtrl.dispose);
      final guard = PgActionGuard();
      addTearDown(guard.dispose);

      String? toggledTag;
      int? toggledIdx;

      await tester.pumpWidget(
        MaterialApp(
          theme: PlateGridTheme.light(),
          home: Scaffold(
            body: SizedBox(
              width: 460,
              height: 700,
              child: WaiterKotCartPanel(
                table: table,
                hasActiveSession: false,
                guestCount: 2,
                cart: const [
                  OrderLineItem(
                    menuItemId: 'itm-1',
                    name: 'Dal Fry',
                    qty: 1,
                    unitPrice: 210,
                    gstPercent: 5,
                    prepTags: ['Jain'],
                  ),
                ],
                cartTotal: 210,
                itemCount: 1,
                currencySymbol: '₹',
                ticketNoteController: noteCtrl,
                actionGuard: guard,
                onUpdateQty: (_, _) {},
                onEditItemNote: (_) async {},
                onTogglePrepTag: (idx, tag) {
                  toggledIdx = idx;
                  toggledTag = tag;
                },
                onChangeGuestCount: (_) {},
                onClearCart: () async {},
                onSendKot: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Jain'), findsOneWidget);
      expect(find.text('Swaminarayan'), findsOneWidget);
      expect(find.text('No Onion/Garlic'), findsOneWidget);

      await tester.tap(find.text('Swaminarayan'));
      await tester.pumpAndSettle();
      expect(toggledIdx, 0);
      expect(toggledTag, 'Swaminarayan');

      final kot = KotOrder(
        id: 'kot-99',
        kotNumber: 'KOT-0099',
        tableId: 'tbl-4',
        tableCode: 'T04',
        items: const [
          OrderLineItem(
            menuItemId: 'itm-1',
            name: 'Dal Fry',
            qty: 1,
            unitPrice: 210,
            gstPercent: 5,
            prepTags: ['Jain', 'Swaminarayan'],
          ),
        ],
        createdByUserId: 'usr-1',
        createdByName: 'Ravi',
        createdAt: DateTime.utc(2026, 12, 29, 12),
        updatedAt: DateTime.utc(2026, 12, 29, 12),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PlateGridTheme.dark(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 380,
                child: KdsTicketCard(
                  kot: kot,
                  now: DateTime.utc(2026, 12, 29, 12, 5),
                  onToggleItemDone: (_) {},
                  onChangeStatus: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('JAIN'), findsOneWidget);
      expect(find.text('SWAMINARAYAN'), findsOneWidget);
    });

    test('initialize() restores auth session, silently refreshes token, and reconnects WS', () async {
      final container = ProviderContainer(
        overrides: [jsonDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      final vault = SecureVault(store: MemorySecureKeyValueStore());
      await vault.writePairingJson(
        jsonEncode({
          'cloudApiBaseUrl': 'https://api.gulmoharbistro.in',
          'restaurantId': 'rest-1',
          'restaurantSlug': 'gulmohar',
          'restaurantName': 'Gulmohar Bistro',
          'deviceId': 'dev-boot-1',
          'deviceName': 'Counter PC',
        }),
      );
      await vault.writeAuthSessionJson(
        jsonEncode({
          'accessToken': 'stale-access-token',
          'refreshToken': 'valid-refresh-token',
          'expiresAt': '2025-01-01T00:00:00Z',
        }),
      );

      var refreshCalled = false;
      String? wsTokenUsed;

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/api/v1/auth/refresh') {
          refreshCalled = true;
          return http.Response(
            jsonEncode({
              'access_token': 'fresh-access-token',
              'refresh_token': 'rotated-refresh-token',
              'expires_at': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 15))
                  .toIso8601String(),
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/sync/bootstrap') {
          return http.Response(
            jsonEncode({'sync_seq': 4, 'entities': const {}}),
            200,
          );
        }
        return http.Response(jsonEncode({'detail': 'Not found'}), 404);
      });

      final service = CloudSyncService(
        repository: repo,
        secureVault: vault,
        httpClient: mockHttp,
        wsConnector: (uri, {required String accessToken}) async {
          wsTokenUsed = accessToken;
          return _NoopWebSocketChannel();
        },
      );
      addTearDown(service.dispose);

      await service.initialize();

      expect(refreshCalled, isTrue);
      expect(wsTokenUsed, 'fresh-access-token');
      expect(repo.snapshot.cloudStatus.mode, AppMode.cloudOnline);
      expect(repo.snapshot.cloudStatus.isOnline, isTrue);
      expect(await vault.readAuthSessionJson(), contains('rotated-refresh-token'));
    });

    test('DefaultCloudMenuConfig has no hardcoded Firebase secrets and preserves legacy JSON', () {
      expect(DefaultCloudMenuConfig.hostedMenuUrl, isEmpty);
      expect(DefaultCloudMenuConfig.firebaseProjectId, isEmpty);
      expect(DefaultCloudMenuConfig.cloudSyncKey, isEmpty);

      final parsedLegacy = RestaurantConfig.fromJson({
        'name': 'Legacy Cafe',
        'hostedMenuUrl': 'https://legacy-cafe.web.app',
        'firebaseProjectId': 'legacy-cafe',
        'cloudSyncKey': 'legacy-key-999',
      });
      expect(parsedLegacy.hostedMenuUrl, 'https://legacy-cafe.web.app');
      expect(parsedLegacy.firebaseProjectId, 'legacy-cafe');
      expect(parsedLegacy.cloudSyncKey, 'legacy-key-999');
    });

    testWidgets('CloudHubScreen stacks pairing fields < 600px and ProfileScreen hides Save & Push Live in Cloud Hybrid', (tester) async {
      final vault = SecureVault(store: MemorySecureKeyValueStore());
      final container = ProviderContainer(
        overrides: [
          jsonDatabaseProvider.overrideWithValue(db),
          cloudSyncServiceProvider.overrideWith(
            (ref) => CloudSyncService(
              repository: ref.read(appDataProvider.notifier),
              secureVault: vault,
              httpClient: MockClient((_) async => http.Response('{}', 404)),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final repo = container.read(appDataProvider.notifier);
      final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
      repo.setCurrentUser(admin);
      repo.setCloudStatus(
        const CloudSyncStatus(
          mode: AppMode.cloudOnline,
          isPaired: true,
          isOnline: true,
          cloudApiBaseUrl: 'https://api.gulmoharbistro.in',
        ),
      );
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. Mobile (< 600px) vs Desktop (>= 1024px) CloudHubScreen pairing fields
      for (final size in [const Size(390, 844), const Size(1440, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: PlateGridTheme.light(),
              home: const CloudHubScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        final pairingTop = tester
            .getTopLeft(find.widgetWithText(TextField, 'Restaurant Pairing Code'))
            .dy;
        final deviceTop = tester
            .getTopLeft(find.widgetWithText(TextField, 'Terminal Name'))
            .dy;
        if (size.width < 600) {
          expect(deviceTop, greaterThan(pairingTop));
        } else {
          expect(deviceTop, equals(pairingTop));
        }
      }

      // 2. ProfileScreen in Cloud Hybrid mode shows single Save Profile button cleanly
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: PlateGridTheme.light(),
            home: const Scaffold(body: RestaurantProfileScreen()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('profile_save_btn')), findsOneWidget);
      expect(find.byKey(const Key('profile_save_push_btn')), findsNothing);
    });
  });
}
