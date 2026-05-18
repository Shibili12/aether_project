import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'chat_service.dart';
import 'raid_service.dart';
import 'world_event_service.dart';

/// WorldScreen is the single-screen "Nervous System" of the MMORPG.
///
/// It renders three panels:
///   1. Global Pulse — 100ms countdown timer to World Boss spawn.
///   2. Geo-Raid     — atomic slot-limited Join button (15 slots).
///   3. Engagement Chat — real-time sharded chat box.
class WorldScreen extends StatefulWidget {
  const WorldScreen({super.key});

  @override
  State<WorldScreen> createState() => _WorldScreenState();
}

class _WorldScreenState extends State<WorldScreen> {
  // ── Services ─────────────────────────────────────────────────────────────

  // @AETHER: Services are instantiated with injected Firestore so they can
  // be swapped for FakeFirebaseFirestore in tests without any code changes.
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  late final RaidService _raidService;
  late final ChatService _chatService;
  late final WorldEventService _worldEventService;

  // ── UI State ─────────────────────────────────────────────────────────────

  bool _isJoining = false;
  bool? _joinResult;
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  // Hardcoded user identity for demo purposes.
  // In production, this comes from FirebaseAuth.
  static const String _demoUserId = 'demo_player_001';
  static const String _demoDisplayName = 'Aether Ranger';

  @override
  void initState() {
    super.initState();
    _raidService = RaidService(firestore: _firestore);
    _chatService = ChatService(firestore: _firestore);
    // Boss spawns 2 hours from app launch for demo.
    _worldEventService = WorldEventService(
      bossSpawnTime: DateTime.now().add(const Duration(hours: 2)),
    );
  }

