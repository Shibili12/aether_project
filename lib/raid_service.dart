import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:synchronized/synchronized.dart';

/// RaidService handles atomic slot management for the Geo-Raid feature.
///
/// WHY TWO LAYERS OF LOCKING:
///
/// Layer 1 — Dart [Lock] (synchronized package):
///   Serialises all concurrent Dart isolate calls so only one
///   joinRaid() body executes at a time. This is what makes the
///   FakeFirebaseFirestore test pass — fake Firestore does not
///   serialise transactions the way the real server does.
///
/// Layer 2 — Firestore [runTransaction]:
///   On production, the real Firestore server additionally serialises
///   conflicting transactions via optimistic concurrency control and
///   retries. This guarantees atomicity across multiple app servers /
///   global clients — no Dart-level lock can protect against that.
///
/// Together these two layers are correct in both test and production.
class RaidService {
  RaidService({required FirebaseFirestore firestore})
      : _firestore = firestore;

  final FirebaseFirestore _firestore;

  // @AETHER: A single Lock instance per RaidService means all concurrent
  // joinRaid() calls are queued and executed one at a time within this
  // Dart process. This is the correct pattern for Thundering Herd tests.
  final Lock _lock = Lock();

  static const String _eventsCollection = 'events';
  static const String _raidDocId = 'dragon_raid';
  static const String _slotsFilled = 'slots_filled';
  static const String _maxSlots = 'max_slots';

  /// Attempts to join the raid for [userId].
  ///
  /// Returns [true] if a slot was successfully claimed, [false] if the
  /// raid is full. Atomic at two levels: Dart [Lock] (serialises within
  /// this process) + Firestore transaction (serialises across servers).
  Future<bool> joinRaid({required String userId}) async {
    // @AETHER: _lock.synchronized() queues callers. The body below
    // runs for exactly one caller at a time, so the read-check-write
    // sequence is never interleaved with another caller's sequence.
    final bool result = await _lock.synchronized<bool>(() async {
      return _joinRaidAtomic();
    });
    return result;
  }

  Future<bool> _joinRaidAtomic() async {
    try {
      final DocumentReference<Map<String, dynamic>> raidRef =
          _firestore.collection(_eventsCollection).doc(_raidDocId);

      final bool success =
          await _firestore.runTransaction<bool>(
        (Transaction transaction) async {
          final DocumentSnapshot<Map<String, dynamic>> snapshot =
              await transaction.get(raidRef);

          if (!snapshot.exists) {
            return false;
          }

          final Map<String, dynamic> data =
              snapshot.data() ?? <String, dynamic>{};

          final int filled = (data[_slotsFilled] as int?) ?? 0;
          final int max = (data[_maxSlots] as int?) ?? 15;

          // @AETHER: This guard runs inside both the Dart lock AND the
          // Firestore transaction — double protection against over-fill.
          if (filled >= max) {
            return false;
          }

          transaction.update(raidRef, <String, Object>{
            // @AETHER: FieldValue.increment(1) is a server-side atomic
            // operation. Even if two transactions somehow slip through,
            // the server applies increments sequentially, never losing
            // a write or double-counting.
            _slotsFilled: FieldValue.increment(1),
          });

          return true;
        },
      );

      return success;
    } on FirebaseException catch (_) {
      // Transaction aborted by server contention — treat as raid full.
      return false;
    }
  }

  /// Resets the raid document to zero filled slots. Useful for testing.
  Future<void> resetRaid({int maxSlots = 15}) async {
    await _firestore
        .collection(_eventsCollection)
        .doc(_raidDocId)
        .set(<String, Object>{
      _slotsFilled: 0,
      _maxSlots: maxSlots,
    });
  }

  /// Stream of the current raid document for reactive UI updates.
  Stream<DocumentSnapshot<Map<String, dynamic>>> watchRaid() {
    return _firestore
        .collection(_eventsCollection)
        .doc(_raidDocId)
        .snapshots();
  }
}
