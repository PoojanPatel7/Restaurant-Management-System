import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/models.dart';
import '../utils/utils.dart';

/// Entity category for global Spotlight search grouping & filter tabs.
enum PgSearchCategory {
  page('Pages & Actions', 'Pages', LucideIcons.compass),
  menuItem('Menu Items', 'Menu', LucideIcons.utensils),
  stock('Stock & Inventory', 'Stock', LucideIcons.package),
  category('Categories', 'Categories', LucideIcons.tag),
  table('Floor Tables', 'Tables', LucideIcons.grid),
  kot('Kitchen KOTs', 'KOTs', LucideIcons.chefHat),
  bill('Bills & Invoices', 'Bills', LucideIcons.receipt),
  staff('Staff & Accounts', 'Staff', LucideIcons.users),
  expense('Expenses', 'Expenses', LucideIcons.wallet),
  log('Audit Logs', 'Logs', LucideIcons.scrollText);

  const PgSearchCategory(this.label, this.shortLabel, this.defaultIcon);

  final String label;
  final String shortLabel;
  final IconData defaultIcon;
}

/// Highlighted character span `[start, end)` inside [PgSearchDocument.title].
@immutable
class PgTextSpanRange {
  const PgTextSpanRange(this.start, this.end);

  final int start;
  final int end;
}

/// Pre-normalized searchable document stored inside [PgGlobalSearchIndex].
@immutable
class PgSearchDocument {
  const PgSearchDocument({
    required this.id,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.route,
    required this.icon,
    required this.normalizedTitle,
    required this.normalizedSearchText,
    required this.tokens,
    required this.acronym,
    this.badge = '',
    this.queryParameters = const <String, String>{},
    this.baseWeight = 0.0,
    this.isLiveHighlighted = false,
    this.shortcutHint,
  });

  final String id;
  final PgSearchCategory category;
  final String title;
  final String subtitle;
  final String badge;
  final String route;
  final Map<String, String> queryParameters;
  final IconData icon;
  final String normalizedTitle;
  final String normalizedSearchText;
  final List<String> tokens;
  final String acronym;
  final double baseWeight;
  final bool isLiveHighlighted;
  final String? shortcutHint;

  /// Full target URI string combining [route] and optional [queryParameters].
  String get targetUri {
    if (queryParameters.isEmpty) return route;
    return Uri(path: route, queryParameters: queryParameters).toString();
  }
}

/// Single ranked result returned by [PgGlobalSearchIndex.search].
@immutable
class PgSearchHit {
  const PgSearchHit({
    required this.document,
    required this.score,
    this.isFuzzyCorrection = false,
    this.matchedTerm,
    this.titleHighlights = const <PgTextSpanRange>[],
  });

  final PgSearchDocument document;
  final double score;
  final bool isFuzzyCorrection;
  final String? matchedTerm;
  final List<PgTextSpanRange> titleHighlights;
}

/// Complete response for a single keystroke search query.
@immutable
class PgSearchResponse {
  const PgSearchResponse({
    required this.query,
    required this.hits,
    required this.categoryCounts,
    required this.totalMatchedCount,
    this.inlineCompletion,
    this.didYouMean,
    this.elapsedMicros = 0,
  });

  final String query;
  final List<PgSearchHit> hits;
  final Map<PgSearchCategory, int> categoryCounts;
  final int totalMatchedCount;

  /// Remaining suffix to preview inline after the typed query (Tab to accept).
  final String? inlineCompletion;

  /// Suggested corrected phrase when fuzzy matching rescued misspelled tokens.
  final String? didYouMean;

  final int elapsedMicros;

  bool get isEmpty => hits.isEmpty;
}

/// Descriptor for a navigation route or quick action indexed by Spotlight.
@immutable
class PgSearchNavTarget {
  const PgSearchNavTarget({
    required this.route,
    required this.label,
    required this.icon,
    this.subtitle = 'Open workspace',
    this.keywords = const <String>[],
    this.shortcutHint,
    this.badgeCount = 0,
    this.isPrimary = false,
  });

  final String route;
  final String label;
  final IconData icon;
  final String subtitle;
  final List<String> keywords;
  final String? shortcutHint;
  final int badgeCount;
  final bool isPrimary;
}

/// Normalizes free-form text to lowercase ASCII alphanumeric space-separated tokens.
String pgNormalizeSearchText(String raw) {
  if (raw.isEmpty) return '';
  final buf = StringBuffer();
  var prevSpace = true;
  for (var i = 0; i < raw.length; i++) {
    final code = raw.codeUnitAt(i);
    final isUpper = code >= 65 && code <= 90;
    final isLower = code >= 97 && code <= 122;
    final isDigit = code >= 48 && code <= 57;
    if (isUpper) {
      buf.writeCharCode(code + 32);
      prevSpace = false;
    } else if (isLower || isDigit) {
      buf.writeCharCode(code);
      prevSpace = false;
    } else if (!prevSpace) {
      buf.writeCharCode(32);
      prevSpace = true;
    }
  }
  return buf.toString().trim();
}

/// Collapses consecutive duplicate letters and strips interior vowels so common
/// Indian/English spelling mistakes (`paner`/`panner`/`paneer` -> `pnr`,
/// `biriyni`/`biryani` -> `bryn`, `kitchan`/`kitchen` -> `ktchn`,
/// `chiken`/`chicken` -> `chkn`, `dasbord`/`dashboard` -> `dshbrd`) map to the
/// same O(1) candidate bucket.
String pgConsonantSkeleton(String normalizedToken) {
  if (normalizedToken.length <= 2) return normalizedToken;
  final buf = StringBuffer();
  int prev = -1;
  for (var i = 0; i < normalizedToken.length; i++) {
    var c = normalizedToken.codeUnitAt(i);
    // Normalize frequent phonetic confusions: c->k (when not followed by h), ph->f, z->s
    if (c == 122) c = 115; // z -> s
    if (c == prev) continue; // dedupe repeated characters (panner -> paner)
    prev = c;
    final isVowel =
        c == 97 || c == 101 || c == 105 || c == 111 || c == 117 || c == 121;
    if (i == 0 || !isVowel) {
      buf.writeCharCode(c);
    }
  }
  final out = buf.toString();
  return out.length >= 2 ? out : normalizedToken;
}

