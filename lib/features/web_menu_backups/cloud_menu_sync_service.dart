import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';

/// Exception thrown when pushing or checking the live hosted web menu fails.
class CloudMenuSyncException implements Exception {
  const CloudMenuSyncException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Result returned after pushing the menu snapshot to Firebase Firestore.
class CloudMenuPushResult {
  const CloudMenuPushResult({
    required this.menuVersion,
    required this.pushedAt,
    required this.categoryCount,
    required this.totalItemCount,
    required this.availableItemCount,
    required this.hostedUrl,
  });

  final int menuVersion;
  final DateTime pushedAt;
  final int categoryCount;
  final int totalItemCount;
  final int availableItemCount;
  final String hostedUrl;
}

/// Live status metadata read back from the hosted Firebase menu document.
class LiveCloudMenuStatus {
  const LiveCloudMenuStatus({
    required this.isLive,
    required this.menuVersion,
    required this.totalItemCount,
    required this.availableItemCount,
    required this.categoryCount,
    this.pushedAt,
    this.pushedBy,
    this.restaurantName,
  });

  final bool isLive;
  final int menuVersion;
  final int totalItemCount;
  final int availableItemCount;
  final int categoryCount;
  final DateTime? pushedAt;
  final String? pushedBy;
  final String? restaurantName;
}

/// Publishes the POS menu catalog, item availability, tables, and restaurant info
/// directly to Firebase Cloud Firestore via pure HTTPS REST API (`documents:commit`).
///
/// The hosted static web app on Firebase Hosting reads `menus/live` immediately
/// so diners scanning any table QR always see up-to-date prices and availability.
class CloudMenuSyncService {
  CloudMenuSyncService({http.Client? httpClient}) : _client = httpClient;

  static const Uuid _uuid = Uuid();
  final http.Client? _client;

  /// Builds the public table ordering URL for a table on the hosted web app.
  static String buildHostedTableUrl({
    required String baseUrl,
    TableModel? table,
  }) {
    final cleanBase = baseUrl.trim().isEmpty
        ? DefaultCloudMenuConfig.hostedMenuUrl
        : baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (table == null) return cleanBase;
    final seg = table.code.trim().isNotEmpty ? table.code.trim() : table.id;
    return '$cleanBase/?table=${Uri.encodeQueryComponent(seg)}';
  }

  /// Validates an HTTPS hosted menu base URL.
  static String? validateHostedUrl(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Hosted web menu URL is required';
    final uri = Uri.tryParse(v);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.trim().isEmpty) {
      return 'Enter a valid URL (e.g. https://plategrid-live-menu-2026.web.app)';
    }
    return null;
  }

