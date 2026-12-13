import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/feedback_ticket_model.dart';
import 'firebase_bootstrap.dart';

class TicketSubmissionResult {
  final FeedbackTicket ticket;
  final bool sentImmediately;
  final bool queuedOffline;

  const TicketSubmissionResult({
    required this.ticket,
    required this.sentImmediately,
    required this.queuedOffline,
  });
}

class FeedbackRemoteService {
  static const String appVersion = '1.0.0';
  static const String _idAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final Random _secureRandom = Random.secure();

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  /// Generates a collision-resistant, human-readable ticket ID (60 bits of
  /// cryptographic entropy) that works 100% offline.
  static String generateTicketId() {
    final buffer = StringBuffer('POD-');
    for (var i = 0; i < 12; i++) {
      buffer.write(_idAlphabet[_secureRandom.nextInt(_idAlphabet.length)]);
    }
    return buffer.toString();
  }

  /// Generates a collision-resistant message ID combining timestamp and
  /// cryptographic randomness (works 100% offline).
  static String generateMessageId() {
    final buffer = StringBuffer('msg_${DateTime.now().millisecondsSinceEpoch}_');
    for (var i = 0; i < 8; i++) {
      buffer.write(_idAlphabet[_secureRandom.nextInt(_idAlphabet.length)]);
    }
    return buffer.toString();
  }

  /// Builds diagnostic metadata included when user consents (`includeDiagnostics == true`).
  static Map<String, dynamic> buildDiagnosticsData() {
    return {
      'appVersion': appVersion,
      'os': Platform.operatingSystem,
      'device': Platform.operatingSystemVersion,
    };
  }

  /// Creates `feedback_tickets/{ticketId}` and initial user message in
  /// `feedback_tickets/{ticketId}/messages/{messageId}`.
  ///
  /// Uses Firestore offline persistence when user already has an anonymous `uid`.
  /// If device has never been online yet (`uid == null`), marks `pendingSync = true`
  /// so it can be uploaded automatically once connection is restored.
  Future<TicketSubmissionResult> submitTicket(
    FeedbackTicket draft, {
    String? fcmToken,
    bool isOnline = true,
  }) async {
    String? uid = FirebaseBootstrap.currentUserId;
    if (uid == null && isOnline) {
      uid = await FirebaseBootstrap.ensureAnonymousSignedIn();
    }

    final diagnostics = draft.includeDiagnostics
        ? (draft.diagnosticsData ?? buildDiagnosticsData())
        : null;

    final initialMessage = TicketMessage(
      id: generateMessageId(),
      sender: 'user',
      senderName: 'Uživatel',
      text: draft.description,
      timestamp: draft.createdAt,
    );

    if (uid == null || !FirebaseBootstrap.isAvailable) {
      final localTicket = draft.copyWith(
        diagnosticsData: diagnostics,
        fcmToken: fcmToken,
        messages: [initialMessage],
        pendingSync: true,
      );
      return TicketSubmissionResult(
        ticket: localTicket,
        sentImmediately: false,
        queuedOffline: true,
      );
    }

    final ticketRef = _firestore.collection('feedback_tickets').doc(draft.id);
    final messageRef = ticketRef.collection('messages').doc(initialMessage.id);

    final ticketPayload = draft.toFirestoreCreateMap(
      userId: uid,
      fcmToken: fcmToken,
      diagnosticsData: diagnostics,
    );
    final messagePayload = initialMessage.toFirestoreCreateMap();

    final enrichedTicket = draft.copyWith(
      userId: uid,
      diagnosticsData: diagnostics,
      fcmToken: fcmToken,
      messages: [initialMessage],
      pendingSync: !isOnline,
    );

    if (!isOnline) {
      // Queue directly into Firestore local persistence without blocking UI on server ACK.
      unawaited(ticketRef.set(ticketPayload));
      unawaited(messageRef.set(messagePayload));
      return TicketSubmissionResult(
        ticket: enrichedTicket,
        sentImmediately: false,
        queuedOffline: true,
      );
    }

    try {
      await Future.wait([
        ticketRef.set(ticketPayload),
        messageRef.set(messagePayload),
      ]).timeout(const Duration(seconds: 5));
      return TicketSubmissionResult(
        ticket: enrichedTicket.copyWith(pendingSync: false),
        sentImmediately: true,
        queuedOffline: false,
      );
    } on TimeoutException {
      // Write remains queued in Firestore offline persistence.
      return TicketSubmissionResult(
        ticket: enrichedTicket.copyWith(pendingSync: true),
        sentImmediately: false,
        queuedOffline: true,
      );
    }
  }