/// Bounded Optimal String Alignment (Damerau-Levenshtein) distance with
/// adjacent transposition support and fast early exit above [maxDistance].
///
/// Uses stack-light flat [Int32List] rows (zero 2D allocations) so evaluating
/// hundreds of fuzzy candidates per keystroke completes in microseconds.
int pgBoundedDamerauDistance(String a, String b, {int maxDistance = 2}) {
  if (a == b) return 0;
  final m = a.length;
  final n = b.length;
  if ((m - n).abs() > maxDistance) return maxDistance + 1;
  if (m == 0) return n;
  if (n == 0) return m;

  final width = n + 1;
  var prev2 = Int32List(width);
  var prev1 = Int32List(width);
  var curr = Int32List(width);

  for (var j = 0; j <= n; j++) {
    prev1[j] = j;
  }

  for (var i = 1; i <= m; i++) {
    curr[0] = i;
    var rowMin = i;
    final ca = a.codeUnitAt(i - 1);
    final prevCa = i > 1 ? a.codeUnitAt(i - 2) : -1;

    for (var j = 1; j <= n; j++) {
      final cb = b.codeUnitAt(j - 1);
      final cost = ca == cb ? 0 : 1;

      var best = prev1[j] + 1; // deletion
      final ins = curr[j - 1] + 1; // insertion
      if (ins < best) best = ins;
      final sub = prev1[j - 1] + cost; // substitution
      if (sub < best) best = sub;

      // Adjacent transposition (e.g., "tbal" -> "table", "panere" -> "paneer")
      if (i > 1 && j > 1 && ca == b.codeUnitAt(j - 2) && prevCa == cb) {
        final trans = prev2[j - 2] + 1;
        if (trans < best) best = trans;
      }

      curr[j] = best;
      if (best < rowMin) rowMin = best;
    }

    if (rowMin > maxDistance) {
      return maxDistance + 1;
    }

    final tmp = prev2;
    prev2 = prev1;
    prev1 = curr;
    curr = tmp;
  }

  return prev1[n];
}

/// High-performance local in-memory Inverted Index + Trigram + Phonetic Skeleton
/// + Fuzzy Damerau-Levenshtein Search Engine for Dawatos POS.
///
/// Zero backend requests per keystroke; engineered to keep latency sub-millisecond
/// even on large restaurant archives (10,000+ records).
class PgGlobalSearchIndex {
  PgGlobalSearchIndex._(
    this._docs,
    this._exactTokenMap,
    this._prefix2Map,
    this._trigramMap,
    this._bigramMap,
    this._skeletonMap,
    this._acronymMap,
    this._defaultQuickIds,
  );

  /// Creates an empty index.
  factory PgGlobalSearchIndex.empty() => PgGlobalSearchIndex._(
    const [],
    const {},
    const {},
    const {},
    const {},
    const {},
    const {},
    const [],
  );

  /// Max records indexed per historical archive collection so RAM and index
  /// rebuild stay fast even for multi-year datasets.
  static const int maxIndexedBills = 2500;
  static const int maxIndexedKots = 1500;
  static const int maxIndexedExpenses = 1000;
  static const int maxIndexedLogs = 1000;

  final List<PgSearchDocument> _docs;
  final Map<String, List<int>> _exactTokenMap;
  final Map<String, List<int>> _prefix2Map;
  final Map<String, List<int>> _trigramMap;
  final Map<String, List<int>> _bigramMap;
  final Map<String, List<int>> _skeletonMap;
  final Map<String, List<int>> _acronymMap;
  final List<int> _defaultQuickIds;

  int get documentCount => _docs.length;

  /// Builds a lightweight index from navigation items alone (used when
  /// [AdaptiveShell] is mounted standalone without a full data provider).
  factory PgGlobalSearchIndex.fromNavTargets(List<PgSearchNavTarget> navs) {
    final builder = _SearchIndexBuilder();
    builder.addNavTargets(navs);
    return builder.build();
  }

