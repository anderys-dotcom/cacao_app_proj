import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'pin_service.dart';

enum LockState {
  checking,
  signedOut,
  needsPinSetup,
  locked,
  unlocked,
  needsReauth,
  unavailable,
}

class LockService extends ChangeNotifier {
  LockService(
    this.auth,
    this.pins, {
    Connectivity? connectivity,
    DateTime Function()? clock,
    Future<void> Function(String uid)? beforeSignOut,
  }) : connectivity = connectivity ?? Connectivity(),
       clock = clock ?? DateTime.now,
       beforeSignOut = beforeSignOut ?? ((_) async {}) {
    _startupTimer = Timer(startupTimeout, () => _set(LockState.unavailable));
    _authSubscription = auth.authStateChanges().listen(
      (user) {
        if (_submittingPassword || user?.uid != auth.currentUser?.uid) return;
        if (!_receivedAuthEvent || user?.uid != _uid) {
          _receivedAuthEvent = true;
          _verificationUid = null;
          _uid = user?.uid;
          _checking();
          unawaited(restore());
        }
      },
      onError: (Object error, StackTrace stackTrace) =>
          _set(LockState.unavailable),
    );
    _connectivitySubscription = this.connectivity.onConnectivityChanged.listen((
      _,
    ) {
      if (state == LockState.unlocked || state == LockState.locked) {
        unawaited(checkToken());
      }
    });
  }
  final FirebaseAuth auth;
  final PinService pins;
  final Connectivity connectivity;
  final DateTime Function() clock;
  final Future<void> Function(String uid) beforeSignOut;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  LockState state = LockState.checking;
  PinRecord? record;
  int? pendingAuthTime;
  String? _uid;
  String? _verificationUid;
  bool _submittingPassword = false;
  bool _receivedAuthEvent = false;
  int _revision = 0;
  Timer? _expiry;
  Timer? _startupTimer;
  Future<void> _attemptQueue = Future.value();
  static const window = Duration(days: 15);
  static const _clockChannel = MethodChannel('cacao_app/clock');
  static const _restartChannel = MethodChannel('cacao_app/restart');
  static const cacheResetKey = 'staff_cache_reset_pending';
  static const startupTimeout = Duration(seconds: 10);
  static const pinSetupTimeout = Duration(seconds: 60);
  int get secondsNow => clock().toUtc().millisecondsSinceEpoch ~/ 1000;

  Future<PinRecord> _clockChecked(PinRecord current) async {
    final data = await _clockChannel.invokeMapMethod<String, dynamic>(
      'checkpoint',
    );
    final boot = data?['bootCount'] as int?;
    final elapsed = data?['elapsedSeconds'] as int?;
    if (elapsed == null || elapsed < 0) {
      throw StateError('Device clock unavailable');
    }
    if (boot != null && boot >= 0 &&
        current.bootCount == boot && current.elapsedSeconds != null) {
      final passed = elapsed - current.elapsedSeconds!;
      if (passed < 0 || secondsNow + 300 < current.highestTime + passed) {
        throw const FormatException('Clock moved backwards');
      }
    }
    return current.copyWith(
      highestTime: secondsNow > current.highestTime
          ? secondsNow
          : current.highestTime,
      bootCount: boot == null || boot < 0 ? -1 : boot,
      elapsedSeconds: elapsed,
    );
  }

  void _set(LockState next) {
    if (next != LockState.checking) _startupTimer?.cancel();
    state = next;
    notifyListeners();
  }

  void _checking() {
    _set(LockState.checking);
    _startupTimer?.cancel();
    _startupTimer = Timer(startupTimeout, () => _set(LockState.unavailable));
  }

  void retry() {
    final user = auth.currentUser;
    if (user != null && _verificationUid == user.uid) {
      unawaited(_finishPasswordSignIn(user));
    } else {
      unawaited(restore());
    }
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final remaining = (record!.authTime + window.inSeconds - secondsNow).clamp(
      0,
      window.inSeconds,
    );
    _expiry = Timer(Duration(seconds: remaining), () {
      if (state == LockState.unlocked || state == LockState.locked) {
        _set(LockState.needsReauth);
      }
    });
  }

  bool get _expired =>
      record == null ||
      secondsNow >= record!.authTime + window.inSeconds ||
      secondsNow < record!.highestTime;

  Future<void> restore() async {
    final revision = ++_revision;
    final user = auth.currentUser;
    if (user == null) {
      record = null;
      pendingAuthTime = null;
      _expiry?.cancel();
      _set(LockState.signedOut);
      return;
    }
    _checking();
    try {
      final restored = await pins.readFor(user.uid).timeout(startupTimeout);
      if (auth.currentUser?.uid != user.uid || revision != _revision) return;
      record = restored;
      if (record == null) {
        _set(LockState.needsReauth);
        return;
      }
      if (record!.attempts >= 5) {
        await signOut();
        return;
      }
      if (_expired) {
        _set(LockState.needsReauth);
        return;
      }
      final checked = await _clockChecked(record!).timeout(startupTimeout);
      if (auth.currentUser?.uid != user.uid || revision != _revision) return;
      await pins.save(checked).timeout(startupTimeout);
      if (auth.currentUser?.uid != user.uid || revision != _revision) return;
      record = checked;
      _set(LockState.locked);
      _scheduleExpiry();
      unawaited(checkToken());
    } on FormatException {
      if (revision != _revision) return;
      record = null;
      _set(LockState.needsReauth);
    } catch (_) {
      if (revision != _revision) return;
      _set(LockState.unavailable);
    }
  }

