import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/law_explanation_model.dart';
import '../models/sync_manifest_model.dart';
import '../models/tax_parameters_model.dart';
import 'firebase_bootstrap.dart';
import 'law_data_service.dart';
import 'local_storage_service.dart';
import 'native_bridge_service.dart';

class OfflineSyncData {
  final List<LawExplanation> explanations;
  final TaxParameters taxParameters;
  final int lawVersion;
  final int taxVersion;
  final DateTime? lastSyncAt;

  const OfflineSyncData({
    required this.explanations,
    required this.taxParameters,
    required this.lawVersion,
    required this.taxVersion,
    this.lastSyncAt,
  });
}

class SyncResult {
  final List<LawExplanation> explanations;
  final TaxParameters taxParameters;
  final int lawVersion;
  final int taxVersion;
  final DateTime? lastSyncAt;
  final bool lawExplanationsUpdated;
  final bool taxParametersUpdated;
  final bool syncedFromRemote;

  const SyncResult({
    required this.explanations,
    required this.taxParameters,
    required this.lawVersion,
    required this.taxVersion,
    this.lastSyncAt,
    this.lawExplanationsUpdated = false,
    this.taxParametersUpdated = false,
    this.syncedFromRemote = false,
  });
}

abstract class SyncRemoteDataSource {
  Future<SyncManifest?> fetchSyncManifest(Duration timeout);
  Future<List<LawExplanation>> fetchPublishedLawExplanations(Duration timeout);
  Future<TaxParameters?> fetchTaxParameters(Duration timeout);
}

class FirestoreSyncRemoteDataSource implements SyncRemoteDataSource {
  const FirestoreSyncRemoteDataSource();

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  @override
  Future<SyncManifest?> fetchSyncManifest(Duration timeout) async {
    final doc = await _firestore
        .collection('app_config')
        .doc('sync_manifest')
        .get(const GetOptions(source: Source.server))
        .timeout(timeout);
    if (!doc.exists || doc.data() == null) return null;
    return SyncManifest.fromJson(doc.data()!);
  }

  @override
  Future<List<LawExplanation>> fetchPublishedLawExplanations(
    Duration timeout,
  ) async {
    QuerySnapshot<Map<String, dynamic>> snapshot;
    try {
      snapshot = await _firestore
          .collection('law_explanations')
          .where('isPublished', isEqualTo: true)
          .orderBy('sortOrder')
          .get(const GetOptions(source: Source.server))
          .timeout(timeout);
    } on FirebaseException catch (e) {
      if (e.code != 'failed-precondition') rethrow;
      // Fallback when composite index on (isPublished, sortOrder) is not created yet.
      snapshot = await _firestore
          .collection('law_explanations')
          .where('isPublished', isEqualTo: true)
          .get(const GetOptions(source: Source.server))
          .timeout(timeout);
    }

    final items = snapshot.docs
        .map((d) => LawExplanation.fromJson(d.data(), documentId: d.id))
        .toList();
    items.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return items;
  }

  @override
  Future<TaxParameters?> fetchTaxParameters(Duration timeout) async {
    final doc = await _firestore
        .collection('app_config')
        .doc('tax_parameters')
        .get(const GetOptions(source: Source.server))
        .timeout(timeout);
    if (!doc.exists || doc.data() == null) return null;
    return TaxParameters.fromJson(doc.data()!);
  }
}

class SyncService {
  final LocalStorageService _storage;
  final SyncRemoteDataSource _remote;
  final Future<bool> Function() _isOnlineCheck;
  final Future<bool> Function() _ensureFirebaseReady;

  SyncService({
    LocalStorageService? storage,
    SyncRemoteDataSource? remote,
    Future<bool> Function()? isOnlineCheck,
    Future<bool> Function()? ensureFirebaseReady,
  })  : _storage = storage ?? LocalStorageService(),
        _remote = remote ?? const FirestoreSyncRemoteDataSource(),
        _isOnlineCheck = isOnlineCheck ?? NativeBridgeService.isInternetConnected,
        _ensureFirebaseReady =
            ensureFirebaseReady ?? FirebaseBootstrap.ensureInitialized;

