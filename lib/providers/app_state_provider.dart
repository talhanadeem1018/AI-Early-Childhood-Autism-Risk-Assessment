import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/constants/app_config.dart';
import '../core/constants/disclaimers.dart';
import '../core/localization/app_strings.dart';
import '../core/services/api_client.dart';
import '../core/services/dataset_loader_service.dart';
import '../core/services/local_cache_service.dart';
import '../core/services/session_service.dart';
import '../core/services/sync_queue_service.dart';
import '../core/utils/age_utils.dart';
import '../models/activity_model.dart';
import '../models/assessment_model.dart';
import '../models/child_profile.dart';
import '../models/observation_model.dart';
import '../models/parent_profile.dart';
import '../models/report_model.dart';
import '../models/screen_time_model.dart';
import '../models/sync_item_model.dart';

class AppStateProvider extends ChangeNotifier {
  AppStateProvider({
    SessionService? session,
    LocalCacheService? cache,
    SyncQueueService? syncQueue,
    DatasetLoaderService? datasets,
  }) : _session = session ?? SessionService.instance,
       _cache = cache ?? LocalCacheService.instance,
       _datasets = datasets ?? DatasetLoaderService.instance {
    _syncQueue =
        syncQueue ?? SyncQueueService(api: _session.api, cache: _cache);
    _syncQueue.addListener(notifyListeners);
  }

  static final AppStateProvider instance = AppStateProvider();

  final SessionService _session;
  final LocalCacheService _cache;
  final DatasetLoaderService _datasets;
  late final SyncQueueService _syncQueue;

  static const String _consentKey = 'parent_consent_v1';
  static const String _parentAvatarKey = 'parent_avatar_v1';
  static const String _childrenKey = 'child_profiles_v1';
  static const String _selectedChildKey = 'selected_child_id_v1';
  static const String _assessmentsKey = 'assessments_v1';
  static const String _draftsKey = 'assessment_drafts_v1';
  static const String _observationsKey = 'observations_v1';
  static const String _screenTimeKey = 'screen_time_v1';
  static const String _activityProgressKey = 'activity_progress_v1';
  static const String _reportsKey = 'reports_v1';
  static const String _chatHistoryKey = 'chat_history_v1';
  static const String _cacheOwnerUserKey = 'cache_owner_user_id_v1';
  static const String _themeModeKey = 'app_theme_mode_v1';