  /// Sends a follow-up user message into `feedback_tickets/{ticketId}/messages/{messageId}`
  /// and refreshes `updatedAt` on the ticket document.
  Future<bool> sendReply({
    required String ticketId,
    required TicketMessage message,
    bool isOnline = true,
  }) async {
    final uid = await FirebaseBootstrap.ensureAnonymousSignedIn();
    if (uid == null || !FirebaseBootstrap.isAvailable) {
      return false;
    }

    final ticketRef = _firestore.collection('feedback_tickets').doc(ticketId);
    final msgRef = ticketRef.collection('messages').doc(message.id);

    if (!isOnline) {
      unawaited(msgRef.set(message.toFirestoreCreateMap()));
      unawaited(ticketRef.update({'updatedAt': FieldValue.serverTimestamp()}));
      return false;
    }

    try {
      await Future.wait([
        msgRef.set(message.toFirestoreCreateMap()),
        ticketRef.update({'updatedAt': FieldValue.serverTimestamp()}),
      ]).timeout(const Duration(seconds: 5));
      return true;
    } on TimeoutException {
      return false;
    }
  }

  /// Fetches user's own tickets filtered by `userId`.
  Future<List<FeedbackTicket>> fetchUserTickets({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final uid = FirebaseBootstrap.currentUserId ??
        await FirebaseBootstrap.ensureAnonymousSignedIn(timeout: timeout);
    if (uid == null || !FirebaseBootstrap.isAvailable) return [];

    final snapshot = await _firestore
        .collection('feedback_tickets')
        .where('userId', isEqualTo: uid)
        .get()
        .timeout(timeout);

    final tickets = <FeedbackTicket>[];
    for (final doc in snapshot.docs) {
      List<TicketMessage>? subMessages;
      try {
        final msgSnap = await doc.reference
            .collection('messages')
            .orderBy('timestamp', descending: false)
            .get()
            .timeout(timeout);
        if (msgSnap.docs.isNotEmpty) {
          subMessages = msgSnap.docs
              .map((m) => TicketMessage.fromJson(m.data(), documentId: m.id))
              .toList();
        }
      } catch (_) {}

      tickets.add(
        FeedbackTicket.fromJson(
          doc.data(),
          documentId: doc.id,
          overrideMessages: subMessages,
        ),
      );
    }

    tickets.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return tickets;
  }

  /// Watches user's own tickets in real time (`where('userId', isEqualTo: uid)`).
  Stream<List<FeedbackTicket>> watchUserTickets(String uid) {
    return _firestore
        .collection('feedback_tickets')
        .where('userId', isEqualTo: uid)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((doc) => FeedbackTicket.fromJson(doc.data(), documentId: doc.id))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Watches a single ticket document for live status updates.
  Stream<FeedbackTicket?> watchTicket(String ticketId) {
    return _firestore
        .collection('feedback_tickets')
        .doc(ticketId)
        .snapshots()
        .map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return FeedbackTicket.fromJson(doc.data()!, documentId: doc.id);
    });
  }

  /// Watches messages subcollection ordered ascending by `timestamp`.
  Stream<List<TicketMessage>> watchTicketMessages(String ticketId) {
    return _firestore
        .collection('feedback_tickets')
        .doc(ticketId)
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .snapshots()
        .map((snap) {
      return snap.docs
          .map((doc) => TicketMessage.fromJson(doc.data(), documentId: doc.id))
          .toList();
    });
  }

  /// Uploads any tickets that were drafted offline before an anonymous `uid` existed.
  Future<List<FeedbackTicket>> flushPendingTickets(
    List<FeedbackTicket> currentTickets,
  ) async {
    final pending = currentTickets.where((t) => t.pendingSync).toList();
    if (pending.isEmpty) return currentTickets;

    final uid = await FirebaseBootstrap.ensureAnonymousSignedIn();
    if (uid == null || !FirebaseBootstrap.isAvailable) return currentTickets;

    final updatedList = List<FeedbackTicket>.from(currentTickets);
    for (final ticket in pending) {
      try {
        final ticketRef = _firestore.collection('feedback_tickets').doc(ticket.id);
        final payload = ticket.toFirestoreCreateMap(
          userId: uid,
          fcmToken: ticket.fcmToken,
          diagnosticsData: ticket.diagnosticsData,
        );
        await ticketRef.set(payload).timeout(const Duration(seconds: 5));

        final messagesToUpload = ticket.messages.isNotEmpty
            ? ticket.messages
            : [
                TicketMessage(
                  id: generateMessageId(),
                  sender: 'user',
                  senderName: 'Uživatel',
                  text: ticket.description,
                  timestamp: ticket.createdAt,
                ),
              ];

        for (final msg in messagesToUpload) {
          if (msg.isFromUser) {
            await ticketRef
                .collection('messages')
                .doc(msg.id)
                .set(msg.toFirestoreCreateMap())
                .timeout(const Duration(seconds: 5));
          }
        }

        final idx = updatedList.indexWhere((t) => t.id == ticket.id);
        if (idx != -1) {
          updatedList[idx] = ticket.copyWith(userId: uid, pendingSync: false);
        }
      } catch (_) {}
    }

    return updatedList;
  }
}
