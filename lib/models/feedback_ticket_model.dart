import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../utils/firestore_parsers.dart';

enum TicketStatus {
  submitted,  // Nově předáno
  inProgress, // V řešení administrátorem
  resolved,   // Vyřešeno
  closed,     // Uzavřeno
}

class TicketMessage {
  final String id;
  final String sender; // 'user' | 'admin' | 'system'
  final String senderName;
  final String text;
  final DateTime timestamp;

  const TicketMessage({
    required this.id,
    required this.sender,
    required this.senderName,
    required this.text,
    required this.timestamp,
  });

  bool get isFromAdmin => sender == 'admin';
  bool get isFromUser => sender == 'user';
  bool get isSystem => sender == 'system';

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender': sender,
        'senderName': senderName,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
      };

  /// Payload compatible with Firestore subcollection `feedback_tickets/{ticketId}/messages/{messageId}`
  Map<String, dynamic> toFirestoreCreateMap() => {
        'id': id,
        'sender': 'user',
        'senderName': 'Uživatel',
        'text': text,
        'timestamp': FieldValue.serverTimestamp(),
      };

  factory TicketMessage.fromJson(Map<String, dynamic> json, {String? documentId}) {
    final rawId = json['id'] as String?;
    final sender = json['sender'] as String? ?? 'user';
    final defaultName = sender == 'admin'
        ? 'Podpora Paragraf v kapse'
        : (sender == 'system' ? 'Systém' : 'Uživatel');

    return TicketMessage(
      id: (rawId != null && rawId.isNotEmpty) ? rawId : (documentId ?? ''),
      sender: sender,
      senderName: (json['senderName'] as String?)?.isNotEmpty == true
          ? json['senderName'] as String
          : defaultName,
      text: json['text'] as String? ?? '',
      timestamp: parseFlexibleDateTime(json['timestamp']) ?? DateTime.now(),
    );
  }
}

class FeedbackTicket {
  final String id;
  final String? userId;
  final String title;
  final String category;
  final String description;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final TicketStatus status;
  final List<TicketMessage> messages;
  final String? userEmail;
  final bool includeDiagnostics;
  final Map<String, dynamic>? diagnosticsData;
  final String? fcmToken;
  final String? adminNote;
  final bool pendingSync;

  const FeedbackTicket({
    required this.id,
    this.userId,
    required this.title,
    required this.category,
    required this.description,
    required this.createdAt,
    this.updatedAt,
    this.status = TicketStatus.submitted,
    this.messages = const [],
    this.userEmail,
    this.includeDiagnostics = true,
    this.diagnosticsData,
    this.fcmToken,
    this.adminNote,
    this.pendingSync = false,
  });

  String get statusLabel {
    switch (status) {
      case TicketStatus.submitted:
        return 'Předáno';
      case TicketStatus.inProgress:
        return 'V řešení';
      case TicketStatus.resolved:
        return 'Vyřešeno';
      case TicketStatus.closed:
        return 'Uzavřeno';
    }
  }

  Color get statusColor {
    switch (status) {
      case TicketStatus.submitted:
        return AppColors.primary;
      case TicketStatus.inProgress:
        return AppColors.warning;
      case TicketStatus.resolved:
        return AppColors.secondary;
      case TicketStatus.closed:
        return AppColors.outline;
    }
  }

  IconData get statusIcon {
    switch (status) {
      case TicketStatus.submitted:
        return Icons.outbox;
      case TicketStatus.inProgress:
        return Icons.hourglass_top;
      case TicketStatus.resolved:
        return Icons.check_circle;
      case TicketStatus.closed:
        return Icons.archive;
    }
  }

  FeedbackTicket copyWith({
    String? id,
    String? userId,
    String? title,
    String? category,
    String? description,
    DateTime? createdAt,
    DateTime? updatedAt,
    TicketStatus? status,
    List<TicketMessage>? messages,
    String? userEmail,
    bool? includeDiagnostics,
    Map<String, dynamic>? diagnosticsData,
    String? fcmToken,
    String? adminNote,
    bool? pendingSync,
  }) {
    return FeedbackTicket(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      category: category ?? this.category,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
      messages: messages ?? this.messages,
      userEmail: userEmail ?? this.userEmail,
      includeDiagnostics: includeDiagnostics ?? this.includeDiagnostics,
      diagnosticsData: diagnosticsData ?? this.diagnosticsData,
      fcmToken: fcmToken ?? this.fcmToken,
      adminNote: adminNote ?? this.adminNote,
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (userId != null) 'userId': userId,
        'title': title,
        'category': category,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
        'status': status.name,
        'messages': messages.map((m) => m.toJson()).toList(),
        'userEmail': userEmail,
        'includeDiagnostics': includeDiagnostics,
        if (diagnosticsData != null) 'diagnosticsData': diagnosticsData,
        if (fcmToken != null) 'fcmToken': fcmToken,
        'adminNote': adminNote,
        'pendingSync': pendingSync,
      };

  /// Builds Firestore document payload for creating `feedback_tickets/{ticketId}`.
  /// Deliberately omits `adminNote` and forces `status: 'submitted'` to comply with `firestore.rules`.
  Map<String, dynamic> toFirestoreCreateMap({
    required String userId,
    String? fcmToken,
    Map<String, dynamic>? diagnosticsData,
  }) {
    final trimmedEmail = userEmail?.trim();
    return {
      'id': id,
      'userId': userId,
      'title': title,
      'category': category,
      'description': description,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'status': TicketStatus.submitted.name,
      'userEmail': (trimmedEmail != null && trimmedEmail.isNotEmpty) ? trimmedEmail : null,
      'includeDiagnostics': includeDiagnostics,
      'diagnosticsData': includeDiagnostics ? (diagnosticsData ?? this.diagnosticsData) : null,
      'fcmToken': fcmToken ?? this.fcmToken,
    };
  }

  factory FeedbackTicket.fromJson(
    Map<String, dynamic> json, {
    String? documentId,
    List<TicketMessage>? overrideMessages,
  }) {
    TicketStatus parsedStatus;
    try {
      parsedStatus = TicketStatus.values.byName(json['status'] as String? ?? 'submitted');
    } catch (_) {
      parsedStatus = TicketStatus.submitted;
    }

    final rawMessages = json['messages'] as List<dynamic>? ?? [];
    final messages = overrideMessages ??
        rawMessages
            .map((m) => TicketMessage.fromJson(Map<String, dynamic>.from(m as Map)))
            .toList();

    final rawId = json['id'] as String?;
    final rawDiag = json['diagnosticsData'];

    return FeedbackTicket(
      id: (rawId != null && rawId.isNotEmpty) ? rawId : (documentId ?? ''),
      userId: json['userId'] as String?,
      title: json['title'] as String? ?? 'Podnět',
      category: json['category'] as String? ?? 'Chyba v aplikaci',
      description: json['description'] as String? ?? '',
      createdAt: parseFlexibleDateTime(json['createdAt']) ?? DateTime.now(),
      updatedAt: parseFlexibleDateTime(json['updatedAt']),
      status: parsedStatus,
      messages: messages,
      userEmail: json['userEmail'] as String?,
      includeDiagnostics: json['includeDiagnostics'] as bool? ?? true,
      diagnosticsData: rawDiag is Map ? Map<String, dynamic>.from(rawDiag) : null,
      fcmToken: json['fcmToken'] as String?,
      adminNote: json['adminNote'] as String?,
      pendingSync: json['pendingSync'] as bool? ?? false,
    );
  }
}
