import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'native_bridge_service.dart';

/// Handles safe, offline-resilient initialization of Firebase and silent
/// anonymous authentication without requiring user sign-up.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static bool _persistenceConfigured = false;

  static bool get isAvailable => Firebase.apps.isNotEmpty;

  /// Initializes Firebase if native/platform configuration is present.
  /// Never throws when unconfigured (e.g. unit tests) or offline.
  static Future<bool> ensureInitialized() async {
    if (Firebase.apps.isNotEmpty) {
      _configureFirestorePersistence();
      return true;
    }

    try {
      await Firebase.initializeApp();
      _configureFirestorePersistence();
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static void _configureFirestorePersistence() {
    if (_persistenceConfigured || Firebase.apps.isEmpty) return;
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      _persistenceConfigured = true;
    } catch (_) {}
  }

  /// Returns current anonymous/authenticated UID if available.
  static String? get currentUserId {
    if (!isAvailable) return null;
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  /// Silently ensures an anonymous Firebase user is signed in when online.
  /// Returns cached `uid` immediately if already signed in, or `null` offline.
  static Future<String?> ensureAnonymousSignedIn({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final initialized = await ensureInitialized();
    if (!initialized) return null;

    try {
      final auth = FirebaseAuth.instance;
      if (auth.currentUser != null) {
        return auth.currentUser!.uid;
      }

      final online = await NativeBridgeService.isInternetConnected();
      if (!online) return null;

      final credential = await auth.signInAnonymously().timeout(timeout);
      return credential.user?.uid;
    } catch (_) {
      return null;
    }
  }
}