  Future<void> checkToken() async {
    final revision = _revision;
    final user = auth.currentUser;
    if (user == null || record == null || state == LockState.needsReauth) {
      return;
    }
    IdTokenResult result;
    try {
      result = await user.getIdTokenResult(true).timeout(startupTimeout);
      if (revision != _revision || auth.currentUser?.uid != user.uid) return;
    } on FirebaseAuthException catch (error) {
      if (revision != _revision) return;
      if (error.code != 'network-request-failed' &&
          error.code != 'unavailable') {
        _set(LockState.needsReauth);
      }
      return;
    } on PlatformException catch (error) {
      if (revision != _revision) return;
      if (error.code != 'network-request-failed' &&
          error.code != 'unavailable') {
        _set(LockState.needsReauth);
      }
      return;
    } on TimeoutException {
      return;
    }
    try {
      if (auth.currentUser?.uid != user.uid) return;
      final claims = result.claims ?? {};
      final authTime = claims['auth_time'];
      final issued = claims['iat'];
      final provider = (claims['firebase'] as Map?)?['sign_in_provider'];
      if (claims['sub'] != user.uid ||
          provider != 'password' ||
          authTime is! num ||
          issued is! num ||
          authTime.toInt() != record!.authTime ||
          issued.toInt() < authTime.toInt() ||
          secondsNow < issued.toInt() - 300 ||
          _expired) {
        _set(LockState.needsReauth);
        return;
      }
      final checked = await _clockChecked(
        record!.copyWith(
          highestTime: secondsNow > record!.highestTime
              ? secondsNow
              : record!.highestTime,
        ),
      );
      if (revision != _revision || auth.currentUser?.uid != user.uid) return;
      await pins.save(checked);
      if (revision != _revision || auth.currentUser?.uid != user.uid) return;
      record = checked;
      _scheduleExpiry();
    } on FormatException {
      if (revision != _revision) return;
      _set(LockState.needsReauth);
    } catch (_) {
      if (revision != _revision) return;
      _set(LockState.unavailable);
    }
  }

  Future<void> signIn(String email, String password) async {
    if (_submittingPassword) return;
    _submittingPassword = true;
    ++_revision;
    try {
      final credential = await auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = credential.user;
      if (user == null || auth.currentUser?.uid != user.uid) {
        throw StateError('Account changed during sign-in.');
      }
      _receivedAuthEvent = true;
      _uid = user.uid;
      _verificationUid = user.uid;
      await _finishPasswordSignIn(user);
    } finally {
      _submittingPassword = false;
      if (auth.currentUser?.uid != _uid) {
        _verificationUid = null;
        _uid = auth.currentUser?.uid;
        await restore();
      }
    }
  }

  Future<void> _finishPasswordSignIn(User user) async {
    final revision = ++_revision;
    _uid = user.uid;
    _checking();
    try {
      final result = await user.getIdTokenResult(true).timeout(startupTimeout);
      if (revision != _revision || auth.currentUser?.uid != user.uid) return;
      final claims = result.claims ?? {};
      final time = claims['auth_time'];
      if (claims['sub'] != user.uid ||
          (claims['firebase'] as Map?)?['sign_in_provider'] != 'password' ||
          time is! num ||
          secondsNow >= time + window.inSeconds ||
          secondsNow < time - 300) {
        _verificationUid = null;
        _set(LockState.needsReauth);
        return;
      }
      PinRecord? existing;
      try {
        existing = await pins.readFor(user.uid).timeout(startupTimeout);
      } on FormatException {
        await pins.clearFor(user.uid).timeout(startupTimeout);
      }
      if (revision != _revision || auth.currentUser?.uid != user.uid) return;
      if (existing != null && existing.uid == user.uid) {
        final checked = await _clockChecked(
          PinRecord(
            uid: existing.uid,
            salt: existing.salt,
            hash: existing.hash,
            length: existing.length,
            authTime: time.toInt(),
            highestTime: secondsNow,
          ),
        ).timeout(startupTimeout);
        if (revision != _revision || auth.currentUser?.uid != user.uid) return;
        await pins.save(checked).timeout(startupTimeout);
        if (revision != _revision || auth.currentUser?.uid != user.uid) return;
        record = checked;
        _set(LockState.unlocked);
        _scheduleExpiry();
      } else {
        record = null;
        pendingAuthTime = time.toInt();
        _set(LockState.needsPinSetup);
      }
      _verificationUid = null;
    } on FirebaseAuthException catch (error) {
      if (revision != _revision) return;
      if ([
        'user-disabled',
        'user-not-found',
        'user-token-expired',
        'invalid-user-token',
      ].contains(error.code)) {
        _verificationUid = null;
        _set(LockState.needsReauth);
      } else {
        _set(LockState.unavailable);
      }
    } catch (_) {
      if (revision == _revision) _set(LockState.unavailable);
    }
  }

