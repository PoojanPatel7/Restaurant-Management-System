import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/providers/app_providers.dart';
import 'package:plategrid_local/core/storage/json_database.dart';
import 'package:plategrid_local/core/theme/plategrid_theme.dart';
import 'package:plategrid_local/core/widgets/widgets.dart';
import 'package:plategrid_local/features/logs/logs.dart';

void main() {
  late Directory tempDir;
  late JsonDatabase db;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('plategrid_audit_ui_');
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

  Future<ProviderContainer> seedAndPump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1440, 900),
    ThemeMode themeMode = ThemeMode.light,
    List<AuditLog>? logs,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    if (logs != null) {
      await tester.runAsync(() => db.saveLogs(logs));
    }

    final admin = db.accounts.firstWhere((a) => a.role == UserRole.admin);
    final container = ProviderContainer(
      overrides: [jsonDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    container.read(appDataProvider.notifier).setCurrentUser(admin);
    container.read(themeModeProvider.notifier).setThemeMode(themeMode);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: PgThemeRevealHost(
          child: Consumer(
            builder: (context, ref, _) {
              final mode = ref.watch(themeModeProvider);
              return MaterialApp(
                theme: PlateGridTheme.light(),
                darkTheme: PlateGridTheme.dark(),
                themeMode: mode,
                home: PgToastScope(
                  child: Scaffold(body: child),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  List<AuditLog> sampleLogs({DateTime? now}) {
    final base = (now ?? DateTime.now()).toUtc();
    return [
      AuditLog(
        id: 'log-void-1',
        timestamp: base.subtract(const Duration(minutes: 5)),
        category: AuditCategory.billing,
        severity: AuditSeverity.critical,
        action: 'BILL_VOIDED',
        message: 'Voided Bill #INV-2041 (guest duplicate order)',
        userId: 'usr-admin',
        userName: 'Owner Admin',
        userRole: 'admin',
        deviceId: 'pos-host',
        metadata: const {
          'billNumber': 'INV-2041',
          'beforeState': {'status': 'PAID', 'amount': 1450.0},
          'afterState': {'status': 'VOIDED', 'amount': 0.0},
          'reason': 'Duplicate entry',
        },
      ),
      AuditLog(
        id: 'log-bill-2',
        timestamp: base.subtract(const Duration(minutes: 15)),
        category: AuditCategory.billing,
        severity: AuditSeverity.info,
        action: 'BILL_CREATED',
        message: 'Settled Table T04 bill INV-2040 (₹920.00 via UPI)',
        userId: 'usr-chloe',
        userName: 'Chloe',
        userRole: 'cashier',
        deviceId: 'tab-01',
        metadata: const {
          'billNumber': 'INV-2040',
          'tableCode': 'T04',
          'grandTotal': 920.0,
        },
      ),
      AuditLog(
        id: 'log-menu-3',
        timestamp: base.subtract(const Duration(minutes: 30)),
        category: AuditCategory.menu,
        severity: AuditSeverity.warning,
        action: 'MENU_ITEM_PRICE_OVERRIDE',
        message: 'Updated Truffle Pasta price from ₹420 to ₹460',
        userId: 'usr-sam',
        userName: 'Sam',
        userRole: 'manager',
        deviceId: 'pos-host',
        metadata: const {
          'itemId': 'item-pasta',
          'oldPrice': 420,
          'newPrice': 460,
        },
      ),
      AuditLog(
        id: 'log-sec-4',
        timestamp: base.subtract(const Duration(minutes: 45)),
        category: AuditCategory.auth,
        severity: AuditSeverity.critical,
        action: 'LOGIN_FAILED',
        message: 'Failed PIN login attempt for "chloe"',
        userId: 'usr-chloe',
        userName: 'Chloe',
        userRole: 'cashier',
        deviceId: 'tab-02',
        metadata: const {
          'clientIp': '192.168.1.44',
          'pinAttempt': '****',
        },
      ),
      AuditLog(
        id: 'log-old-5',
        timestamp: base.subtract(const Duration(days: 5)),
        category: AuditCategory.backups,
        severity: AuditSeverity.info,
        action: 'BACKUP_CREATED',
        message: 'Saved scheduled local snapshot plategrid_backup.json',
        userId: 'system',
        userName: 'System',
        userRole: 'system',
        deviceId: 'pos-host',
      ),
    ];
  }

  group('AuditLogClassifier & Exporter Unit Tests', () {
    test('classifies categories, extracts diffs, and handles legacy payloads', () {
      final logs = sampleLogs();
      final classifiedVoid = AuditLogClassifier.classify(logs[0]);
      final classifiedBill = AuditLogClassifier.classify(logs[1]);
      final classifiedMenu = AuditLogClassifier.classify(logs[2]);
      final classifiedSec = AuditLogClassifier.classify(logs[3]);
      final classifiedSys = AuditLogClassifier.classify(logs[4]);

      expect(classifiedVoid.category, AuditEventCategory.voids);
      expect(classifiedVoid.pillLabel, 'VOID BILL');
      expect(classifiedVoid.pillTone, AuditPillTone.crimson);
      expect(classifiedVoid.uiSeverity, AuditUiSeverity.critical);
      expect(classifiedVoid.diffLines.length, 2);
      expect(classifiedVoid.diffLines.first.beforeValue, 'PAID');
      expect(classifiedVoid.diffLines.first.afterValue, 'VOIDED');

      expect(classifiedBill.category, AuditEventCategory.billing);
      expect(classifiedBill.pillLabel, 'SETTLED');
      expect(classifiedBill.pillTone, AuditPillTone.teal);
      expect(classifiedBill.diffLines, isEmpty);
      expect(classifiedBill.payloadFields, isNotEmpty);

      expect(classifiedMenu.category, AuditEventCategory.menu);
      expect(classifiedMenu.pillLabel, 'PRICE OVERRIDE');
      expect(classifiedMenu.pillTone, AuditPillTone.brass);
      expect(classifiedMenu.isDiscountOrEdit, isTrue);
      expect(classifiedMenu.diffLines.single.beforeValue, '420');
      expect(classifiedMenu.diffLines.single.afterValue, '460');

      expect(classifiedSec.category, AuditEventCategory.security);
      expect(classifiedSec.pillLabel, 'AUTH FAIL');
      expect(classifiedSec.pillTone, AuditPillTone.crimson);
      expect(classifiedSec.isSecurityAlert, isTrue);
      expect(classifiedSec.sourceDisplay, contains('•••.•••.•••.44'));

      expect(classifiedSys.category, AuditEventCategory.system);
      expect(classifiedSys.pillLabel, 'BACKUP');
      expect(classifiedSys.pillTone, AuditPillTone.teal);
      expect(classifiedSys.shortHash.length, 12);
    });

    test('verifyLedger computes deterministic digest and detects chain mismatch', () {
      final logs = sampleLogs();
      final result1 = AuditLogClassifier.verifyLedger(logs);
      final result2 = AuditLogClassifier.verifyLedger(logs);

      expect(result1.status, AuditIntegrityStatus.verified);
      expect(result1.verifiedCount, logs.length);
      expect(result1.digest, result2.digest);
      expect(result1.shortDigest.length, 12);
      expect(result1.flaggedEntryIds, isEmpty);
      expect(
        result1.summaryMessage,
        'Verified ${logs.length} ledger entries • Digest ${result1.shortDigest}',
      );

      final broken = [
        AuditLog(
          id: 'chain-1',
          timestamp: DateTime.utc(2026, 12, 24, 10, 0),
          category: AuditCategory.billing,
          action: 'BILL_CREATED',
          message: 'Bill 1',
          metadata: const {'entryHash': 'abcdef1234567890abcdef1234567890'},
        ),
        AuditLog(
          id: 'chain-2',
          timestamp: DateTime.utc(2026, 12, 24, 10, 5),
          category: AuditCategory.billing,
          action: 'BILL_VOIDED',
          message: 'Bill 2',
          metadata: const {
            'previousHash': '00000000000000000000000000000000',
            'entryHash': '1234567890abcdef1234567890abcdef',
          },
        ),
      ];
      final mismatch = AuditLogClassifier.verifyLedger(broken);
      expect(mismatch.status, AuditIntegrityStatus.mismatch);
      expect(mismatch.flaggedEntryIds, contains('chain-2'));
    });

    test('RFC 4180 CSV neutralizes formula injection (=SUM(A1), +CMD, -1+CMD, @SUM)', () {
      final dangerous = [
        AuditLog(
          id: 'csv-sec-1',
          timestamp: DateTime.utc(2026, 12, 24, 12, 0),
          category: AuditCategory.billing,
          severity: AuditSeverity.warning,
          action: '=SUM(A1)',
          message: 'Quoted "line"\nwith newline, and comma',
          userName: '+CMD|calc',
          userRole: '@SUM(1,2)',
          deviceId: '-1+CMD',
          metadata: const {'secretToken': 'top-secret-xyz', 'note': '=HYPERLINK("x")'},
        ),
      ];

      final csv = AuditLogExporter.buildCsv(dangerous);
      expect(csv, contains("'=SUM(A1)"));
      expect(csv, contains("'+CMD|calc"));
      expect(csv, contains("'@SUM(1,2)"));
      expect(csv, contains("'-1+CMD"));
      expect(csv, contains('"Quoted ""line""\nwith newline, and comma"'));
      expect(csv, contains('[REDACTED]'));
      expect(csv, isNot(contains('top-secret-xyz')));
    });
  });

  group('AuditLogsScreen Dual-Mode & Responsive Rendering', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final viewport in [
        const Size(1440, 900),
        const Size(900, 700),
        const Size(390, 844),
      ]) {
        testWidgets(
          'renders cleanly in ${mode.name} mode at ${viewport.width.toInt()}x${viewport.height.toInt()}',
          (tester) async {
            final logs = sampleLogs();
            await seedAndPump(
              tester,
              const AuditLogsScreen(),
              size: viewport,
              themeMode: mode,
              logs: logs,
            );

            expect(find.text('Audit Logs'), findsOneWidget);
            expect(find.text('Events Today'), findsOneWidget);
            expect(find.text('Voids & Refunds'), findsOneWidget);
            expect(find.text('Discounts & Edits'), findsOneWidget);
            expect(find.text('Security Alerts'), findsOneWidget);

            if (viewport.width >= 1120) {
              expect(find.byKey(const Key('logs_ledger_list')), findsOneWidget);
              expect(find.byKey(const Key('logs_event_inspector')), findsOneWidget);
              expect(find.text('EVENT INSPECTOR'), findsOneWidget);
              expect(find.text('CHANGE DIFF'), findsOneWidget);
            } else {
              // Tapping a row on tablet/mobile opens inspector bottom sheet.
              await tester.tap(find.byKey(const Key('log_row_log-void-1')));
              await tester.pumpAndSettle();
              expect(find.text('EVENT INSPECTOR'), findsOneWidget);
              expect(find.byKey(const Key('logs_copy_event_btn')), findsOneWidget);
              Navigator.of(tester.element(find.text('EVENT INSPECTOR'))).pop();
              await tester.pumpAndSettle();
            }

            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('AuditLogsScreen Interactive Filtering & Master-Detail', () {
    testWidgets(
      'KPI cards, category pills, search, staff dropdown, and row selection update ledger & inspector',
      (tester) async {
        final logs = sampleLogs();
        await seedAndPump(
          tester,
          const AuditLogsScreen(),
          size: const Size(1440, 900),
          logs: logs,
        );

        // Tap Voids & Refunds KPI card -> filters to Voids
        await tester.tap(find.byKey(const Key('logs_kpi_voids')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-void-1')), findsOneWidget);
        expect(find.byKey(const Key('log_row_log-bill-2')), findsNothing);

        // Tap Security Alerts KPI card -> filters to Security alerts
        await tester.tap(find.byKey(const Key('logs_kpi_security')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-sec-4')), findsOneWidget);
        expect(find.byKey(const Key('log_row_log-void-1')), findsNothing);

        // Tap Billing category pill
        await tester.tap(find.byKey(const Key('logs_category_billing')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-bill-2')), findsOneWidget);
        expect(find.byKey(const Key('log_row_log-sec-4')), findsNothing);

        // Tap Menu category pill
        await tester.tap(find.byKey(const Key('logs_category_menu')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-menu-3')), findsOneWidget);
        expect(find.text('PRICE OVERRIDE'), findsOneWidget);

        // Tap All category pill, then search for INV-2040
        await tester.tap(find.byKey(const Key('logs_category_all')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('logs_search_field')),
          'INV-2040',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-bill-2')), findsOneWidget);
        expect(find.byKey(const Key('log_row_log-void-1')), findsNothing);
        expect(find.text('Settled Bill #INV-2040'), findsOneWidget);

        // Enter unmatched search -> empty state with Reset Filters
        await tester.enterText(
          find.byKey(const Key('logs_search_field')),
          'NON_EXISTENT_QUERY_999',
        );
        await tester.pumpAndSettle();
        expect(find.text('No Matching Audit Events'), findsOneWidget);
        await tester.tap(find.text('Reset Filters'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-void-1')), findsOneWidget);

        // Date dropdown filter -> Today hides 5-day-old backup log
        await tester.tap(find.byKey(const Key('logs_date_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Today').last);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-old-5')), findsNothing);
        expect(find.byKey(const Key('log_row_log-bill-2')), findsOneWidget);

        // Staff dropdown filter -> select Chloe
        await tester.tap(find.byKey(const Key('logs_user_filter')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chloe (Cashier)').last);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('log_row_log-bill-2')), findsOneWidget);
        expect(find.byKey(const Key('log_row_log-sec-4')), findsOneWidget);
        expect(find.byKey(const Key('log_row_log-void-1')), findsNothing);

        // Tap row to update inspector
        await tester.tap(find.byKey(const Key('log_row_log-sec-4')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Failed PIN login attempt'), findsWidgets);
        expect(find.textContaining('•••.•••.•••.44'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AuditLogsScreen Anti-Double-Click Protection', () {
    testWidgets(
      'Verify Integrity, Export CSV, and Copy Event Details execute exactly once under rapid double-taps',
      (tester) async {
        final logs = sampleLogs();
        var verifyCount = 0;
        var exportCount = 0;
        var copyCount = 0;

        final verifyCompleter = Completer<AuditIntegrityResult>();
        final exportCompleter = Completer<void>();
        final copyCompleter = Completer<void>();

        await seedAndPump(
          tester,
          AuditLogsScreen(
            onVerifyIntegrityOverride: (allLogs) {
              verifyCount++;
              return verifyCompleter.future;
            },
            onExportCsvOverride: (filtered) {
              exportCount++;
              return exportCompleter.future;
            },
            onCopyEventOverride: (event) {
              copyCount++;
              return copyCompleter.future;
            },
          ),
          size: const Size(1440, 900),
          logs: logs,
        );

        // Rapid double-tap Verify Integrity
        final verifyBtn = find.byKey(const Key('logs_verify_integrity_btn'));
        await tester.tap(verifyBtn);
        await tester.pump();
        await tester.tap(verifyBtn, warnIfMissed: false);
        await tester.pump();
        expect(verifyCount, 1);

        verifyCompleter.complete(AuditLogClassifier.verifyLedger(logs));
        await tester.pumpAndSettle();
        expect(find.textContaining('Hash Verified'), findsOneWidget);
        // Allow top-right success toast to auto-dismiss before tapping Export CSV.
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        // Rapid double-tap Export CSV
        final exportBtn = find.byKey(const Key('logs_export_csv_btn'));
        await tester.tap(exportBtn);
        await tester.pump();
        await tester.tap(exportBtn, warnIfMissed: false);
        await tester.pump();
        expect(exportCount, 1);

        exportCompleter.complete();
        await tester.pumpAndSettle();

        // Rapid double-tap Copy Event Details
        final copyBtn = find.byKey(const Key('logs_copy_event_btn'));
        await tester.tap(copyBtn);
        await tester.pump();
        await tester.tap(copyBtn, warnIfMissed: false);
        await tester.pump();
        expect(copyCount, 1);

        copyCompleter.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
