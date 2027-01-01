import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pg_global_search_engine.dart';

/// Stores the latest user queries for instant zero-state Spotlight recall.
class RecentGlobalSearchesNotifier extends StateNotifier<List<String>> {
  RecentGlobalSearchesNotifier() : super(const <String>[]);

  static const int maxRecent = 6;

  void record(String query) {
    final clean = query.trim();
    if (clean.length < 2) return;
    final lower = clean.toLowerCase();
    final next = <String>[
      clean,
      ...state.where((q) => q.toLowerCase() != lower),
    ];
    if (next.length > maxRecent) {
      next.removeRange(maxRecent, next.length);
    }
    state = List<String>.unmodifiable(next);
  }

  void clear() {
    if (state.isNotEmpty) {
      state = const <String>[];
    }
  }
}

/// Session-scoped recent Spotlight search queries.
final recentGlobalSearchesProvider =
    StateNotifierProvider<RecentGlobalSearchesNotifier, List<String>>(
      (ref) => RecentGlobalSearchesNotifier(),
    );

/// Shared incremental reference-equality cache so [PgGlobalSearchIndex] is
/// never rebuilt unless an underlying POS collection actually changes.
final globalSearchIndexCacheProvider = Provider<PgGlobalSearchIndexCache>(
  (ref) => PgGlobalSearchIndexCache(),
);
