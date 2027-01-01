import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:plategrid_local/core/models/models.dart';
import 'package:plategrid_local/core/utils/security_utils.dart';

/// Generates a massive, realistic, randomized 1-year busy restaurant dataset
/// packaged into a single checksum-verified Dawatos JSON backup file
/// (`test_data/dawatos_1year_busy_restaurant_backup.json`) ready to load via
/// Settings -> Backups -> Restore from Backup.
///
/// Covers 365 full days ending on 2027-01-01 with:
/// - 18 Tables across 4 Zones
/// - 8 Categories & 56 Menu Dishes (Veg/Non-Veg/Egg, 0%/5%/12%/18% GST, Variants, Add-ons)
/// - 8 Staff Accounts with real hashed PINs (Admin PIN: 1234)
/// - ~5,600+ Settled & Voided Bills spanning Breakfast, Lunch, Evening & Dinner peaks
/// - ~2,600+ Table Sessions & ~2,800+ KOTs with realistic dining durations
/// - ~1,150+ Operating & Procurement Expenses across all 12 months
/// - ~600+ Cryptographically Chained Audit Logs
Future<void> main() async {
  final rng = Random(20270101);
  final startDay = DateTime(2026, 1, 2); // 365 days inclusive through 2027-01-01

  // ── 1. STAFF ACCOUNTS (real hashed PINs so every role can sign in!) ────────
  UserAccount makeStaff({
    required String id,
    required String username,
    required String displayName,
    required UserRole role,
    required String pin,
    required String password,
  }) {
    final pinSalt = SecurityUtils.generateSalt(byteLength: 12);
    final passSalt = SecurityUtils.generateSalt(byteLength: 12);
    final now = DateTime.utc(2026, 1, 1);
    return UserAccount(
      id: id,
      username: username,
      displayName: displayName,
      role: role,
      permissions: UserPermissions.defaultsForRole(role),
      pinSalt: pinSalt,
      pinHash: SecurityUtils.hashSecret(pin, pinSalt),
      passwordSalt: passSalt,
      passwordHash: SecurityUtils.hashSecret(password, passSalt),
      isActive: true,
      acceptedPrivacyVersion: LegalPolicyVersions.privacyVersion,
      acceptedPrivacyAt: now,
      acceptedTermsVersion: LegalPolicyVersions.termsVersion,
      acceptedTermsAt: now,
      createdAt: now,
      updatedAt: now,
    );
  }

  final accounts = <UserAccount>[
    makeStaff(
      id: 'f2f1b376-80db-4da3-828c-4830de49d386',
      username: 'admin',
      displayName: 'Kishan',
      role: UserRole.admin,
      pin: '1234',
      password: 'Password@123',
    ),
    makeStaff(
      id: '2b2ef36a-05d3-4355-8750-edce80af7cec',
      username: 'manager1',
      displayName: 'Manager Demo',
      role: UserRole.manager,
      pin: '2222',
      password: 'Password@123',
    ),
    makeStaff(
      id: 'a0363282-57ca-4c81-86fa-4c0b37d3de88',
      username: 'cashier1',
      displayName: 'Cashier Desk',
      role: UserRole.cashier,
      pin: '3333',
      password: 'Password@123',
    ),
    makeStaff(
      id: 'c8f4b211-94a3-4a8e-b71d-220194de8104',
      username: 'cashier2',
      displayName: 'Neha Verma',
      role: UserRole.cashier,
      pin: '3334',
      password: 'Password@123',
    ),
    makeStaff(
      id: '7630d600-c04d-43da-a664-83b6f33f75e2',
      username: 'waiter1',
      displayName: 'Waiter Demo',
      role: UserRole.waiter,
      pin: '4444',
      password: 'Password@123',
    ),
    makeStaff(
      id: '9e2170a8-6341-42f5-8c04-7d98e62b4419',
      username: 'waiter2',
      displayName: 'Priya Nair',
      role: UserRole.waiter,
      pin: '4445',
      password: 'Password@123',
    ),
    makeStaff(
      id: '4a7b51c9-2d81-4092-9f31-51be04a78223',
      username: 'waiter3',
      displayName: 'Kabir Joshi',
      role: UserRole.waiter,
      pin: '4446',
      password: 'Password@123',
    ),
    makeStaff(
      id: 'f511a88f-bd9a-44d8-90d9-2bd068a3e6b0',
      username: 'kitchen1',
      displayName: 'Kitchen Chef',
      role: UserRole.kitchen,
      pin: '5555',
      password: 'Password@123',
    ),
  ];

  final billingStaff = [accounts[0], accounts[1], accounts[2], accounts[3]];
  final waiters = [accounts[4], accounts[5], accounts[6]];

  // ── 2. CATEGORIES & 56 REALISTIC MENU DISHES ───────────────────────────────
  final categories = <MenuCategory>[
    const MenuCategory(id: 'cat-starters', name: 'Starters & Kebabs', sortOrder: 1),
    const MenuCategory(id: 'cat-tandoor', name: 'Tandoor & Breads', sortOrder: 2),
    const MenuCategory(id: 'cat-curries', name: 'Signature Curries', sortOrder: 3),
    const MenuCategory(id: 'cat-biryani', name: 'Biryanis & Rice', sortOrder: 4),
    const MenuCategory(id: 'cat-chinese', name: 'Indo-Chinese & Bowls', sortOrder: 5),
    const MenuCategory(id: 'cat-drinks', name: 'Mocktails & Beverages', sortOrder: 6),
    const MenuCategory(id: 'cat-desserts', name: 'Desserts & Kulfi', sortOrder: 7),
    const MenuCategory(id: 'cat-combos', name: 'Thalis & Family Combos', sortOrder: 8),
  ];

  // Tuple: (id, catId, name, price, gst, diet, weight, isAvailable, isBest, prepMin, hasVariants, hasAddOns)
  final dishSpecs = <(String, String, String, double, double, DietaryType, double, bool, bool, int, bool, bool)>[
    // Starters (9)
    ('m-01', 'cat-starters', 'Smoked Paneer Tikka', 340, 5, DietaryType.veg, 9.5, true, true, 14, true, true),
    ('m-02', 'cat-starters', 'Tandoori Chicken Half', 420, 5, DietaryType.nonVeg, 8.8, true, true, 18, true, true),
    ('m-03', 'cat-starters', 'Hara Bhara Kebab', 270, 5, DietaryType.veg, 5.2, true, false, 12, false, true),
    ('m-04', 'cat-starters', 'Crispy Corn Chilli Pepper', 260, 5, DietaryType.veg, 7.6, true, true, 10, false, true),
    ('m-05', 'cat-starters', 'Mutton Seekh Kebab', 490, 5, DietaryType.nonVeg, 3.6, true, false, 16, false, true),
    ('m-06', 'cat-starters', 'Dahi Ke Sholey', 290, 5, DietaryType.veg, 4.9, true, false, 12, false, false),
    ('m-07', 'cat-starters', 'Egg Pepper Fry', 240, 5, DietaryType.egg, 3.2, true, false, 10, false, false),
    ('m-08', 'cat-starters', 'Loaded Nachos Salsa', 310, 5, DietaryType.veg, 2.8, false, false, 9, false, true),
    ('m-09', 'cat-starters', 'Truffle Mushroom Galouti', 460, 5, DietaryType.veg, 1.3, true, false, 15, false, false),

    // Tandoor & Breads (8)
    ('m-10', 'cat-tandoor', 'Butter Garlic Naan', 95, 5, DietaryType.veg, 14.5, true, true, 6, false, true),
    ('m-11', 'cat-tandoor', 'Tandoori Butter Roti', 55, 5, DietaryType.veg, 13.0, true, false, 5, false, false),
    ('m-12', 'cat-tandoor', 'Lachha Paratha', 85, 5, DietaryType.veg, 8.4, true, false, 7, false, false),
    ('m-13', 'cat-tandoor', 'Cheese Chilli Kulcha', 145, 5, DietaryType.veg, 6.2, true, true, 8, false, true),
    ('m-14', 'cat-tandoor', 'Missi Roti', 70, 5, DietaryType.veg, 3.4, true, false, 6, false, false),
    ('m-15', 'cat-tandoor', 'Plain Tandoori Naan', 75, 5, DietaryType.veg, 5.1, true, false, 5, false, false),
    ('m-16', 'cat-tandoor', 'Roomali Roti', 65, 5, DietaryType.veg, 2.9, true, false, 5, false, false),
    ('m-17', 'cat-tandoor', 'Peshawari Dry Fruit Naan', 175, 5, DietaryType.veg, 0.9, true, false, 9, false, false),

    // Signature Curries (10)
    ('m-18', 'cat-curries', 'Paneer Butter Masala', 380, 5, DietaryType.veg, 11.2, true, true, 14, true, true),
    ('m-19', 'cat-curries', 'Old Delhi Butter Chicken', 460, 5, DietaryType.nonVeg, 10.6, true, true, 16, true, true),
    ('m-20', 'cat-curries', '24-Hour Dal Makhani', 330, 5, DietaryType.veg, 10.4, true, true, 12, true, true),
    ('m-21', 'cat-curries', 'Kadhai Paneer', 360, 5, DietaryType.veg, 7.1, true, false, 14, true, false),
    ('m-22', 'cat-curries', 'Rara Mutton Curry', 560, 5, DietaryType.nonVeg, 3.1, true, false, 20, true, false),
    ('m-23', 'cat-curries', 'Dal Tadka Lasooni', 260, 5, DietaryType.veg, 6.8, true, false, 10, false, true),
    ('m-24', 'cat-curries', 'Malai Kofta Shahi', 390, 5, DietaryType.veg, 4.4, true, false, 15, false, false),
    ('m-25', 'cat-curries', 'Dhaba Egg Curry', 310, 5, DietaryType.egg, 3.0, true, false, 12, false, false),
    ('m-26', 'cat-curries', 'Palak Burrata Saag', 440, 5, DietaryType.veg, 1.4, true, false, 15, false, false),
    ('m-27', 'cat-curries', 'Smoked Bhindi Do Pyaza', 280, 5, DietaryType.veg, 0.7, false, false, 12, false, false),

    // Biryanis & Rice (7)
    ('m-28', 'cat-biryani', 'Hyderabadi Chicken Dum Biryani', 440, 5, DietaryType.nonVeg, 9.8, true, true, 16, true, true),
    ('m-29', 'cat-biryani', 'Subz Handi Dum Biryani', 360, 5, DietaryType.veg, 7.9, true, true, 15, true, true),
    ('m-30', 'cat-biryani', 'Jeera Ghee Rice', 210, 5, DietaryType.veg, 6.4, true, false, 8, false, false),
    ('m-31', 'cat-biryani', 'Egg Dum Biryani', 350, 5, DietaryType.egg, 3.5, true, false, 14, false, true),
    ('m-32', 'cat-biryani', 'Awadhi Mutton Biryani', 550, 5, DietaryType.nonVeg, 2.7, true, false, 18, false, true),
    ('m-33', 'cat-biryani', 'Steamed Basmati Rice', 170, 5, DietaryType.veg, 3.9, true, false, 7, false, false),
    ('m-34', 'cat-biryani', 'Kashmiri Saffron Pulao', 320, 5, DietaryType.veg, 0.8, true, false, 12, false, false),

    // Indo-Chinese & Bowls (6)
    ('m-35', 'cat-chinese', 'Veg Hakka Noodles', 270, 5, DietaryType.veg, 7.4, true, true, 11, false, true),
    ('m-36', 'cat-chinese', 'Chilli Paneer Dry', 320, 5, DietaryType.veg, 6.8, true, true, 12, false, true),
    ('m-37', 'cat-chinese', 'Burnt Garlic Fried Rice', 260, 5, DietaryType.veg, 5.1, true, false, 10, false, false),
    ('m-38', 'cat-chinese', 'Dragon Chicken Bowl', 390, 5, DietaryType.nonVeg, 4.7, true, false, 13, false, true),
    ('m-39', 'cat-chinese', 'Manchow Soup', 190, 5, DietaryType.veg, 6.2, true, false, 8, false, false),
    ('m-40', 'cat-chinese', 'Tofu Black Bean Stir Fry', 350, 5, DietaryType.veg, 0.5, false, false, 13, false, false),

    // Mocktails & Beverages (8)
    ('m-41', 'cat-drinks', 'Fresh Lime Soda', 110, 12, DietaryType.veg, 10.5, true, true, 4, true, false),
    ('m-42', 'cat-drinks', 'Virgin Mint Mojito', 175, 12, DietaryType.veg, 8.9, true, true, 5, false, false),
    ('m-43', 'cat-drinks', 'Belgian Cold Coffee', 210, 12, DietaryType.veg, 7.6, true, true, 5, true, true),
    ('m-44', 'cat-drinks', 'Masala Chaas Pitcher', 120, 5, DietaryType.veg, 6.5, true, false, 4, false, false),
    ('m-45', 'cat-drinks', 'Mango Lassi Thick', 165, 5, DietaryType.veg, 5.2, true, false, 5, false, false),
    ('m-46', 'cat-drinks', 'Craft Ginger Peach Iced Tea', 190, 12, DietaryType.veg, 4.1, true, false, 4, false, false),
    ('m-47', 'cat-drinks', 'Artisan Cold Brew Tonic', 240, 18, DietaryType.veg, 2.2, true, false, 5, false, false),
    ('m-48', 'cat-drinks', 'Mineral Water 1L', 40, 0, DietaryType.veg, 12.0, true, false, 1, false, false),

    // Desserts & Kulfi (5)
    ('m-49', 'cat-desserts', 'Sizzling Brownie Sundae', 295, 18, DietaryType.veg, 6.3, true, true, 9, false, true),
    ('m-50', 'cat-desserts', 'Warm Gulab Jamun (2 pcs)', 155, 5, DietaryType.veg, 7.8, true, true, 5, false, true),
    ('m-51', 'cat-desserts', 'Matka Malai Kulfi', 180, 5, DietaryType.veg, 4.9, true, false, 4, false, false),
    ('m-52', 'cat-desserts', 'Saffron Rasmalai', 195, 5, DietaryType.veg, 3.8, true, false, 4, false, false),
    ('m-53', 'cat-desserts', 'Lotus Biscoff Cheesecake', 360, 18, DietaryType.veg, 1.5, false, false, 6, false, false),

    // Thalis & Family Combos (3)
    ('m-54', 'cat-combos', 'Gulmohar Royal Veg Thali', 495, 5, DietaryType.veg, 6.9, true, true, 16, false, true),
    ('m-55', 'cat-combos', 'Executive Lunch Combo', 340, 5, DietaryType.veg, 8.2, true, true, 12, false, false),
    ('m-56', 'cat-combos', 'Grand Family Feast Box (Serves 4)', 1490, 5, DietaryType.veg, 2.9, true, false, 22, false, true),
  ];

  final menuItems = <MenuItem>[];
  final dishWeights = <double>[];
  for (var i = 0; i < dishSpecs.length; i++) {
    final d = dishSpecs[i];
    dishWeights.add(d.$7);
    menuItems.add(
      MenuItem(
        id: d.$1,
        categoryId: d.$2,
        name: d.$3,
        description: 'Freshly prepared signature dish at Gulmohar Bistro.',
        price: d.$4,
        gstPercent: d.$5,
        dietaryType: d.$6,
        variants: d.$11
            ? [
                MenuVariant(name: 'Regular', price: d.$4),
                MenuVariant(name: 'Large / Full', price: (d.$4 * 1.45).roundToDouble()),
              ]
            : const [],
        addOns: d.$12
            ? const [
                MenuAddOn(name: 'Extra Cheese', price: 45),
                MenuAddOn(name: 'Extra Butter / Dip', price: 35),
                MenuAddOn(name: 'Raita / Salad Side', price: 50),
              ]
            : const [],
        isAvailable: d.$8,
        sku: 'GB-${(i + 1).toString().padLeft(3, '0')}',
        prepTimeMinutes: d.$10,
        sortOrder: i + 1,
        isBestSeller: d.$9,
      ),
    );
  }
  final totalDishWeight = dishWeights.fold<double>(0, (s, w) => s + w);

  MenuItem pickWeightedDish() {
    var roll = rng.nextDouble() * totalDishWeight;
    for (var i = 0; i < menuItems.length; i++) {
      roll -= dishWeights[i];
      if (roll <= 0) return menuItems[i];
    }
    return menuItems.first;
  }

  // ── 3. 18 TABLES ACROSS 4 ZONES (WITH REALISTIC POPULARITY WEIGHTS) ────────
  final tableSpecs = <(String, String, String, String, int, double)>[
    ('tbl-01', 'T01', 'Window Booth 1', 'Main Hall', 4, 11.0),
    ('tbl-02', 'T02', 'Center Table 2', 'Main Hall', 4, 10.2),
    ('tbl-03', 'T03', 'Center Table 3', 'Main Hall', 4, 9.6),
    ('tbl-04', 'T04', 'Family Table 4', 'Main Hall', 6, 9.4),
    ('tbl-05', 'T05', 'Duo Table 5', 'Main Hall', 2, 7.5),
    ('tbl-06', 'T06', 'Duo Table 6', 'Main Hall', 2, 6.8),
    ('tbl-07', 'T07', 'Corner Table 7', 'Main Hall', 4, 5.2),
    ('tbl-08', 'T08', 'Back Alcove 8', 'Main Hall', 4, 3.1),
    ('tbl-09', 'P01', 'Garden Table 1', 'Courtyard Patio', 4, 8.8),
    ('tbl-10', 'P02', 'Garden Table 2', 'Courtyard Patio', 4, 7.9),
    ('tbl-11', 'P03', 'Banyan Table 3', 'Courtyard Patio', 6, 7.2),
    ('tbl-12', 'P04', 'Patio Corner 4', 'Courtyard Patio', 2, 3.4),
    ('tbl-13', 'R01', 'Skyline Table 1', 'Rooftop Lounge', 4, 8.1),
    ('tbl-14', 'R02', 'Skyline Table 2', 'Rooftop Lounge', 4, 7.4),
    ('tbl-15', 'R03', 'Lounge Sofa 3', 'Rooftop Lounge', 6, 6.5),
    ('tbl-16', 'R04', 'Bar Edge 4', 'Rooftop Lounge', 2, 2.7),
    ('tbl-17', 'V01', 'Maharaja Private 1', 'Private VIP', 8, 5.4),
    ('tbl-18', 'V02', 'Executive Private 2', 'Private VIP', 8, 2.5),
  ];

  final tables = <TableModel>[
    for (final t in tableSpecs)
      TableModel(
        id: t.$1,
        code: t.$2,
        name: t.$3,
        zone: t.$4,
        capacity: t.$5,
        status: TableStatus.free,
        qrHeadline: 'Scan to Order · ${t.$2}',
        qrUrl:
            'https://dawatos-menu.netlify.app/?r=gulmohar-bistro&t=${t.$2}&v=1',
        qrSig: SecurityUtils.sha256Hex('gulmohar-bistro:${t.$2}:1')
            .substring(0, 32),
        updatedAt: DateTime.utc(2027, 1, 1),
      ),
  ];
  final totalTableWeight = tableSpecs.fold<double>(0, (s, t) => s + t.$6);

  TableModel pickWeightedTable() {
    var roll = rng.nextDouble() * totalTableWeight;
    for (var i = 0; i < tables.length; i++) {
      roll -= tableSpecs[i].$6;
      if (roll <= 0) return tables[i];
    }
    return tables.first;
  }

  // ── 4. GENERATE 365 DAYS OF BILLS, SESSIONS, KOTS, EXPENSES & AUDIT LOGS ──
  final bills = <BillModel>[];
  final sessions = <TableSession>[];
  final kots = <KotOrder>[];
  final expenses = <ExpenseItem>[];
  final logs = <AuditLog>[];

  const customerNames = [
    'Aarav Sharma',
    'Diya Patel',
    'Vivaan Mehta',
    'Ananya Iyer',
    'Reyansh Kapoor',
    'Ishaan Verma',
    'Saanvi Kulkarni',
    'Aditya Nair',
    'Myra Deshmukh',
    'Kabir Malhotra',
    'Riya Choudhary',
    'Siddharth Joshi',
    '',
    '',
    '',
  ];
  const voidReasons = [
    'Guest changed payment mode / re-billed',
    'Duplicate KOT entry by trainee',
    'Kitchen out of key ingredient',
    'Wrong table selected on counter',
  ];
  const prepNotes = [
    'Less spicy',
    'Extra crispy',
    'Jain (no onion/garlic)',
    'Serve hot together',
    'Extra butter',
  ];

  int billSeq = 1;
  int kotSeq = 1;
  int sessionSeq = 1;
  int expenseSeq = 1;
  int logSeq = 1;
  String? prevLogHash;

  void appendChainedLog({
    required DateTime timestamp,
    required AuditCategory category,
    AuditSeverity severity = AuditSeverity.info,
    required String action,
    required String message,
    required UserAccount actor,
  }) {
    final id = 'log-${logSeq.toString().padLeft(5, '0')}';
    logSeq++;
    final payload = '$id|${timestamp.toIso8601String()}|${category.wireValue}|$action|$message|${prevLogHash ?? "GENESIS"}';
    final hash = SecurityUtils.sha256Hex(payload);
    logs.add(
      AuditLog(
        id: id,
        timestamp: timestamp,
        category: category,
        severity: severity,
        action: action,
        message: message,
        userId: actor.id,
        userName: actor.displayName,
        userRole: actor.role.wireValue,
        deviceId: 'dawatos-counter-pc',
        prevHash: prevLogHash,
        entryHash: hash,
      ),
    );
    prevLogHash = hash;
  }

  // Monthly seasonality multipliers (Oct-Dec festive season, May summer boost, Feb calmer)
  const monthMult = <int, double>{
    1: 1.05,
    2: 0.92,
    3: 1.00,
    4: 0.98,
    5: 1.08,
    6: 0.95,
    7: 0.94,
    8: 1.04,
    9: 1.02,
    10: 1.24,
    11: 1.28,
    12: 1.32,
  };

  // Hour probability weights from 8 AM to 11 PM (strong Lunch 12-3PM & Dinner 7-10PM peaks)
  const hourWeights = <int, double>{
    8: 1.2,
    9: 2.0,
    10: 2.4,
    11: 3.5,
    12: 8.5,
    13: 12.0,
    14: 10.5,
    15: 4.5,
    16: 3.2,
    17: 4.2,
    18: 6.5,
    19: 12.5,
    20: 16.5,
    21: 15.5,
    22: 8.5,
    23: 3.0,
  };
  final totalHourWeight = hourWeights.values.fold<double>(0, (s, w) => s + w);

  int pickOrderHour() {
    var r = rng.nextDouble() * totalHourWeight;
    for (final e in hourWeights.entries) {
      r -= e.value;
      if (r <= 0) return e.key;
    }
    return 20;
  }

  double roundMoney(double v) => (v * 100).roundToDouble() / 100;

  for (var dayIdx = 0; dayIdx < 365; dayIdx++) {
    final day = DateTime(startDay.year, startDay.month, startDay.day + dayIdx);
    final isWeekend = day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;
    final isFriday = day.weekday == DateTime.friday;
    final mFactor = monthMult[day.month] ?? 1.0;

    // 10-16 bills on quiet weekdays, 16-24 on Fri/Sat/Sun & holidays (~5,200 bills/year)
    final baseOrders = isWeekend ? 18.5 : (isFriday ? 15.5 : 11.5);
    final dailyOrders = max(
      7,
      (baseOrders * mFactor + rng.nextInt(5) - 2).round(),
    );

    // Record detailed KOTs/Sessions for the last 180 days + sampled historical turns
    // so turn-time analytics, KDS history, and JSON size (~12 MB) are all optimal!
    final recordSessionAndKot = dayIdx >= 185 || (dayIdx % 2 == 0);

    for (var o = 0; o < dailyOrders; o++) {
      final hour = pickOrderHour();
      final minute = rng.nextInt(60);
      final orderTime = DateTime(day.year, day.month, day.day, hour, minute).toUtc();

      // Order Type split: 66% Dine-In, 22% Takeaway, 12% Direct Counter
      final chRoll = rng.nextDouble();
      final orderType = chRoll < 0.66
          ? OrderType.table
          : (chRoll < 0.88 ? OrderType.takeaway : OrderType.directCounter);
      final table = orderType == OrderType.table ? pickWeightedTable() : null;
      final isVipTable = table != null && table.zone == 'Private VIP';

      // Build 2 to 5 distinct line items (VIP tables 4 to 7)
      final itemCount = isVipTable ? (4 + rng.nextInt(4)) : (2 + rng.nextInt(4));
      final pickedIds = <String>{};
      final lineItems = <OrderLineItem>[];
      double subtotal = 0;

      for (var k = 0; k < itemCount; k++) {
        var dish = pickWeightedDish();
        var guard = 0;
        while (pickedIds.contains(dish.id) && guard < 8) {
          dish = pickWeightedDish();
          guard++;
        }
        pickedIds.add(dish.id);

        final qty = (dish.categoryId == 'cat-tandoor' || dish.categoryId == 'cat-drinks')
            ? (1 + rng.nextInt(3))
            : (1 + (rng.nextDouble() < 0.25 ? 1 : 0));

        String? variantName;
        var unitPrice = dish.price;
        if (dish.variants.isNotEmpty && rng.nextDouble() < 0.32) {
          final v = dish.variants[rng.nextInt(dish.variants.length)];
          variantName = v.name;
          unitPrice = v.price;
        }

        final addOns = <OrderAddOn>[];
        if (dish.addOns.isNotEmpty && rng.nextDouble() < 0.24) {
          final a = dish.addOns[rng.nextInt(dish.addOns.length)];
          addOns.add(OrderAddOn(name: a.name, price: a.price));
        }

        final note = rng.nextDouble() < 0.10
            ? prepNotes[rng.nextInt(prepNotes.length)]
            : '';

        final line = OrderLineItem(
          menuItemId: dish.id,
          name: dish.name,
          variantName: variantName,
          addOns: addOns,
          qty: qty,
          unitPrice: unitPrice,
          gstPercent: dish.gstPercent,
          notes: note,
          isDone: true,
          isServed: true,
          dietaryType: dish.dietaryType,
        );
        subtotal += line.lineSubtotal;
        lineItems.add(line);
      }

      subtotal = roundMoney(subtotal);

      // Discounts on ~15% of bills
      var discountType = DiscountType.none;
      double discountValue = 0;
      double discountAmount = 0;
      final discRoll = rng.nextDouble();
      if (discRoll < 0.10) {
        discountType = DiscountType.percent;
        discountValue = rng.nextBool() ? 5.0 : 10.0;
        discountAmount = roundMoney(subtotal * discountValue / 100);
      } else if (discRoll < 0.15 && subtotal > 600) {
        discountType = DiscountType.flatInr;
        discountValue = rng.nextBool() ? 50.0 : 100.0;
        discountAmount = discountValue;
      }

      // 96% GST Taxable, 4% Non-GST Exempt
      final gstEnabled = rng.nextDouble() >= 0.04;
      double totalTax = 0;
      if (gstEnabled) {
        final discRatio = subtotal > 0 ? (discountAmount / subtotal) : 0.0;
        for (final li in lineItems) {
          final taxable = li.lineSubtotal * (1.0 - discRatio);
          totalTax += taxable * (li.gstPercent / 100.0);
        }
        totalTax = roundMoney(totalTax);
      }
      final cgst = roundMoney(totalTax / 2);
      final sgst = roundMoney(totalTax - cgst);
      final grandTotal = roundMoney(subtotal - discountAmount + totalTax);

      // Payment mode: 53% UPI, 27% Cash, 14% Card, 6% Split
      final payRoll = rng.nextDouble();
      late PaymentMode payMode;
      var paymentBreakdown = const <String, double>{};
      double cashReceived = 0;
      double changeDue = 0;
      if (payRoll < 0.53) {
        payMode = PaymentMode.upi;
      } else if (payRoll < 0.80) {
        payMode = PaymentMode.cash;
        cashReceived = ((grandTotal / 100).ceil() * 100).toDouble();
        changeDue = roundMoney(cashReceived - grandTotal);
      } else if (payRoll < 0.94) {
        payMode = PaymentMode.card;
      } else {
        payMode = PaymentMode.split;
        final cashPart = roundMoney(grandTotal * 0.4);
        final upiPart = roundMoney(grandTotal - cashPart);
        paymentBreakdown = {'cash': cashPart, 'upi': upiPart};
      }

      final staff = billingStaff[rng.nextInt(billingStaff.length)];
      final waiter = waiters[rng.nextInt(waiters.length)];
      final isVoided = rng.nextDouble() < 0.021;
      final voidReason =
          isVoided ? voidReasons[rng.nextInt(voidReasons.length)] : '';

      final billId = 'bill-${billSeq.toString().padLeft(5, '0')}';
      final billNo =
          'INV-${day.year.toString().substring(2)}${day.month.toString().padLeft(2, '0')}-${billSeq.toString().padLeft(4, '0')}';
      billSeq++;

      String? sessionId;
      if (table != null && recordSessionAndKot) {
        sessionId = 'sess-${sessionSeq.toString().padLeft(5, '0')}';
        sessionSeq++;
        final turnMins = isVipTable
            ? (55 + rng.nextInt(45))
            : (28 + rng.nextInt(42));
        final openedAt = orderTime.subtract(Duration(minutes: turnMins));
        final kotId = 'kot-${kotSeq.toString().padLeft(5, '0')}';
        final kotNum = 'KOT-${kotSeq.toString().padLeft(4, '0')}';
        kotSeq++;

        sessions.add(
          TableSession(
            sessionId: sessionId,
            tableId: table.id,
            tableCode: table.code,
            status: SessionStatus.closed,
            token: 'tk$sessionSeq',
            pinRotatedAt: openedAt,
            kotIds: [kotId],
            verifiedByWaiterId: waiter.id,
            verifiedByWaiterName: waiter.displayName,
            createdAt: openedAt,
            verifiedAt: openedAt.add(const Duration(minutes: 2)),
            closedAt: orderTime,
            guestCount: max(1, min(table.capacity, 1 + rng.nextInt(table.capacity))),
          ),
        );

        kots.add(
          KotOrder(
            id: kotId,
            kotNumber: kotNum,
            sessionId: sessionId,
            tableId: table.id,
            tableCode: table.code,
            source: rng.nextDouble() < 0.35 ? KotSource.customerSelfOrder : KotSource.table,
            status: isVoided ? KotStatus.voided : KotStatus.served,
            items: lineItems,
            createdByUserId: waiter.id,
            createdByName: waiter.displayName,
            createdAt: openedAt.add(const Duration(minutes: 3)),
            updatedAt: orderTime,
            preparedAt: openedAt.add(const Duration(minutes: 6)),
            readyAt: openedAt.add(const Duration(minutes: 18)),
            servedAt: openedAt.add(const Duration(minutes: 20)),
            idempotencyKey: 'idem-$kotId',
          ),
        );
      }

      final custName = customerNames[rng.nextInt(customerNames.length)];
      bills.add(
        BillModel(
          id: billId,
          billNumber: billNo,
          orderType: orderType,
          sessionId: sessionId,
          tableId: table?.id,
          tableCode: table?.code,
          items: lineItems,
          subtotal: subtotal,
          gstEnabled: gstEnabled,
          cgstAmount: cgst,
          sgstAmount: sgst,
          totalTax: totalTax,
          discountType: discountType,
          discountValue: discountValue,
          discountAmount: discountAmount,
          grandTotal: grandTotal,
          paymentMode: payMode,
          paymentBreakdown: paymentBreakdown,
          cashReceived: cashReceived,
          changeDue: changeDue,
          createdByUserId: staff.id,
          createdByName: staff.displayName,
          createdAt: orderTime,
          isVoided: isVoided,
          voidReason: voidReason,
          voidedByUserId: isVoided ? accounts[0].id : null,
          voidedAt: isVoided ? orderTime.add(const Duration(minutes: 4)) : null,
          customerName: custName,
          customerPhone: custName.isNotEmpty
              ? '98${(10000000 + rng.nextInt(89999999))}'
              : '',
          idempotencyKey: 'idem-$billId',
          originMode: 'cloud',
        ),
      );

      // Log notable events (voids, high-value discounts, and periodic billing samples)
      if (isVoided) {
        appendChainedLog(
          timestamp: orderTime.add(const Duration(minutes: 4)),
          category: AuditCategory.billing,
          severity: AuditSeverity.warning,
          action: 'BILL_VOIDED',
          message: 'Voided $billNo (${grandTotal.toStringAsFixed(0)} INR): $voidReason',
          actor: accounts[0],
        );
      } else if (discountAmount >= 100) {
        appendChainedLog(
          timestamp: orderTime,
          category: AuditCategory.billing,
          severity: AuditSeverity.info,
          action: 'DISCOUNT_APPLIED',
          message: 'Applied Rs.${discountAmount.toStringAsFixed(0)} discount on $billNo',
          actor: staff,
        );
      } else if (billSeq % 25 == 0) {
        appendChainedLog(
          timestamp: orderTime,
          category: AuditCategory.billing,
          action: 'BILL_SETTLED',
          message: 'Settled $billNo (${payMode.label}) for Rs.${grandTotal.toStringAsFixed(2)}',
          actor: staff,
        );
      }
    }

    // ── DAILY / WEEKLY / MONTHLY OPERATING EXPENSES ──────────────────────────
    void addExp({
      required String title,
      required String category,
      required double amount,
      PaymentMode mode = PaymentMode.upi,
      String notes = '',
    }) {
      final dt = DateTime(day.year, day.month, day.day, 10, 30).toUtc();
      final expId = 'exp-${expenseSeq.toString().padLeft(5, '0')}';
      expenses.add(
        ExpenseItem(
          id: expId,
          title: title,
          category: category,
          amount: roundMoney(amount),
          paymentMode: mode,
          notes: notes,
          date: dt,
          createdByUserId: accounts[1].id,
          createdByName: accounts[1].displayName,
          createdAt: dt,
          idempotencyKey: 'idem-$expId',
        ),
      );
      expenseSeq++;
    }

    // 1st of every month: Fixed overheads (Rent, Staff Salaries, Utilities, Marketing)
    if (day.day == 1) {
      addExp(
        title: 'Outlet Monthly Lease Rent',
        category: 'Rent',
        amount: 72000,
        mode: PaymentMode.upi,
        notes: 'Commercial bistro premises rent',
      );
      addExp(
        title: 'Monthly Staff Payroll (8 Staff)',
        category: 'Salaries',
        amount: 118000 + (day.month >= 10 ? 8000 : 0),
        mode: PaymentMode.upi,
        notes: 'Kitchen, waiters, cashiers & manager payroll',
      );
      final acSpike = (day.month >= 4 && day.month <= 6) ? 11000.0 : 0.0;
      addExp(
        title: 'Electricity & Water Utility Bill',
        category: 'Utilities',
        amount: 24500 + acSpike + rng.nextInt(3500),
        mode: PaymentMode.upi,
      );
      addExp(
        title: 'Local Instagram & Google Ads',
        category: 'Marketing',
        amount: 6500 + (day.month >= 10 ? 4500 : 0),
        mode: PaymentMode.card,
      );
      addExp(
        title: 'Kitchen Chimney & Equipment AMC',
        category: 'Maintenance',
        amount: 4200.0 + rng.nextInt(2400),
        mode: PaymentMode.upi,
      );
    }

    // Mon / Wed / Fri: Fresh Vegetables, Paneer, Dairy & Poultry Procurement
    if (day.weekday == DateTime.monday ||
        day.weekday == DateTime.wednesday ||
        day.weekday == DateTime.friday) {
      addExp(
        title: 'Fresh Vegetables, Herbs & Produce Mandi',
        category: 'Ingredients',
        amount: (3400 + rng.nextInt(1900)) * mFactor,
        mode: PaymentMode.cash,
      );
      addExp(
        title: 'Fresh Paneer, Cream, Butter & Dairy',
        category: 'Ingredients',
        amount: (2900 + rng.nextInt(1600)) * mFactor,
        mode: PaymentMode.upi,
      );
    }

    // Tuesdays: Spices, Basmati Rice, Flour & Cooking Oil Dry Stock
    if (day.weekday == DateTime.tuesday) {
      addExp(
        title: 'Basmati Rice, Atta, Oil & Whole Spices',
        category: 'Ingredients',
        amount: (6200 + rng.nextInt(2800)) * mFactor,
        mode: PaymentMode.upi,
      );
      addExp(
        title: 'Commercial LPG Gas Cylinders',
        category: 'Utilities',
        amount: 4800.0 + rng.nextInt(1400),
        mode: PaymentMode.cash,
      );
    }

    // Thursdays: Takeaway Boxes, Kraft Bags & Cutlery Packaging
    if (day.weekday == DateTime.thursday) {
      addExp(
        title: 'Eco Takeaway Containers, Foil & Bags',
        category: 'Packaging',
        amount: (2400 + rng.nextInt(1200)) * mFactor,
        mode: PaymentMode.upi,
      );
    }

    // Saturdays: Poultry / Mutton & Specialty Cold Beverage Stock
    if (day.weekday == DateTime.saturday) {
      addExp(
        title: 'Fresh Chicken, Mutton & Eggs Supply',
        category: 'Ingredients',
        amount: (4900 + rng.nextInt(2200)) * mFactor,
        mode: PaymentMode.upi,
      );
    }

    // 15th of month: Housekeeping & Cleaning Misc
    if (day.day == 15) {
      addExp(
        title: 'Dishwash Liquid, Napkins & Sanitizers',
        category: 'Housekeeping',
        amount: 3100.0 + rng.nextInt(900),
        mode: PaymentMode.cash,
      );
      appendChainedLog(
        timestamp: DateTime(day.year, day.month, day.day, 22, 0).toUtc(),
        category: AuditCategory.backups,
        action: 'MONTHLY_AUDIT_CHECK',
        message: 'Verified mid-month ledger snapshot & cash drawer count.',
        actor: accounts[0],
      );
    }
  }

  // Sort newest-first to match Dawatos runtime convention
  bills.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  sessions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  kots.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  expenses.sort((a, b) => b.date.compareTo(a.date));
  final newestFirstLogs = logs.reversed.toList();

  // ── 5. FULL RESTAURANT CONFIG (EXACT LIVE PROFILE FORMAT + RECEIPT STUDIO) ─
  final backupSigningSecret = SecurityUtils.generateSecretKey();
  final config = RestaurantConfig(
    restaurantId: '01b75f7e-2a93-4d36-ae93-4bdb154e2e5f',
    slug: 'gulmohar-bistro',
    cloudApiBaseUrl: 'https://plategrid-api.onrender.com',
    publicOrderBaseUrl: 'https://order.plategrid.in',
    customMenuUrl: 'https://dawatos-menu.netlify.app',
    menuUrlMode: 'custom_cloudflare',
    onboardingStep: 'menu_linked',
    planTier: 'trial',
    subscriptionStatus: 'trial',
    name: 'Gulmohar Bistro',
    tagline: 'Modern Indian Dining · Crafted Fresh Daily',
    ownerName: 'Kishan',
    ownerEmail: 'owner@gulmoharbistro.in',
    address: '14 Sindhu Bhavan Road, Bodakdev, Ahmedabad 380054',
    phone: '+919825011111',
    email: 'owner@gulmoharbistro.in',
    website: 'https://dawatos-menu.netlify.app',
    city: 'Ahmedabad',
    stateCode: '24',
    gstin: '24AABCG8421K1Z5',
    fssaiNumber: '10726031001482',
    billPrefix: 'INV',
    roundOffBillTotal: true,
    gstEnabledByDefault: true,
    defaultGstPercent: 5.0,
    autoBackupIntervalMinutes: 1440,
    currencySymbol: '₹',
    terminalName: 'Dawatos Counter PC',
    enableCustomerSelfOrder: true,
    requireSignedQrUrls: true,
    requireWaiterQrApproval: true,
    highTicketVerifyThreshold: 3000.0,
    backupSigningSecret: backupSigningSecret,
    printerPaperSize: PrinterPaperSize.mm80,
    preferredPrinterName: 'Epson TM-T88 Counter',
    kitchenPrinterName: 'Epson TM-T82 Kitchen',
    barPrinterName: 'Star TSP143 Bar',
    dessertPrinterName: 'Epson TM-T82 Kitchen',
    directSilentPrint: false,
    autoRouteKotToKitchen: true,
    categoryPrinterRoutes: const {
      'cat-starters': 'kitchen',
      'cat-tandoor': 'kitchen',
      'cat-curries': 'kitchen',
      'cat-biryani': 'kitchen',
      'cat-chinese': 'kitchen',
      'cat-drinks': 'bar',
      'cat-desserts': 'dessert',
      'cat-combos': 'kitchen',
    },
    kotPrintCopies: 2,
    billPrintCopies: 2,
    printLogoOnReceipt: true,
    printGstBreakdown: true,
    printQrOnReceipt: true,
    receiptStyle: ReceiptPrintStyle.detailedGst,
    receiptFontSize: ReceiptFontSize.medium,
    receiptDividerStyle: ReceiptDividerStyle.dashed,
    receiptHeaderText: 'Modern Indian Kitchen · Est. 2021',
    receiptPromoText: 'Free Wi-Fi: Gulmohar5G · 10% off weekday lunch!',
    billFooterNote: 'Thank you for dining with us!',
    receiptQrMode: ReceiptQrMode.upiPayment,
    customReceiptQrData: 'gulmoharbistro@okicici',
    customReceiptQrLabel: 'Scan to Pay or Review',
    nextKotSeq: kotSeq,
    nextBillSeq: billSeq,
    updatedAt: DateTime.utc(2027, 1, 1, 18, 45),
  );

  // ── 6. PACKAGE INTO EXACT DAWATOS SCHEMA v1 SIGNED BACKUP BUNDLE ──────────
  final collections = <String, dynamic>{
    'config': config.toJson(),
    'accounts': accounts.map((e) => e.toJson()).toList(),
    'menu': {
      'categories': categories.map((e) => e.toJson()).toList(),
      'items': menuItems.map((e) => e.toJson()).toList(),
    },
    'tables': tables.map((e) => e.toJson()).toList(),
    'sessions': sessions.map((e) => e.toJson()).toList(),
    'kots': kots.map((e) => e.toJson()).toList(),
    'bills': bills.map((e) => e.toJson()).toList(),
    'expenses': expenses.map((e) => e.toJson()).toList(),
    'logs': newestFirstLogs.map((e) => e.toJson()).toList(),
  };

  final checksum = SecurityUtils.computeCanonicalChecksum(collections);
  final serverKeyId = SecurityUtils.keyFingerprint(backupSigningSecret);
  final integrityHmac = SecurityUtils.computeBackupHmac(
    key: backupSigningSecret,
    checksumSha256: checksum,
    schemaVersion: 1,
  );
  final counts = <String, int>{
    'accounts': accounts.length,
    'categories': categories.length,
    'menuItems': menuItems.length,
    'tables': tables.length,
    'sessions': sessions.length,
    'kots': kots.length,
    'bills': bills.length,
    'expenses': expenses.length,
    'logs': newestFirstLogs.length,
  };

  final bundle = <String, dynamic>{
    'schemaVersion': 1,
    'exportedAt': DateTime.utc(2027, 1, 1, 18, 45).toIso8601String(),
    'reason': 'manual_1year_busy_restaurant',
    'counts': counts,
    'checksumSha256': checksum,
    'hmacKind': 'server',
    'integrityHmacSha256': integrityHmac,
    'serverKeyId': serverKeyId,
    'collections': collections,
  };

  final outDir = Directory('test_data');
  if (!await outDir.exists()) {
    await outDir.create(recursive: true);
  }
  final outFile = File('test_data/dawatos_1year_busy_restaurant_backup.json');
  final encoded = jsonEncode(bundle);
  await outFile.writeAsString(encoded);

  final sizeMb = (utf8.encode(encoded).length / (1024 * 1024)).toStringAsFixed(2);
  final totalRev = bills.where((b) => !b.isVoided).fold<double>(0, (s, b) => s + b.grandTotal);
  final totalExp = expenses.fold<double>(0, (s, e) => s + e.amount);

  stdout.writeln('Generated ${outFile.path}');
  stdout.writeln('Size: $sizeMb MB (limit: 25.00 MB)');
  stdout.writeln('Checksum: $checksum');
  stdout.writeln('Counts: $counts');
  stdout.writeln(
    '1-Year Totals -> Revenue: Rs.${totalRev.toStringAsFixed(2)} | Expenses: Rs.${totalExp.toStringAsFixed(2)} | Staff Admin PIN: 1234',
  );
}
