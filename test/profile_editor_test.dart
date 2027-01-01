import 'test_settle.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/app/kaamdown_app.dart';
import 'package:kaamdown/features/settings/device_profile.dart';
import 'package:kaamdown/features/settings/profile_media.dart';
import 'package:kaamdown/features/settings/profile_page.dart';
import 'package:kaamdown/features/tasks/personal_schedule.dart';
import 'package:kaamdown/features/today/screens/today_screen.dart';
import 'package:material_ui/material_ui.dart';

class _FakePicker implements AvatarPicker {
  _FakePicker(this.handler);
  final Future<PickedAvatar?> Function() handler;

  @override
  Future<PickedAvatar?> pick() => handler();
}

class _FakeStorage implements AvatarStorage {
  String? path;
  Uint8List? stored;
  bool failReplace = false;
  int removes = 0;

  @override
  Future<String?> loadPath() async => path;

  @override
  Future<Uint8List?> download(String p) async => p == path ? stored : null;

  @override
  Future<String> replace(
    Uint8List bytes,
    String mimeType, {
    String? previous,
  }) async {
    if (failReplace) throw StateError('upload failed');
    path = 'owner/avatar-new';
    stored = bytes;
    return path!;
  }

  @override
  Future<void> remove(String p) async {
    removes++;
    if (p == path) {
      path = null;
      stored = null;
    }
  }
}

Uint8List _jpegBytes(int length) {
  final bytes = Uint8List(length);
  bytes[0] = 0xFF;
  bytes[1] = 0xD8;
  bytes[2] = 0xFF;
  return bytes;
}

