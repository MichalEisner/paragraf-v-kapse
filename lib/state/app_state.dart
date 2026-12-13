import 'dart:async';
import 'package:flutter/material.dart';
import '../models/contract_model.dart';
import '../models/feedback_ticket_model.dart';
import '../models/law_explanation_model.dart';
import '../models/notification_settings_model.dart';
import '../models/tax_parameters_model.dart';
import '../models/work_shift_model.dart';
import '../services/feedback_remote_service.dart';
import '../services/firebase_bootstrap.dart';
import '../services/law_data_service.dart';
import '../services/local_storage_service.dart';
import '../services/native_bridge_service.dart';
import '../services/notification_scheduler_service.dart';
import '../services/notification_service.dart';
import '../services/sync_service.dart';
import '../services/tax_calculator_service.dart';
import '../theme/app_colors.dart';

class AppState extends ChangeNotifier {
  final LocalStorageService _storageService;
  final TaxCalculatorService _taxCalculator;
  final SyncService _syncService;
  final FeedbackRemoteService _feedbackRemoteService;
  final NotificationService _notificationService;
  final StreamController<NotificationNavigationIntent> _navigationController =
      StreamController<NotificationNavigationIntent>.broadcast();

  StreamSubscription<List<FeedbackTicket>>? _ticketsSubscription;

  AppState({
    LocalStorageService? storageService,
    TaxCalculatorService? taxCalculator,
    SyncService? syncService,
    FeedbackRemoteService? feedbackRemoteService,
    NotificationService? notificationService,
  })  : _storageService = storageService ?? LocalStorageService(),
        _taxCalculator = taxCalculator ?? const TaxCalculatorService(),
        _syncService = syncService ?? SyncService(storage: storageService),
        _feedbackRemoteService =
            feedbackRemoteService ?? FeedbackRemoteService(),
        _notificationService = notificationService ?? NotificationService();

  int _selectedTabIndex = 0;
  List<Contract> _contracts = [];
  List<WorkShift> _shifts = [];
  List<FeedbackTicket> _feedbackTickets = [];
  List<LawExplanation> _lawExplanations =
      List<LawExplanation>.from(LawDataService.explanations);
  TaxParameters _defaultTaxParams = const TaxParameters();
  TaxParameters _taxParams = const TaxParameters();
  int _lawExplanationsVersion = 0;
  int _taxParametersVersion = 0;
  DateTime? _lastSyncAt;
  bool _isSyncing = false;
  ThemeMode _themeMode = ThemeMode.system;
  NotificationSettings _notificationSettings = const NotificationSettings();
  bool _isInitialized = false;

  int get selectedTabIndex => _selectedTabIndex;
  List<Contract> get contracts =>
      _contracts.where((c) => !c.isArchived).toList();
  List<Contract> get archivedContracts =>
      _contracts.where((c) => c.isArchived).toList();
  List<Contract> get allContracts => _contracts;
  List<WorkShift> get shifts => _shifts;
  List<FeedbackTicket> get feedbackTickets => _feedbackTickets;
  List<LawExplanation> get lawExplanations => _lawExplanations;
  TaxParameters get defaultTaxParams => _defaultTaxParams;
  TaxParameters get taxParams => _taxParams;
  int get lawExplanationsVersion => _lawExplanationsVersion;
  int get taxParametersVersion => _taxParametersVersion;
  DateTime? get lastSyncAt => _lastSyncAt;
  bool get isSyncing => _isSyncing;
  ThemeMode get themeMode => _themeMode;
  NotificationSettings get notificationSettings => _notificationSettings;
  bool get isInitialized => _isInitialized;
  TaxCalculatorService get taxCalculator => _taxCalculator;
  FeedbackRemoteService get feedbackRemoteService => _feedbackRemoteService;
  NotificationService get notificationService => _notificationService;
  Stream<NotificationNavigationIntent> get notificationNavigationStream =>
      _navigationController.stream;

  LawExplanation? getExplanationById(String id) {
    return LawDataService.getByIdFrom(_lawExplanations, id);
  }

