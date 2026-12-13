import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paragraf_do_kapsy/models/contract_model.dart';
import 'package:paragraf_do_kapsy/models/feedback_ticket_model.dart';
import 'package:paragraf_do_kapsy/models/notification_settings_model.dart';
import 'package:paragraf_do_kapsy/services/diagnostics_collector.dart';
import 'package:paragraf_do_kapsy/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    DiagnosticsCollector.clearLastError();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('paragraf/native'),
            (MethodCall call) async {
      if (call.method == 'areNotificationsEnabled') return true;
      if (call.method == 'isOnline') return false;
      return null;
    });
  });

  group('DiagnosticsCollector', () {
    test('collect returns all required anonymous keys with exact names and no PII', () async {
      final appState = AppState();
      await appState.init();
      await appState.setThemeMode(ThemeMode.dark);
      await appState.setNotificationSettings(
        const NotificationSettings(enabled: true),
      );
      await appState.addContract(
        Contract(
          id: 'secret_contract_1',
          companyName: 'Tajný Zaměstnavatel s.r.o.',
          jobTitle: 'Tajná pozice',
          contractType: ContractType.hpp,
          monthlyGrossWage: 99999,
          startDate: DateTime(2026, 1, 1),
          notes: 'Osobní poznámka s telefonem 777123456',
        ),
      );

      DiagnosticsCollector.recordError(
        StateError('Test error for user@example.com'),
        StackTrace.fromString('#0 main (package:paragraf_do_kapsy/main.dart:10:3)'),
      );

      final data = await DiagnosticsCollector.collect(
        appState: appState,
        sourceScreen: 'Detail: misto_vykonu',
        deviceInfoProvider: () async => {
          'appVersion': '1.4.2+18',
          'platform': 'Android',
          'osVersion': 'Android 15 (SDK 35)',
          'deviceModel': 'Samsung SM-S921B',
        },
        onlineCheck: () async => true,
        notificationsEnabledCheck: () async => true,
      );

      // 1. Aplikace a offline cache
      expect(data['appVersion'], '1.4.2+18');
      expect(data['buildMode'], isIn(['debug', 'profile', 'release']));
      expect(data['localLawExplanationsVersion'], isA<int>());
      expect(data['localTaxParametersVersion'], isA<int>());
      expect(data['lastSyncAt'], 'Nikdy');
      expect(data['sourceScreen'], 'Detail: misto_vykonu');
      expect(data['contractsCount'], appState.allContracts.length);

      // 2. Zařízení, displej a systém
      expect(data['platform'], 'Android');
      expect(data['osVersion'], 'Android 15 (SDK 35)');
      expect(data['deviceModel'], 'Samsung SM-S921B');
      expect(data['screenSize'], endsWith('dp'));
      expect(data['textScaleFactor'], endsWith('x'));
      expect(data['themeMode'], 'dark');
      expect(data['locale'], isA<String>());
      expect((data['locale'] as String).isNotEmpty, isTrue);
      expect(data['timezone'], isA<String>());
      expect((data['timezone'] as String).isNotEmpty, isTrue);

      // 3. Připojení, notifikace a poslední chyba
      expect(data['isOnline'], isTrue);
      expect(data['notificationsEnabled'], isTrue);
      expect(data['lastAppError'], isA<String>());
      expect((data['lastAppError'] as String).contains('user@example.com'), isFalse);
      expect((data['lastAppError'] as String).contains('[redacted-email]'), isTrue);

      // Privacy check: no contract content leaked anywhere in serialized values
      final serialized = data.values.join(' ');
      expect(serialized.contains('Tajný Zaměstnavatel'), isFalse);
      expect(serialized.contains('Tajná pozice'), isFalse);
      expect(serialized.contains('99999'), isFalse);
      expect(serialized.contains('777123456'), isFalse);
    });

    test('omits lastAppError when no error occurred and truncates long errors to <= 300 chars', () async {
      final appState = AppState();
      await appState.init();

      final withoutError = await DiagnosticsCollector.collect(
        appState: appState,
        deviceInfoProvider: () async => null,
        onlineCheck: () async => false,
        notificationsEnabledCheck: () async => false,
      );
      expect(withoutError.containsKey('lastAppError'), isFalse);
      expect(withoutError['appVersion'], DiagnosticsCollector.fallbackAppVersion);
      expect(withoutError['isOnline'], isFalse);
      expect(withoutError['notificationsEnabled'], isFalse);

      final longError = 'E' * 600;
      DiagnosticsCollector.recordError(Exception(longError));
      expect(DiagnosticsCollector.lastAppError, isNotNull);
      expect(
        DiagnosticsCollector.lastAppError!.length,
        lessThanOrEqualTo(DiagnosticsCollector.maxErrorLength),
      );
    });

    test('FeedbackTicket sets diagnosticsData to null when includeDiagnostics is false', () {
      final ticket = FeedbackTicket(
        id: 'POD-TEST12345678',
        title: 'Test',
        category: 'Jiné',
        description: 'Popis',
        createdAt: DateTime(2026, 12, 11),
        includeDiagnostics: false,
        diagnosticsData: {'appVersion': '1.0.0+1'},
      );

      final payload = ticket.toFirestoreCreateMap(userId: 'uid_1');
      expect(payload['includeDiagnostics'], isFalse);
      expect(payload['diagnosticsData'], isNull);
    });
  });
}