  /// Builds the public JSON document body pushed to Firestore `menus/live`.
  static Map<String, dynamic> buildLiveMenuPayload({
    required RestaurantConfig config,
    required List<MenuCategory> categories,
    required List<MenuItem> items,
    required List<TableModel> tables,
    required int nextVersion,
    required DateTime pushedAt,
    required String pushedBy,
    required String syncNonce,
  }) {
    final sortedCategories = List<MenuCategory>.from(categories)
      ..sort((a, b) {
        final cmp = a.sortOrder.compareTo(b.sortOrder);
        return cmp != 0
            ? cmp
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final activeCategories = sortedCategories.where((c) => c.isActive).toList();
    final activeCatIds = activeCategories.map((c) => c.id).toSet();

    final sortedItems = List<MenuItem>.from(items)
      ..sort((a, b) {
        final cmp = a.sortOrder.compareTo(b.sortOrder);
        return cmp != 0
            ? cmp
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final publishedItems = sortedItems.where((item) {
      if (activeCatIds.isNotEmpty && !activeCatIds.contains(item.categoryId)) {
        return false;
      }
      if (config.hideUnavailableOnWebMenu && !item.isAvailable) {
        return false;
      }
      return true;
    }).toList();

    final sortedTables = List<TableModel>.from(tables)
      ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));

    return <String, dynamic>{
      'restaurant': {
        'name': config.name,
        'tagline': config.tagline,
        'address': config.address,
        'phone': config.phone,
        'email': config.email,
        'website': config.website,
        'gstin': config.gstin,
        if (config.logoBase64 != null && config.logoBase64!.trim().isNotEmpty)
          'logoBase64': config.logoBase64,
        'currencySymbol': config.currencySymbol,
        'gstEnabledByDefault': config.gstEnabledByDefault,
        'defaultGstPercent': config.defaultGstPercent,
        'billFooterNote': config.billFooterNote,
      },
      'categories': activeCategories.map((c) => c.toJson()).toList(),
      'items': publishedItems.map((i) => i.toJson()).toList(),
      'tables': sortedTables
          .map(
            (t) => <String, dynamic>{
              'id': t.id,
              'code': t.code,
              'name': t.name,
              'zone': t.zone,
              'capacity': t.capacity,
              'status': t.status.wireValue,
              'isPreBooked': t.status == TableStatus.preBooked,
              if (t.status == TableStatus.preBooked &&
                  t.preBookedTime.trim().isNotEmpty)
                'preBookedTime': t.preBookedTime.trim(),
              if (t.status == TableStatus.preBooked &&
                  t.preBookedNote.trim().isNotEmpty)
                'preBookedNote': t.preBookedNote.trim(),
            },
          )
          .toList(),
      'hideUnavailable': config.hideUnavailableOnWebMenu,
      'menuVersion': nextVersion,
      'pushedAt': pushedAt.toUtc().toIso8601String(),
      'pushedBy': pushedBy,
      'syncNonce': syncNonce,
    };
  }

  /// Atomically commits `sync_auth/gate` and `menus/live` in one HTTPS POST.
  Future<CloudMenuPushResult> pushLiveMenu({
    required RestaurantConfig config,
    required List<MenuCategory> categories,
    required List<MenuItem> items,
    required List<TableModel> tables,
    String pushedBy = 'Admin',
  }) async {
    final projectId = config.firebaseProjectId.trim();
    final syncKey = config.cloudSyncKey.trim();
    if (projectId.isEmpty) {
      throw const CloudMenuSyncException(
        'Firebase Project ID is missing in Web Menu settings.',
      );
    }
    if (syncKey.isEmpty) {
      throw const CloudMenuSyncException(
        'Cloud Sync Key is missing in Web Menu settings.',
      );
    }

    final now = DateTime.now().toUtc();
    final nextVersion = config.liveMenuVersion + 1;
    final nonce = '${_uuid.v4()}-${now.millisecondsSinceEpoch}';
    final livePayload = buildLiveMenuPayload(
      config: config,
      categories: categories,
      items: items,
      tables: tables,
      nextVersion: nextVersion,
      pushedAt: now,
      pushedBy: pushedBy,
      syncNonce: nonce,
    );

    final gateDocPath =
        'projects/$projectId/databases/(default)/documents/sync_auth/gate';
    final menuDocPath =
        'projects/$projectId/databases/(default)/documents/menus/live';

    final commitBody = <String, dynamic>{
      'writes': [
        {
          'update': {
            'name': gateDocPath,
            'fields': toFirestoreFields({
              'key': syncKey,
              'nonce': nonce,
              'updatedAt': now.toIso8601String(),
            }),
          },
        },
        {
          'update': {
            'name': menuDocPath,
            'fields': toFirestoreFields(livePayload),
          },
        },
      ],
    };

    final uri = Uri.parse(
      'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents:commit',
    );

    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    try {
      final response = await client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode(commitBody),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = _extractFirestoreError(
          response.body,
          response.statusCode,
        );
        throw CloudMenuSyncException(message, statusCode: response.statusCode);
      }

      final publishedItems = livePayload['items'] as List;
      final publishedCategories = livePayload['categories'] as List;
      final availableCount = publishedItems
          .whereType<Map>()
          .where((m) => m['isAvailable'] != false)
          .length;

      return CloudMenuPushResult(
        menuVersion: nextVersion,
        pushedAt: now,
        categoryCount: publishedCategories.length,
        totalItemCount: publishedItems.length,
        availableItemCount: availableCount,
        hostedUrl: config.normalizedHostedMenuUrl,
      );
    } on CloudMenuSyncException {
      rethrow;
    } catch (e) {
      throw CloudMenuSyncException(
        'Could not reach Firebase hosting backend. Check internet connection ($e).',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Checks the live Firestore `menus/live` document to verify hosting sync health.
  Future<LiveCloudMenuStatus> fetchLiveMenuStatus({
    required String firebaseProjectId,
  }) async {
    final projectId = firebaseProjectId.trim();
    if (projectId.isEmpty) {
      throw const CloudMenuSyncException('Firebase Project ID is empty.');
    }

    final uri = Uri.parse(
      'https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/menus/live',
    );

    final client = _client ?? http.Client();
    final ownsClient = _client == null;
    try {
      final response = await client
          .get(uri, headers: const {'Cache-Control': 'no-cache'})
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 404) {
        return const LiveCloudMenuStatus(
          isLive: false,
          menuVersion: 0,
          totalItemCount: 0,
          availableItemCount: 0,
          categoryCount: 0,
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CloudMenuSyncException(
          _extractFirestoreError(response.body, response.statusCode),
          statusCode: response.statusCode,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['fields'] is! Map) {
        return const LiveCloudMenuStatus(
          isLive: false,
          menuVersion: 0,
          totalItemCount: 0,
          availableItemCount: 0,
          categoryCount: 0,
        );
      }

      final map = fromFirestoreFields(
        Map<String, dynamic>.from(decoded['fields'] as Map),
      );
      final items = map['items'] is List ? map['items'] as List : const [];
      final categories = map['categories'] is List
          ? map['categories'] as List
          : const [];
      final restaurant = map['restaurant'] is Map
          ? Map<String, dynamic>.from(map['restaurant'] as Map)
          : const <String, dynamic>{};
      final availCount = items
          .whereType<Map>()
          .where((m) => m['isAvailable'] != false)
          .length;

      return LiveCloudMenuStatus(
        isLive: true,
        menuVersion: (map['menuVersion'] as num?)?.toInt() ?? 0,
        totalItemCount: items.length,
        availableItemCount: availCount,
        categoryCount: categories.length,
        pushedAt: map['pushedAt'] != null
            ? DateTime.tryParse(map['pushedAt'].toString())
            : null,
        pushedBy: map['pushedBy']?.toString(),
        restaurantName: restaurant['name']?.toString(),
      );
    } on CloudMenuSyncException {
      rethrow;
    } catch (e) {
      throw CloudMenuSyncException(
        'Unable to verify live menu status. Check internet connection ($e).',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Converts a Dart JSON map into Firestore REST API `fields` format.
  static Map<String, dynamic> toFirestoreFields(Map<String, dynamic> map) {
    return {
      for (final entry in map.entries)
        entry.key: toFirestoreValue(entry.value),
    };
  }

  /// Converts a Dart primitive/list/map value to Firestore REST API `Value`.
  static Map<String, dynamic> toFirestoreValue(Object? value) {
    if (value == null) return const {'nullValue': null};
    if (value is bool) return {'booleanValue': value};
    if (value is int) return {'integerValue': value.toString()};
    if (value is double) {
      return value.isFinite ? {'doubleValue': value} : const {'doubleValue': 0.0};
    }
    if (value is num) return {'doubleValue': value.toDouble()};
    if (value is String) return {'stringValue': value};
    if (value is List) {
      return {
        'arrayValue': {
          'values': value.map(toFirestoreValue).toList(),
        },
      };
    }
    if (value is Map) {
      final typed = Map<String, dynamic>.from(value);
      return {
        'mapValue': {
          'fields': toFirestoreFields(typed),
        },
      };
    }
    return {'stringValue': value.toString()};
  }

  /// Converts Firestore REST API `fields` back into standard Dart maps/lists/primitives.
  static Map<String, dynamic> fromFirestoreFields(
    Map<String, dynamic> fields,
  ) {
    return {
      for (final entry in fields.entries)
        entry.key: fromFirestoreValue(entry.value),
    };
  }

  static dynamic fromFirestoreValue(Object? raw) {
    if (raw is! Map) return null;
    if (raw.containsKey('nullValue')) return null;
    if (raw.containsKey('booleanValue')) return raw['booleanValue'] as bool?;
    if (raw.containsKey('integerValue')) {
      return int.tryParse(raw['integerValue'].toString()) ?? 0;
    }
    if (raw.containsKey('doubleValue')) {
      return (raw['doubleValue'] as num?)?.toDouble() ?? 0.0;
    }
    if (raw.containsKey('stringValue')) {
      return raw['stringValue']?.toString() ?? '';
    }
    if (raw.containsKey('arrayValue')) {
      final arr = raw['arrayValue'];
      if (arr is Map && arr['values'] is List) {
        return (arr['values'] as List).map(fromFirestoreValue).toList();
      }
      return <dynamic>[];
    }
    if (raw.containsKey('mapValue')) {
      final mv = raw['mapValue'];
      if (mv is Map && mv['fields'] is Map) {
        return fromFirestoreFields(
          Map<String, dynamic>.from(mv['fields'] as Map),
        );
      }
      return <String, dynamic>{};
    }
    return null;
  }

  static String _extractFirestoreError(String body, int statusCode) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        final msg = decoded['error']['message']?.toString().trim();
        if (msg != null && msg.isNotEmpty) {
          if (statusCode == 403) {
            return 'Sync rejected by Firebase (403). Check your Cloud Sync Key in Web Menu settings.';
          }
          return 'Firebase error ($statusCode): $msg';
        }
      }
    } catch (_) {}
    if (statusCode == 403) {
      return 'Sync rejected by Firebase (403). Verify your Cloud Sync Key.';
    }
    return 'Firebase sync failed (HTTP $statusCode).';
  }
}
