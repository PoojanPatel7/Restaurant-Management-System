import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Zero-dependency offline chime & haptic alert controller for KDS & Waiter POS.
///
/// Safe on desktop and headless test environments where platform sounds or
/// haptics may be unavailable.
class KdsAudioChime extends ChangeNotifier {
  KdsAudioChime({
    bool initialMuted = false,
    this.onAlertPlayed,
    this.enablePlatformFeedback = true,
  }) : _isMuted = initialMuted;

  /// Optional test/telemetry hook invoked every time an unmuted alert fires.
  final VoidCallback? onAlertPlayed;

  /// Set to `false` in unit tests that want to avoid platform channel calls.
  final bool enablePlatformFeedback;

  bool _isMuted;
  int _playCount = 0;
  int _skippedMutedCount = 0;

  /// Whether audible/haptic alerts are currently muted.
  bool get isMuted => _isMuted;

  /// Number of alerts that fired while unmuted.
  int get playCount => _playCount;

  /// Number of alerts suppressed because [isMuted] was `true`.
  int get skippedMutedCount => _skippedMutedCount;

  /// Toggles mute state and notifies listeners.
  void toggleMute() => setMuted(!_isMuted);

  /// Updates mute state and notifies listeners if changed.
  void setMuted(bool muted) {
    if (_isMuted == muted) return;
    _isMuted = muted;
    notifyListeners();
  }

  /// Plays the alert chime when a new KOT arrives at the kitchen.
  ///
  /// Returns `true` if the alert fired, or `false` if suppressed due to mute.
  Future<bool> playNewKotAlert() => _trigger(isUrgent: true);

  /// Plays the alert chime when a KOT becomes ready for waiter pickup.
  ///
  /// Returns `true` if the alert fired, or `false` if suppressed due to mute.
  Future<bool> playReadyAlert() => _trigger(isUrgent: false);

  /// Resets test counters without changing mute preference.
  void resetCounters() {
    _playCount = 0;
    _skippedMutedCount = 0;
    notifyListeners();
  }

  Future<bool> _trigger({required bool isUrgent}) async {
    if (_isMuted) {
      _skippedMutedCount += 1;
      notifyListeners();
      return false;
    }

    _playCount += 1;
    onAlertPlayed?.call();
    notifyListeners();

    if (enablePlatformFeedback) {
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {
        // Ignore on headless/unsupported platforms.
      }
      try {
        if (isUrgent) {
          await HapticFeedback.mediumImpact();
        } else {
          await HapticFeedback.lightImpact();
        }
      } catch (_) {
        // Ignore on desktop/headless platforms.
      }
    }
    return true;
  }
}

/// Shared Riverpod instance for KDS audio mute state across navigations.
final kdsAudioChimeProvider = Provider<KdsAudioChime>((ref) {
  final chime = KdsAudioChime();
  ref.onDispose(chime.dispose);
  return chime;
});
