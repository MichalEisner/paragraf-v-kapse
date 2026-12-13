import '../utils/firestore_parsers.dart';

class LawExplanation {
  final String id;
  final String title;
  final String statuteRef;
  final String shortStatute;
  final String category;
  final String practicalMeaning;
  final String employerTrick;
  final String fullStatuteText;
  final String videoTitle;
  final String videoDuration;
  final String videoThumbnailUrl;
  final String youtubeUrl;
  final String safeClauseSuggestion;
  final bool isPublished;
  final int sortOrder;
  final int version;
  final DateTime? updatedAt;

  const LawExplanation({
    required this.id,
    required this.title,
    required this.statuteRef,
    required this.shortStatute,
    required this.category,
    required this.practicalMeaning,
    required this.employerTrick,
    required this.fullStatuteText,
    required this.videoTitle,
    required this.videoDuration,
    this.videoThumbnailUrl = '',
    this.youtubeUrl = 'https://www.youtube.com',
    this.safeClauseSuggestion = '',
    this.isPublished = true,
    this.sortOrder = 0,
    this.version = 1,
    this.updatedAt,
  });

  factory LawExplanation.fromJson(
    Map<String, dynamic> json, {
    String? documentId,
  }) {
    final rawId = json['id'] as String?;
    return LawExplanation(
      id: (rawId != null && rawId.isNotEmpty) ? rawId : (documentId ?? ''),
      title: json['title'] as String? ?? '',
      statuteRef: json['statuteRef'] as String? ?? '',
      shortStatute: json['shortStatute'] as String? ?? '',
      category: json['category'] as String? ?? 'Povinné náležitosti',
      practicalMeaning: json['practicalMeaning'] as String? ?? '',
      employerTrick: json['employerTrick'] as String? ?? '',
      fullStatuteText: json['fullStatuteText'] as String? ?? '',
      videoTitle: json['videoTitle'] as String? ?? '',
      videoDuration: json['videoDuration'] as String? ?? '',
      videoThumbnailUrl: json['videoThumbnailUrl'] as String? ?? '',
      youtubeUrl: (json['youtubeUrl'] as String?)?.isNotEmpty == true
          ? json['youtubeUrl'] as String
          : 'https://www.youtube.com',
      safeClauseSuggestion: json['safeClauseSuggestion'] as String? ?? '',
      isPublished: json['isPublished'] as bool? ?? true,
      sortOrder: parseFlexibleInt(json['sortOrder']),
      version: parseFlexibleInt(json['version'], fallback: 1),
      updatedAt: parseFlexibleDateTime(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'statuteRef': statuteRef,
        'shortStatute': shortStatute,
        'category': category,
        'practicalMeaning': practicalMeaning,
        'employerTrick': employerTrick,
        'fullStatuteText': fullStatuteText,
        'videoTitle': videoTitle,
        'videoDuration': videoDuration,
        'videoThumbnailUrl': videoThumbnailUrl,
        'youtubeUrl': youtubeUrl,
        'safeClauseSuggestion': safeClauseSuggestion,
        'isPublished': isPublished,
        'sortOrder': sortOrder,
        'version': version,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  LawExplanation copyWith({
    String? id,
    String? title,
    String? statuteRef,
    String? shortStatute,
    String? category,
    String? practicalMeaning,
    String? employerTrick,
    String? fullStatuteText,
    String? videoTitle,
    String? videoDuration,
    String? videoThumbnailUrl,
    String? youtubeUrl,
    String? safeClauseSuggestion,
    bool? isPublished,
    int? sortOrder,
    int? version,
    DateTime? updatedAt,
  }) {
    return LawExplanation(
      id: id ?? this.id,
      title: title ?? this.title,
      statuteRef: statuteRef ?? this.statuteRef,
      shortStatute: shortStatute ?? this.shortStatute,
      category: category ?? this.category,
      practicalMeaning: practicalMeaning ?? this.practicalMeaning,
      employerTrick: employerTrick ?? this.employerTrick,
      fullStatuteText: fullStatuteText ?? this.fullStatuteText,
      videoTitle: videoTitle ?? this.videoTitle,
      videoDuration: videoDuration ?? this.videoDuration,
      videoThumbnailUrl: videoThumbnailUrl ?? this.videoThumbnailUrl,
      youtubeUrl: youtubeUrl ?? this.youtubeUrl,
      safeClauseSuggestion: safeClauseSuggestion ?? this.safeClauseSuggestion,
      isPublished: isPublished ?? this.isPublished,
      sortOrder: sortOrder ?? this.sortOrder,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
