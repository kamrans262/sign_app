import 'dart:async';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/services/active_company_session.dart';
import '../../auth/data/mobile_auth_repository.dart';
import '../data/m20_push_api.dart';

/// M20 Stage 2: one background-safe device registration coordinator. Never
/// stores a Firebase Installation ID (FID) in preferences or logs. The OS permission
/// is requested once on the first authenticated launch after company selection.
class M20PushCoordinator with WidgetsBindingObserver {
  M20PushCoordinator({M20PushApi? api}) : _api = api ?? M20PushApi.shared;

  static final shared = M20PushCoordinator();
  static final navigatorKey = GlobalKey<NavigatorState>();
  static const _storage = FlutterSecureStorage();
  static const _installationKey = 's2d.m20.push.installation.id';
  static const _permissionRequestedKey = 's2d.m20.push.permission.requested.v1';
  final M20PushApi _api;
  final ValueNotifier<int> inboxChanges = ValueNotifier<int>(0);
  static const _androidAlerts = MethodChannel('sign2digital/notification_alerts');
  final Set<String> _foregroundIds = <String>{};

  StreamSubscription<String>? _refreshSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  VoidCallback? _openInbox;
  bool _started = false;
  bool _registering = false;
  bool _syncing = false;
  bool _syncAgain = false;
  int? _pendingOpenCompany;
  int? _pendingNotificationId;
  int? _openedNotificationId;

  int? takeOpenedNotificationId() {
    final id = _openedNotificationId;
    _openedNotificationId = null;
    return id;
  }