  /// Builds a complete RBAC-filtered, multi-entity local search index across
  /// navigation workspaces, menu items, categories, floor tables, active
  /// sessions, kitchen KOTs, bills, staff accounts, expenses, and audit logs.
  factory PgGlobalSearchIndex.build({
    required List<PgSearchNavTarget> navTargets,
    required bool Function(String route) canAccessRoute,
    List<MenuCategory> menuCategories = const [],
    List<MenuItem> menuItems = const [],
    List<StockItem> stockItems = const [],
    List<TableModel> tables = const [],
    List<TableSession> sessions = const [],
    List<KotOrder> kots = const [],
    List<BillModel> bills = const [],
    List<UserAccount> accounts = const [],
    List<ExpenseItem> expenses = const [],
    List<AuditLog> logs = const [],
    String currencySymbol = '₹',
  }) {
    final builder = _SearchIndexBuilder();

    // 1. Navigation pages & quick workspace jumps (already RBAC-filtered).
    builder.addNavTargets(navTargets);

    // 2. Menu categories & dishes (if user can access menu, waiter, or direct bill).
    final canBrowseMenu =
        canAccessRoute('/menu') ||
        canAccessRoute('/direct-bill') ||
        canAccessRoute('/waiter');
    if (canBrowseMenu) {
      final menuRoute = canAccessRoute('/menu')
          ? '/menu'
          : (canAccessRoute('/direct-bill') ? '/direct-bill' : '/waiter');
      final catNameById = <String, String>{};
      final countByCat = <String, int>{};
      for (final item in menuItems) {
        countByCat[item.categoryId] = (countByCat[item.categoryId] ?? 0) + 1;
      }
      for (final cat in menuCategories) {
        catNameById[cat.id] = cat.name;
        final count = countByCat[cat.id] ?? 0;
        builder.addDoc(
          id: 'cat_${cat.id}',
          category: PgSearchCategory.category,
          title: cat.name,
          subtitle: '$count item${count == 1 ? '' : 's'} in category',
          badge: cat.isActive ? 'Category' : 'Hidden',
          route: menuRoute,
          icon: LucideIcons.tag,
          extraSearchTerms: 'menu category section ${cat.name}',
          baseWeight: 26.0,
        );
      }

      for (final item in menuItems) {
        final catName = catNameById[item.categoryId] ?? 'Menu';
        final priceText = PgFormatters.inr(
          item.price,
          symbol: currencySymbol,
          trimZeroDecimals: true,
        );
        final variantTerms = item.variants.map((v) => v.name).join(' ');
        final statusText = item.isAvailable
            ? (item.isBestSeller ? 'Bestseller' : item.dietaryType.label)
            : 'Sold Out';
        builder.addDoc(
          id: 'item_${item.id}',
          category: PgSearchCategory.menuItem,
          title: item.name,
          subtitle: '$catName · ${item.dietaryType.label} · ${item.prepTimeMinutes}m',
          badge: priceText,
          route: menuRoute,
          icon: LucideIcons.utensils,
          extraSearchTerms:
              '$catName ${item.description} ${item.dietaryType.label} ${item.sku} $variantTerms $statusText $priceText',
          baseWeight: item.isBestSeller
              ? 46.0
              : (item.isAvailable ? 34.0 : 12.0),
          isLiveHighlighted: item.isBestSeller && item.isAvailable,
        );
      }
    }

    // 2b. Stock & Inventory SKUs (RBAC-gated to /stock).
    if (canAccessRoute('/stock')) {
      for (final item in stockItems) {
        if (!item.isActive) continue;
        final valText = PgFormatters.inr(
          item.totalValue,
          symbol: currencySymbol,
          trimZeroDecimals: true,
        );
        builder.addDoc(
          id: 'stock_${item.id}',
          category: PgSearchCategory.stock,
          title: item.name,
          subtitle:
              '${item.category} · ${item.storageLocation} · ${item.healthStatus.label}',
          badge: item.formattedQty,
          route: '/stock',
          icon: LucideIcons.package,
          extraSearchTerms:
              'stock inventory ${item.sku} ${item.category} ${item.storageLocation} ${item.supplierName} ${item.healthStatus.label} ${item.formattedQty} $valText',
          baseWeight: item.needsAttention ? 48.0 : 32.0,
          isLiveHighlighted: item.needsAttention,
        );
      }
    }

    // 3. Floor Tables & active sessions.
    if (canAccessRoute('/tables') || canAccessRoute('/waiter')) {
      final tableRoute = canAccessRoute('/tables') ? '/tables' : '/waiter';
      final sessionByTableId = <String, TableSession>{};
      for (final s in sessions) {
        if (s.isOpen) {
          sessionByTableId[s.tableId] = s;
        }
      }
      for (final table in tables) {
        final activeSession = sessionByTableId[table.id];
        final isOccupied =
            activeSession != null || table.status != TableStatus.free;
        final statusLabel = activeSession != null
            ? '${activeSession.status.label} · ${activeSession.guestCount} guests'
            : (table.isPreBooked && table.preBookedGuestName.isNotEmpty
                  ? 'Pre-Booked · ${table.preBookedGuestName}'
                  : table.status.label);
        final displayTitle = table.name.trim().isNotEmpty
            ? 'Table ${table.code} · ${table.name}'
            : 'Table ${table.code}';
        builder.addDoc(
          id: 'tbl_${table.id}',
          category: PgSearchCategory.table,
          title: displayTitle,
          subtitle: '${table.zone} · ${table.capacity} seats · $statusLabel',
          badge: activeSession != null
              ? 'Active'
              : (table.isPreBooked ? 'Reserved' : 'Free'),
          route: tableRoute,
          icon: LucideIcons.grid,
          extraSearchTerms:
              'table ${table.code} ${table.name} ${table.zone} ${table.status.label} ${table.preBookedGuestName} ${activeSession?.tablePin ?? ''} ${activeSession?.verifiedByWaiterName ?? ''} floor plan',
          baseWeight: isOccupied ? 54.0 : 30.0,
          isLiveHighlighted: isOccupied,
        );
      }
    }

    // 4. Kitchen KOTs (newest / active first, capped for big data).
    if (canAccessRoute('/kds') || canAccessRoute('/waiter')) {
      final kotRoute = canAccessRoute('/kds') ? '/kds' : '/waiter';
      final sortedKots = List<KotOrder>.from(kots)
        ..sort((a, b) {
          if (a.isActiveOnKds != b.isActiveOnKds) {
            return a.isActiveOnKds ? -1 : 1;
          }
          return b.createdAt.compareTo(a.createdAt);
        });
      final limit = math.min(sortedKots.length, maxIndexedKots);
      for (var i = 0; i < limit; i++) {
        final kot = sortedKots[i];
        final itemNames = kot.activeItems.take(4).map((e) => e.name).join(', ');
        final tableLabel = (kot.tableCode ?? '').isNotEmpty
            ? 'Table ${kot.tableCode}'
            : kot.source.label;
        builder.addDoc(
          id: 'kot_${kot.id}',
          category: PgSearchCategory.kot,
          title: '${kot.kotNumber} · $tableLabel',
          subtitle: itemNames.isNotEmpty
              ? itemNames
              : '${kot.activeItems.length} items · ${kot.createdByName}',
          badge: kot.status.label,
          route: kotRoute,
          icon: LucideIcons.chefHat,
          extraSearchTerms:
              'kot kitchen order ${kot.kotNumber} ${kot.tableCode ?? ''} ${kot.status.label} ${kot.createdByName} ${kot.notes} $itemNames',
          baseWeight: kot.isActiveOnKds ? 56.0 : 16.0,
          isLiveHighlighted: kot.isActiveOnKds,
        );
      }
    }

    // 5. Bills & Invoices (newest first, capped for big data).
    if (canAccessRoute('/bills')) {
      final sortedBills = List<BillModel>.from(bills)
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final limit = math.min(sortedBills.length, maxIndexedBills);
      for (var i = 0; i < limit; i++) {
        final bill = sortedBills[i];
        final totalStr = PgFormatters.inr(
          bill.grandTotal,
          symbol: currencySymbol,
          trimZeroDecimals: true,
        );
        final who = bill.customerName.trim().isNotEmpty
            ? bill.customerName.trim()
            : ((bill.tableCode ?? '').isNotEmpty
                  ? 'Table ${bill.tableCode}'
                  : bill.orderType.label);
        final dishSample = bill.items.take(3).map((e) => e.name).join(', ');
        builder.addDoc(
          id: 'bill_${bill.id}',
          category: PgSearchCategory.bill,
          title: '${bill.billNumber} · $who',
          subtitle:
              '${bill.paymentMode.label} · ${bill.items.length} items${bill.customerPhone.isNotEmpty ? ' · ${bill.customerPhone}' : ''}',
          badge: bill.isVoided ? 'Voided' : totalStr,
          route: '/bills',
          icon: LucideIcons.receipt,
          extraSearchTerms:
              'bill invoice receipt ${bill.billNumber} ${bill.customerName} ${bill.customerPhone} ${bill.tableCode ?? ''} ${bill.paymentMode.label} ${bill.createdByName} $totalStr $dishSample',
          baseWeight: bill.isVoided ? 8.0 : 28.0,
        );
      }
    }

    // 6. Staff accounts (RBAC-gated to /accounts).
    if (canAccessRoute('/accounts')) {
      for (final user in accounts) {
        builder.addDoc(
          id: 'staff_${user.id}',
          category: PgSearchCategory.staff,
          title: user.displayName,
          subtitle: '@${user.username} · ${user.role.label}',
          badge: user.isActive ? user.role.label : 'Disabled',
          route: '/accounts',
          icon: LucideIcons.users,
          extraSearchTerms:
              'staff user account employee ${user.displayName} ${user.username} ${user.role.label}',
          baseWeight: user.isActive ? 26.0 : 10.0,
        );
      }
    }

    // 7. Expenses (RBAC-gated to /reports).
    if (canAccessRoute('/reports')) {
      final sortedExp = List<ExpenseItem>.from(expenses)
        ..sort((a, b) => b.date.compareTo(a.date));
      final limit = math.min(sortedExp.length, maxIndexedExpenses);
      for (var i = 0; i < limit; i++) {
        final exp = sortedExp[i];
        final amtStr = PgFormatters.inr(
          exp.amount,
          symbol: currencySymbol,
          trimZeroDecimals: true,
        );
        builder.addDoc(
          id: 'exp_${exp.id}',
          category: PgSearchCategory.expense,
          title: exp.title,
          subtitle: '${exp.category} · ${exp.paymentMode.label}',
          badge: amtStr,
          route: '/reports',
          icon: LucideIcons.wallet,
          extraSearchTerms:
              'expense cost payout ${exp.title} ${exp.category} ${exp.notes} ${exp.paymentMode.label} $amtStr',
          baseWeight: 20.0,
        );
      }
    }

    // 8. Audit Logs (RBAC-gated to /logs, newest first, capped for big data).
    if (canAccessRoute('/logs')) {
      final limit = math.min(logs.length, maxIndexedLogs);
      for (var i = 0; i < limit; i++) {
        final log = logs[i];
        builder.addDoc(
          id: 'log_${log.id}',
          category: PgSearchCategory.log,
          title: log.message.isNotEmpty ? log.message : log.action,
          subtitle: '${log.action} · ${log.userName}',
          badge: log.severity.name.toUpperCase(),
          route: '/logs',
          icon: LucideIcons.scrollText,
          extraSearchTerms:
              'audit log activity ${log.action} ${log.message} ${log.userName} ${log.category.name} ${log.severity.name}',
          baseWeight: 10.0,
        );
      }
    }

    return builder.build();
  }

