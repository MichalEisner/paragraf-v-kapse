import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart' hide NotificationSettings;
import '../models/notification_settings_model.dart';
import 'firebase_bootstrap.dart';
import 'native_bridge_service.dart';

enum NotificationActionType {
  openExplanations,
  openCalculator,
  openTicket,
  none,
}

class NotificationNavigationIntent {
  final NotificationActionType actionType;
  final String? ticketId;

  const NotificationNavigationIntent({
    required this.actionType,
    this.ticketId,
  });

  static NotificationNavigationIntent fromData(Map<String, dynamic> data) {
    final rawAction = data['actionType'] as String? ?? 'none';
    final ticketId = data['ticketId'] as String?;

    switch (rawAction) {
      case 'open_explanations':
        return const NotificationNavigationIntent(
          actionType: NotificationActionType.openExplanations,
        );
      case 'open_calculator':
        return const NotificationNavigationIntent(
          actionType: NotificationActionType.openCalculator,
        );
      case 'open_ticket':
        return NotificationNavigationIntent(
          actionType: NotificationActionType.openTicket,
          ticketId: ticketId,
        );
      default:
        return const NotificationNavigationIntent(
          actionType: NotificationActionType.none,
        );
    }
  }
}

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await FirebaseBootstrap.ensureInitialized();
}

class NotificationService {
  static const String updatesChannelId = 'paragraf_updates';
  static const String topicAllUsers = 'all_users';
  static const String topicLawUpdates = 'law_updates';
  static const String topicCalculatorUpdates = 'calculator_updates';

  bool _initialized = false;
  String? _cachedToken;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onOpenedAppSub;
  StreamSubscription<String>? _onTokenRefreshSub;

  void Function(NotificationNavigationIntent intent)? _onNavigate;

  String? get cachedToken => _cachedToken;

  Future<void> init({
    required NotificationSettings settings,
    required void Function(NotificationNavigationIntent intent) onNavigate,
    bool requestPermissionOnStartup = false,
    Future<void> Function(bool granted)? onStartupPermissionResult,
  }) async {
    _onNavigate = onNavigate;

    await NativeBridgeService.ensureUpdatesChannel();
    NativeBridgeService.setNotificationTapHandler((actionType, ticketId) {
      _onNavigate?.call(
        NotificationNavigationIntent.fromData({
          'actionType': actionType,
          'ticketId': ?ticketId,
        }),
      );
    });

    final initialNativeTap = await NativeBridgeService.getInitialNotificationTap();
    if (initialNativeTap != null && initialNativeTap['actionType'] != null) {
      _onNavigate?.call(
        NotificationNavigationIntent.fromData({
          'actionType': initialNativeTap['actionType'],
          if (initialNativeTap['ticketId'] != null)
            'ticketId': initialNativeTap['ticketId'],
        }),
      );
    }

    final firebaseReady = await FirebaseBootstrap.ensureInitialized();
    if (!firebaseReady || _initialized) return;

    try {
      final messaging = FirebaseMessaging.instance;
      var effectiveSettings = settings;

      if (requestPermissionOnStartup) {
        // Request runtime permission only once on first launch via FCM (which triggers
        // Android 13+ POST_NOTIFICATIONS dialog once without a duplicate native prompt).
        final permResult = await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        final granted =
            permResult.authorizationStatus == AuthorizationStatus.authorized ||
            permResult.authorizationStatus == AuthorizationStatus.provisional;
        if (onStartupPermissionResult != null) {
          await onStartupPermissionResult(granted);
        }
        effectiveSettings = settings.copyWith(enabled: granted);
      }

      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      _cachedToken = await messaging.getToken().timeout(
            const Duration(seconds: 4),
            onTimeout: () => null,
          );

      _onTokenRefreshSub = messaging.onTokenRefresh.listen((token) {
        _cachedToken = token;
      });

      _onMessageSub = FirebaseMessaging.onMessage.listen((message) {
        final title = message.notification?.title ??
            message.data['title'] as String? ??
            'Paragraf v kapse';
        final body = message.notification?.body ??
            message.data['body'] as String? ??
            '';
        if (body.isNotEmpty || title.isNotEmpty) {
          NativeBridgeService.showSystemNotification(
            title: title,
            body: body,
            channelId: updatesChannelId,
            actionType: message.data['actionType'] as String?,
            ticketId: message.data['ticketId'] as String?,
          );
        }
      });

      _onOpenedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        _handleRemoteMessageTap(message);
      });

      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _handleRemoteMessageTap(initialMessage);
      }

      await syncTopicSubscriptions(effectiveSettings);
      _initialized = true;
    } catch (_) {
      // Offline or unconfigured Firebase environment - keep offline-first behavior.
    }
  }

  void _handleRemoteMessageTap(RemoteMessage message) {
    final intent = NotificationNavigationIntent.fromData(message.data);
    _onNavigate?.call(intent);
  }

  /// Returns current FCM token when available and notifications are permitted.
  Future<String?> getTokenIfPermitted(NotificationSettings settings) async {
    if (!FirebaseBootstrap.isAvailable) return null;
    try {
      final permissionGranted =
          settings.enabled || await NativeBridgeService.areNotificationsEnabled();
      if (!permissionGranted) return null;
      _cachedToken ??= await FirebaseMessaging.instance
          .getToken()
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
      return _cachedToken;
    } catch (_) {
      return null;
    }
  }

  /// Synchronizes FCM topic subscriptions (`all_users`, `law_updates`, `calculator_updates`).
  /// When global notifications are disabled, unsubscribes from all remote topics.
  Future<void> syncTopicSubscriptions(NotificationSettings settings) async {
    if (!FirebaseBootstrap.isAvailable) return;
    try {
      final online = await NativeBridgeService.isInternetConnected();
      if (!online) return;

      final messaging = FirebaseMessaging.instance;
      if (!settings.enabled) {
        await messaging.unsubscribeFromTopic(topicAllUsers);
        await messaging.unsubscribeFromTopic(topicLawUpdates);
        await messaging.unsubscribeFromTopic(topicCalculatorUpdates);
        return;
      }

      await messaging.subscribeToTopic(topicAllUsers);

      if (settings.lawUpdatesTopic) {
        await messaging.subscribeToTopic(topicLawUpdates);
      } else {
        await messaging.unsubscribeFromTopic(topicLawUpdates);
      }

      if (settings.calculatorUpdatesTopic) {
        await messaging.subscribeToTopic(topicCalculatorUpdates);
      } else {
        await messaging.unsubscribeFromTopic(topicCalculatorUpdates);
      }
    } catch (_) {}
  }

  void dispose() {
    _onMessageSub?.cancel();
    _onOpenedAppSub?.cancel();
    _onTokenRefreshSub?.cancel();
  }
}
