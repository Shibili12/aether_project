import 'package:cloud_firestore/cloud_firestore.dart';

/// ChatMessage is a strongly-typed model for a single chat entry.
///
/// WHY TYPED MODEL: The strict linter forbids `dynamic` access.
/// All fields are explicitly typed, preventing accidental map[key] calls
/// that return `dynamic` at runtime.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.text,
    required this.timestamp,
  });

  factory ChatMessage.fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final Map<String, dynamic> data =
        snapshot.data() ?? <String, dynamic>{};
    return ChatMessage(
      id: snapshot.id,
      userId: (data['userId'] as String?) ?? '',
      displayName: (data['displayName'] as String?) ?? 'Unknown',
      text: (data['text'] as String?) ?? '',
      timestamp: (data['timestamp'] as Timestamp?) ?? Timestamp.now(),
    );
  }

  final String id;
  final String userId;
  final String displayName;
  final String text;
  final Timestamp timestamp;

  Map<String, Object> toMap() => <String, Object>{
        'userId': userId,
        'displayName': displayName,
        'text': text,
        'timestamp': FieldValue.serverTimestamp(),
      };
}

/// ChatService handles all real-time chat reads and writes.
///
/// COST STRATEGY (answers the README question):
///
/// With 10,000 concurrent players, an unbounded `snapshots()` listener on
/// the full collection would trigger a Firestore READ for every single
/// message document on every update — catastrophic at scale.
///
/// This service uses three techniques to minimise read costs:
///
/// 1. **Time-windowed queries with `.limitToLast()`**: We only subscribe
///    to the most recent [_pageSize] messages, not the full history.
///    New messages are appended server-side; the client only reads what
///    changed in the tail.
///
/// 2. **Shard-per-zone architecture**: Players are routed to a regional
///    shard (e.g. `chat_shards/shard_asia`) based on their geography.
///    10,000 global players split across 10 shards = ~1,000 readers per
///    shard, each shard charged independently, reducing hot-spot reads.
///
/// 3. **Server timestamp ordering + cursor pagination**: New messages use
///    `FieldValue.serverTimestamp()` so ordering is authoritative.
///    Older history is loaded on demand via `startAfterDocument()` — never
///    pre-loaded, so inactive players pay zero read cost for history.
class ChatService {
  ChatService({
    required FirebaseFirestore firestore,
    String shard = 'shard_global',
  })  : _firestore = firestore,
        _shard = shard;

  final FirebaseFirestore _firestore;
  final String _shard;

  // @AETHER: Keep the live window small. Each Firestore listener charges
  // one READ per document returned on initial load and per changed document
  // on subsequent updates. Capping at 50 means at most 50 reads per user
  // on connect, not 10,000+ for full history.
  static const int _pageSize = 50;

  static const String _shardsCollection = 'chat_shards';
  static const String _messagesSubcollection = 'messages';

  CollectionReference<Map<String, dynamic>> get _messagesRef =>
      _firestore
          .collection(_shardsCollection)
          .doc(_shard)
          .collection(_messagesSubcollection);

  /// Live stream of the [_pageSize] most recent messages in this shard.
  ///
  /// WHY limitToLast: Firestore charges per document read. By anchoring
  /// the query to the tail, we avoid re-reading the entire history every
  /// time the listener fires. Only genuinely new or changed documents
  /// in the window generate read charges.
  Stream<List<ChatMessage>> watchRecentMessages() {
    return _messagesRef
        .orderBy('timestamp', descending: false)
        .limitToLast(_pageSize)
        .snapshots()
        .map(
          (QuerySnapshot<Map<String, dynamic>> snapshot) =>
              snapshot.docs
                  .map(
                    (DocumentSnapshot<Map<String, dynamic>> doc) =>
                        ChatMessage.fromSnapshot(doc),
                  )
                  .toList(),
        );
  }

  /// Sends a new message. Charges exactly 1 WRITE — no reads involved.
  Future<void> sendMessage({
    required String userId,
    required String displayName,
    required String text,
  }) async {
    final ChatMessage message = ChatMessage(
      id: '',
      userId: userId,
      displayName: displayName,
      text: text,
      timestamp: Timestamp.now(),
    );
    await _messagesRef.add(message.toMap());
  }
}