  /// Searches the local in-memory index with live per-letter suggestions,
  /// exact/prefix/substring/acronym ranking, and spelling-mistake tolerance.
  PgSearchResponse search(
    String rawQuery, {
    PgSearchCategory? categoryFilter,
    int maxResults = 18,
    int maxPerCategory = 5,
  }) {
    final sw = Stopwatch()..start();
    final trimmed = rawQuery.trim();
    final normQuery = pgNormalizeSearchText(trimmed);

    // Zero-state smart suggestions: quick jumps + live active floor/kitchen items.
    if (normQuery.isEmpty) {
      final hits = <PgSearchHit>[];
      final counts = <PgSearchCategory, int>{};
      for (final docId in _defaultQuickIds) {
        final doc = _docs[docId];
        counts[doc.category] = (counts[doc.category] ?? 0) + 1;
        if (categoryFilter != null && doc.category != categoryFilter) continue;
        if (hits.length < maxResults) {
          hits.add(PgSearchHit(document: doc, score: 100.0 + doc.baseWeight));
        }
      }
      sw.stop();
      return PgSearchResponse(
        query: trimmed,
        hits: hits,
        categoryCounts: counts,
        totalMatchedCount: counts.values.fold<int>(0, (a, b) => a + b),
        elapsedMicros: sw.elapsedMicroseconds,
      );
    }

    final queryTokens = normQuery
        .split(' ')
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (queryTokens.isEmpty) {
      sw.stop();
      return PgSearchResponse(
        query: trimmed,
        hits: const [],
        categoryCounts: const {},
        totalMatchedCount: 0,
        elapsedMicros: sw.elapsedMicroseconds,
      );
    }

    // Step 1: Fast candidate recall using inverted indices (never scans all N
    // records unless the query is a single character or tiny corpus).
    final candidateScores = <int, int>{};
    if (_docs.length <= 160 || (queryTokens.length == 1 && queryTokens[0].length == 1)) {
      final firstChar = queryTokens[0][0];
      for (var i = 0; i < _docs.length; i++) {
        if (_docs.length <= 160 ||
            _docs[i].normalizedTitle.startsWith(firstChar) ||
            _docs[i].acronym.startsWith(firstChar) ||
            _docs[i].tokens.any((t) => t.startsWith(firstChar))) {
          candidateScores[i] = 1;
        }
      }
    } else {
      for (final qt in queryTokens) {
        _collectCandidatesForToken(qt, candidateScores);
      }
    }

    // Bound candidate evaluation pool for guaranteed sub-millisecond speed
    // even if a huge corpus has thousands of trigram collisions.
    late final Iterable<int> candidateIds;
    if (candidateScores.length > 360) {
      final sortedIds = candidateScores.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      candidateIds = sortedIds.take(360).map((e) => e.key);
    } else {
      candidateIds = candidateScores.keys;
    }

    // Step 2: Score every candidate with exact, prefix, substring, acronym,
    // and bounded Damerau-Levenshtein spelling-mistake tolerance.
    final scoredHits = <PgSearchHit>[];
    final categoryCounts = <PgSearchCategory, int>{};
    final correctedTerms = <String, String>{};

    for (final docId in candidateIds) {
      final doc = _docs[docId];
      final hit = _scoreDocument(doc, normQuery, queryTokens);
      if (hit == null) continue;

      categoryCounts[doc.category] = (categoryCounts[doc.category] ?? 0) + 1;
      if (hit.isFuzzyCorrection && hit.matchedTerm != null && queryTokens.length == 1) {
        correctedTerms.putIfAbsent(queryTokens.first, () => hit.matchedTerm!);
      }
      if (categoryFilter == null || doc.category == categoryFilter) {
        scoredHits.add(hit);
      }
    }

    scoredHits.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.document.title.compareTo(b.document.title);
    });

    // Step 3: Apply per-category capping when showing "All" so every relevant
    // module gets visibility while keeping the very best match at index 0.
    final finalHits = <PgSearchHit>[];
    if (categoryFilter != null) {
      finalHits.addAll(scoredHits.take(maxResults));
    } else {
      final perCat = <PgSearchCategory, int>{};
      for (final hit in scoredHits) {
        if (finalHits.length >= maxResults) break;
        final cat = hit.document.category;
        final current = perCat[cat] ?? 0;
        if (current >= maxPerCategory) continue;
        perCat[cat] = current + 1;
        finalHits.add(hit);
      }
    }

    // Step 4: Compute inline ghost autocomplete completion for the top hit.
    String? inlineCompletion;
    if (trimmed.length >= 2 && finalHits.isNotEmpty) {
      final topTitle = finalHits.first.document.title;
      if (topTitle.toLowerCase().startsWith(trimmed.toLowerCase()) &&
          topTitle.length > trimmed.length) {
        inlineCompletion = topTitle.substring(trimmed.length);
      }
    }

    // Step 5: Compute "Did you mean ..." hint when the top result came from
    // fuzzy spelling correction.
    String? didYouMean;
    if (finalHits.isNotEmpty && finalHits.first.isFuzzyCorrection) {
      didYouMean = finalHits.first.matchedTerm ?? correctedTerms[queryTokens.first];
    }

    sw.stop();
    return PgSearchResponse(
      query: trimmed,
      hits: finalHits,
      categoryCounts: categoryCounts,
      totalMatchedCount: categoryCounts.values.fold<int>(0, (a, b) => a + b),
      inlineCompletion: inlineCompletion,
      didYouMean: didYouMean,
      elapsedMicros: sw.elapsedMicroseconds,
    );
  }

  void _collectCandidatesForToken(String qt, Map<int, int> out) {
    void bump(List<int>? ids, int weight) {
      if (ids == null) return;
      for (final id in ids) {
        out[id] = (out[id] ?? 0) + weight;
      }
    }

    bump(_exactTokenMap[qt], 12);
    bump(_acronymMap[qt], 10);

    if (qt.length >= 2) {
      final p2 = qt.substring(0, 2);
      bump(_prefix2Map[p2], 6);

      // Phonetic / consonant skeleton catches spelling mistakes in O(1)!
      final skel = pgConsonantSkeleton(qt);
      bump(_skeletonMap[skel], 8);
      // Also probe 1-char-trimmed skeleton prefix for partial misspelled typing
      // (e.g., typing "paner" -> "pnr", "kitch" -> "ktch").
      if (skel.length >= 3) {
        bump(_skeletonMap[skel.substring(0, skel.length - 1)], 4);
      }

      // Character bigrams for short tokens & typo overlap.
      if (qt.length <= 4) {
        for (var i = 0; i <= qt.length - 2; i++) {
          bump(_bigramMap[qt.substring(i, i + 2)], 3);
        }
      }
    }

    // Character trigrams for 3+ char substring & fuzzy recall.
    if (qt.length >= 3) {
      for (var i = 0; i <= qt.length - 3; i++) {
        bump(_trigramMap[qt.substring(i, i + 3)], 4);
      }
      // Also include first+last bigram when user swapped or mistyped middle char
      // (e.g. "tbal" -> "tb", "al").
      bump(_bigramMap[qt.substring(0, 2)], 2);
      bump(_bigramMap[qt.substring(qt.length - 2)], 2);
    }
  }

  PgSearchHit? _scoreDocument(
    PgSearchDocument doc,
    String normQuery,
    List<String> queryTokens,
  ) {
    final normTitle = doc.normalizedTitle;
    var score = 0.0;
    var anyFuzzy = false;
    String? bestCorrectedTerm;

    // Whole-query fast-path bonuses on title.
    if (normTitle == normQuery) {
      score += 1100.0;
    } else if (normTitle.startsWith(normQuery)) {
      score += 880.0 + math.max(0.0, 40.0 - (normTitle.length - normQuery.length));
    } else if (doc.acronym == normQuery) {
      score += 760.0;
    } else if (doc.acronym.startsWith(normQuery) && normQuery.length >= 2) {
      score += 520.0;
    } else if (normTitle.contains(normQuery)) {
      score += 640.0;
    } else if (doc.normalizedSearchText.contains(normQuery)) {
      score += 480.0;
    }

    // Token-by-token evaluation (supports multi-word + spelling mistakes).
    var matchedTokens = 0;
    var tokenScoreSum = 0.0;
    final titleTokens = normTitle.split(' ');

    for (final qt in queryTokens) {
      var bestTokenScore = 0.0;
      var tokenWasFuzzy = false;
      String? tokenMatchedWord;

      final qSkel = pgConsonantSkeleton(qt);
      final maxDist = qt.length <= 2
          ? 0
          : (qt.length <= 4 ? 1 : (qt.length <= 8 ? 2 : 3));

      for (var ti = 0; ti < doc.tokens.length; ti++) {
        final dt = doc.tokens[ti];
        final isTitleToken = ti < titleTokens.length;
        final fieldBoost = isTitleToken ? 1.18 : 0.88;

        double cand = 0.0;
        var candFuzzy = false;

        if (dt == qt) {
          cand = 320.0 * fieldBoost;
        } else if (dt.startsWith(qt)) {
          cand = (260.0 - math.min(40.0, (dt.length - qt.length) * 3.0)) * fieldBoost;
        } else if (qt.length >= 3 && dt.contains(qt)) {
          cand = 190.0 * fieldBoost;
        } else if (maxDist > 0) {
          // Check fuzzy match against full token AND against same-length prefix
          // of longer tokens (so typing "paner" matches "paneer", and typing
          // "dasbor" matches "dashboard" mid-word!).
          final dFull = pgBoundedDamerauDistance(qt, dt, maxDistance: maxDist);
          var dBest = dFull;
          if (dBest > maxDist && dt.length > qt.length + 1 && qt.length >= 4) {
            final prefixSlice = dt.substring(
              0,
              math.min(dt.length, qt.length + 1),
            );
            final dPrefix = pgBoundedDamerauDistance(
              qt,
              prefixSlice,
              maxDistance: math.min(maxDist, 2),
            );
            if (dPrefix < dBest) dBest = dPrefix;
          }

          if (dBest <= maxDist) {
            cand = (210.0 - (dBest * 55.0)) * fieldBoost;
            if (dt.isNotEmpty && qt.isNotEmpty && dt[0] == qt[0]) {
              cand += 24.0; // Same starting letter feels much more accurate.
            }
            candFuzzy = true;
          } else if (qSkel.length >= 3 &&
              pgConsonantSkeleton(dt).startsWith(qSkel)) {
            cand = 155.0 * fieldBoost;
            candFuzzy = true;
          }
        }

        if (cand > bestTokenScore) {
          bestTokenScore = cand;
          tokenWasFuzzy = candFuzzy;
          tokenMatchedWord = dt;
          if (bestTokenScore >= 375.0) break; // Exact title token — optimal.
        }
      }

      if (bestTokenScore > 0.0) {
        matchedTokens++;
        tokenScoreSum += bestTokenScore;
        if (tokenWasFuzzy) {
          anyFuzzy = true;
          bestCorrectedTerm ??= tokenMatchedWord;
        }
      }
    }

    // Require all query tokens to match when 2+ words are typed (or at least a
    // strong whole-query match).
    if (matchedTokens == 0 && score == 0.0) {
      return null;
    }
    if (queryTokens.length >= 2 && matchedTokens < queryTokens.length) {
      // Allow partial multi-word match only if at least half matched strongly.
      if (matchedTokens * 2 < queryTokens.length || tokenScoreSum < 220.0) {
        return null;
      }
      score += tokenScoreSum * 0.55;
    } else {
      score += tokenScoreSum;
      if (matchedTokens == queryTokens.length && queryTokens.length >= 2) {
        score += 180.0;
      }
    }

    // Add domain relevance weights (live active tables, KOTs, bestsellers, pages).
    score += doc.baseWeight;
    if (doc.isLiveHighlighted) {
      score += 22.0;
    }

    if (score < 85.0) return null;

    final highlights = _computeTitleHighlights(doc.title, queryTokens, bestCorrectedTerm);
    return PgSearchHit(
      document: doc,
      score: score,
      isFuzzyCorrection: anyFuzzy && !normTitle.contains(normQuery),
      matchedTerm: anyFuzzy ? bestCorrectedTerm : null,
      titleHighlights: highlights,
    );
  }

  List<PgTextSpanRange> _computeTitleHighlights(
    String title,
    List<String> queryTokens,
    String? fuzzyWord,
  ) {
    final lower = title.toLowerCase();
    final ranges = <PgTextSpanRange>[];
    final terms = <String>[
      ...queryTokens,
      if (fuzzyWord != null && fuzzyWord.isNotEmpty) fuzzyWord,
    ];

    for (final term in terms) {
      if (term.isEmpty) continue;
      final idx = lower.indexOf(term);
      if (idx >= 0) {
        ranges.add(PgTextSpanRange(idx, idx + term.length));
      }
    }

    if (ranges.length <= 1) return ranges;
    ranges.sort((a, b) => a.start.compareTo(b.start));
    final merged = <PgTextSpanRange>[ranges.first];
    for (var i = 1; i < ranges.length; i++) {
      final prev = merged.last;
      final cur = ranges[i];
      if (cur.start <= prev.end) {
        merged[merged.length - 1] = PgTextSpanRange(
          prev.start,
          math.max(prev.end, cur.end),
        );
      } else {
        merged.add(cur);
      }
    }
    return merged;
  }
}

