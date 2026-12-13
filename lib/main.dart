import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'screens/feedback_history_screen.dart';
import 'screens/home_shell_screen.dart';
import 'services/diagnostics_collector.dart';
import 'services/firebase_bootstrap.dart';
import 'services/notification_service.dart';
import 'state/app_state.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DiagnosticsCollector.installGlobalErrorHandlers();
  await initializeDateFormatting('cs_CZ', null);

  final firebaseReady = await FirebaseBootstrap.ensureInitialized();
  if (firebaseReady) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  final appState = AppState();
  await appState.init();

  runApp(ParagrafApp(appState: appState));
}

class ParagrafApp extends StatefulWidget {
  final AppState appState;

  const ParagrafApp({super.key, required this.appState});

  @override
  State<ParagrafApp> createState() => _ParagrafAppState();
}

class _ParagrafAppState extends State<ParagrafApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<NotificationNavigationIntent>? _navSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncTheme();
    _navSub = widget.appState.notificationNavigationStream
        .listen(_handleNotificationIntent);
  }

  @override
  void dispose() {
    _navSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _handleNotificationIntent(NotificationNavigationIntent intent) {
    final nav = _navigatorKey.currentState;
    if (nav == null) return;

    nav.popUntil((route) => route.isFirst);
    switch (intent.actionType) {
      case NotificationActionType.openExplanations:
        widget.appState.setTabIndex(1);
        break;
      case NotificationActionType.openCalculator:
        widget.appState.setTabIndex(2);
        break;
      case NotificationActionType.openTicket:
        final ticketId = intent.ticketId;
        if (ticketId != null && ticketId.isNotEmpty) {
          nav.push(
            MaterialPageRoute(
              builder: (_) => FeedbackDetailScreen(
                appState: widget.appState,
                ticketId: ticketId,
              ),
            ),
          );
        } else {
          nav.push(FeedbackHistoryScreen.route(widget.appState));
        }
        break;
      case NotificationActionType.none:
        widget.appState.setTabIndex(0);
        break;
    }
  }

  @override
  void didChangePlatformBrightness() {
    setState(() {
      _syncTheme();
    });
  }

  void _syncTheme() {
    final sysDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    final isDark = widget.appState.themeMode == ThemeMode.dark ||
        (widget.appState.themeMode == ThemeMode.system && sysDark);
    AppColors.isDark = isDark;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        _syncTheme();

        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'Paragraf v kapse',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: widget.appState.themeMode,
          builder: (context, child) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            AppColors.isDark = isDark;
            return child!;
          },
          home: HomeShellScreen(appState: widget.appState),
        );
      },
    );
  }
}
