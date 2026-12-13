/// Utilities for normalizing video URLs and deriving YouTube thumbnails.
class YoutubeUtils {
  YoutubeUtils._();

  static final RegExp _videoIdRegex = RegExp(r'^[a-zA-Z0-9_-]{11}$');

  /// Normalizes a raw URL string by trimming whitespace and prepending `https://`
  /// when no scheme is present. Returns `null` if empty or invalid.
  static Uri? normalizeVideoUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;

    final withScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(trimmed)
        ? trimmed
        : 'https://$trimmed';

    final uri = Uri.tryParse(withScheme);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  /// Extracts the 11-character YouTube video ID from standard watch, youtu.be,
  /// shorts, live, or embed URLs. Returns `null` if not a specific video URL.
  static String? extractVideoId(String rawUrl) {
    final uri = normalizeVideoUri(rawUrl);
    if (uri == null) return null;

    final host = uri.host.toLowerCase();
    final segments = uri.pathSegments;

    String? candidate;
    if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
      if (segments.isNotEmpty) {
        candidate = segments.first;
      }
    } else if (host == 'youtube.com' || host.endsWith('.youtube.com')) {
      if (uri.queryParameters['v'] != null) {
        candidate = uri.queryParameters['v'];
      } else if (segments.length >= 2 &&
          const {'shorts', 'embed', 'live', 'v'}.contains(segments.first)) {
        candidate = segments[1];
      }
    }

    if (candidate != null && _videoIdRegex.hasMatch(candidate)) {
      return candidate;
    }
    return null;
  }

  /// Resolves the best thumbnail URL: prefers explicit [customThumbnailUrl],
  /// otherwise derives `https://img.youtube.com/vi/<id>/hqdefault.jpg` from [youtubeUrl].
  static String? resolveThumbnailUrl({
    required String customThumbnailUrl,
    required String youtubeUrl,
  }) {
    final custom = normalizeVideoUri(customThumbnailUrl);
    if (custom != null) {
      return custom.toString();
    }

    final videoId = extractVideoId(youtubeUrl);
    if (videoId != null) {
      return 'https://img.youtube.com/vi/$videoId/hqdefault.jpg';
    }
    return null;
  }
}