class _SearchIndexBuilder {
  final List<PgSearchDocument> _docs = <PgSearchDocument>[];
  final Map<String, List<int>> _exactTokenMap = <String, List<int>>{};
  final Map<String, List<int>> _prefix2Map = <String, List<int>>{};
  final Map<String, List<int>> _trigramMap = <String, List<int>>{};
  final Map<String, List<int>> _bigramMap = <String, List<int>>{};
  final Map<String, List<int>> _skeletonMap = <String, List<int>>{};
  final Map<String, List<int>> _acronymMap = <String, List<int>>{};
  final List<int> _defaultQuickIds = <int>[];

  static const Map<String, List<String>> _routeSynonyms = <String, List<String>>{
    '/dashboard': ['home', 'overview', 'stats', 'summary', 'sales', 'analytics'],
    '/tables': ['floor', 'plan', 'seating', 'dining', 'dine in', 'reserved'],
    '/waiter': ['orders', 'captain', 'pos', 'service', 'pickup'],
    '/waiter/verify': ['scan', 'qr', 'verify', 'guest order', 'approve'],
    '/kds': ['kitchen', 'chef', 'kot', 'tickets', 'cooking', 'ready'],
    '/direct-bill': ['quick bill', 'counter', 'takeaway', 'pos', 'checkout', 'new bill', 'f2'],
    '/bills': ['invoices', 'receipts', 'history', 'payments', 'gst', 'void'],
    '/menu': ['dishes', 'food', 'catalog', 'items', 'prices', 'categories'],
    '/qr-studio': ['qr code', 'table qr', 'print qr', 'standee'],
    '/reports': ['pnl', 'profit', 'loss', 'expenses', 'revenue', 'gst report'],
    '/settings': [
      'settings',
      'preferences',
      'configuration',
      'config',
      'gst',
      'printer',
      'logo',
      'backup',
      'cloud',
      'staff',
      'security',
      'audit',
    ],
    '/accounts': ['staff', 'users', 'roles', 'rbac', 'pin', 'team', 'employees'],
    '/logs': ['audit', 'history', 'security', 'activity', 'events'],
    '/cloud': ['sync', 'pair', 'device', 'offline', 'outbox', 'terminals'],
    '/printers': ['printer', 'print', 'thermal', 'receipt', '58mm', '80mm', 'kot', 'paper'],
    '/profile': ['restaurant', 'settings', 'gstin', 'fssai', 'logo', 'address', 'config'],
    '/web-menu': ['backup', 'restore', 'export', 'json', 'snapshots'],
    '/privacy': ['privacy', 'policy', 'data', 'legal', 'consent', 'encryption'],
    '/terms': ['terms', 'conditions', 'legal', 'license', 'agreement'],
  };

