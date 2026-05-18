import 'dart:async';

import 'package:flutter/foundation.dart';

/// WorldEventService drives the Global Pulse countdown timer.
///
/// WHY ValueNotifier + RepaintBoundary (used in UI):
/// A 100ms ticker on a StatefulWidget would call setState() 10× per
/// second and rebuild the ENTIRE widget tree — catastrophic for an
/// MMORPG UI with many live elements. Instead, we expose a ValueNotifier
/// so only the specific Text widget displaying the countdown repaints.
/// Combined with RepaintBoundary in the UI layer, this isolates repaints
/// to a single leaf node.
class WorldEventService {
  WorldEventService({required DateTime bossSpawnTime})
      : _bossSpawnTime = bossSpawnTime {
    _startTicker();
  }

  final DateTime _bossSpawnTime;

  // @AETHER: ValueNotifier<Duration> is the minimal reactive primitive.
  // It notifies exactly one listener (the countdown Text widget) without
  // triggering a full setState rebuild of parent widgets.
  final ValueNotifier<Duration> remainingTime =
      ValueNotifier<Duration>(Duration.zero);

  Timer? _ticker;

  void _startTicker() {
    // @AETHER: 100ms interval as per spec. We use a periodic Timer —
    // not an AnimationController — to decouple from vsync/frame rate
    // and keep the timer accurate even when the app is in background.
    _ticker = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _tick(),
    );
    _tick(); // immediate first update
  }

  void _tick() {
    final Duration delta =
        _bossSpawnTime.difference(DateTime.now());
    remainingTime.value =
        delta.isNegative ? Duration.zero : delta;
  }

  /// Call dispose() when the widget using this service is removed
  /// to cancel the Timer and prevent a resource leak.
  /// cancel_subscriptions lint enforced.
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    remainingTime.dispose();
  }
}
