import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/menu/widgets/menu_catalog_header.dart';
import 'package:plategrid_local/features/tables/widgets/pre_book_table_dialog.dart';

class _RecordingSyncDelegate implements SyncDelegate {
  final List<({String method, String path, Map<String, dynamic>? body})> calls =
      [];
  Map<String, dynamic>? nextResponse;

  @override
  int? get lastMutationStatusCode => 200;

  @override
  Map<String, dynamic>? get lastMutationResponseBody => nextResponse;

  @override
  String? get lastMutationError => null;

  @override
  Future<bool> forwardMutation({
    required String method,
    required String path,
    Map<String, dynamic>? body,
  }) async {
    calls.add((method: method, path: path, body: body));
    return true;
  }

  @override
  Future<void> logout() async {}

  @override
  Future<void> drainOutbox() async {}

  @override
  Future<void> refreshBootstrap() async {}

  @override
  Future<bool> updateDeviceSettings({
    String? deviceId,
    bool? isPrintHost,
    bool? autoPrintBills,
    bool? autoPrintKots,
  }) async => true;

  @override
  Future<void> revokeDevice(String deviceId) async {}

  @override
  Future<void> rotateQrKey() async {}

  @override
  Future<void> revokeAllStaffTokens() async {}
}

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dawatos_phase2_');
    db = JsonDatabase(rootDirectory: tempDir);
    await db.init();
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('RestaurantConfig parses and merges owner_name and logo_base64', () {
    final pngB64 = base64Encode([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final base = RestaurantConfig(
      name: 'Dawatos Bistro',
      address: 'CG Road',
      phone: '+919825012345',
      updatedAt: DateTime.utc(2026, 12, 30),
    );

    final merged = RestaurantConfig.mergeServerResponse(base, {
      'tagline': 'Authentic Gujarati & Cafe',
      'owner_name': 'Kishan Patel',
      'email': 'hello@dawatos.in',
      'website': 'https://dawatos.in',
      'logo_base64': pngB64,
    });

    expect(merged.tagline, 'Authentic Gujarati & Cafe');
    expect(merged.ownerName, 'Kishan Patel');
    expect(merged.email, 'hello@dawatos.in');
    expect(merged.website, 'https://dawatos.in');
    expect(merged.logoBase64, pngB64);

    final cleared = RestaurantConfig.mergeServerResponse(merged, {
      'logo_base64': null,
    });
    expect(cleared.logoBase64, isNull);
  });

  test('AppDataRepository.updateConfig sends branding fields and setTablePreBooked routes to FastAPI endpoints', () async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
    final syncDelegate = _RecordingSyncDelegate();
    repo.registerSyncDelegate(syncDelegate);
    repo.setCurrentUser(admin);
    repo.setCloudStatus(
      const CloudSyncStatus(
        mode: AppMode.cloudOnline,
        isPaired: true,
        isOnline: true,
        cloudApiBaseUrl: 'https://api.dawatos.in',
      ),
    );

    final pngB64 = base64Encode([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    syncDelegate.nextResponse = {
      'name': 'Dawatos Bistro',
      'tagline': 'Wood Fired & Chai',
      'owner_name': 'Aarav Shah',
      'email': 'aarav@dawatos.in',
      'website': 'https://dawatos.in',
      'logo_base64': pngB64,
      'updated_at': DateTime.utc(2026, 12, 30).toIso8601String(),
    };

    await repo.updateConfig(
      repo.state.config.copyWith(
        name: 'Dawatos Bistro',
        tagline: 'Wood Fired & Chai',
        ownerName: 'Aarav Shah',
        email: 'aarav@dawatos.in',
        website: 'https://dawatos.in',
        logoBase64: pngB64,
      ),
    );

    final cfgCall = syncDelegate.calls.singleWhere((c) => c.path == '/api/v1/config');
    expect(cfgCall.method, 'PUT');
    expect(cfgCall.body?['tagline'], 'Wood Fired & Chai');
    expect(cfgCall.body?['owner_name'], 'Aarav Shah');
    expect(cfgCall.body?['email'], 'aarav@dawatos.in');
    expect(cfgCall.body?['website'], 'https://dawatos.in');
    expect(cfgCall.body?['logo_base64'], pngB64);

    final t01 = repo.state.tables.firstWhere((t) => t.code == 'T01');
    syncDelegate.nextResponse = {
      ...t01.toJson(),
      'status': 'preBooked',
      'pre_booked_guest_name': 'Meera',
      'pre_booked_time': '8:30 PM',
      'pre_booked_note': 'Corner',
      'pre_booked_by': admin.displayName,
      'pre_booked_at': DateTime.utc(2026, 12, 30).toIso8601String(),
    };

    final booked = await repo.setTablePreBooked(
      tableId: t01.id,
      preBooked: true,
      guestName: 'Meera',
      bookingTime: '8:30 PM',
      note: 'Corner',
    );
    expect(booked.isPreBooked, isTrue);
    expect(booked.preBookedGuestName, 'Meera');
    final preCall = syncDelegate.calls.last;
    expect(preCall.method, 'POST');
    expect(preCall.path, '/api/v1/tables/${t01.id}/prebook');
    expect(preCall.body?['guest_name'], 'Meera');
    expect(preCall.body?['booking_time'], '8:30 PM');

    syncDelegate.nextResponse = {
      ...t01.toJson(),
      'status': 'free',
      'pre_booked_guest_name': '',
      'pre_booked_time': '',
      'pre_booked_note': '',
      'pre_booked_by': '',
      'pre_booked_at': null,
    };
    final cleared = await repo.setTablePreBooked(
      tableId: t01.id,
      preBooked: false,
    );
    expect(cleared.status, TableStatus.free);
    final clearCall = syncDelegate.calls.last;
    expect(clearCall.method, 'POST');
    expect(clearCall.path, '/api/v1/tables/${t01.id}/prebook/clear');
  });

  testWidgets('MenuLiveSyncBanner & MenuCatalogHeader show calm Dawatos Cloud indicator without Firebase push nags when paired', (tester) async {
    final searchCtrl = TextEditingController();
    final focusNode = FocusNode();
    addTearDown(() {
      searchCtrl.dispose();
      focusNode.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: PlateGridTheme.light(),
        home: Scaffold(
          body: Column(
            children: [
              MenuCatalogHeader(
                totalItems: 12,
                activeCount: 10,
                outOfStockCount: 2,
                canEditMenu: true,
                searchController: searchCtrl,
                searchFocusNode: focusNode,
                onSearchChanged: (_) {},
                onAddItem: () {},
                liveMenuVersion: 1,
                pendingChangesCount: 3,
                isCloudHybrid: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dawatos Cloud'), findsOneWidget);
    expect(find.byKey(const Key('menu_live_sync_banner')), findsNothing);
    expect(find.byKey(const Key('menu_push_live_web_btn')), findsNothing);
    expect(find.byKey(const Key('menu_header_sync_web_btn')), findsNothing);
  });

  testWidgets('runToggleTablePreBookedFlow routes through AppDataRepository in Cloud Hybrid mode', (tester) async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final waiter = db.accounts.firstWhere((a) => a.role == UserRole.waiter);
    final syncDelegate = _RecordingSyncDelegate();
    repo.registerSyncDelegate(syncDelegate);
    repo.setCurrentUser(waiter);
    repo.setCloudStatus(
      const CloudSyncStatus(
        mode: AppMode.cloudOnline,
        isPaired: true,
        isOnline: true,
        cloudApiBaseUrl: 'https://api.dawatos.in',
      ),
    );

    final t01 = repo.state.tables.firstWhere((t) => t.code == 'T01');
    syncDelegate.nextResponse = {
      ...t01.toJson(),
      'status': 'preBooked',
      'pre_booked_guest_name': 'Priya',
      'pre_booked_time': '9:00 PM',
    };

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: PlateGridTheme.light(),
          builder: (_, child) => PgToastScope(child: child ?? const SizedBox.shrink()),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () => runToggleTablePreBookedFlow(
                  context,
                  ref,
                  table: ref.read(tablesProvider).firstWhere((t) => t.code == 'T01'),
                ),
                child: const Text('PreBook'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('PreBook'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('prebook_guest_field')), 'Priya');
    await tester.enterText(find.byKey(const Key('prebook_time_field')), '9:00 PM');
    await tester.tap(find.byKey(const Key('prebook_confirm_btn')));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(
      syncDelegate.calls.any((c) => c.path == '/api/v1/tables/${t01.id}/prebook'),
      isTrue,
    );
    expect(
      container
          .read(tablesProvider)
          .firstWhere((t) => t.code == 'T01')
          .isPreBooked,
      isTrue,
    );
  });

  testWidgets('PreBookTableDialog validates max lengths before submitting', (
    tester,
  ) async {
    PreBookDialogInput? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: PlateGridTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                result = await showPreBookTableDialog(
                  context,
                  table: TableModel(
                    id: 'tbl-v1',
                    code: 'T09',
                    name: 'Table 09',
                    zone: 'Main Hall',
                    capacity: 4,
                    qrUrl: '',
                    updatedAt: DateTime.utc(2026),
                  ),
                );
              },
              child: const Text('OpenPreBook'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OpenPreBook'));
    await tester.pumpAndSettle();

    // Pure punctuation is rejected by PgValidators.personNameOptional.
    await tester.enterText(
      find.byKey(const Key('prebook_guest_field')),
      '@@@',
    );
    await tester.tap(find.byKey(const Key('prebook_confirm_btn')));
    await tester.pump();
    expect(find.text('Enter a valid name'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(
      find.byKey(const Key('prebook_guest_field')),
      'Aarav Mehta',
    );
    await tester.enterText(
      find.byKey(const Key('prebook_time_field')),
      '8:30 PM',
    );
    await tester.tap(find.byKey(const Key('prebook_confirm_btn')));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.guestName, 'Aarav Mehta');
  });

  test('applyRemoteWsEvent syncs session kotIds and clears approved pendingQrOrders', () async {
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(appDataProvider.notifier);
    final t01 = repo.state.tables.firstWhere((t) => t.code == 'T01');
    final now = DateTime.utc(2026, 12, 30, 12);

    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.sessionOpened,
        payload: TableSession(
          sessionId: 'ses-sync-1',
          tableId: t01.id,
          tableCode: t01.code,
          status: SessionStatus.waiterVerified,
          token: 'tok-1',
          createdAt: now,
        ).toJson(),
        timestamp: now,
      ),
    );
    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.pendingQrOrderCreated,
        payload: PendingQrOrder(
          id: 'pqr-sync-1',
          idempotencyKey: 'idem-pqr-1',
          sessionId: 'ses-sync-1',
          tableId: t01.id,
          tableCode: t01.code,
          items: const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Paneer Tikka',
              qty: 1,
              unitPrice: 220,
              gstPercent: 5,
            ),
          ],
          estimatedTotal: 231,
          status: 'pending',
          expiresAt: now.add(const Duration(minutes: 15)),
          createdAt: now,
        ).toJson(),
        timestamp: now,
      ),
    );
    expect(repo.state.pendingQrOrders.length, 1);

    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.kotCreated,
        payload: KotOrder(
          id: 'kot-sync-1',
          kotNumber: 'KOT-0099',
          sessionId: 'ses-sync-1',
          tableId: t01.id,
          tableCode: t01.code,
          status: KotStatus.newOrder,
          items: const [
            OrderLineItem(
              menuItemId: 'item-1',
              name: 'Paneer Tikka',
              qty: 1,
              unitPrice: 220,
              gstPercent: 5,
            ),
          ],
          createdByUserId: 'usr-waiter',
          createdByName: 'Waiter',
          createdAt: now,
          updatedAt: now,
        ).toJson(),
        timestamp: now,
      ),
    );
    await repo.applyRemoteWsEvent(
      WsEvent(
        type: WsEventType.pendingQrOrderUpdated,
        payload: PendingQrOrder(
          id: 'pqr-sync-1',
          idempotencyKey: 'idem-pqr-1',
          sessionId: 'ses-sync-1',
          tableId: t01.id,
          tableCode: t01.code,
          items: const [],
          estimatedTotal: 231,
          status: 'approved',
          expiresAt: now.add(const Duration(minutes: 15)),
          createdAt: now,
        ).toJson(),
        timestamp: now,
      ),
    );

    final updatedSess = repo.state.sessions
        .firstWhere((s) => s.sessionId == 'ses-sync-1');
    expect(updatedSess.kotIds, contains('kot-sync-1'));
    expect(repo.state.pendingQrOrders, isEmpty);
  });
}