  @override
  void dispose() {
    // @AETHER: cancel_subscriptions lint — always cancel timers,
    // subscriptions and controllers in dispose() to prevent leaks.
    _worldEventService.dispose();
    _chatController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _onJoinRaid() async {
    if (_isJoining) {
      return;
    }
    setState(() {
      _isJoining = true;
      _joinResult = null;
    });

    final bool success =
        await _raidService.joinRaid(userId: _demoUserId);

    setState(() {
      _isJoining = false;
      _joinResult = success;
    });
  }

  Future<void> _onSendMessage() async {
    final String text = _chatController.text.trim();
    if (text.isEmpty) {
      return;
    }
    _chatController.clear();

    await _chatService.sendMessage(
      userId: _demoUserId,
      displayName: _demoDisplayName,
      text: text,
    );

    // Scroll to bottom after send.
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D0D1A),
        title: const Text(
          '⚔️  Project Aether — World Event',
          style: TextStyle(
            color: Color(0xFF7B2FFF),
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
          ),
        ),
      ),
      body: Column(
        children: <Widget>[
          // Panel 1: Global Pulse
          _GlobalPulsePanel(eventService: _worldEventService),

          const Divider(color: Color(0xFF7B2FFF), height: 1),

          // Panel 2: Geo-Raid
          _GeoRaidPanel(
            raidService: _raidService,
            isJoining: _isJoining,
            joinResult: _joinResult,
            onJoin: _onJoinRaid,
          ),

          const Divider(color: Color(0xFF7B2FFF), height: 1),

          // Panel 3: Engagement Chat (expands to fill remaining space)
          Expanded(
            child: _EngagementChatPanel(
              chatService: _chatService,
              chatController: _chatController,
              scrollController: _scrollController,
              onSend: _onSendMessage,
              currentUserId: _demoUserId,
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Panel 1 — Global Pulse (100ms countdown)
// ═══════════════════════════════════════════════════════════════════════════

class _GlobalPulsePanel extends StatelessWidget {
  const _GlobalPulsePanel({required this.eventService});

  final WorldEventService eventService;

  String _formatDuration(Duration d) {
    final int hours = d.inHours;
    final int minutes = d.inMinutes.remainder(60);
    final int seconds = d.inSeconds.remainder(60);
    final int tenths = (d.inMilliseconds.remainder(1000) ~/ 100);
    return '${hours.toString().padLeft(2, '0')}'
        ':${minutes.toString().padLeft(2, '0')}'
        ':${seconds.toString().padLeft(2, '0')}'
        '.$tenths';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      color: const Color(0xFF0D0D1A),
      child: Column(
        children: <Widget>[
          const Text(
            '🌍  GLOBAL PULSE — WORLD BOSS',
            style: TextStyle(
              color: Color(0xFFFF4B4B),
              fontSize: 12,
              letterSpacing: 2,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          // @AETHER: RepaintBoundary isolates the 10×/sec ticker repaint
          // to this single widget, preventing the raid and chat panels
          // from being unnecessarily repainted at 100ms intervals.
          RepaintBoundary(
            child: ValueListenableBuilder<Duration>(
              valueListenable: eventService.remainingTime,
              builder: (BuildContext context, Duration value, Widget? child) {
                return Text(
                  _formatDuration(value),
                  style: const TextStyle(
                    color: Color(0xFF00FF88),
                    fontSize: 42,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    letterSpacing: 4,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Until Dragon Kaelthas Spawns',
            style: TextStyle(color: Colors.white38, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Panel 2 — Geo-Raid (exactly 15 atomic slots)
// ═══════════════════════════════════════════════════════════════════════════

class _GeoRaidPanel extends StatelessWidget {
  const _GeoRaidPanel({
    required this.raidService,
    required this.isJoining,
    required this.joinResult,
    required this.onJoin,
  });

  final RaidService raidService;
  final bool isJoining;
  final bool? joinResult;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      color: const Color(0xFF16163A),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '🗡️  GEO-RAID  —  Dragon\'s Lair',
            style: TextStyle(
              color: Color(0xFF7B2FFF),
              fontSize: 13,
              letterSpacing: 1.5,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: raidService.watchRaid(),
            builder: (
              BuildContext context,
              AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot,
            ) {
              final int filled =
                  (snapshot.data?.data()?['slots_filled'] as int?) ?? 0;
              final int max =
                  (snapshot.data?.data()?['max_slots'] as int?) ?? 15;
              final bool isFull = filled >= max;

              return Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Slots: $filled / $max',
                          style: TextStyle(
                            color: isFull
                                ? const Color(0xFFFF4B4B)
                                : const Color(0xFF00FF88),
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: max > 0 ? filled / max : 0,
                          backgroundColor: const Color(0xFF2A2A4A),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isFull
                                ? const Color(0xFFFF4B4B)
                                : const Color(0xFF7B2FFF),
                          ),
                        ),
                        if (joinResult != null) ...<Widget>[
                          const SizedBox(height: 6),
                          Text(
                            joinResult == true
                                ? '✅ You secured a slot!'
                                : '❌ Raid is full — try next event.',
                            style: TextStyle(
                              color: joinResult == true
                                  ? const Color(0xFF00FF88)
                                  : const Color(0xFFFF4B4B),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  ElevatedButton(
                    onPressed:
                        (isJoining || isFull || joinResult == true)
                            ? null
                            : onJoin,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7B2FFF),
                      disabledBackgroundColor: const Color(0xFF3A3A5A),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 14,
                      ),
                    ),
                    child: isJoining
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'JOIN RAID',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Panel 3 — Engagement Chat (real-time sharded)
// ═══════════════════════════════════════════════════════════════════════════

class _EngagementChatPanel extends StatelessWidget {
  const _EngagementChatPanel({
    required this.chatService,
    required this.chatController,
    required this.scrollController,
    required this.onSend,
    required this.currentUserId,
  });

  final ChatService chatService;
  final TextEditingController chatController;
  final ScrollController scrollController;
  final VoidCallback onSend;
  final String currentUserId;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          padding:
              const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          color: const Color(0xFF0D0D1A),
          child: const Text(
            '💬  ENGAGEMENT CHAT',
            style: TextStyle(
              color: Color(0xFF7B2FFF),
              fontSize: 12,
              letterSpacing: 2,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<ChatMessage>>(
            stream: chatService.watchRecentMessages(),
            builder: (
              BuildContext context,
              AsyncSnapshot<List<ChatMessage>> snapshot,
            ) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFF7B2FFF),
                  ),
                );
              }

              final List<ChatMessage> messages =
                  snapshot.data ?? <ChatMessage>[];

              if (messages.isEmpty) {
                return const Center(
                  child: Text(
                    'No messages yet. Say something, hero!',
                    style: TextStyle(color: Colors.white38),
                  ),
                );
              }

              return ListView.builder(
                controller: scrollController,
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                itemCount: messages.length,
                itemBuilder: (BuildContext context, int index) {
                  final ChatMessage msg = messages[index];
                  final bool isMe = msg.userId == currentUserId;
                  return _ChatBubble(message: msg, isMe: isMe);
                },
              );
            },
          ),
        ),
        // Message input bar
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: const Color(0xFF16163A),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: chatController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    hintText: 'Say something, hero...',
                    hintStyle: TextStyle(color: Colors.white38),
                    border: OutlineInputBorder(
                      borderSide:
                          BorderSide(color: Color(0xFF7B2FFF)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderSide:
                          BorderSide(color: Color(0xFF7B2FFF)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide:
                          BorderSide(color: Color(0xFF3A3A5A)),
                    ),
                    contentPadding: EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    isDense: true,
                  ),
                  onSubmitted: (_) => onSend(),
                  textInputAction: TextInputAction.send,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: onSend,
                icon: const Icon(Icons.send,
                    color: Color(0xFF7B2FFF)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.isMe,
  });

  final ChatMessage message;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment:
          isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(
            horizontal: 12, vertical: 8),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.72,
        ),
        decoration: BoxDecoration(
          color: isMe
              ? const Color(0xFF7B2FFF)
              : const Color(0xFF1E1E3F),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(12),
            topRight: const Radius.circular(12),
            bottomLeft: Radius.circular(isMe ? 12 : 0),
            bottomRight: Radius.circular(isMe ? 0 : 12),
          ),
        ),
        child: Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: <Widget>[
            if (!isMe)
              Text(
                message.displayName,
                style: const TextStyle(
                  color: Color(0xFF00FF88),
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            Text(
              message.text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
