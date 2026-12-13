import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paragraf_do_kapsy/models/feedback_ticket_model.dart';
import 'package:paragraf_do_kapsy/models/law_explanation_model.dart';
import 'package:paragraf_do_kapsy/models/notification_settings_model.dart';
import 'package:paragraf_do_kapsy/models/sync_manifest_model.dart';
import 'package:paragraf_do_kapsy/models/tax_parameters_model.dart';
import 'package:paragraf_do_kapsy/services/feedback_remote_service.dart';
import 'package:paragraf_do_kapsy/services/law_data_service.dart';
import 'package:paragraf_do_kapsy/services/local_storage_service.dart';
import 'package:paragraf_do_kapsy/services/notification_service.dart';
import 'package:paragraf_do_kapsy/services/sync_service.dart';
import 'package:paragraf_do_kapsy/utils/youtube_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSyncRemoteDataSource implements SyncRemoteDataSource {
  SyncManifest? manifest;
  List<LawExplanation> explanations;
  TaxParameters? taxParameters;
  bool throwOnFetch;

  int manifestCalls = 0;
  int lawsCalls = 0;
  int taxCalls = 0;

  _FakeSyncRemoteDataSource({
    this.manifest,
    this.explanations = const [],
    this.taxParameters,
    this.throwOnFetch = false,
  });

  @override
  Future<SyncManifest?> fetchSyncManifest(Duration timeout) async {
    manifestCalls++;
    if (throwOnFetch) throw Exception('Network timeout');
    return manifest;
  }

  @override
  Future<List<LawExplanation>> fetchPublishedLawExplanations(
    Duration timeout,
  ) async {
    lawsCalls++;
    if (throwOnFetch) throw Exception('Network timeout');
    return explanations;
  }

  @override
  Future<TaxParameters?> fetchTaxParameters(Duration timeout) async {
    taxCalls++;
    if (throwOnFetch) throw Exception('Network timeout');
    return taxParameters;
  }
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  group('Firestore & JSON model parsing', () {
    test('SyncManifest parses Timestamp and version comparison works', () {
      final now = DateTime(2026, 12, 10, 14, 30);
      final manifest = SyncManifest.fromJson({
        'lawExplanationsVersion': 4,
        'taxParametersVersion': 2,
        'lastUpdatedAt': Timestamp.fromDate(now),
      });

      expect(manifest.lawExplanationsVersion, 4);
      expect(manifest.taxParametersVersion, 2);
      expect(manifest.lastUpdatedAt, now);
      expect(manifest.needsLawExplanationsUpdate(3), isTrue);
      expect(manifest.needsLawExplanationsUpdate(4), isFalse);
      expect(manifest.needsTaxParametersUpdate(1), isTrue);
      expect(manifest.needsTaxParametersUpdate(2), isFalse);
    });

    test('LawExplanation parses Firestore fields and Timestamp safely', () {
      final updated = DateTime(2026, 11, 20, 9, 15);
      final item = LawExplanation.fromJson({
        'title': 'Výpovědní doba',
        'statuteRef': '§ 51 Zákoníku práce',
        'shortStatute': '§ 51',
        'category': 'Doplňková ujednání',
        'practicalMeaning': 'Výpovědní doba činí nejméně 2 měsíce.',
        'employerTrick': 'Snaha o zkrácení výpovědní doby jen pro zaměstnavatele.',
        'fullStatuteText': 'Výpovědní doba musí být stejná pro obě strany.',
        'videoTitle': 'Výpovědní doba v praxi',
        'videoDuration': '3:10 min',
        'videoThumbnailUrl': 'https://example.com/thumb.jpg',
        'youtubeUrl': 'https://youtube.com/watch?v=abc',
        'safeClauseSuggestion': 'Výpovědní doba činí 2 měsíce.',
        'isPublished': true,
        'sortOrder': 5,
        'version': 3,
        'updatedAt': Timestamp.fromDate(updated),
      }, documentId: 'vypovedni_doba');

      expect(item.id, 'vypovedni_doba');
      expect(item.title, 'Výpovědní doba');
      expect(item.isPublished, isTrue);
      expect(item.sortOrder, 5);
      expect(item.version, 3);
      expect(item.updatedAt, updated);

      final roundTrip = LawExplanation.fromJson(item.toJson());
      expect(roundTrip.id, 'vypovedni_doba');
      expect(roundTrip.sortOrder, 5);
      expect(roundTrip.updatedAt, updated);
    });

    test('TaxParameters parses admin config numbers and metadata', () {
      final effective = DateTime(2027, 1, 1);
      final updated = DateTime(2026, 12, 1);
      final params = TaxParameters.fromJson({
        'dppThreshold': 11500,
        'dpcThreshold': 4500,
        'socialInsuranceRate': 0.071,
        'healthInsuranceRate': 0.045,
        'taxRate': 0.15,
        'basicTaxRelief': 2570,
        'child1Relief': 1267,
        'child2Relief': 1860,
        'child3PlusRelief': 2320,
        'disability12Relief': 210,
        'disability3Relief': 420,
        'ztpRelief': 1345,
        'effectiveFrom': Timestamp.fromDate(effective),
        'version': 7,
        'updatedAt': Timestamp.fromDate(updated),
        'changeNote': 'Nový limit DPP pro rok 2027',
      });

      expect(params.dppThreshold, 11500.0);
      expect(params.version, 7);
      expect(params.effectiveFrom, effective);
      expect(params.updatedAt, updated);
      expect(params.changeNote, 'Nový limit DPP pro rok 2027');

      final roundTrip = TaxParameters.fromJson(params.toJson());
      expect(roundTrip.dppThreshold, 11500.0);
      expect(roundTrip.changeNote, 'Nový limit DPP pro rok 2027');
    });

    test('NotificationSettings persists FCM topic toggles', () {
      const settings = NotificationSettings(
        enabled: true,
        lawUpdatesTopic: false,
        calculatorUpdatesTopic: true,
      );
      final restored = NotificationSettings.fromJson(settings.toJson());
      expect(restored.enabled, isTrue);
      expect(restored.lawUpdatesTopic, isFalse);
      expect(restored.calculatorUpdatesTopic, isTrue);
    });
  });

  group('FeedbackTicket Firestore payload', () {
    test('toFirestoreCreateMap matches firestore.rules requirements and omits adminNote', () {
      final ticket = FeedbackTicket(
        id: 'POD-12345',
        title: 'Chyba u DPP',
        category: 'Chyba v aplikaci',
        description: 'Popis problému',
        createdAt: DateTime(2026, 12, 10),
        status: TicketStatus.inProgress, // must be forced to submitted on create
        userEmail: '  uzivatel@example.cz  ',
        includeDiagnostics: true,
        adminNote: 'Should not be sent',
      );

      final payload = ticket.toFirestoreCreateMap(
        userId: 'anon_uid_999',
        fcmToken: 'fcm_tok_abc',
        diagnosticsData: {'appVersion': '1.0.0', 'os': 'android', 'device': 'API 35'},
      );

      expect(payload['id'], 'POD-12345');
      expect(payload['userId'], 'anon_uid_999');
      expect(payload['title'], 'Chyba u DPP');
      expect(payload['category'], 'Chyba v aplikaci');
      expect(payload['description'], 'Popis problému');
      expect(payload['status'], 'submitted');
      expect(payload['userEmail'], 'uzivatel@example.cz');
      expect(payload['includeDiagnostics'], isTrue);
      expect(payload['diagnosticsData'], {
        'appVersion': '1.0.0',
        'os': 'android',
        'device': 'API 35',
      });
      expect(payload['fcmToken'], 'fcm_tok_abc');
      expect(payload['createdAt'], isA<FieldValue>());
      expect(payload['updatedAt'], isA<FieldValue>());
      expect(payload.containsKey('adminNote'), isFalse);
    });

    test('toFirestoreCreateMap sets userEmail and diagnosticsData to null when omitted', () {
      final ticket = FeedbackTicket(
        id: 'POD-00001',
        title: 'Návrh',
        category: 'Návrh na zlepšení',
        description: 'Přidat widget',
        createdAt: DateTime(2026, 12, 10),
        userEmail: '   ',
        includeDiagnostics: false,
      );

      final payload = ticket.toFirestoreCreateMap(
        userId: 'anon_uid_1',
        fcmToken: null,
        diagnosticsData: {'appVersion': '1.0.0'},
      );

      expect(payload['userEmail'], isNull);
      expect(payload['includeDiagnostics'], isFalse);
      expect(payload['diagnosticsData'], isNull);
      expect(payload['fcmToken'], isNull);
      expect(payload.containsKey('adminNote'), isFalse);
    });

    test('TicketMessage toFirestoreCreateMap formats user reply correctly', () {
      final msg = TicketMessage(
        id: 'msg_1',
        sender: 'user',
        senderName: 'Uživatel',
        text: 'Děkuji za odpověď',
        timestamp: DateTime(2026, 12, 10),
      );

      final payload = msg.toFirestoreCreateMap();
      expect(payload['id'], 'msg_1');
      expect(payload['sender'], 'user');
      expect(payload['senderName'], 'Uživatel');
      expect(payload['text'], 'Děkuji za odpověď');
      expect(payload['timestamp'], isA<FieldValue>());
    });

    test('generateTicketId and generateMessageId produce unique formatted IDs', () {
      final ticketIds = <String>{};
      final messageIds = <String>{};
      final ticketPattern = RegExp(r'^POD-[A-HJ-NP-Z2-9]{12}$');
      final messagePattern = RegExp(r'^msg_\d+_[A-HJ-NP-Z2-9]{8}$');

      for (var i = 0; i < 1000; i++) {
        final tid = FeedbackRemoteService.generateTicketId();
        final mid = FeedbackRemoteService.generateMessageId();
        expect(ticketPattern.hasMatch(tid), isTrue);
        expect(messagePattern.hasMatch(mid), isTrue);
        ticketIds.add(tid);
        messageIds.add(mid);
      }

      expect(ticketIds.length, 1000);
      expect(messageIds.length, 1000);
    });
  });

  group('SyncService offline-first & sync_manifest logic', () {
    test('First offline launch falls back to built-in explanations and default TaxParameters', () async {
      final remote = _FakeSyncRemoteDataSource();
      final service = SyncService(
        storage: LocalStorageService(),
        remote: remote,
        isOnlineCheck: () async => false,
        ensureFirebaseReady: () async => false,
      );

      final result = await service.syncIfNeeded();
      expect(result.syncedFromRemote, isFalse);
      expect(result.explanations.length, LawDataService.explanations.length);
      expect(result.taxParameters.dppThreshold, const TaxParameters().dppThreshold);
      expect(remote.manifestCalls, 0);
    });

    test('Downloads updates when remote manifest versions are newer and serves them offline later', () async {
      final storage = LocalStorageService();
      final remoteLaw = LawExplanation(
        id: 'novy_paragraf',
        title: 'Dovolená u dohod',
        statuteRef: '§ 77 odst. 2 Zákoníku práce',
        shortStatute: '§ 77',
        category: 'Dohody',
        practicalMeaning: 'Nárok na dovolenou vzniká i u DPP a DPČ.',
        employerTrick: 'Tvrzení, že dohodáři nemají nárok na dovolenou.',
        fullStatuteText: 'Zaměstnanci pracujícímu na dohodu vzniká právo na dovolenou.',
        videoTitle: 'Dovolená na DPP/DPČ',
        videoDuration: '3:00 min',
        sortOrder: 1,
        version: 2,
      );
      const remoteTax = TaxParameters(dppThreshold: 11000.0, version: 3);

      final remote = _FakeSyncRemoteDataSource(
        manifest: const SyncManifest(
          lawExplanationsVersion: 2,
          taxParametersVersion: 3,
        ),
        explanations: [remoteLaw],
        taxParameters: remoteTax,
      );

      final onlineService = SyncService(
        storage: storage,
        remote: remote,
        isOnlineCheck: () async => true,
        ensureFirebaseReady: () async => true,
      );

      final sync1 = await onlineService.syncIfNeeded();
      expect(sync1.syncedFromRemote, isTrue);
      expect(sync1.lawExplanationsUpdated, isTrue);
      expect(sync1.taxParametersUpdated, isTrue);
      expect(sync1.explanations.single.id, 'novy_paragraf');
      expect(sync1.taxParameters.dppThreshold, 11000.0);
      expect(remote.manifestCalls, 1);
      expect(remote.lawsCalls, 1);
      expect(remote.taxCalls, 1);

      // Second sync with same versions must NOT re-download laws or tax params
      final sync2 = await onlineService.syncIfNeeded();
      expect(sync2.lawExplanationsUpdated, isFalse);
      expect(sync2.taxParametersUpdated, isFalse);
      expect(remote.manifestCalls, 2);
      expect(remote.lawsCalls, 1);
      expect(remote.taxCalls, 1);

      // Subsequent offline launch reads cached updated data
      final offlineService = SyncService(
        storage: storage,
        remote: _FakeSyncRemoteDataSource(throwOnFetch: true),
        isOnlineCheck: () async => false,
        ensureFirebaseReady: () async => true,
      );
      final offlineData = await offlineService.loadOfflineData();
      expect(offlineData.lawVersion, 2);
      expect(offlineData.taxVersion, 3);
      expect(offlineData.explanations.single.id, 'novy_paragraf');
      expect(offlineData.taxParameters.dppThreshold, 11000.0);
    });

    test('Remote fetch failure gracefully returns cached/default offline data', () async {
      final service = SyncService(
        storage: LocalStorageService(),
        remote: _FakeSyncRemoteDataSource(throwOnFetch: true),
        isOnlineCheck: () async => true,
        ensureFirebaseReady: () async => true,
      );

      final result = await service.syncIfNeeded();
      expect(result.syncedFromRemote, isFalse);
      expect(result.explanations.length, LawDataService.explanations.length);
      expect(result.taxParameters.dppThreshold, const TaxParameters().dppThreshold);
    });
  });

  group('NotificationNavigationIntent parsing', () {
    test('Parses all supported actionType payloads', () {
      expect(
        NotificationNavigationIntent.fromData({'actionType': 'open_explanations'}).actionType,
        NotificationActionType.openExplanations,
      );
      expect(
        NotificationNavigationIntent.fromData({'actionType': 'open_calculator'}).actionType,
        NotificationActionType.openCalculator,
      );
      final ticketIntent = NotificationNavigationIntent.fromData({
        'actionType': 'open_ticket',
        'ticketId': 'POD-777',
      });
      expect(ticketIntent.actionType, NotificationActionType.openTicket);
      expect(ticketIntent.ticketId, 'POD-777');
      expect(
        NotificationNavigationIntent.fromData({'actionType': 'none'}).actionType,
        NotificationActionType.none,
      );
      expect(
        NotificationNavigationIntent.fromData({}).actionType,
        NotificationActionType.none,
      );
    });
  });

  group('YoutubeUtils', () {
    test('Normalizes URLs with or without scheme', () {
      expect(
        YoutubeUtils.normalizeVideoUri('youtu.be/dQw4w9WgXcQ').toString(),
        'https://youtu.be/dQw4w9WgXcQ',
      );
      expect(
        YoutubeUtils.normalizeVideoUri('https://www.youtube.com/watch?v=dQw4w9WgXcQ').toString(),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(YoutubeUtils.normalizeVideoUri('   '), isNull);
    });

    test('Extracts YouTube video ID and resolves thumbnail URL', () {
      expect(
        YoutubeUtils.extractVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=12s'),
        'dQw4w9WgXcQ',
      );
      expect(
        YoutubeUtils.extractVideoId('https://youtu.be/dQw4w9WgXcQ?si=abc'),
        'dQw4w9WgXcQ',
      );
      expect(
        YoutubeUtils.extractVideoId('https://www.youtube.com/shorts/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        YoutubeUtils.extractVideoId('https://www.youtube.com'),
        isNull,
      );

      expect(
        YoutubeUtils.resolveThumbnailUrl(
          customThumbnailUrl: '',
          youtubeUrl: 'https://youtu.be/dQw4w9WgXcQ',
        ),
        'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      expect(
        YoutubeUtils.resolveThumbnailUrl(
          customThumbnailUrl: 'https://cdn.example.com/custom.jpg',
          youtubeUrl: 'https://youtu.be/dQw4w9WgXcQ',
        ),
        'https://cdn.example.com/custom.jpg',
      );
      expect(
        YoutubeUtils.resolveThumbnailUrl(
          customThumbnailUrl: '',
          youtubeUrl: 'https://www.youtube.com',
        ),
        isNull,
      );
    });
  });
}