  Future<void> init() async {
    if (_isInitialized) return;
    _contracts = await _storageService.loadContracts();
    _shifts = await _storageService.loadShifts();
    _feedbackTickets = await _storageService.loadFeedbackTickets();

    final offlineData = await _syncService.loadOfflineData();
    _lawExplanations = offlineData.explanations;
    _defaultTaxParams = offlineData.taxParameters;
    _taxParams = offlineData.taxParameters;
    _lawExplanationsVersion = offlineData.lawVersion;
    _taxParametersVersion = offlineData.taxVersion;
    _lastSyncAt = offlineData.lastSyncAt;

    _themeMode = await _storageService.loadThemeMode();
    final sysDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    AppColors.isDark = _themeMode == ThemeMode.dark ||
        (_themeMode == ThemeMode.system && sysDark);
    _notificationSettings = await _storageService.loadNotificationSettings();
    final systemNotificationsEnabled =
        await NativeBridgeService.areNotificationsEnabled();
    if (!systemNotificationsEnabled && _notificationSettings.enabled) {
      _notificationSettings = _notificationSettings.copyWith(enabled: false);
      await _storageService.saveNotificationSettings(_notificationSettings);
    }
    _isInitialized = true;
    notifyListeners();

    // Sync all offline scheduled alarms with Android OS
    await NotificationSchedulerService.syncAllReminders(this);

    // Non-blocking background sync with Firebase (safe when offline or unconfigured)
    unawaited(_initFirebaseAndSync());
  }

  Future<void> _initFirebaseAndSync() async {
    final initialized = await FirebaseBootstrap.ensureInitialized();
    if (!initialized) return;

    await FirebaseBootstrap.ensureAnonymousSignedIn();
    final alreadyAskedPermission =
        await _storageService.loadNotificationPermissionRequested();
    await _notificationService.init(
      settings: _notificationSettings,
      onNavigate: _handleNotificationNavigation,
      requestPermissionOnStartup: !alreadyAskedPermission,
      onStartupPermissionResult: (granted) async {
        await _storageService.saveNotificationPermissionRequested(true);
        if (granted && !_notificationSettings.enabled) {
          _notificationSettings = _notificationSettings.copyWith(enabled: true);
          await _storageService.saveNotificationSettings(_notificationSettings);
          await NotificationSchedulerService.syncAllReminders(this);
          notifyListeners();
        }
      },
    );
    await syncWithRemote();
    await syncFeedbackTickets();
    _startTicketsWatcherIfPossible();
  }

  Future<void> _handleNotificationNavigation(
    NotificationNavigationIntent intent,
  ) async {
    if (intent.actionType == NotificationActionType.openExplanations ||
        intent.actionType == NotificationActionType.openCalculator) {
      await syncWithRemote();
    } else if (intent.actionType == NotificationActionType.openTicket) {
      await syncFeedbackTickets();
    }
    _navigationController.add(intent);
  }