  /// Loads cached data immediately for offline-first startup, falling back to
  /// built-in defaults on the very first offline launch.
  Future<OfflineSyncData> loadOfflineData() async {
    final cachedLaws = await _storage.loadCachedLawExplanations();
    final cachedTax = await _storage.loadCachedTaxParameters();
    final lawVersion = await _storage.loadLawExplanationsVersion();
    final taxVersion = await _storage.loadTaxParametersVersion();
    final lastSyncAt = await _storage.loadLastSyncAt();

    final explanations = (cachedLaws != null && cachedLaws.isNotEmpty)
        ? cachedLaws
        : List<LawExplanation>.from(LawDataService.explanations);

    final taxParameters = cachedTax ?? const TaxParameters();

    return OfflineSyncData(
      explanations: explanations,
      taxParameters: taxParameters,
      lawVersion: lawVersion,
      taxVersion: taxVersion,
      lastSyncAt: lastSyncAt,
    );
  }

  /// Checks `app_config/sync_manifest` with a short timeout and selectively
  /// downloads updated `law_explanations` and `app_config/tax_parameters`
  /// into local offline cache.
  Future<SyncResult> syncIfNeeded({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final offline = await loadOfflineData();

    try {
      final online = await _isOnlineCheck();
      if (!online) {
        return SyncResult(
          explanations: offline.explanations,
          taxParameters: offline.taxParameters,
          lawVersion: offline.lawVersion,
          taxVersion: offline.taxVersion,
          lastSyncAt: offline.lastSyncAt,
        );
      }

      final firebaseReady = await _ensureFirebaseReady();
      if (!firebaseReady) {
        return SyncResult(
          explanations: offline.explanations,
          taxParameters: offline.taxParameters,
          lawVersion: offline.lawVersion,
          taxVersion: offline.taxVersion,
          lastSyncAt: offline.lastSyncAt,
        );
      }

      final manifest = await _remote.fetchSyncManifest(timeout);
      if (manifest == null) {
        return SyncResult(
          explanations: offline.explanations,
          taxParameters: offline.taxParameters,
          lawVersion: offline.lawVersion,
          taxVersion: offline.taxVersion,
          lastSyncAt: offline.lastSyncAt,
        );
      }

      var explanations = offline.explanations;
      var lawVersion = offline.lawVersion;
      var lawUpdated = false;

      if (manifest.needsLawExplanationsUpdate(offline.lawVersion)) {
        final remoteLaws = await _remote.fetchPublishedLawExplanations(timeout);
        if (remoteLaws.isNotEmpty) {
          explanations = remoteLaws;
          lawVersion = manifest.lawExplanationsVersion;
          lawUpdated = true;
          await _storage.saveCachedLawExplanations(
            explanations,
            version: lawVersion,
          );
        }
      }

      var taxParameters = offline.taxParameters;
      var taxVersion = offline.taxVersion;
      var taxUpdated = false;

      if (manifest.needsTaxParametersUpdate(offline.taxVersion)) {
        final remoteTax = await _remote.fetchTaxParameters(timeout);
        if (remoteTax != null) {
          taxVersion = manifest.taxParametersVersion;
          taxParameters = remoteTax.copyWith(version: taxVersion);
          taxUpdated = true;
          await _storage.saveCachedTaxParameters(
            taxParameters,
            version: taxVersion,
          );
        }
      }

      final now = DateTime.now();
      await _storage.saveLastSyncAt(now);

      return SyncResult(
        explanations: explanations,
        taxParameters: taxParameters,
        lawVersion: lawVersion,
        taxVersion: taxVersion,
        lastSyncAt: now,
        lawExplanationsUpdated: lawUpdated,
        taxParametersUpdated: taxUpdated,
        syncedFromRemote: true,
      );
    } catch (_) {
      return SyncResult(
        explanations: offline.explanations,
        taxParameters: offline.taxParameters,
        lawVersion: offline.lawVersion,
        taxVersion: offline.taxVersion,
        lastSyncAt: offline.lastSyncAt,
      );
    }
  }
}
