import 'dart:io';
import 'package:flutter/services.dart';

class LocalBackupFileInfo {
  final File? file;
  final String? contentUri;
  final String name;
  final DateTime modifiedAt;
  final int sizeBytes;

  const LocalBackupFileInfo({
    this.file,
    this.contentUri,
    required this.name,
    required this.modifiedAt,
    required this.sizeBytes,
  });

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
  }

  Future<String> readContent() async {
    if (contentUri != null) {
      final text = await NativeBridgeService.readBackupUri(contentUri!);
      if (text != null) return text;
    }
    if (file != null) {
      return await file!.readAsString();
    }
    throw const FileSystemException('Soubor zálohy se nepodařilo přečíst.');
  }
}

class PickedBackupFile {
  final String name;
  final String content;

  const PickedBackupFile({
    required this.name,
    required this.content,
  });
}

class NativeBridgeService {
  static const MethodChannel _channel = MethodChannel('paragraf/native');
  static const String updatesChannelId = 'paragraf_updates';
  static void Function(String actionType, String? ticketId)? _notificationTapHandler;

  /// For testing and manual simulation of offline mode
  static bool? simulatedOnline;

  /// Registers a callback for taps on foreground notifications shown natively.
  static void setNotificationTapHandler(
    void Function(String actionType, String? ticketId) handler,
  ) {
    _notificationTapHandler = handler;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationTap') {
        final args = call.arguments;
        if (args is Map) {
          final actionType = args['actionType'] as String? ?? 'none';
          final ticketId = args['ticketId'] as String?;
          _notificationTapHandler?.call(actionType, ticketId);
        }
      }
    });
  }

  /// Reads notification tap extras if app was cold-started from a native notification.
  static Future<Map<String, String?>?> getInitialNotificationTap() async {
    try {
      final res = await _channel
          .invokeMethod<Map>('getInitialNotificationTap')
          .timeout(const Duration(milliseconds: 500));
      if (res != null) {
        return {
          'actionType': res['actionType'] as String?,
          'ticketId': res['ticketId'] as String?,
        };
      }
    } catch (_) {}
    return null;
  }

  /// Ensures Android notification channels (including `paragraf_updates`) exist.
  static Future<bool> ensureUpdatesChannel() async {
    try {
      final res = await _channel
          .invokeMethod<bool>('ensureUpdatesChannel')
          .timeout(const Duration(milliseconds: 500));
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns anonymous Android app & device info (appVersion, platform, osVersion, deviceModel).
  static Future<Map<String, String>?> getDeviceAndAppInfo() async {
    try {
      final res = await _channel
          .invokeMethod<Map>('getDeviceAndAppInfo')
          .timeout(const Duration(milliseconds: 500));
      if (res != null) {
        return res.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
      }
    } catch (_) {}
    return null;
  }

  /// Checks whether device has active internet access (via native ConnectivityManager or DNS lookup)
  static Future<bool> isInternetConnected() async {
    if (simulatedOnline != null) {
      return simulatedOnline!;
    }

    try {
      final res = await _channel.invokeMethod<bool>('isOnline')
          .timeout(const Duration(milliseconds: 500));
      if (res != null) return res;
    } catch (_) {}

    // Fallback: Dart socket DNS lookup
    try {
      final result = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Checks if system notifications are currently enabled
  static Future<bool> areNotificationsEnabled() async {
    try {
      final res = await _channel.invokeMethod<bool>('areNotificationsEnabled')
          .timeout(const Duration(milliseconds: 500));
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Requests Android 13+ (API 33+) POST_NOTIFICATIONS runtime permission from the user.
  /// Does not use a short timeout because the user needs time to respond to the OS dialog.
  static Future<bool> requestNotificationPermission() async {
    try {
      final res = await _channel.invokeMethod<bool>('requestNotificationPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the system notification settings for this application
  static Future<void> openNotificationSettings() async {
    try {
      await _channel.invokeMethod<bool>('openNotificationSettings')
          .timeout(const Duration(milliseconds: 500));
    } catch (_) {}
  }

  /// Displays immediate native Android notification in status bar and drawer
  static Future<bool> showSystemNotification({
    required String title,
    required String body,
    String? channelId,
    String? actionType,
    String? ticketId,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('showNotification', {
        'title': title,
        'body': body,
        'channelId': ?channelId,
        'actionType': ?actionType,
        'ticketId': ?ticketId,
      }).timeout(const Duration(milliseconds: 500));
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Schedules a native AlarmManager alarm that wakes up Android and fires even when the app is closed.
  static Future<bool> scheduleBackgroundAlarm({
    required int id,
    required DateTime scheduledDate,
    required String title,
    required String body,
    String? contractId,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('scheduleAlarm', {
        'id': id,
        'triggerTimeMillis': scheduledDate.millisecondsSinceEpoch,
        'title': title,
        'body': body,
        'contractId': ?contractId,
      }).timeout(const Duration(seconds: 1));
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Cancels a scheduled background alarm by id
  static Future<bool> cancelBackgroundAlarm(int id) async {
    try {
      final res = await _channel.invokeMethod<bool>('cancelAlarm', {
        'id': id,
      }).timeout(const Duration(seconds: 1));
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Cancels all scheduled background alarms
  static Future<bool> cancelAllBackgroundAlarms() async {
    try {
      final res = await _channel.invokeMethod<bool>('cancelAllAlarms')
          .timeout(const Duration(seconds: 1));
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Gets diagnostic list of currently scheduled native background alarms
  static Future<List<Map<String, dynamic>>> getScheduledBackgroundAlarms() async {
    try {
      final res = await _channel.invokeListMethod<Map>('getScheduledAlarms')
          .timeout(const Duration(seconds: 1));
      if (res != null) {
        return res.map((item) => Map<String, dynamic>.from(item)).toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  /// Saves encrypted backup into Android Downloads via MediaStore (works on Android 10+).
  static Future<String?> saveBackupFileToDownloads({
    required String fileName,
    required String content,
  }) async {
    try {
      final savedPath = await _channel.invokeMethod<String>('saveBackupToDownloads', {
        'fileName': fileName,
        'content': content,
      });
      return savedPath;
    } catch (_) {
      return null;
    }
  }

  /// Reads a backup file via Android ContentResolver URI or local file path.
  static Future<String?> readBackupUri(String uri) async {
    try {
      return await _channel.invokeMethod<String>('readBackupUri', {'uri': uri});
    } catch (_) {
      return null;
    }
  }

  /// Opens native Android system file picker (ACTION_OPEN_DOCUMENT) and returns file name + content.
  /// No short timeout is applied so the user has time to browse and select a file.
  static Future<PickedBackupFile?> pickBackupFile() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('pickBackupFile');
      if (raw is Map) {
        final content = raw['content'] as String?;
        final name = raw['name'] as String? ?? 'Vybraný soubor ze zařízení';
        if (content != null && content.isNotEmpty) {
          return PickedBackupFile(name: name, content: content);
        }
      } else if (raw is String && raw.isNotEmpty) {
        return PickedBackupFile(
          name: 'Vybraný soubor ze zařízení',
          content: raw,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Backwards-compatible helper returning only the picked file content.
  static Future<String?> pickBackupFileContent() async {
    final picked = await pickBackupFile();
    return picked?.content;
  }

  /// Searches Android Downloads (via MediaStore + filesystem fallback) for `.paragraf` backup files.
  static Future<List<LocalBackupFileInfo>> findLocalBackupFiles() async {
    final results = <LocalBackupFileInfo>[];
    final seenKeys = <String>{};

    // 1. Native Android MediaStore.Downloads + Downloads folder scan
    try {
      final nativeList = await _channel
          .invokeListMethod<Map>('findBackupFilesInDownloads')
          .timeout(const Duration(seconds: 3));
      if (nativeList != null) {
        for (final item in nativeList) {
          final uri = item['uri'] as String?;
          final name = item['name'] as String?;
          final size = (item['sizeBytes'] as num?)?.toInt() ?? 0;
          final modMs = (item['modifiedAtMillis'] as num?)?.toInt() ?? 0;
          if (uri != null && name != null) {
            final key = '${name.toLowerCase()}_$size';
            if (seenKeys.add(key)) {
              results.add(LocalBackupFileInfo(
                contentUri: uri,
                name: name,
                modifiedAt: DateTime.fromMillisecondsSinceEpoch(modMs),
                sizeBytes: size,
              ));
            }
          }
        }
      }
    } catch (_) {}

    // 2. Dart filesystem fallback (older Androids / desktop / tests)
    final candidateDirs = <Directory>[
      Directory('/storage/emulated/0/Download'),
      Directory.current,
    ];

    for (final dir in candidateDirs) {
      try {
        if (await dir.exists()) {
          final entities = dir.listSync();
          for (final entity in entities) {
            if (entity is File && entity.path.toLowerCase().endsWith('.paragraf')) {
              try {
                final stat = await entity.stat();
                final name = entity.path.split(RegExp(r'[/\\]')).last;
                final key = '${name.toLowerCase()}_${stat.size}';
                if (seenKeys.add(key)) {
                  results.add(LocalBackupFileInfo(
                    file: entity,
                    name: name,
                    modifiedAt: stat.modified,
                    sizeBytes: stat.size,
                  ));
                }
              } catch (_) {}
            }
          }
        }
      } catch (_) {}
    }

    results.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return results;
  }
}