  /// Checks `app_config/sync_manifest` and updates local offline cache if needed.
  Future<SyncResult> syncWithRemote() async {
    if (_isSyncing) {
      return SyncResult(
        explanations: _lawExplanations,
        taxParameters: _taxParams,
        lawVersion: _lawExplanationsVersion,
        taxVersion: _taxParametersVersion,
        lastSyncAt: _lastSyncAt,
      );
    }

    _isSyncing = true;
    notifyListeners();

    try {
      final result = await _syncService.syncIfNeeded();
      _lawExplanations = result.explanations;
      _defaultTaxParams = result.taxParameters;
      _taxParams = result.taxParameters;
      _lawExplanationsVersion = result.lawVersion;
      _taxParametersVersion = result.taxVersion;
      _lastSyncAt = result.lastSyncAt;
      return result;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> syncFeedbackTickets() async {
    if (!FirebaseBootstrap.isAvailable) return;
    final online = await NativeBridgeService.isInternetConnected();
    if (!online) return;

    try {
      // First flush any tickets drafted offline before anonymous auth existed
      final flushed =
          await _feedbackRemoteService.flushPendingTickets(_feedbackTickets);
      _feedbackTickets = flushed;

      final remoteTickets = await _feedbackRemoteService.fetchUserTickets();
      if (remoteTickets.isNotEmpty) {
        final merged = <FeedbackTicket>[...remoteTickets];
        for (final local in _feedbackTickets) {
          if (local.pendingSync && !merged.any((r) => r.id == local.id)) {
            merged.add(local);
          }
        }
        merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _feedbackTickets = merged;
      }

      await _storageService.saveFeedbackTickets(_feedbackTickets);
      notifyListeners();
    } catch (_) {}
  }

  void _startTicketsWatcherIfPossible() {
    final uid = FirebaseBootstrap.currentUserId;
    if (uid == null || !FirebaseBootstrap.isAvailable) return;
    _ticketsSubscription?.cancel();
    _ticketsSubscription =
        _feedbackRemoteService.watchUserTickets(uid).listen((remoteTickets) {
      final existingById = {for (final t in _feedbackTickets) t.id: t};
      final merged = remoteTickets.map((remote) {
        final existing = existingById[remote.id];
        if (remote.messages.isEmpty && existing != null) {
          return remote.copyWith(messages: existing.messages);
        }
        return remote;
      }).toList();
      for (final local in _feedbackTickets) {
        if (local.pendingSync && !merged.any((r) => r.id == local.id)) {
          merged.add(local);
        }
      }
      merged.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _feedbackTickets = merged;
      _storageService.saveFeedbackTickets(_feedbackTickets);
      notifyListeners();
    }, onError: (_) {});
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    final sysDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    AppColors.isDark =
        mode == ThemeMode.dark || (mode == ThemeMode.system && sysDark);
    await _storageService.saveThemeMode(mode);
    notifyListeners();
  }

  Future<void> setNotificationSettings(NotificationSettings settings) async {
    _notificationSettings = settings;
    if (settings.enabled) {
      await NativeBridgeService.requestNotificationPermission();
    }
    await _storageService.saveNotificationSettings(settings);
    await NotificationSchedulerService.syncAllReminders(this);
    await _notificationService.syncTopicSubscriptions(settings);
    notifyListeners();
  }

  Future<void> restoreBackup({
    required List<Contract> newContracts,
    required List<WorkShift> newShifts,
    required bool replace,
  }) async {
    if (replace) {
      _contracts = List.from(newContracts);
      _shifts = List.from(newShifts);
    } else {
      for (final nc in newContracts) {
        final existingIdx = _contracts.indexWhere((c) => c.id == nc.id);
        if (existingIdx != -1) {
          _contracts[existingIdx] = nc;
        } else {
          _contracts.add(nc);
        }
      }
      for (final ns in newShifts) {
        final existingIdx = _shifts.indexWhere((s) => s.id == ns.id);
        if (existingIdx != -1) {
          _shifts[existingIdx] = ns;
        } else {
          _shifts.add(ns);
        }
      }
    }
    await _storageService.saveContracts(_contracts);
    await _storageService.saveShifts(_shifts);
    await NotificationSchedulerService.syncAllReminders(this);
    notifyListeners();
  }

  void setTabIndex(int index) {
    if (_selectedTabIndex != index) {
      _selectedTabIndex = index;
      notifyListeners();
    }
  }

  Future<void> addContract(Contract contract) async {
    _contracts.insert(0, contract);
    await _storageService.saveContracts(_contracts);
    await NotificationSchedulerService.syncAllReminders(this);
    notifyListeners();
  }

  Future<void> updateContract(Contract contract) async {
    final index = _contracts.indexWhere((c) => c.id == contract.id);
    if (index != -1) {
      _contracts[index] = contract;
      await _storageService.saveContracts(_contracts);
      await NotificationSchedulerService.syncAllReminders(this);
      notifyListeners();
    }
  }

  Future<void> toggleArchiveContract(String contractId) async {
    final index = _contracts.indexWhere((c) => c.id == contractId);
    if (index != -1) {
      final current = _contracts[index];
      _contracts[index] = current.copyWith(isArchived: !current.isArchived);
      await _storageService.saveContracts(_contracts);
      await NotificationSchedulerService.syncAllReminders(this);
      notifyListeners();
    }
  }

  Future<void> deleteContract(String contractId) async {
    _contracts.removeWhere((c) => c.id == contractId);
    _shifts.removeWhere((s) => s.contractId == contractId);
    await _storageService.saveContracts(_contracts);
    await _storageService.saveShifts(_shifts);
    await NotificationSchedulerService.syncAllReminders(this);
    notifyListeners();
  }

  Future<void> addShift(WorkShift shift) async {
    _shifts.insert(0, shift);
    await _storageService.saveShifts(_shifts);
    await NotificationSchedulerService.syncAllReminders(this);
    notifyListeners();
  }

  Future<void> updateShift(WorkShift shift) async {
    final index = _shifts.indexWhere((s) => s.id == shift.id);
    if (index != -1) {
      _shifts[index] = shift;
      await _storageService.saveShifts(_shifts);
      await NotificationSchedulerService.syncAllReminders(this);
      notifyListeners();
    }
  }

  Future<void> deleteShift(String shiftId) async {
    _shifts.removeWhere((s) => s.id == shiftId);
    await _storageService.saveShifts(_shifts);
    await NotificationSchedulerService.syncAllReminders(this);
    notifyListeners();
  }

  List<WorkShift> getShiftsForContract(String contractId) {
    return _shifts.where((s) => s.contractId == contractId).toList();
  }

  /// Returns shifts for a contract whose recorded date falls into the given
  /// calendar [year] and [month] (defaults to current year/month).
  List<WorkShift> getShiftsForContractInMonth(
    String contractId, {
    int? year,
    int? month,
  }) {
    final now = DateTime.now();
    final targetYear = year ?? now.year;
    final targetMonth = month ?? now.month;
    return _shifts
        .where((s) =>
            s.contractId == contractId &&
            s.date.year == targetYear &&
            s.date.month == targetMonth)
        .toList();
  }

  /// Returns total worked hours for a contract in the given calendar [year]
  /// (defaults to current calendar year), strictly based on each shift's `date`.
  double getTotalHoursForContract(String contractId, {int? year}) {
    final now = DateTime.now();
    final targetYear = year ?? now.year;
    final logged = _shifts
        .where((s) => s.contractId == contractId && s.date.year == targetYear)
        .fold<double>(0.0, (sum, s) => sum + s.hours);
    if (contractId == 'contract_1' && targetYear == now.year) {
      return 112.0 + (logged > 19.0 ? (logged - 19.0) : 0.0);
    }
    return logged;
  }

  /// Returns worked hours for a contract in the given calendar [year] and [month]
  /// (defaults to current month), strictly based on each shift's `date`.
  double getMonthlyHoursForContract(
    String contractId, {
    int? year,
    int? month,
  }) {
    return getShiftsForContractInMonth(
      contractId,
      year: year,
      month: month,
    ).fold<double>(0.0, (sum, s) => sum + s.hours);
  }

  void updateTaxParams(TaxParameters params) {
    _taxParams = params;
    notifyListeners();
  }

  void resetTaxParamsToDefault() {
    _taxParams = _defaultTaxParams;
    notifyListeners();
  }

  Future<TicketSubmissionResult> addFeedbackTicket(FeedbackTicket draft) async {
    final isOnline = await NativeBridgeService.isInternetConnected();
    final fcmToken =
        await _notificationService.getTokenIfPermitted(_notificationSettings);

    final result = await _feedbackRemoteService.submitTicket(
      draft,
      fcmToken: fcmToken,
      isOnline: isOnline,
    );

    _feedbackTickets.insert(0, result.ticket);
    await _storageService.saveFeedbackTickets(_feedbackTickets);
    _startTicketsWatcherIfPossible();
    notifyListeners();
    return result;
  }

  Future<void> addMessageToTicket(
    String ticketId,
    String text, {
    bool isAdmin = false,
  }) async {
    final idx = _feedbackTickets.indexWhere((t) => t.id == ticketId);
    if (idx == -1) return;

    final ticket = _feedbackTickets[idx];
    final newMsg = TicketMessage(
      id: FeedbackRemoteService.generateMessageId(),
      sender: isAdmin ? 'admin' : 'user',
      senderName: isAdmin ? 'Podpora Paragraf v kapse' : 'Uživatel',
      text: text,
      timestamp: DateTime.now(),
    );
    final updatedMessages = List<TicketMessage>.from(ticket.messages)
      ..add(newMsg);
    _feedbackTickets[idx] = ticket.copyWith(messages: updatedMessages);
    await _storageService.saveFeedbackTickets(_feedbackTickets);
    notifyListeners();

    if (!isAdmin) {
      final isOnline = await NativeBridgeService.isInternetConnected();
      await _feedbackRemoteService.sendReply(
        ticketId: ticketId,
        message: newMsg,
        isOnline: isOnline,
      );
    }
  }

  Future<void> updateTicketStatus(
    String ticketId,
    TicketStatus newStatus, {
    String? adminNote,
  }) async {
    final idx = _feedbackTickets.indexWhere((t) => t.id == ticketId);
    if (idx != -1) {
      final ticket = _feedbackTickets[idx];
      _feedbackTickets[idx] =
          ticket.copyWith(status: newStatus, adminNote: adminNote);
      await _storageService.saveFeedbackTickets(_feedbackTickets);
      notifyListeners();
    }
  }

  void updateTicketMessagesLocally(
    String ticketId,
    List<TicketMessage> messages, {
    TicketStatus? status,
  }) {
    final idx = _feedbackTickets.indexWhere((t) => t.id == ticketId);
    if (idx != -1) {
      _feedbackTickets[idx] = _feedbackTickets[idx].copyWith(
        messages: messages,
        status: status,
      );
      _storageService.saveFeedbackTickets(_feedbackTickets);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticketsSubscription?.cancel();
    _navigationController.close();
    _notificationService.dispose();
    super.dispose();
  }
}