void main() {
  test('validateAvatarBytes enforces 5 MB limit and magic bytes', () {
    expect(validateAvatarBytes(_jpegBytes(maxAvatarBytes)), 'image/jpeg');
    expect(
      () => validateAvatarBytes(_jpegBytes(maxAvatarBytes + 1)),
      throwsA(isA<AvatarValidationException>()),
    );
    expect(
      () => validateAvatarBytes(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8])),
      throwsA(isA<AvatarValidationException>()),
    );
    expect(
      () => validateAvatarBytes(Uint8List(0)),
      throwsA(isA<AvatarValidationException>()),
    );
    final png = Uint8List.fromList([
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0x00,
    ]);
    expect(validateAvatarBytes(png), 'image/png');
    final webp = Uint8List.fromList([
      0x52,
      0x49,
      0x46,
      0x46,
      0x00,
      0x00,
      0x00,
      0x00,
      0x57,
      0x45,
      0x42,
      0x50,
    ]);
    expect(validateAvatarBytes(webp), 'image/webp');
  });

  testWidgets(
    'V2-05 inline editor saves Unicode name in session, keeps email outside Form, and discards on Cancel',
    (tester) async {
      final profile = DeviceProfile(
        'owner-1',
        email: 'owner@example.invalid',
        name: 'Demouser',
      )..ready = true;
      final schedule = PersonalSchedule()..replace([]);
      addTearDown(profile.dispose);
      addTearDown(schedule.dispose);

      var pickCount = 0;
      final sampleJpeg = _jpegBytes(64);
      final picker = _FakePicker(() async {
        pickCount++;
        if (pickCount == 1) {
          return PickedAvatar(bytes: sampleJpeg, mimeType: 'image/jpeg');
        }
        if (pickCount == 2) {
          return PickedAvatar(
            bytes: Uint8List.fromList([1, 2, 3, 4]),
            mimeType: 'image/jpeg',
          );
        }
        return null;
      });

      await tester.pumpWidget(
        ProfileScope(
          profile: profile,
          onSignOut: () {},
          child: PersonalScope(
            schedule: schedule,
            openTasks: () {},
            child: KaamdownApp(
              home: ProfilePage(timeZone: 'IST', picker: picker),
            ),
          ),
        ),
      );
      await settleFrames(tester);

      await tester.ensureVisible(find.text('Edit profile'));
      await tester.tap(find.text('Edit profile'));
      await settleFrames(tester);

      // Email stays strictly outside the Form.
      expect(
        find.descendant(
          of: find.byType(Form),
          matching: find.text('owner@example.invalid'),
        ),
        findsNothing,
      );
      expect(
        find.text('Name and photo changes last for this session.'),
        findsOneWidget,
      );

      // Valid JPEG pick succeeds.
      await tester.ensureVisible(find.text('Choose photo'));
      await tester.tap(find.text('Choose photo'));
      await settleFrames(tester);
      expect(find.text('Remove photo'), findsOneWidget);

      // Invalid bytes keep previous preview and show inline error.
      await tester.tap(find.text('Choose photo'));
      await settleFrames(tester);
      expect(find.text('Choose a JPEG, PNG or WebP image.'), findsOneWidget);
      expect(find.text('Remove photo'), findsOneWidget);

      // Cancelled picker preserves preview.
      await tester.tap(find.text('Choose photo'));
      await settleFrames(tester);
      expect(find.text('Remove photo'), findsOneWidget);

      // Blank name fails inline validation.
      await tester.enterText(find.byType(TextFormField), '   ');
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await settleFrames(tester);
      expect(find.text('Enter a display name.'), findsOneWidget);

      // Unicode name saves to session state.
      await tester.enterText(find.byType(TextFormField), 'अर्जुन');
      await tester.tap(find.text('Save'));
      await settleFrames(tester);
      expect(profile.displayName, 'अर्जुन');
      expect(profile.hasPhoto, isTrue);

      // Remove photo + Cancel restores last saved session state.
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 400),
      );
      await settleFrames(tester);
      await tester.ensureVisible(find.text('Edit profile'));
      await tester.tap(find.text('Edit profile'));
      await settleFrames(tester);
      await tester.ensureVisible(find.text('Remove photo'));
      await tester.tap(find.text('Remove photo'));
      await settleFrames(tester);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await settleFrames(tester);
      await tester.tap(find.text('Discard'));
      await settleFrames(tester);
      expect(profile.hasPhoto, isTrue);
      expect(profile.displayName, 'अर्जुन');
    },
  );

  testWidgets('V2-05 discards late picker result after sign-out', (
    tester,
  ) async {
    const channel = MethodChannel('kaamdown/reminders');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => '{}');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final completer = Completer<PickedAvatar?>();
    final profile = DeviceProfile('owner-1', name: 'Asha')..ready = true;
    final schedule = PersonalSchedule()..replace([]);
    addTearDown(schedule.dispose);

    await tester.pumpWidget(
      ProfileScope(
        profile: profile,
        onSignOut: () {},
        child: PersonalScope(
          schedule: schedule,
          openTasks: () {},
          child: KaamdownApp(
            home: ProfilePage(
              timeZone: 'IST',
              picker: _FakePicker(() => completer.future),
            ),
          ),
        ),
      ),
    );
    await settleFrames(tester);
    await tester.ensureVisible(find.text('Edit profile'));
    await tester.tap(find.text('Edit profile'));
    await settleFrames(tester);
    await tester.ensureVisible(find.text('Choose photo'));
    await tester.tap(find.text('Choose photo'));
    await tester.pump();
    await profile.signOut();
    completer.complete(
      PickedAvatar(bytes: _jpegBytes(32), mimeType: 'image/jpeg'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(profile.photoBytes, isNull);
    profile.dispose();
  });

  testWidgets('V2-05 saved display name updates Today greeting immediately', (
    tester,
  ) async {
    final profile = DeviceProfile('owner-1', name: 'OldName')..ready = true;
    addTearDown(profile.dispose);
    await tester.pumpWidget(
      ProfileScope(
        profile: profile,
        onSignOut: () {},
        child: KaamdownApp(
          home: Builder(
            builder: (context) => TodayScreen(
              tasks: const [],
              name: ProfileScope.of(context)?.displayName,
              onViewAll: () {},
            ),
          ),
        ),
      ),
    );
    await settleFrames(tester);
    expect(find.textContaining('OldName'), findsOneWidget);
    profile.saveSessionProfile(displayName: 'NewName');
    await settleFrames(tester);
    expect(find.textContaining('NewName'), findsOneWidget);
  });

  testWidgets('V2-06 failed remote photo replace keeps previous photo', (
    tester,
  ) async {
    final storage = _FakeStorage()
      ..path = 'owner-1/old.jpg'
      ..stored = _jpegBytes(24);
    final profile = DeviceProfile(
      'owner-1',
      name: 'Asha',
      avatarStorage: storage,
    )..ready = true;
    addTearDown(profile.dispose);
    await profile.loadRemoteAvatar();
    expect(profile.remotePhotoPath, 'owner-1/old.jpg');

    storage.failReplace = true;
    await expectLater(
      profile.saveRemoteAvatar(_jpegBytes(48), 'image/jpeg'),
      throwsStateError,
    );
    expect(profile.remotePhotoPath, 'owner-1/old.jpg');
    expect(profile.photoBytes?.length, 24);

    await profile.removeRemoteAvatar();
    expect(storage.removes, 1);
    expect(profile.remotePhotoPath, isNull);
    expect(profile.photoBytes, isNull);
  });
}