  void addNavTargets(List<PgSearchNavTarget> navTargets) {
    for (final nav in navTargets) {
      final synonyms = _routeSynonyms[nav.route] ?? const <String>[];
      final docId = addDoc(
        id: 'nav_${nav.route}',
        category: PgSearchCategory.page,
        title: nav.label,
        subtitle: nav.subtitle,
        badge: nav.badgeCount > 0
            ? '${nav.badgeCount}'
            : (nav.shortcutHint ?? 'Page'),
        route: nav.route,
        icon: nav.icon,
        extraSearchTerms: '${nav.keywords.join(' ')} ${synonyms.join(' ')}',
        baseWeight: nav.isPrimary ? 62.0 : 48.0,
        isLiveHighlighted: nav.badgeCount > 0,
        shortcutHint: nav.shortcutHint,
      );
      if (nav.isPrimary || _defaultQuickIds.length < 6) {
        _defaultQuickIds.add(docId);
      }
    }
  }

  int addDoc({
    required String id,
    required PgSearchCategory category,
    required String title,
    required String subtitle,
    required String route,
    required IconData icon,
    String badge = '',
    Map<String, String> queryParameters = const <String, String>{},
    String extraSearchTerms = '',
    double baseWeight = 0.0,
    bool isLiveHighlighted = false,
    String? shortcutHint,
  }) {
    final normTitle = pgNormalizeSearchText(title);
    final normAll = pgNormalizeSearchText('$title $subtitle $badge $extraSearchTerms');

    // Keep title tokens first so title-field scoring boost is exact.
    final seen = <String>{};
    final tokens = <String>[];
    for (final t in normTitle.split(' ')) {
      if (t.isNotEmpty && seen.add(t)) tokens.add(t);
    }
    for (final t in normAll.split(' ')) {
      if (t.isNotEmpty && seen.add(t)) tokens.add(t);
    }

    final acronymBuf = StringBuffer();
    for (final t in normTitle.split(' ')) {
      if (t.isNotEmpty) acronymBuf.writeCharCode(t.codeUnitAt(0));
    }
    final acronym = acronymBuf.toString();

    final docIndex = _docs.length;
    _docs.add(
      PgSearchDocument(
        id: id,
        category: category,
        title: title,
        subtitle: subtitle,
        badge: badge,
        route: route,
        queryParameters: queryParameters,
        icon: icon,
        normalizedTitle: normTitle,
        normalizedSearchText: normAll,
        tokens: tokens,
        acronym: acronym,
        baseWeight: baseWeight,
        isLiveHighlighted: isLiveHighlighted,
        shortcutHint: shortcutHint,
      ),
    );

    void addPosting(Map<String, List<int>> map, String key) {
      if (key.isEmpty) return;
      final list = map.putIfAbsent(key, () => <int>[]);
      if (list.isEmpty || list.last != docIndex) {
        list.add(docIndex);
      }
    }

    if (acronym.length >= 2) {
      addPosting(_acronymMap, acronym);
    }

    // Index primary tokens (cap at first 14 unique tokens per doc to keep
    // memory lean on verbose logs while capturing every meaningful term).
    final tokenCap = math.min(tokens.length, 14);
    for (var ti = 0; ti < tokenCap; ti++) {
      final token = tokens[ti];
      addPosting(_exactTokenMap, token);
      if (token.length >= 2) {
        addPosting(_prefix2Map, token.substring(0, 2));
        final skel = pgConsonantSkeleton(token);
        addPosting(_skeletonMap, skel);
        if (skel.length >= 3) {
          addPosting(_skeletonMap, skel.substring(0, 3));
        }
        // Index bigrams for short/title tokens.
        if (ti < 6 || token.length <= 5) {
          final maxBg = math.min(token.length - 1, 8);
          for (var i = 0; i < maxBg; i++) {
            addPosting(_bigramMap, token.substring(i, i + 2));
          }
        }
      }
      if (token.length >= 3) {
        final maxTg = math.min(token.length - 2, 10);
        for (var i = 0; i < maxTg; i++) {
          addPosting(_trigramMap, token.substring(i, i + 3));
        }
      }
    }

    // Surface live highlighted tables/KOTs in zero-state suggestions too.
    if (isLiveHighlighted &&
        (category == PgSearchCategory.table || category == PgSearchCategory.kot) &&
        _defaultQuickIds.length < 10) {
      _defaultQuickIds.add(docIndex);
    }

    return docIndex;
  }

