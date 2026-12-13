import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../state/app_state.dart';
import '../utils/date_formatter.dart';
import 'native_bridge_service.dart';

/// Collects strictly anonymous technical diagnostics attached to feedback tickets
/// when the user opts in (`includeDiagnostics == true`).
///
/// Never collects personal or work data (contracts content, employers, wages,
/// notes, GPS location, phone numbers, or emails).
class DiagnosticsCollector {
  DiagnosticsCollector._();

  static const String fallbackAppVersion = '1.0.0+1';
  static const int maxErrorLength = 300;

  static String? _lastAppError;
  static bool _handlersInstalled = false;

  static String? get lastAppError => _lastAppError;

  /// Installs non-destructive global error hooks to keep the latest runtime
  /// error message in memory (sanitized and truncated to [maxErrorLength] chars).
  static void installGlobalErrorHandlers() {
    if (_handlersInstalled) return;
    _handlersInstalled = true;

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      recordError(details.exception, details.stack);
      if (previousFlutterError != null) {
        previousFlutterError(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    final previousPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      recordError(error, stack);
      if (previousPlatformError != null) {
        return previousPlatformError(error, stack);
      }
      return false;
    };
  }

  /// Records and sanitizes an error message in memory.
  static void recordError(Object error, [StackTrace? stack]) {
    _lastAppError = sanitizeError(error, stack);
  }

  /// Clears stored error (useful for testing).
  static void clearLastError() {
    _lastAppError = null;
  }

  /// Sanitizes an error into a concise single-line string (<= 300 chars)
  /// without obvious personal identifiers like email addresses.
  static String sanitizeError(Object error, [StackTrace? stack]) {
    final buffer = StringBuffer(error.toString());
    if (stack != null) {
      final firstFrame = stack
          .toString()
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.isNotEmpty, orElse: () => '');
      if (firstFrame.isNotEmpty) {
        buffer.write(' | $firstFrame');
      }
    }

    var text = buffer
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        // Redact email-like tokens just in case
        .replaceAll(
          RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'),
          '[redacted-email]',
        )
        .trim();

    if (text.length > maxErrorLength) {
      text = '${text.substring(0, maxErrorLength - 1)}…';
    }
    return text;
  }

  static String currentBuildMode() {
    if (kReleaseMode) return 'release';
    if (kProfileMode) return 'profile';
    return 'debug';
  }

  static String _friendlyPlatformName() {
    if (kIsWeb) return 'Web';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    return Platform.operatingSystem;
  }

  /// Collects all anonymous diagnostic keys expected by the admin app.
  static Future<Map<String, dynamic>> collect({
    required AppState appState,
    String sourceScreen = 'Nastavení',
    BuildContext? context,
    Future<Map<String, String>?> Function()? deviceInfoProvider,
    Future<bool> Function()? onlineCheck,
    Future<bool> Function()? notificationsEnabledCheck,
  }) async {
    // Capture MediaQuery metrics synchronously before any async gaps.
    Size? logicalSize;
    double textScale = 1.0;

    if (context != null) {
      logicalSize = MediaQuery.maybeSizeOf(context);
      final scaler = MediaQuery.maybeTextScalerOf(context);
      if (scaler != null) {
        textScale = scaler.scale(1.0);
      }
    }

    final nativeInfo = await (deviceInfoProvider ?? NativeBridgeService.getDeviceAndAppInfo)();
    final isOnline = await (onlineCheck ?? NativeBridgeService.isInternetConnected)();
    final systemNotifEnabled =
        await (notificationsEnabledCheck ?? NativeBridgeService.areNotificationsEnabled)();

    final appVersion = (nativeInfo?['appVersion']?.isNotEmpty == true)
        ? nativeInfo!['appVersion']!
        : fallbackAppVersion;

    final platform = (nativeInfo?['platform']?.isNotEmpty == true)
        ? nativeInfo!['platform']!
        : _friendlyPlatformName();

    final osVersion = (nativeInfo?['osVersion']?.isNotEmpty == true)
        ? nativeInfo!['osVersion']!
        : (kIsWeb ? 'Web' : Platform.operatingSystemVersion);

    final deviceModel = (nativeInfo?['deviceModel']?.isNotEmpty == true)
        ? nativeInfo!['deviceModel']!
        : platform;

    if (logicalSize == null) {
      final views = PlatformDispatcher.instance.views;
      if (views.isNotEmpty) {
        final view = views.first;
        if (view.devicePixelRatio > 0) {
          logicalSize = view.physicalSize / view.devicePixelRatio;
        }
      }
      textScale = PlatformDispatcher.instance.textScaleFactor;
    }

    final screenSize = logicalSize != null
        ? '${logicalSize.width.round()}x${logicalSize.height.round()} dp'
        : 'Neznámé';

    final textScaleFactor = '${textScale.toStringAsFixed(2)}x';

    final localeObj = PlatformDispatcher.instance.locale;
    final localeStr = localeObj.countryCode != null && localeObj.countryCode!.isNotEmpty
        ? '${localeObj.languageCode}_${localeObj.countryCode}'
        : localeObj.languageCode;

    final tzName = DateTime.now().timeZoneName;
    final timezone = tzName.isNotEmpty
        ? tzName
        : 'UTC${DateTime.now().timeZoneOffset.inHours >= 0 ? '+' : ''}${DateTime.now().timeZoneOffset.inHours}';

    final lastSyncStr = appState.lastSyncAt != null
        ? CzechDateFormatter.formatDateTime(appState.lastSyncAt!)
        : 'Nikdy';

    final notificationsEnabled =
        appState.notificationSettings.enabled && systemNotifEnabled;

    return <String, dynamic>{
      // 1. Aplikace a offline cache
      'appVersion': appVersion,
      'buildMode': currentBuildMode(),
      'localLawExplanationsVersion': appState.lawExplanationsVersion,
      'localTaxParametersVersion': appState.taxParametersVersion,
      'lastSyncAt': lastSyncStr,
      'sourceScreen': sourceScreen,
      'contractsCount': appState.allContracts.length,
      // 2. Zařízení, displej a systém
      'platform': platform,
      'osVersion': osVersion,
      'deviceModel': deviceModel,
      'screenSize': screenSize,
      'textScaleFactor': textScaleFactor,
      'themeMode': appState.themeMode.name,
      'locale': localeStr,
      'timezone': timezone,
      // 3. Připojení, notifikace a poslední chyba
      'isOnline': isOnline,
      'notificationsEnabled': notificationsEnabled,
      if (_lastAppError != null) 'lastAppError': _lastAppError,
    };
  }
}