  Future<void> setup(String pin) async {
    final user = auth.currentUser;
    final revision = _revision;
    if (user == null ||
        state != LockState.needsPinSetup ||
        pendingAuthTime == null) {
      throw StateError('Sign in first');
    }
    final created = await pins
        .createVerifier(user.uid, pin, pendingAuthTime!)
        .timeout(pinSetupTimeout);
    if (revision != _revision || auth.currentUser?.uid != user.uid) return;
    final checked = await _clockChecked(created).timeout(startupTimeout);
    if (revision != _revision || auth.currentUser?.uid != user.uid) return;
    await pins.save(checked).timeout(pinSetupTimeout);
    if (revision != _revision || auth.currentUser?.uid != user.uid) return;
    record = checked;
    pendingAuthTime = null;
    _set(LockState.unlocked);
    _scheduleExpiry();
  }

  Future<bool> enter(String pin, {VoidCallback? onLockout}) async {
    final revision = _revision;
    final completer = Completer<bool>();
    _attemptQueue = _attemptQueue.then((_) async {
      try {
        final current = record;
        if (state != LockState.locked ||
            current == null ||
            auth.currentUser?.uid != current.uid ||
            _expired) {
          _set(LockState.needsReauth);
          completer.complete(false);
          return;
        }
        record = current.copyWith(attempts: current.attempts + 1);
        await pins.save(record!);
        final valid = await pins.verify(record!, pin);
        if (revision != _revision || auth.currentUser?.uid != current.uid) {
          completer.complete(false);
          return;
        }
        if (valid) {
          record = await _clockChecked(record!.copyWith(attempts: 0));
          await pins.save(record!);
          _set(LockState.unlocked);
        } else if (record!.attempts >= 5) {
          onLockout?.call();
          await Future<void>.delayed(const Duration(milliseconds: 850));
          await signOut();
        }
        completer.complete(valid);
      } on FormatException {
        if (revision != _revision) {
          completer.complete(false);
          return;
        }
        _set(LockState.needsReauth);
        completer.complete(false);
      } catch (error) {
        if (revision != _revision) {
          completer.complete(false);
          return;
        }
        _set(LockState.unavailable);
        completer.completeError(error);
      }
    });
    return completer.future;
  }

  void lock() {
    if (state == LockState.unlocked) {
      _set(_expired ? LockState.needsReauth : LockState.locked);
    }
  }

  Future<void> signOut() async {
    ++_revision;
    _verificationUid = null;
    final signedOutUid = auth.currentUser?.uid;
    _checking();
    _expiry?.cancel();
    record = null;
    pendingAuthTime = null;
    try {
      await WidgetsBinding.instance.endOfFrame.timeout(startupTimeout);
      if (signedOutUid != null) {
        try {
          await beforeSignOut(signedOutUid).timeout(startupTimeout);
        } catch (error) {
          debugPrint('Sign-out reminder cleanup failed: $error');
        }
      }
      await auth.signOut().timeout(startupTimeout);
      _uid = null;
      _set(LockState.signedOut);
    } catch (_) {
      _set(LockState.unavailable);
      rethrow;
    }
  }

  Future<void> switchAccount() async {
    final user = auth.currentUser;
    if (user == null) return;
    await user.getIdTokenResult(true).timeout(const Duration(seconds: 10));
    await FirebaseFirestore.instance.waitForPendingWrites().timeout(
      const Duration(seconds: 15),
    );
    if (auth.currentUser?.uid != user.uid) {
      throw StateError('Account changed during cleanup');
    }
    _checking();
    try {
      await WidgetsBinding.instance.endOfFrame.timeout(startupTimeout);
      try {
        await beforeSignOut(user.uid).timeout(startupTimeout);
      } catch (error) {
        debugPrint('Account switch reminder cleanup failed: $error');
      }
      await pins.storage
          .write(key: cacheResetKey, value: 'true')
          .timeout(startupTimeout);
      record = null;
      pendingAuthTime = null;
      await auth.signOut().timeout(startupTimeout);
      await FirebaseFirestore.instance.terminate().timeout(startupTimeout);
      await FirebaseFirestore.instance.clearPersistence().timeout(
        startupTimeout,
      );
      await _restartChannel
          .invokeMethod<void>('restart')
          .timeout(startupTimeout);
    } catch (_) {
      _set(
        auth.currentUser?.uid == user.uid && record != null
            ? LockState.locked
            : LockState.unavailable,
      );
      rethrow;
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _startupTimer?.cancel();
    _authSubscription?.cancel();
    _connectivitySubscription?.cancel();
    super.dispose();
  }
}