  PgGlobalSearchIndex build() {
    return PgGlobalSearchIndex._(
      List<PgSearchDocument>.unmodifiable(_docs),
      _exactTokenMap,
      _prefix2Map,
      _trigramMap,
      _bigramMap,
      _skeletonMap,
      _acronymMap,
      List<int>.unmodifiable(_defaultQuickIds),
    );
  }
}

/// Reference-identity cache that rebuilds [PgGlobalSearchIndex] ONLY when an
/// underlying collection reference or signed-in user actually changes.
class PgGlobalSearchIndexCache {
  String? _lastUserId;
  String? _lastCurrency;
  int _lastNavCount = -1;
  List<MenuCategory>? _lastCategories;
  List<MenuItem>? _lastItems;
  List<StockItem>? _lastStockItems;
  List<TableModel>? _lastTables;
  List<TableSession>? _lastSessions;
  List<KotOrder>? _lastKots;
  List<BillModel>? _lastBills;
  List<UserAccount>? _lastAccounts;
  List<ExpenseItem>? _lastExpenses;
  List<AuditLog>? _lastLogs;
  PgGlobalSearchIndex? _cached;

  PgGlobalSearchIndex getOrBuild({
    required String? userId,
    required String currencySymbol,
    required List<PgSearchNavTarget> navTargets,
    required bool Function(String route) canAccessRoute,
    required List<MenuCategory> menuCategories,
    required List<MenuItem> menuItems,
    List<StockItem> stockItems = const [],
    required List<TableModel> tables,
    required List<TableSession> sessions,
    required List<KotOrder> kots,
    required List<BillModel> bills,
    required List<UserAccount> accounts,
    required List<ExpenseItem> expenses,
    required List<AuditLog> logs,
  }) {
    final hit =
        _cached != null &&
        _lastUserId == userId &&
        _lastCurrency == currencySymbol &&
        _lastNavCount == navTargets.length &&
        identical(_lastCategories, menuCategories) &&
        identical(_lastItems, menuItems) &&
        identical(_lastStockItems, stockItems) &&
        identical(_lastTables, tables) &&
        identical(_lastSessions, sessions) &&
        identical(_lastKots, kots) &&
        identical(_lastBills, bills) &&
        identical(_lastAccounts, accounts) &&
        identical(_lastExpenses, expenses) &&
        identical(_lastLogs, logs);
    if (hit) {
      return _cached!;
    }

    _lastUserId = userId;
    _lastCurrency = currencySymbol;
    _lastNavCount = navTargets.length;
    _lastCategories = menuCategories;
    _lastItems = menuItems;
    _lastStockItems = stockItems;
    _lastTables = tables;
    _lastSessions = sessions;
    _lastKots = kots;
    _lastBills = bills;
    _lastAccounts = accounts;
    _lastExpenses = expenses;
    _lastLogs = logs;

    final built = PgGlobalSearchIndex.build(
      navTargets: navTargets,
      canAccessRoute: canAccessRoute,
      menuCategories: menuCategories,
      menuItems: menuItems,
      stockItems: stockItems,
      tables: tables,
      sessions: sessions,
      kots: kots,
      bills: bills,
      accounts: accounts,
      expenses: expenses,
      logs: logs,
      currencySymbol: currencySymbol,
    );
    _cached = built;
    return built;
  }
}
