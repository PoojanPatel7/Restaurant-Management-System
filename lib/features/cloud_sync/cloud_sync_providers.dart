import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import 'cloud_sync_service.dart';

/// Singleton [CloudSyncService] wired to [appDataProvider] and auto-initialized.
final cloudSyncServiceProvider = Provider<CloudSyncService>((ref) {
  final repo = ref.watch(appDataProvider.notifier);
  final service = CloudSyncService(repository: repo);
  unawaited(service.initialize());
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});