  static bool get _supported => !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
       defaultTargetPlatform == TargetPlatform.iOS);

  static bool get _initialized => _supported && Firebase.apps.isNotEmpty;

  static String get _platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  void attach({VoidCallback? openInbox}) {
    if (openInbox != null) { _openInbox = openInbox; }
    if (!_initialized || _started) { return; }
    _started = true;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: true, badge: true, sound: true,
          ).catchError((Object _) {}));
    }
    WidgetsBinding.instance.addObserver(this);
    ActiveCompanySession.selected.addListener(_companyChanged);
    _refreshSubscription = FirebaseMessaging.instance.onRegistered.listen(
      (fid) { unawaited(_registerIfEnabled(fid)); },
      onError: (Object _) {},
    );
    if (defaultTargetPlatform == TargetPlatform.android) {
      _androidAlerts.setMethodCallHandler((call) async {
        if (call.method == 'open' && call.arguments is Map) {
          _onOpenedData(Map<String, dynamic>.from(call.arguments as Map));
        }
      });
      unawaited(_androidAlerts.invokeMapMethod<String, dynamic>('takeInitial')
          .then<void>((data) { if (data != null) _onOpenedData(data); })
          .catchError((Object _) {}));
    }
    _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
      inboxChanges.value++;
      if (defaultTargetPlatform == TargetPlatform.android) {
        unawaited(_showAndroidForeground(message));
      }
    });
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _onOpened(message);
    });
    unawaited(FirebaseMessaging.instance.getInitialMessage().then((message) {
      if (message != null) { _onOpened(message); }
    }).catchError((Object _) {}));
    _companyChanged();
  }

  Future<void> _showAndroidForeground(RemoteMessage message) async {
    final company = int.tryParse(message.data['company_id']?.toString() ?? '');
    final id = int.tryParse(message.data['notification_id']?.toString() ?? '');
    final notification = message.notification;
    if (!MobileAuthRepository.shared.isSignedIn || company == null ||
        company != ActiveCompanySession.companyId || id == null || id < 1 ||
        notification == null) return;
    final key = '$company:$id';
    if (!_foregroundIds.add(key)) return;
    if (_foregroundIds.length > 200) _foregroundIds.remove(_foregroundIds.first);
    try {
      await _androidAlerts.invokeMethod<void>('show', {
        'company_id': company.toString(), 'notification_id': id.toString(),
        'title': notification.title ?? 'Sign2Digital',
        'body': notification.body ?? '',
      });
    } catch (_) {
      // Native notifications are best effort, and must respect OS settings.
    }
  }

  void _onOpened(RemoteMessage message) => _onOpenedData(message.data);

  void _onOpenedData(Map<String, dynamic> data) {
    final company = int.tryParse(data['company_id']?.toString() ?? '');
    if (company == null || company < 1) { return; }
    _pendingOpenCompany = company;
    _pendingNotificationId = int.tryParse(data['notification_id']?.toString() ?? '');
    _tryOpen();
  }

  void _tryOpen() {
    if (_pendingOpenCompany != ActiveCompanySession.companyId ||
        !MobileAuthRepository.shared.isSignedIn || _openInbox == null) { return; }
    final company = _pendingOpenCompany;
    final notificationId = _pendingNotificationId;
    _pendingOpenCompany = null;
    _pendingNotificationId = null;
    // The inbox will independently load the authenticated user's records;
    // never navigate directly to a document based on untrusted push data.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigatorKey.currentState != null &&
          MobileAuthRepository.shared.isSignedIn &&
          company == ActiveCompanySession.companyId) {
        _openedNotificationId = notificationId;
        _openInbox?.call();
      }
    });
  }

  void _companyChanged() {
    _foregroundIds.clear();
    if (!MobileAuthRepository.shared.isSignedIn ||
        ActiveCompanySession.companyId == null) { return; }
    _tryOpen();
    // Wait for the authenticated company screen to appear before the OS dialog.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_started && MobileAuthRepository.shared.isSignedIn &&
          ActiveCompanySession.companyId != null) {
        unawaited(syncRegistration());
      }
    });
  }

  /// Resume/reselect can restore a rotated Firebase installation or APNs mapping.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      inboxChanges.value++;
      unawaited(syncRegistration());
    }
  }

  static String _uuid() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<String> _installationId() async {
    final existing = await _storage.read(key: _installationKey);
    if (existing != null && existing.length == 36) { return existing; }
    final id = _uuid();
    await _storage.write(key: _installationKey, value: id);
    return id;
  }

  Future<String?> _currentFid() async {
    if (!_initialized) { return null; }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // APNs can become available a few seconds after the first permission
      // grant. Retry briefly so the user does not have to reopen the app.
      var apnsReady = false;
      for (var attempt = 0; attempt < 5; attempt++) {
        final apns = await FirebaseMessaging.instance.getAPNSToken();
        if (apns != null && apns.isNotEmpty) {
          apnsReady = true;
          break;
        }
        if (attempt < 4) await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!apnsReady) return null;
    }
    // 17.x emits the FID asynchronously through onRegistered.
    final received = Completer<String?>();
    final subscription = FirebaseMessaging.instance.onRegistered.listen((fid) {
      if (!received.isCompleted) { received.complete(fid); }
    });
    try {
      await FirebaseMessaging.instance.register();
      return await received.future.timeout(
        const Duration(seconds: 15), onTimeout: () => null,
      );
    } finally {
      await subscription.cancel();
    }
  }

  Future<void> _registerIfEnabled(String fid) async {
    if (_syncing || _registering || !MobileAuthRepository.shared.isSignedIn ||
        ActiveCompanySession.companyId == null || !_initialized) { return; }
    _registering = true;
    try {
      final company = ActiveCompanySession.companyId;
      final preferences = await _api.preferences();
      if (!preferences.pushEnabled || !preferences.pushAvailable ||
          company != ActiveCompanySession.companyId) { return; }
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) { return; }
      if (fid.isNotEmpty) {
        await _api.register(installationId: await _installationId(),
            platform: _platform, fid: fid);
      }
    } catch (_) {
      // Push setup must never interrupt existing authenticated workflows.
    } finally {
      _registering = false;
    }
  }

  @visibleForTesting
  static bool shouldRequestPermission(AuthorizationStatus status, {
    required bool isAndroid,
    required bool previouslyRequested,
  }) =>
      !previouslyRequested &&
      (status == AuthorizationStatus.notDetermined ||
       (isAndroid && status == AuthorizationStatus.denied));

  @visibleForTesting
  static bool hasPushPermission(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  /// Automatically requests OS permission only once, after an authenticated
  /// company is selected, then registers this installation with Laravel.
  /// Subsequent launches refresh registration without asking again. A denial
  /// is respected, and an unavailable server never triggers an OS prompt.
  Future<void> syncRegistration() async {
    if (!_initialized || !_started || !MobileAuthRepository.shared.isSignedIn ||
        ActiveCompanySession.companyId == null) { return; }
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    _syncing = true;
    try {
      final company = ActiveCompanySession.companyId;
      final preferences = await _api.preferences();
      if (!preferences.pushAvailable ||
          company != ActiveCompanySession.companyId) { return; }

      var settings = await FirebaseMessaging.instance.getNotificationSettings();
      // On Android 13+, an unasked permission can report "denied" rather
      // than "notDetermined". Persist the first request locally so a prior
      // denial is never treated as permission to ask repeatedly.
      final previouslyRequested =
          await _storage.read(key: _permissionRequestedKey) == '1';
      if (shouldRequestPermission(settings.authorizationStatus,
          isAndroid: defaultTargetPlatform == TargetPlatform.android,
          previouslyRequested: previouslyRequested)) {
        await _storage.write(key: _permissionRequestedKey, value: '1');
        settings = await FirebaseMessaging.instance.requestPermission(
          alert: true, badge: true, sound: true, provisional: false,
        );
      }
      // Do not repeat denied prompts or register without device consent.
      if (!hasPushPermission(settings.authorizationStatus) ||
          !MobileAuthRepository.shared.isSignedIn ||
          company != ActiveCompanySession.companyId) { return; }

      // Firebase emits the private installation ID through onRegistered.
      // On Apple platforms registration waits until APNs has issued a token.
      final fid = await _currentFid();
      if (fid == null || fid.isEmpty ||
          !MobileAuthRepository.shared.isSignedIn ||
          company != ActiveCompanySession.companyId) { return; }

      await _api.register(installationId: await _installationId(),
          platform: _platform, fid: fid);
      if (!preferences.pushEnabled &&
          MobileAuthRepository.shared.isSignedIn &&
          company == ActiveCompanySession.companyId) {
        await _api.update(preferences, pushEnabled: true);
      }
    } catch (_) {
      // A temporary Firebase/API failure must not interrupt other modules.
      // Registration is retried when the app resumes or company changes.
    } finally {
      _syncing = false;
      if (_syncAgain) {
        _syncAgain = false;
        unawaited(syncRegistration());
      }
    }
  }

  Future<void> revokeBeforeLogout() async {
    if (!_initialized || !MobileAuthRepository.shared.isSignedIn) { return; }
    try {
      final id = await _storage.read(key: _installationKey);
      if (id != null) { await _api.revoke(installationId: id); }
    } catch (_) {
      // Logout must remain available offline; this device's next login will
      // revoke registrations for previous users with the same installation.
    }
  }

  void dispose() {
    ActiveCompanySession.selected.removeListener(_companyChanged);
    WidgetsBinding.instance.removeObserver(this);
    _refreshSubscription?.cancel();
    _messageSubscription?.cancel();
    _openedSubscription?.cancel();
    if (defaultTargetPlatform == TargetPlatform.android) {
      _androidAlerts.setMethodCallHandler(null);
    }
    _foregroundIds.clear();
    _started = false;
  }
}