  bool _loaded = false;
  Timer? _calendarDayTicker;
  DateTime _calendarDay = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );
  ParentProfile? _parentProfile;
  String? _parentAvatarPath;
  bool _profileLoading = false;
  String? _profileError;
  bool _consentAccepted = false;
  DateTime? _consentAcceptedAt;
  String _consentVersion = AppConfig.consentVersion;
  ThemeMode _themeMode = ThemeMode.light;

  List<ChildProfile> _children = [];
  String? _selectedChildId;
  final Map<String, List<AssessmentRecord>> _assessmentsByChild = {};
  final Map<String, Map<String, dynamic>> _draftsByChild = {};

  // In-flight request sharing prevents duplicate network calls when several
  // screens refresh the same child at once.
  final Map<String, Future<void>> _historyRefreshInFlight = {};
  final Map<String, Future<DraftResumeResponse?>> _draftFetchInFlight = {};
  final Map<String, Future<AssessmentRecord>> _submitInFlight = {};
  final Map<String, List<ObservationSessionRecord>> _observationsByChild = {};
  final Map<String, List<ScreenTimeEntry>> _screenTimeByChild = {};
  final Map<String, Map<String, Map<String, dynamic>>>
  _activityProgressByChild = {};
  final Map<String, List<GeneratedReportRecord>> _reportsByChild = {};
  final Map<String, Map<String, dynamic>> _reportMetadataByAssessment = {};
  final Map<String, List<Map<String, dynamic>>> _chatHistoryByChild = {};

  List<DevelopmentalActivity> _catalogActivities = [];
  List<GuidedCameraActivity> _guidedCameraActivities = [];
  List<Map<String, dynamic>> _cdcMilestones = [];
  List<Map<String, dynamic>> _whoGuidelines = [];
  List<String> _behaviorTags = [];

  bool get isLoaded => _loaded;
  bool get hasConsent => _consentAccepted;
  DateTime? get consentAcceptedAt => _consentAcceptedAt;
  String get consentVersion => _consentVersion;
  ThemeMode get themeMode => _themeMode;

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _cache.write(_themeModeKey, mode.index);
    notifyListeners();
  }

  ParentProfile? get parentProfile => _parentProfile;
  bool get profileLoading => _profileLoading;
  String? get profileError => _profileError;

  int get pendingSyncCount => _syncQueue.pendingCount;
  bool get isSyncing => _syncQueue.isSyncing;
  DateTime? get lastSyncedAt => _syncQueue.lastSyncedAt;
  String? get syncError => _syncQueue.lastError;

  List<ChildProfile> get children => List.unmodifiable(_children);
  ChildProfile? get activeChild {
    if (_children.isEmpty) return null;
    if (_selectedChildId != null) {
      for (final c in _children) {
        if (c.id == _selectedChildId) return c;
      }
    }
    return _children.first;
  }

  List<GuidedCameraActivity> get guidedCameraActivities =>
      List.unmodifiable(_guidedCameraActivities);
  List<Map<String, dynamic>> get cdcMilestones =>
      List.unmodifiable(_cdcMilestones);
  List<Map<String, dynamic>> get whoGuidelines =>
      List.unmodifiable(_whoGuidelines);
  List<String> get behaviorTags => List.unmodifiable(_behaviorTags);

  /// Current calendar day (local). Used to recalculate every child's age while
  /// the app stays open across midnight.
  DateTime get calendarDay => _calendarDay;

  bool _restoringAccount = false;
  bool _hasAttemptedAccountRestore = false;
  String? _activeUserId;
  Future<String?>? _restoreInFlight;

  /// True while we are re-reading this account's records from the backend.
  bool get isRestoringAccount => _restoringAccount;

  /// True once at least one backend restore attempt has finished for the
  /// current authenticated session.
  bool get hasAttemptedAccountRestore => _hasAttemptedAccountRestore;

  /// An error surfaced by the account restore; screens show a retry state.
  String? get restoreError => _restoreError;
  String? _restoreError;

  Future<void> initialize() async {
    if (_loaded) return;
    _startCalendarDayTicker();
    await _cache.initialize();
    await _syncQueue.initialize();
    await _loadDatasets();
    await _restoreFromCache();
    _loaded = true;
    notifyListeners();
    if (_session.isAuthenticated) {
      await restoreAccountAfterLogin();
    }
  }

  /// Clears in-memory account-scoped records when signing out or switching
  /// parents so the next account can never read or flash stale data.
  void clearInMemoryAccountState() {
    _activeUserId = null;
    _hasAttemptedAccountRestore = false;
    _restoreError = null;
    _profileError = null;
    _parentProfile = null;
    _parentAvatarPath = null;
    _consentAccepted = false;
    _consentAcceptedAt = null;
    _children = [];
    _selectedChildId = null;
    _assessmentsByChild.clear();
    _draftsByChild.clear();
    _observationsByChild.clear();
    _screenTimeByChild.clear();
    _activityProgressByChild.clear();
    _reportsByChild.clear();
    _reportMetadataByAssessment.clear();
    _chatHistoryByChild.clear();
    notifyListeners();
  }

  /// Restores every persisted record belonging to the currently signed-in
  /// parent from the backend, which is authoritative. Called at startup,
  /// after login, and on Settings retry.
  ///
  /// Returns `null` when all critical account records were loaded, or an error
  /// message when a backend request failed so callers can distinguish a failed
  /// restore from a genuinely empty account.
  Future<String?> restoreAccountAfterLogin() {
    final existing = _restoreInFlight;
    if (existing != null) return existing;
    final future = _performRestoreAccountAfterLogin();
    _restoreInFlight = future;
    return future.whenComplete(() => _restoreInFlight = null);
  }

  Future<String?> _performRestoreAccountAfterLogin() async {
    _restoringAccount = true;
    _restoreError = null;
    _profileError = null;
    notifyListeners();

    final fatal = <String>[];
    try {
      final currentUid = _session.user?.id;
      final cachedOwner = await _cache.read<String>(_cacheOwnerUserKey);

      // Only wipe account-scoped state when switching to a different parent,
      // never before a same-user retry (which would discard cached data on failure).
      final switchingAccount =
          currentUid != null &&
          ((_activeUserId != null && _activeUserId != currentUid) ||
              (cachedOwner != null && cachedOwner != currentUid));

      if (switchingAccount) {
        clearInMemoryAccountState();
        await _clearAccountScopedCache();
      }

      if (currentUid != null && currentUid.isNotEmpty) {
        _activeUserId = currentUid;
        await _cache.write(_cacheOwnerUserKey, currentUid);
      }

      // Flush queued offline mutations first without discarding unsynced items.
      try {
        await _syncQueue.flush();
      } catch (_) {}

      // 1. Parent profile.
      try {
        final profile = await _fetchParentProfileStrict();
        if (profile != null) {
          _parentProfile = profile;
        }
      } on ApiException catch (err) {
        if (!err.isUnauthorized) {
          _profileError = err.message;
          fatal.add(err.message);
        }
      } on Exception catch (err) {
        final msg = err.toString().replaceFirst('Exception: ', '');
        _profileError = msg;
        fatal.add(msg);
      }

      // 2. Registered children. A network/server failure must NOT be treated
      //    as an empty account; only an explicit list from the backend counts.
      List<ChildProfile>? serverChildren;
      try {
        serverChildren = await _fetchChildrenStrict();
      } on ApiException catch (err) {
        if (!err.isUnauthorized) {
          fatal.add(err.message);
        }
      } on Exception catch (err) {
        fatal.add(err.toString().replaceFirst('Exception: ', ''));
      }

      if (serverChildren != null) {
        final localPhotosById = {
          for (final c in _children)
            if (c.localPhotoPath != null && c.localPhotoPath!.isNotEmpty)
              c.id: c.localPhotoPath!,
        };
        final hydrated = serverChildren.map((child) {
          final localPhoto = localPhotosById[child.id];
          return localPhoto != null
              ? child.copyWith(localPhotoPath: localPhoto)
              : child;
        }).toList();

        _children = _reconcileLocalPendingChildren(hydrated);
        _selectedChildId = _restoreSelectedChild(_children);
        await _saveChildrenCache();
        await _cache.write(_selectedChildKey, _selectedChildId);

        // Drop stale child keys that no longer belong to this parent's children.
        final validChildIds = _children.map((c) => c.id).toSet();
        _assessmentsByChild.removeWhere((k, _) => !validChildIds.contains(k));
        _draftsByChild.removeWhere((k, _) => !validChildIds.contains(k));
        _observationsByChild.removeWhere((k, _) => !validChildIds.contains(k));
        _screenTimeByChild.removeWhere((k, _) => !validChildIds.contains(k));
        _activityProgressByChild.removeWhere(
          (k, _) => !validChildIds.contains(k),
        );
        _reportsByChild.removeWhere((k, _) => !validChildIds.contains(k));
        _chatHistoryByChild.removeWhere((k, _) => !validChildIds.contains(k));
        notifyListeners();

        // 3. Child-specific records for every child (selected child first).
        final orderedChildren = [
          ?activeChild,
          ..._children.where((c) => c.id != activeChild?.id),
        ];
        for (final child in orderedChildren) {
          if (child.isPendingSync) continue;
          try {
            await refreshChildModules(child.id);
          } on ApiException catch (err) {
            if (err.statusCode != 404 && !err.isUnauthorized) {
              fatal.add(err.message);
            }
          } on Exception catch (err) {
            fatal.add(err.toString().replaceFirst('Exception: ', ''));
          }
        }
      }

      // 4. Consent record.
      await refreshConsentFromServer();

      _restoreError = fatal.isEmpty ? null : fatal.first;
      _hasAttemptedAccountRestore = true;
      notifyListeners();
      return _restoreError;
    } finally {
      _restoringAccount = false;
      _hasAttemptedAccountRestore = true;
      notifyListeners();
    }
  }

  Future<ParentProfile?> _fetchParentProfileStrict() async {
    final resp = await _session.api.get('${AppConfig.apiPrefix}/profile');
    final data = resp['data'];
    if (data is Map) {
      return ParentProfile.fromJson(Map<String, dynamic>.from(data))
          .copyWith(localPhotoPath: _parentAvatarPath);
    }
    return null;
  }

  Future<List<ChildProfile>> _fetchChildrenStrict() async {
    final resp = await _session.api.get('${AppConfig.apiPrefix}/children/');
    final data = resp['data'];
    if (data is List) {
      return data
          .whereType<Map>()
          .map((m) => ChildProfile.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    }
    throw const ApiException(502, 'Unexpected response while loading children.');
  }

  /// Keeps locally-created (unsynced) children while merging in the
  /// authoritative backend list. No server row is dropped or duplicated.
  List<ChildProfile> _reconcileLocalPendingChildren(
    List<ChildProfile> serverChildren,
  ) {
    final serverIds = serverChildren.map((c) => c.id).toSet();
    final pending =
        _children.where((c) => c.isPendingSync && !serverIds.contains(c.id));
    return [...pending, ...serverChildren];
  }

  /// Restores the previously selected child when it still exists, otherwise
  /// falls back to the first child. Never selects a child of another account.
  String? _restoreSelectedChild(List<ChildProfile> children) {
    final ids = children.map((c) => c.id).toSet();
    final saved = _selectedChildId;
    if (saved != null && ids.contains(saved)) return saved;
    if (children.isNotEmpty) return children.first.id;
    return null;
  }

  Future<void> _clearAccountScopedCache() async {
    // Removes all data-keyed entries so a re-login cannot surface stale
    // records of a previous account. Consent/theme/avatar are device or
    // account settings handled separately below.
    for (final key in const [
      _childrenKey,
      _selectedChildKey,
      _assessmentsKey,
      _draftsKey,
      _observationsKey,
      _screenTimeKey,
      _activityProgressKey,
      _reportsKey,
      _chatHistoryKey,
    ]) {
      await _cache.remove(key);
    }
  }

  /// Loads the persisted consent record so a fresh install or a second device
  /// does not ask for consent that the backend already holds. A missing
  /// endpoint or a network error leaves the local state untouched.
  Future<void> refreshConsentFromServer() async {
    try {
      final resp = await _session.api.get('${AppConfig.apiPrefix}/consent');
      final data = resp['data'];
      if (data is! Map) {
        final hasQueuedAccept = _syncQueue.items.any(
          (i) => i.operationType == 'consent_accept',
        );
        if (!hasQueuedAccept && _consentAccepted) {
          _consentAccepted = false;
          _consentAcceptedAt = null;
          await _cache.remove(_consentKey);
          notifyListeners();
        }
        return;
      }
      final acceptedAt = DateTime.tryParse(
        (data['accepted_at'] ?? '').toString(),
      );
      final granted =
          data['withdrawn_at'] == null &&
          data['general_consent'] == true &&
          acceptedAt != null;
      if (!granted) {
        final hasQueuedAccept = _syncQueue.items.any(
          (i) => i.operationType == 'consent_accept',
        );
        if (!hasQueuedAccept && _consentAccepted) {
          _consentAccepted = false;
          _consentAcceptedAt = null;
          await _cache.remove(_consentKey);
          notifyListeners();
        }
        return;
      }
      _consentAccepted = true;
      _consentVersion = (data['consent_version'] ?? AppConfig.consentVersion)
          .toString();
      _consentAcceptedAt = acceptedAt;
      await _cache.write(_consentKey, {
        'accepted': true,
        'consent_version': _consentVersion,
        'accepted_at': acceptedAt.toIso8601String(),
        'withdrawn_at': null,
      });
      notifyListeners();
    } on ApiException {
      // Offline or endpoint unavailable: keep whatever the device already has.
    }
  }

  void _startCalendarDayTicker() {
    _calendarDayTicker?.cancel();
    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1, 0, 0, 5);
    _calendarDayTicker = Timer(nextMidnight.difference(now), () {
      _handleCalendarDayChanged();
      _startCalendarDayTicker();
    });
  }

  void _handleCalendarDayChanged() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (today == _calendarDay) return;
    _calendarDay = today;
    notifyListeners();
  }

  /// Called when the application returns from the background. Ages, age groups
  /// and assessment availability are recomputed from the date of birth; no
  /// stored age is trusted.
  Future<void> handleAppResumed() async {
    _handleCalendarDayChanged();
    _startCalendarDayTicker();
    notifyListeners();
  }

  /// The child has moved into a new assessment age group since their latest
  /// saved assessment, so a fresh age-appropriate assessment is available.
  bool needsNewAssessmentForChild(ChildProfile child) {
    final assessments = assessmentsForChild(child.id);
    if (assessments.isEmpty) return false;
    return AgeUtils.needsNewAssessment(
      dateOfBirth: child.dateOfBirth,
      lastAssessmentAgeGroup: assessments.first.ageGroup,
    );
  }

  String currentAgeGroupForChild(ChildProfile child) {
    final months = AgeUtils.calculateAgeInMonths(child.dateOfBirth);
    return AgeUtils.ageBandForMonths(months.clamp(0, 120));
  }

  @override
  void dispose() {
    _calendarDayTicker?.cancel();
    super.dispose();
  }

  // ==================== PARENT PROFILE ====================

  Future<void> refreshParentProfile() async {
    if (_profileLoading) return;
    _profileLoading = true;
    _profileError = null;
    notifyListeners();
    try {
      final resp = await _session.api.get('${AppConfig.apiPrefix}/profile');
      final data = resp['data'];
      if (data is Map) {
        _parentProfile = ParentProfile.fromJson(
          Map<String, dynamic>.from(data),
        ).copyWith(localPhotoPath: _parentAvatarPath);
      }
    } on ApiException catch (err) {
      // Keep whatever was loaded before; report the failure to the screen.
      if (!err.isNetworkError) _profileError = err.message;
    } finally {
      _profileLoading = false;
      notifyListeners();
    }
  }

  Future<void> updateParentProfile({
    String? fullName,
    String? phone,
    String? relationship,
    String? relationshipOther,
    String? localPhotoPath,
    bool removePhoto = false,
  }) async {
    if (removePhoto) {
      _parentAvatarPath = null;
      await _cache.remove(_parentAvatarKey);
    } else if (localPhotoPath != null && localPhotoPath.trim().isNotEmpty) {
      _parentAvatarPath = localPhotoPath.trim();
      await _cache.write(_parentAvatarKey, _parentAvatarPath);
    }

    final body = <String, dynamic>{
      if (fullName != null) 'full_name': fullName.trim(),
      if (phone != null) 'phone': phone.trim(),
      if (relationship != null) 'relationship': relationship,
      if (relationshipOther != null)
        'relationship_other': relationshipOther.trim(),
    };

    final resp = await _session.api.put(
      '${AppConfig.apiPrefix}/profile',
      body: body,
    );
    final data = resp['data'];
    if (data is Map) {
      _parentProfile = ParentProfile.fromJson(Map<String, dynamic>.from(data))
          .copyWith(
            localPhotoPath: _parentAvatarPath,
            clearLocalPhoto: removePhoto,
          );
    } else {
      await refreshParentProfile();
    }
    notifyListeners();
  }

  Future<void> _loadDatasets() async {
    _catalogActivities = await _datasets.loadHomeActivities();
    _guidedCameraActivities = await _datasets.loadGuidedCameraActivities();
    _cdcMilestones = await _datasets.loadMilestones();
    final st = await _datasets.loadScreenTimeGuidelines();
    _whoGuidelines = ((st['age_guidelines'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _behaviorTags = ((st['behavior_tags'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
  }

  Future<void> _restoreFromCache() async {
    final consent = await _cache.readMap(_consentKey);
    if (consent != null && consent['withdrawn_at'] == null) {
      _consentAccepted = consent['accepted'] == true;
      _consentVersion = (consent['consent_version'] ?? AppConfig.consentVersion)
          .toString();
      _consentAcceptedAt = DateTime.tryParse(
        (consent['accepted_at'] ?? '').toString(),
      );
    }

    _parentAvatarPath = await _cache.read<String>(_parentAvatarKey);

    final storedTheme = await _cache.read<int>(_themeModeKey);
    _themeMode = ThemeMode.values.firstWhere(
      (e) => e.index == storedTheme,
      orElse: () => ThemeMode.light,
    );

    final rawChildren = await _cache.readList(_childrenKey);
    _children = rawChildren.map(ChildProfile.fromJson).toList();
    _selectedChildId = await _cache.read<String>(_selectedChildKey);

    final rawAssessments = await _cache.readMap(_assessmentsKey);
    if (rawAssessments != null) {
      _assessmentsByChild.clear();
      rawAssessments.forEach((cid, list) {
        if (list is List) {
          _assessmentsByChild[cid] = list
              .whereType<Map>()
              .map(
                (m) => AssessmentRecord.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList();
        }
      });
    }

    final rawDrafts = await _cache.readMap(_draftsKey);
    if (rawDrafts != null) {
      _draftsByChild.clear();
      rawDrafts.forEach((cid, val) {
        if (val is Map) {
          _draftsByChild[cid] = Map<String, dynamic>.from(val);
        }
      });
    }

    final rawObs = await _cache.readMap(_observationsKey);
    if (rawObs != null) {
      _observationsByChild.clear();
      rawObs.forEach((cid, list) {
        if (list is List) {
          _observationsByChild[cid] = list
              .whereType<Map>()
              .map(
                (m) => ObservationSessionRecord.fromJson(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList();
        }
      });
    }

    final rawSt = await _cache.readMap(_screenTimeKey);
    if (rawSt != null) {
      _screenTimeByChild.clear();
      rawSt.forEach((cid, list) {
        if (list is List) {
          _screenTimeByChild[cid] = list
              .whereType<Map>()
              .map(
                (m) => ScreenTimeEntry.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList();
        }
      });
    }

    final rawProg = await _cache.readMap(_activityProgressKey);
    if (rawProg != null) {
      _activityProgressByChild.clear();
      rawProg.forEach((cid, mapVal) {
        if (mapVal is Map) {
          _activityProgressByChild[cid] = mapVal.map(
            (k, v) => MapEntry(
              k.toString(),
              Map<String, dynamic>.from((v as Map?) ?? {}),
            ),
          );
        }
      });
    }

    final rawReports = await _cache.readMap(_reportsKey);
    if (rawReports != null) {
      _reportsByChild.clear();
      rawReports.forEach((cid, list) {
        if (list is List) {
          _reportsByChild[cid] = list
              .whereType<Map>()
              .map(
                (m) => GeneratedReportRecord.fromJson(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList();
        }
      });
    }

    final rawChat = await _cache.readMap(_chatHistoryKey);
    if (rawChat != null) {
      _chatHistoryByChild.clear();
      rawChat.forEach((cid, list) {
        if (list is List) {
          _chatHistoryByChild[cid] = list
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
      });
    }
  }

  Future<void> syncNow() async {
    await _syncQueue.flush();
    await refreshChildrenFromServer();
    // A pull can fail without throwing (the helper keeps cached children). If
    // the list is still unknown this is a real error, not an empty account.
    if (_children.isEmpty && _session.isAuthenticated) {
      await restoreAccountAfterLogin();
    }
  }

  // ==================== CONSENT ====================

  Future<void> acceptConsent() async {
    final now = DateTime.now().toUtc();
    final payload = {
      'consent_version': AppConfig.consentVersion,
      'general_consent': true,
      'privacy_acknowledged': true,
      'screening_acknowledged': true,
      'camera_acknowledged': true,
    };

    // Record consent only after the server accepted it, or when the device is
    // genuinely offline (queued for later). A missing/rejected endpoint must
    // not be mistaken for a granted consent.
    try {
      await _session.api.post(
        '${AppConfig.apiPrefix}/consent/accept',
        body: payload,
      );
    } on ApiException catch (err) {
      if (!err.isNetworkError) rethrow;
      await _syncQueue.enqueue(
        SyncQueueItem(
          id: 'consent_accept_${now.millisecondsSinceEpoch}',
          operationType: 'consent_accept',
          endpoint: '${AppConfig.apiPrefix}/consent/accept',
          method: 'POST',
          payload: payload,
          createdAt: now,
        ),
      );
    }

    _consentAccepted = true;
    _consentAcceptedAt = now;
    _consentVersion = AppConfig.consentVersion;

    await _cache.write(_consentKey, {
      'accepted': true,
      'consent_version': _consentVersion,
      'accepted_at': now.toIso8601String(),
      'withdrawn_at': null,
    });
    notifyListeners();
  }

  Future<void> withdrawConsent() async {
    final withdrawnAt = DateTime.now().toUtc();
    _consentAccepted = false;
    await _cache.write(_consentKey, {
      'accepted': false,
      'consent_version': _consentVersion,
      'withdrawn_at': withdrawnAt.toIso8601String(),
    });
    notifyListeners();
    try {
      await _session.api.post('${AppConfig.apiPrefix}/consent/withdraw');
    } on ApiException catch (err) {
      if (!err.isNetworkError) rethrow;
      await _syncQueue.enqueue(
        SyncQueueItem(
          id: 'consent_withdraw_${withdrawnAt.millisecondsSinceEpoch}',
          operationType: 'consent_withdraw',
          endpoint: '${AppConfig.apiPrefix}/consent/withdraw',
          method: 'POST',
          payload: const {},
          createdAt: withdrawnAt,
        ),
      );
    }
  }

  // ==================== CHILD PROFILES ====================

  Future<void> refreshChildrenFromServer() async {
    try {
      final resp = await _session.api.get('${AppConfig.apiPrefix}/children/');
      final data = resp['data'];
      if (data is List) {
        final localPhotosById = {
          for (final c in _children)
            if (c.localPhotoPath != null && c.localPhotoPath!.isNotEmpty)
              c.id: c.localPhotoPath!,
        };
        final serverChildren = data.whereType<Map>().map((m) {
          final child = ChildProfile.fromJson(Map<String, dynamic>.from(m));
          final localPhoto = localPhotosById[child.id];
          return localPhoto != null
              ? child.copyWith(localPhotoPath: localPhoto)
              : child;
        }).toList();
        // Preserve any unsynced local children
        final pending = _children.where((c) => c.isPendingSync).toList();
        _children = [...pending, ...serverChildren];
        if (_selectedChildId == null && _children.isNotEmpty) {
          _selectedChildId = _children.first.id;
          await _cache.write(_selectedChildKey, _selectedChildId);
        }
        await _saveChildrenCache();
        notifyListeners();
      }
    } catch (_) {
      // Offline fallback keeps cached children intact.
    }
  }

  Future<String?> selectChild(String childId) async {
    _selectedChildId = childId;
    await _cache.write(_selectedChildKey, childId);
    notifyListeners();
    try {
      await refreshChildModules(childId);
      _restoreError = null;
    } on ApiException catch (err) {
      _restoreError = err.message;
    } catch (err) {
      _restoreError = err.toString().replaceFirst('Exception: ', '');
    }
    notifyListeners();
    return _restoreError;
  }

  /// Loads everything the app needs for [childId]: assessment history,
  /// the in-progress draft, PDF report metadata, chatbot history,
  /// observations, screen-time and activity progress.
  /// Assessment-history failures propagate so the caller can report them;
  /// the remaining modules keep their cached values on a transient error.
  Future<void> refreshChildModules(String childId) async {
    await _refreshAssessmentHistory(childId, throwOnError: true);

    try {
      final draft = await fetchActiveDraft(childId);
      if (draft != null) {
        _draftsByChild[childId] = {
          'draft_id': draft.draft.id,
          'answers': draft.draft.originalAnswers,
          'confirmed_answers': draft.draft.confirmedAnswers,
          'current_question_id': draft.draft.currentQuestionId,
          'resume_status': draft.resumeStatus,
        };
        await _saveMapCache(_draftsKey, _draftsByChild);
      } else {
        _draftsByChild.remove(childId);
        await _saveMapCache(_draftsKey, _draftsByChild);
      }
    } catch (_) {}

    // PDF report metadata for completed assessments of this child.
    final assessments = _assessmentsByChild[childId] ?? const [];
    if (assessments.isNotEmpty) {
      final pendingReports = (_reportsByChild[childId] ?? const [])
          .where((r) => r.isPendingSync)
          .toList();
      final fetchedReports = <GeneratedReportRecord>[];
      for (final assessment in assessments) {
        if (assessment.id.isEmpty) continue;
        try {
          final meta = await getAssessmentReportMetadata(assessment.id);
          _reportMetadataByAssessment[assessment.id] = meta;
          final rawReport = meta['report'];
          if (rawReport is Map) {
            final map = Map<String, dynamic>.from(rawReport);
            map['child_id'] ??= childId;
            map['assessment_id'] ??= assessment.id;
            fetchedReports.add(GeneratedReportRecord.fromJson(map));
          }
        } catch (_) {}
      }
      if (fetchedReports.isNotEmpty || pendingReports.isNotEmpty) {
        _reportsByChild[childId] = [...pendingReports, ...fetchedReports];
        await _saveMapCache(
          _reportsKey,
          _reportsByChild.map(
            (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
          ),
        );
      }
    }

    // Existing chatbot history for this child.
    try {
      final chatList = await _session.api.getList(
        '${AppConfig.apiPrefix}/chatbot/history/$childId',
      );
      _chatHistoryByChild[childId] = chatList
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      await _saveMapCache(_chatHistoryKey, _chatHistoryByChild);
    } catch (_) {}

    try {
      final oResp = await _session.api.get(
        '${AppConfig.apiPrefix}/observations/sessions/$childId',
      );
      if (oResp['data'] is List) {
        _observationsByChild[childId] = (oResp['data'] as List)
            .whereType<Map>()
            .map(
              (m) => ObservationSessionRecord.fromJson(
                Map<String, dynamic>.from(m),
              ),
            )
            .toList();
        await _saveMapCache(
          _observationsKey,
          _observationsByChild.map(
            (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
          ),
        );
      }
    } catch (_) {}

    try {
      final sResp = await _session.api.get(
        '${AppConfig.apiPrefix}/screen-time/history/$childId',
      );
      if (sResp['data'] is List) {
        _screenTimeByChild[childId] = (sResp['data'] as List)
            .whereType<Map>()
            .map((m) => ScreenTimeEntry.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        await _saveMapCache(
          _screenTimeKey,
          _screenTimeByChild.map(
            (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
          ),
        );
      }
    } catch (_) {}

    try {
      final gResp = await _session.api.get(
        '${AppConfig.apiPrefix}/guidance/progress/$childId',
      );
      if (gResp['data'] is List) {
        final map = <String, Map<String, dynamic>>{};
        for (final row in (gResp['data'] as List).whereType<Map>()) {
          final code = (row['activity_code'] ?? '').toString();
          if (code.isNotEmpty) {
            map[code] = Map<String, dynamic>.from(row);
          }
        }
        _activityProgressByChild[childId] = map;
        await _saveMapCache(_activityProgressKey, _activityProgressByChild);
      }
    } catch (_) {}

    notifyListeners();
  }

  Future<void> addChildProfile({
    required String childName,
    required DateTime dateOfBirth,
    required String gender,
    String relationship = 'parent',
    String relationshipOther = '',
    String phone = '',
    File? photoFile,
    Uint8List? photoBytes,
    String? photoDataUrl,
  }) async {
    final localPhoto = photoDataUrl ?? photoFile?.path;
    final payload = {
      'child_name': childName.trim(),
      'date_of_birth':
          '${dateOfBirth.year.toString().padLeft(4, '0')}-${dateOfBirth.month.toString().padLeft(2, '0')}-${dateOfBirth.day.toString().padLeft(2, '0')}',
      'gender': gender,
      'relationship': relationship,
      if (relationshipOther.trim().isNotEmpty)
        'relationship_other': relationshipOther.trim(),
      if (phone.trim().isNotEmpty) 'phone': phone.trim(),
    };

    try {
      final resp = await _session.api.post(
        '${AppConfig.apiPrefix}/children/',
        body: payload,
      );
      // The server row is authoritative for profile fields; only the local
      // photo is kept on the device.
      final created = ChildProfile.fromJson(
        Map<String, dynamic>.from(resp['data'] as Map),
      ).copyWith(localPhotoPath: localPhoto);
      _children.insert(0, created);
      _selectedChildId = created.id;
    } on ApiException {
      rethrow;
    }

    await _saveChildrenCache();
    await _cache.write(_selectedChildKey, _selectedChildId);
    notifyListeners();
  }

  Future<void> updateChildProfile(
    ChildProfile updated, {
    File? newPhotoFile,
    Uint8List? newPhotoBytes,
    String? newPhotoDataUrl,
    bool removePhoto = false,
  }) async {
    String? localPhotoPath = updated.localPhotoPath;

    if (removePhoto) {
      localPhotoPath = null;
    } else if (newPhotoBytes != null ||
        newPhotoFile != null ||
        newPhotoDataUrl != null) {
      localPhotoPath = newPhotoDataUrl ?? newPhotoFile?.path ?? localPhotoPath;
    }

    final finalChild = ChildProfile(
      id: updated.id,
      childName: updated.childName.trim(),
      dateOfBirth: updated.dateOfBirth,
      gender: updated.gender,
      relationship: updated.relationship,
      relationshipOther: updated.relationshipOther.trim(),
      phone: updated.phone.trim(),
      localPhotoPath: localPhotoPath,
      createdAt: updated.createdAt,
      isPendingSync: updated.isPendingSync,
    );

    final idx = _children.indexWhere((c) => c.id == updated.id);
    if (idx >= 0) _children[idx] = finalChild;
    await _saveChildrenCache();
    notifyListeners();

    final payload = {
      'child_name': finalChild.childName,
      'date_of_birth': finalChild.toJson()['date_of_birth'],
      'gender': finalChild.gender,
      'relationship': finalChild.relationship,
      'relationship_other': finalChild.relationshipOther,
      'phone': finalChild.phone,
    };

    try {
      final resp = await _session.api.put(
        '${AppConfig.apiPrefix}/children/${finalChild.id}',
        body: payload,
      );
      if (resp['data'] is Map) {
        final serverChild = ChildProfile.fromJson(
          Map<String, dynamic>.from(resp['data'] as Map),
        ).copyWith(localPhotoPath: finalChild.localPhotoPath);
        final i = _children.indexWhere((c) => c.id == updated.id);
        if (i >= 0) _children[i] = serverChild;
        await _saveChildrenCache();
        notifyListeners();
      }
    } on ApiException {
      rethrow;
    }
  }

  Future<void> deleteChildProfile(String childId) async {
    _children.removeWhere((c) => c.id == childId);
    _assessmentsByChild.remove(childId);
    _draftsByChild.remove(childId);
    _observationsByChild.remove(childId);
    _screenTimeByChild.remove(childId);
    _activityProgressByChild.remove(childId);
    _reportsByChild.remove(childId);
    if (_selectedChildId == childId) {
      _selectedChildId = _children.isEmpty ? null : _children.first.id;
    }
    await _saveChildrenCache();
    await _cache.write(_selectedChildKey, _selectedChildId);
    notifyListeners();

    try {
      await _session.api.delete('${AppConfig.apiPrefix}/children/$childId');
    } on ApiException catch (err) {
      if (err.isNetworkError) {
        await _syncQueue.enqueue(
          SyncQueueItem(
            id: 'child_delete_$childId',
            operationType: 'child_delete',
            endpoint: '${AppConfig.apiPrefix}/children/$childId',
            method: 'DELETE',
            payload: const {},
            createdAt: DateTime.now(),
          ),
        );
      }
    }
  }

  // ==================== MODULE 1: ASSESSMENTS ====================

  Future<Map<String, dynamic>> calculateChildAgeOnServer(DateTime dob) async {
    final formatted =
        '${dob.year.toString().padLeft(4, '0')}-${dob.month.toString().padLeft(2, '0')}-${dob.day.toString().padLeft(2, '0')}';
    final resp = await _session.api.post(
      '${AppConfig.apiPrefix}/assessment/calculate-age',
      query: {'date_of_birth': formatted},
      authenticated: false,
    );
    return Map<String, dynamic>.from((resp['data'] as Map?) ?? {});
  }

  Future<AssessmentQuestionnaireResponse> fetchQuestionnaire(
    String childId, {
    String? language,
  }) async {
    final lang = language ?? NurtureLanguage.current;
    final resp = await _session.api.get(
      '${AppConfig.apiPrefix}/assessment/questionnaire/$childId',
      query: {'language': lang},
    );
    return AssessmentQuestionnaireResponse.fromJson(
      Map<String, dynamic>.from((resp['data'] as Map?) ?? {}),
    );
  }

  Future<FollowUpReviewResponse> fetchFollowUpReview({
    required String childId,
    required Map<String, String> answers,
    String? language,
  }) async {
    final lang = language ?? NurtureLanguage.current;
    final resp = await _session.api.post(
      '${AppConfig.apiPrefix}/assessment/follow-ups',
      query: {'language': lang},
      body: {'child_id': childId, 'answers': answers},
    );
    return FollowUpReviewResponse.fromJson(
      Map<String, dynamic>.from((resp['data'] as Map?) ?? {}),
    );
  }

  Future<DraftResumeResponse?> fetchActiveDraft(String childId) {
    final existing = _draftFetchInFlight[childId];
    if (existing != null) return existing;
    final future = _fetchActiveDraft(childId);
    _draftFetchInFlight[childId] = future;
    return future.whenComplete(() => _draftFetchInFlight.remove(childId));
  }

  Future<DraftResumeResponse?> _fetchActiveDraft(String childId) async {
    try {
      final resp = await _session.api.get(
        '${AppConfig.apiPrefix}/assessment/drafts/$childId',
      );
      final data = resp['data'];
      if (data is Map) {
        return DraftResumeResponse.fromJson(Map<String, dynamic>.from(data));
      }
      return null;
    } on ApiException catch (err) {
      if (err.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<AssessmentDraftModel> saveDraftToServer({
    required String childId,
    String? draftId,
    required Map<String, String> answers,
    Map<String, String>? confirmedAnswers,
    List<Map<String, dynamic>> clarifications = const [],
    String? currentQuestionId,
  }) async {
    final body = <String, dynamic>{
      if (draftId == null) 'child_id': childId,
      'answers': answers,
      if (confirmedAnswers != null) 'confirmed_answers': confirmedAnswers,
      'clarifications': clarifications,
      if (currentQuestionId != null) 'current_question_id': currentQuestionId,
    };

    final resp = draftId == null
        ? await _session.api.post(
            '${AppConfig.apiPrefix}/assessment/drafts',
            body: body,
          )
        : await _session.api.put(
            '${AppConfig.apiPrefix}/assessment/drafts/$draftId',
            body: body,
          );

    final draft = AssessmentDraftModel.fromJson(
      Map<String, dynamic>.from((resp['data'] as Map?) ?? {}),
    );

    _draftsByChild[childId] = {
      'draft_id': draft.id,
      'answers': draft.originalAnswers,
      'confirmed_answers': draft.confirmedAnswers,
      'current_question_id': draft.currentQuestionId,
      'resume_status': 'current',
      'updated_at': draft.updatedAt ?? DateTime.now().toIso8601String(),
    };
    await _saveMapCache(_draftsKey, _draftsByChild);
    notifyListeners();
    return draft;
  }

  Future<void> discardDraftOnServer({
    required String childId,
    required String draftId,
  }) async {
    await _session.api.delete(
      '${AppConfig.apiPrefix}/assessment/drafts/$draftId',
    );
    await clearAssessmentDraft(childId);
  }

  bool hasActiveDraft(String childId) => _draftsByChild[childId] != null;

  String? activeDraftId(String childId) =>
      _draftsByChild[childId]?['draft_id']?.toString();

  Map<String, String> assessmentDraftAnswers(String childId) {
    final draft = _draftsByChild[childId];
    if (draft == null || draft['answers'] is! Map) return {};
    return Map<String, String>.from(
      (draft['answers'] as Map).map(
        (k, v) => MapEntry(k.toString(), v.toString()),
      ),
    );
  }

  int assessmentDraftIndex(String childId) {
    final draft = _draftsByChild[childId];
    return (draft?['current_question_index'] as num?)?.toInt() ?? 0;
  }

  Future<void> saveAssessmentDraft({
    required String childId,
    required Map<String, String> answers,
    required int currentIndex,
  }) async {
    _draftsByChild[childId] = {
      ...?_draftsByChild[childId],
      'answers': answers,
      'current_question_index': currentIndex,
      'updated_at': DateTime.now().toIso8601String(),
    };
    await _saveMapCache(_draftsKey, _draftsByChild);
    notifyListeners();
  }

  Future<void> clearAssessmentDraft(String childId) async {
    _draftsByChild.remove(childId);
    await _saveMapCache(_draftsKey, _draftsByChild);
    notifyListeners();
  }

  List<AssessmentRecord> assessmentsForChild(String childId) {
    final list = _assessmentsByChild[childId] ?? const [];
    return List.unmodifiable(
      [...list]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  Future<void> refreshAssessmentHistory(String childId, {String? language}) {
    final existing = _historyRefreshInFlight[childId];
    if (existing != null) return existing;
    final future = _refreshAssessmentHistory(childId, language: language);
    _historyRefreshInFlight[childId] = future;
    return future.whenComplete(() => _historyRefreshInFlight.remove(childId));
  }

  Future<void> _refreshAssessmentHistory(
    String childId, {
    String? language,
    bool throwOnError = false,
  }) async {
    final lang = language ?? NurtureLanguage.current;
    try {
      final aResp = await _session.api.get(
        '${AppConfig.apiPrefix}/assessment/history/$childId',
        query: {'language': lang},
      );
      if (aResp['data'] is List) {
        _assessmentsByChild[childId] = (aResp['data'] as List)
            .whereType<Map>()
            .map((m) => AssessmentRecord.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        await _saveMapCache(
          _assessmentsKey,
          _assessmentsByChild.map(
            (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
          ),
        );
        notifyListeners();
      }
    } catch (_) {
      if (throwOnError) rethrow;
    }
  }

  Future<AssessmentRecord> fetchAssessmentDetails(
    String assessmentId, {
    String? language,
  }) async {
    final lang = language ?? NurtureLanguage.current;
    final resp = await _session.api.get(
      '${AppConfig.apiPrefix}/assessment/details/$assessmentId',
      query: {'language': lang},
    );
    return AssessmentRecord.fromJson(
      Map<String, dynamic>.from((resp['data'] as Map?) ?? {}),
    );
  }

  Future<AssessmentRecord> submitAssessment({
    required ChildProfile child,
    required List<AssessmentQuestion> questions,
    required Map<String, String> answers,
    List<Map<String, dynamic>> clarifications = const [],
    Map<String, String>? confirmedAnswers,
    String? draftId,
    String? language,
  }) {
    final existing = _submitInFlight[child.id];
    if (existing != null) return existing;
    final future = _submitAssessment(
      child: child,
      questions: questions,
      answers: answers,
      clarifications: clarifications,
      confirmedAnswers: confirmedAnswers,
      draftId: draftId,
      language: language,
    );
    _submitInFlight[child.id] = future;
    return future.whenComplete(() => _submitInFlight.remove(child.id));
  }

  Future<AssessmentRecord> _submitAssessment({
    required ChildProfile child,
    required List<AssessmentQuestion> questions,
    required Map<String, String> answers,
    List<Map<String, dynamic>> clarifications = const [],
    Map<String, String>? confirmedAnswers,
    String? draftId,
    String? language,
  }) async {
    final lang = language ?? NurtureLanguage.current;
    final resp = await _session.api.post(
      '${AppConfig.apiPrefix}/assessment/submit',
      query: {'language': lang},
      body: {
        'child_id': child.id,
        'answers': answers,
        'clarifications': clarifications,
        if (confirmedAnswers != null) 'confirmed_answers': confirmedAnswers,
        if (draftId != null) 'draft_id': draftId,
      },
    );
    final record = AssessmentRecord.fromJson(
      Map<String, dynamic>.from(resp['data'] as Map),
    );
    _assessmentsByChild
        .putIfAbsent(child.id, () => [])
        .removeWhere((item) => item.id == record.id);
    _assessmentsByChild.putIfAbsent(child.id, () => []).insert(0, record);
    await clearAssessmentDraft(child.id);
    await _saveMapCache(
      _assessmentsKey,
      _assessmentsByChild.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
    );
    notifyListeners();
    await refreshAssessmentHistory(child.id, language: lang);
    return record;
  }

  // ==================== MODULE 1: OFFICIAL PDF REPORTS ====================

  Future<Map<String, dynamic>> getAssessmentReportMetadata(
    String assessmentId,
  ) async {
    final resp = await _session.api.get(
      '${AppConfig.apiPrefix}/assessment/reports/$assessmentId',
      query: {'language': 'en', 'format_version': '1.0'},
    );
    return Map<String, dynamic>.from((resp['data'] as Map?) ?? {});
  }

  Future<Map<String, dynamic>> generateAssessmentReport(
    String assessmentId,
  ) async {
    final resp = await _session.api.post(
      '${AppConfig.apiPrefix}/assessment/reports/$assessmentId/generate',
      query: {'language': 'en', 'format_version': '1.0'},
    );
    return Map<String, dynamic>.from((resp['data'] as Map?) ?? {});
  }

  Future<Map<String, dynamic>> getAssessmentReportDownloadLink(
    String reportId,
  ) async {
    final resp = await _session.api.get(
      '${AppConfig.apiPrefix}/assessment/reports/$reportId/download',
    );
    return Map<String, dynamic>.from((resp['data'] as Map?) ?? {});
  }

  Future<Uint8List> downloadAssessmentReportBytes(String downloadUrl) {
    return _session.api.downloadBytes(downloadUrl);
  }

  // ==================== MODULE 2: OBSERVATIONS ====================

  List<ObservationSessionRecord> observationsForChild(String childId) {
    final list = _observationsByChild[childId] ?? const [];
    return List.unmodifiable(
      [...list]..sort((a, b) => b.recordedAt.compareTo(a.recordedAt)),
    );
  }

  Future<ObservationSessionRecord> saveObservationSession(
    ObservationSessionRecord session,
  ) async {
    ObservationSessionRecord saved = session;
    try {
      final resp = await _session.api.post(
        '${AppConfig.apiPrefix}/observations/sessions',
        body: session.toApiPayload(),
      );
      saved = ObservationSessionRecord.fromJson(
        Map<String, dynamic>.from(resp['data'] as Map),
      );
    } on ApiException catch (err) {
      if (!err.isNetworkError) rethrow;
      saved = ObservationSessionRecord(
        id: session.id,
        childId: session.childId,
        activityCode: session.activityCode,
        activityTitle: session.activityTitle,
        durationSeconds: session.durationSeconds,
        framesProcessed: session.framesProcessed,
        faceDetectedFrames: session.faceDetectedFrames,
        faceVisibilityRatio: session.faceVisibilityRatio,
        attentionProxyScore: session.attentionProxyScore,
        engagementLevel: session.engagementLevel,
        lightingStatus: session.lightingStatus,
        summaryText: session.summaryText,
        disclaimer: Disclaimers.observation,
        recordedAt: session.recordedAt,
        metrics: session.metrics,
        isPendingSync: true,
      );
      await _syncQueue.enqueue(
        SyncQueueItem(
          id: 'obs_${session.id}',
          operationType: 'observation_save',
          endpoint: '${AppConfig.apiPrefix}/observations/sessions',
          method: 'POST',
          payload: session.toApiPayload(),
          createdAt: DateTime.now(),
        ),
      );
    }

    _observationsByChild.putIfAbsent(saved.childId, () => []).insert(0, saved);
    await _saveMapCache(
      _observationsKey,
      _observationsByChild.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
    );
    notifyListeners();
    return saved;
  }

  // ==================== MODULE 3: SCREEN TIME ====================

  List<ScreenTimeEntry> screenTimeForChild(String childId) {
    final list = _screenTimeByChild[childId] ?? const [];
    return List.unmodifiable(
      [...list]..sort((a, b) => b.entryDate.compareTo(a.entryDate)),
    );
  }

  int dailyScreenTimeTotal(String childId, DateTime date, {String? excludeId}) {
    final key =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return screenTimeForChild(childId)
        .where((e) => e.formattedDate == key && e.id != excludeId)
        .fold<int>(0, (sum, e) => sum + e.durationMinutes);
  }

  Map<String, dynamic> whoGuidelineForChild(ChildProfile child, int minutes) {
    final ageMonths = AgeUtils.calculateAgeInMonths(child.dateOfBirth);
    Map<String, dynamic>? matched;
    for (final g in _whoGuidelines) {
      final minM = (g['min_age_months'] as num).toInt();
      final maxM = (g['max_age_months'] as num).toInt();
      if (ageMonths >= minM && ageMonths <= maxM) {
        matched = g;
        break;
      }
    }
    final limit =
        (matched?['daily_limit_minutes'] as num?)?.toInt() ??
        (ageMonths >= 24 ? 60 : 0);
    final label = (matched?['label'] ?? '0-60 months').toString();
    final exceeds = minutes > limit;
    return {
      'limit': limit,
      'label': label,
      'exceeds': exceeds,
      'recommendation': (matched?['recommendation'] ?? '').toString(),
      'alert_message': exceeds
          ? 'Daily screen time ($minutes min) exceeds the WHO reference limit ($limit min/day) for $label. Screen exposure is not a diagnosis.'
          : 'Daily screen time ($minutes min) is within the WHO reference guideline ($limit min/day) for $label.',
    };
  }

  Future<void> addScreenTimeEntry(ScreenTimeEntry entry) async {
    final existingDay = dailyScreenTimeTotal(entry.childId, entry.entryDate);
    if (existingDay + entry.durationMinutes > 1440) {
      throw const ApiException(
        422,
        'Total screen time for one date cannot exceed 24 hours (1440 minutes).',
      );
    }

    ScreenTimeEntry saved = entry;
    try {
      final resp = await _session.api.post(
        '${AppConfig.apiPrefix}/screen-time/',
        body: entry.toApiPayload(),
      );
      saved = ScreenTimeEntry.fromJson(
        Map<String, dynamic>.from(resp['data'] as Map),
      );
    } on ApiException catch (err) {
      if (!err.isNetworkError) rethrow;
      saved = ScreenTimeEntry(
        id: entry.id,
        childId: entry.childId,
        entryDate: entry.entryDate,
        durationMinutes: entry.durationMinutes,
        category: entry.category,
        sessionCount: entry.sessionCount,
        device: entry.device,
        supervised: entry.supervised,
        behaviorTags: entry.behaviorTags,
        notes: entry.notes,
        isPendingSync: true,
      );
      await _syncQueue.enqueue(
        SyncQueueItem(
          id: 'st_create_${entry.id}',
          operationType: 'screen_time_create',
          endpoint: '${AppConfig.apiPrefix}/screen-time/',
          method: 'POST',
          payload: entry.toApiPayload(),
          createdAt: DateTime.now(),
        ),
      );
    }

    _screenTimeByChild.putIfAbsent(saved.childId, () => []).insert(0, saved);
    await _saveMapCache(
      _screenTimeKey,
      _screenTimeByChild.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
    );
    notifyListeners();
  }

  Future<void> updateScreenTimeEntry(ScreenTimeEntry updated) async {
    final existingDay = dailyScreenTimeTotal(
      updated.childId,
      updated.entryDate,
      excludeId: updated.id,
    );
    if (existingDay + updated.durationMinutes > 1440) {
      throw const ApiException(
        422,
        'Total screen time for one date cannot exceed 24 hours (1440 minutes).',
      );
    }

    final list = _screenTimeByChild[updated.childId];
    if (list != null) {
      final idx = list.indexWhere((e) => e.id == updated.id);
      if (idx >= 0) list[idx] = updated;
    }
    await _saveMapCache(
      _screenTimeKey,
      _screenTimeByChild.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
    );
    notifyListeners();

    try {
      await _session.api.put(
        '${AppConfig.apiPrefix}/screen-time/${updated.id}',
        body: updated.toApiPayload(),
      );
    } on ApiException catch (err) {
      if (!err.isNetworkError) rethrow;
      await _syncQueue.enqueue(
        SyncQueueItem(
          id: 'st_update_${updated.id}',
          operationType: 'screen_time_update',
          endpoint: '${AppConfig.apiPrefix}/screen-time/${updated.id}',
          method: 'PUT',
          payload: updated.toApiPayload(),
          createdAt: DateTime.now(),
        ),
      );
    }
  }

  Future<void> deleteScreenTimeEntry(String childId, String entryId) async {
    _screenTimeByChild[childId]?.removeWhere((e) => e.id == entryId);
    await _saveMapCache(
      _screenTimeKey,
      _screenTimeByChild.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
    );
    notifyListeners();

    try {
      await _session.api.delete('${AppConfig.apiPrefix}/screen-time/$entryId');
    } on ApiException catch (err) {
      if (err.isNetworkError) {
        await _syncQueue.enqueue(
          SyncQueueItem(
            id: 'st_delete_$entryId',
            operationType: 'screen_time_delete',
            endpoint: '${AppConfig.apiPrefix}/screen-time/$entryId',
            method: 'DELETE',
            payload: const {},
            createdAt: DateTime.now(),
          ),
        );
      }
    }
  }

  // ==================== MODULE 4: HOME GUIDANCE ====================

  List<DevelopmentalActivity> recommendedActivitiesForChild(
    ChildProfile child,
  ) {
    final ageMonths = AgeUtils.calculateAgeInMonths(child.dateOfBirth);
    final assessments = assessmentsForChild(child.id);
    final latest = assessments.isNotEmpty ? assessments.first : null;
    final obsList = observationsForChild(child.id);
    final latestObs = obsList.isNotEmpty ? obsList.first : null;
    final progressMap = _activityProgressByChild[child.id] ?? const {};

    const domainMap = {
      'communication': 'communication',
      'social': 'social_interaction',
      'social_interaction': 'social_interaction',
      'cognitive': 'attention',
      'attention': 'attention',
      'motor': 'motor_development',
      'motor_development': 'motor_development',
      'behavioral': 'general_development',
      'general_development': 'general_development',
    };

    final weights = <String, double>{};
    final flagged = <String>{};
    if (latest != null) {
      for (final d in latest.flaggedDomains) {
        final mapped = domainMap[d] ?? d;
        flagged.add(mapped);
        weights[mapped] = (weights[mapped] ?? 0) + 40;
      }
      for (final d in latest.domains) {
        final mapped = domainMap[d.domain] ?? d.domain;
        final existing = weights[mapped] ?? 0;
        final pct = d.concernPercentage ?? 0.0;
        if (pct > existing) {
          weights[mapped] = pct;
        }
      }
    }
    if (latestObs != null && latestObs.attentionProxyScore < 60) {
      weights['attention'] = (weights['attention'] ?? 0) + 25;
      weights['social_interaction'] = (weights['social_interaction'] ?? 0) + 15;
    }

    final eligible = _catalogActivities
        .where(
          (a) => ageMonths >= a.minAgeMonths && ageMonths <= a.maxAgeMonths,
        )
        .map((a) {
          final prog = progressMap[a.activityId];
          final status = (prog?['status'] ?? 'pending').toString();
          final notes = (prog?['parent_notes'] ?? '').toString();
          final completedAt = prog?['completed_at'] != null
              ? DateTime.tryParse(prog!['completed_at'].toString())
              : null;

          var score = weights[a.domain] ?? 10.0;
          if (flagged.contains(a.domain)) score += 20;
          if (status == 'in_progress') score += 8;
          if (status == 'completed') score -= 15;

          final reason = flagged.contains(a.domain)
              ? 'Prioritized for ${a.domain.replaceAll('_', ' ')} from latest assessment.'
              : (latest == null
                    ? 'Age-appropriate home activity for $ageMonths months.'
                    : 'Recommended for $ageMonths months in ${a.domain.replaceAll('_', ' ')}.');

          return a.copyWith(
            relevanceScore: score,
            recommendationReason: reason,
            progressStatus: status,
            parentNotes: notes,
            completedAt: completedAt,
          );
        })
        .toList();

    eligible.sort((a, b) {
      final cmp = b.relevanceScore.compareTo(a.relevanceScore);
      return cmp != 0 ? cmp : a.title.compareTo(b.title);
    });
    return eligible;
  }

  Future<void> updateActivityStatus({
    required String childId,
    required String activityCode,
    required String status,
    String parentNotes = '',
  }) async {
    final childMap = _activityProgressByChild.putIfAbsent(childId, () => {});
    childMap[activityCode] = {
      'activity_code': activityCode,
      'status': status,
      'parent_notes': parentNotes,
      'completed_at': status == 'completed'
          ? DateTime.now().toUtc().toIso8601String()
          : null,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    await _saveMapCache(_activityProgressKey, _activityProgressByChild);
    notifyListeners();

    final payload = {
      'child_id': childId,
      'activity_code': activityCode,
      'status': status,
      'parent_notes': parentNotes,
    };

    try {
      await _session.api.post(
        '${AppConfig.apiPrefix}/guidance/progress',
        body: payload,
      );
    } on ApiException catch (err) {
      if (err.isNetworkError) {
        await _syncQueue.enqueue(
          SyncQueueItem(
            id: 'act_${childId}_$activityCode',
            operationType: 'activity_progress',
            endpoint: '${AppConfig.apiPrefix}/guidance/progress',
            method: 'POST',
            payload: payload,
            createdAt: DateTime.now(),
          ),
        );
      }
    }
  }

  // ==================== MODULE 5: REPORTS & CHAT HISTORY ====================

  Map<String, dynamic>? reportMetadataForAssessment(String assessmentId) =>
      _reportMetadataByAssessment[assessmentId];

  List<Map<String, dynamic>> chatHistoryForChild(String childId) =>
      List.unmodifiable(_chatHistoryByChild[childId] ?? const []);

  List<GeneratedReportRecord> reportsForChild(String childId) {
    final list = _reportsByChild[childId] ?? const [];
    return List.unmodifiable(
      [...list]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  Future<void> saveReportRecord(GeneratedReportRecord report) async {
    _reportsByChild.putIfAbsent(report.childId, () => []).insert(0, report);
    await _saveMapCache(
      _reportsKey,
      _reportsByChild.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
    );
    notifyListeners();

    final payload = {
      'child_id': report.childId,
      'report_title': report.reportTitle,
      'date_from': report.dateFrom.toIso8601String().substring(0, 10),
      'date_to': report.dateTo.toIso8601String().substring(0, 10),
      'storage_path': report.storagePath,
      'summary_snapshot': {'local_path': report.localFilePath},
    };
    try {
      await _session.api.post('${AppConfig.apiPrefix}/reports/', body: payload);
    } catch (_) {}
  }

  Future<void> deleteReportRecord(
    String childId,
    GeneratedReportRecord report,
  ) async {
    _reportsByChild[childId]?.removeWhere((r) => r.id == report.id);
    await _saveMapCache(
      _reportsKey,
      _reportsByChild.map(
        (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
      ),
    );
    notifyListeners();

    try {
      final f = File(report.localFilePath);
      if (await f.exists()) await f.delete();
    } catch (_) {}

    try {
      await _session.api.delete('${AppConfig.apiPrefix}/reports/${report.id}');
    } catch (_) {}
  }

  Future<void> _saveChildrenCache() async {
    await _cache.write(_childrenKey, _children.map((e) => e.toJson()).toList());
  }

  Future<void> _saveMapCache(String key, Map<String, dynamic> map) async {
    await _cache.write(key, map);
  }
}
