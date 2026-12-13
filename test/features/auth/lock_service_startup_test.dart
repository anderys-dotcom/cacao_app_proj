import 'dart:async';

import 'package:cacao_app_prototype/core/security/lock_service.dart';
import 'package:cacao_app_prototype/core/security/pin_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

class _Auth extends Fake implements FirebaseAuth {
  final events = StreamController<User?>.broadcast();
  bool signedOut = false;
  int submissions = 0;
  final credential = Completer<UserCredential>();

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) {
    submissions++;
    return credential.future;
  }

  User? user;

  @override
  Stream<User?> authStateChanges() => events.stream;

  @override
  User? get currentUser => user;

  @override
  Future<void> signOut() async {
    signedOut = true;
    user = null;
  }
}

class _Credential extends Fake implements UserCredential {
  _Credential(this.user);
  @override
  final User user;
}

class _Token extends Fake implements IdTokenResult {
  @override
  Map<String, dynamic> get claims => {
    'sub': 'staff-a',
    'auth_time': 1000,
    'iat': 1000,
    'firebase': {'sign_in_provider': 'password'},
  };
}

class _User extends Fake implements User {
  @override
  String get uid => 'staff-a';
  bool offline = false;

  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async {
    if (offline) throw FirebaseAuthException(code: 'network-request-failed');
    return _Token();
  }
}

class _Pins extends PinService {
  bool cleared = false;
  PinRecord? saved;
  @override
  Future<PinRecord?> readFor(String uid) async => saved;

  @override
  Future<void> save(PinRecord record) async => saved = record;

  @override
  Future<PinRecord> createVerifier(String uid, String pin, int authTime) async =>
      PinRecord(uid: uid, salt: '', hash: '', length: pin.length,
        authTime: authTime, highestTime: authTime);

  @override
  Future<void> clear() async => cleared = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('PIN setup saves only after the clock check succeeds and accepts missing boot count', (tester) async {
    final auth = _Auth()..user = _User();
    final pins = _Pins();
    const channel = MethodChannel('cacao_app/clock');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var clockAvailable = false;
    messenger.setMockMethodCallHandler(channel, (_) async => {
      'bootCount': -1,
      'elapsedSeconds': clockAvailable ? 5 : -1,
    });
    final service = LockService(auth, pins,
      clock: () => DateTime.fromMillisecondsSinceEpoch(1000 * 1000));
    addTearDown(() async {
      service.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      await auth.events.close();
    });
    final signingIn = service.signIn('staff@example.test', 'password');
    auth.credential.complete(_Credential(auth.user!));
    await signingIn;
    expect(service.state, LockState.needsPinSetup);
    await expectLater(service.setup('1234'), throwsStateError);
    expect(pins.saved, isNull);
    clockAvailable = true;
    await service.setup('1234');
    expect(pins.saved?.uid, 'staff-a');
    expect(service.state, LockState.unlocked);
  });

  for (final existingPin in [true, false]) {
    testWidgets(
      'fresh login owns early auth events, existing PIN = $existingPin',
      (tester) async {
        final auth = _Auth();
        final user = _User();
        final pins = _Pins();
        if (existingPin) {
          pins.saved = PinRecord(
            uid: user.uid,
            length: 4,
            salt: '',
            hash: '',
            authTime: 500,
            highestTime: 500,
          );
        }
        const channel = MethodChannel('cacao_app/clock');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => {'bootCount': 1, 'elapsedSeconds': 5},
        );
        var seconds = 1000;
        final service = LockService(
          auth,
          pins,
          clock: () => DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        );
        final visited = <LockState>[];
        service.addListener(() => visited.add(service.state));
        addTearDown(() async {
          service.dispose();
          messenger.setMockMethodCallHandler(channel, null);
          await auth.events.close();
        });
        auth.events.add(null);
        await tester.pump();
        final first = service.signIn('staff@example.test', 'test');
        await service.signIn('staff@example.test', 'test');
        auth.user = user;
        auth.events.add(user);
        await tester.pump();
        expect(visited, isNot(contains(LockState.needsReauth)));
        user.offline = true;
        auth.credential.complete(_Credential(user));
        await tester.pump();
        await first;
        expect(service.state, LockState.unavailable);
        user.offline = false;
        service.retry();
        await tester.pump();
        expect(auth.submissions, 1);
        expect(
          service.state,
          existingPin ? LockState.unlocked : LockState.needsPinSetup,
        );
        expect(visited, isNot(contains(LockState.needsReauth)));
        if (existingPin) {
          service.lock();
          expect(service.state, LockState.locked);
          seconds += LockService.window.inSeconds;
          await service.restore();
          expect(service.state, LockState.needsReauth);
        }
      },
    );
  }

  testWidgets('first signed-out auth event leaves checking state', (
    tester,
  ) async {
    final auth = _Auth();
    final pins = _Pins();
    final service = LockService(auth, pins);
    addTearDown(() async {
      service.dispose();
      await auth.events.close();
    });

    auth.events.add(null);
    await tester.pump();
    expect(service.state, LockState.signedOut);

    final signOut = service.signOut();
    await tester.pump();
    await signOut;
    expect(auth.signedOut, isTrue);
    expect(pins.cleared, isFalse);
    expect(service.state, LockState.signedOut);
  });

  testWidgets('sign-out cleanup runs before Firebase sign-out', (tester) async {
    final auth = _Auth()..user = _User();
    final pins = _Pins();
    final events = <String>[];
    final service = LockService(
      auth,
      pins,
      beforeSignOut: (uid) async {
        events.add('cleanup:$uid:${auth.signedOut}');
      },
    );
    addTearDown(() async {
      service.dispose();
      await auth.events.close();
    });

    final signOut = service.signOut();
    await tester.pump();
    await signOut;

    expect(events, ['cleanup:staff-a:false']);
    expect(auth.signedOut, isTrue);
    expect(pins.cleared, isFalse);
  });
}
