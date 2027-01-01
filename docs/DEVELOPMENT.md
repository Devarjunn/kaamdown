# Development setup

[Getting started](../README.md) · [Architecture](ARCHITECTURE.md) · [File map](CODEBASE_MAP.md)

## First run

Use Flutter stable 3.50.3 (bundled Dart 3.14.3), JDK 17, Android SDK platform 36, Android SDK command-line tools and an emulator or spare Android device. The app targets Android API 36 and supports API 24 and up. Start the emulator before selecting a device.

```sh
flutter doctor -v
flutter pub get
flutter devices
flutter run
```

The working directory must contain [pubspec.yaml](../pubspec.yaml). For multiple devices use `flutter run -d DEVICE_ID` with the identifier from `flutter devices`. You should land on Today. Try opening Tasks, returning to Today and opening the menu. No account or key is required.

| Mode | Entry and boundaries |
| --- | --- |
| UI preview | No defines. Opens the planner shell with empty data. Use widget tests for a populated screen. |
| Local debug | A debug-only local publishable key selects [LocalPlanner](../lib/app/local_planner.dart). The transport accepts local loopback. |
| Personal APK | The packaged Android app supports offline guest storage and optional sign-in. The hosted configuration is pinned. Use mocks for contributions involving accounts or cloud requests. |

The [example settings](../hosted.example.json) show the field names. Never put provider secrets or signing keys in Flutter, even in a private build. Configured and debug installations share a package ID. Use an emulator for development to avoid losing unsynced tasks on your phone.

## Flutter checks

```sh
flutter analyze
flutter test --no-pub test/task_review_test.dart
flutter test --no-pub
flutter build apk --debug --no-pub
```

The default test run skips two disposable-database cases. For those tests only, [the suite](../test/local_supabase_test.dart) requires `RUN_LOCAL_SUPABASE_TEST=true` and a local `LOCAL_SUPABASE_PUBLISHABLE_KEY`. Its review transport is fixed to `127.0.0.1:56321`. It creates throwaway identities and writes data. Do not enable it against shared infrastructure.

Interactive Android debug sessions use a separate local port, `54321`. If you already run a disposable local Supabase stack with the [migrations](../supabase/migrations/), forward the port using `adb reverse tcp:54321 tcp:54321` and put only the local publishable key in a private, ignored `.env.local.json`. Use `flutter run --dart-define-from-file=.env.local.json`. Remove the forwarding with `adb reverse --remove tcp:54321` when done. Never mix hosted and local defines.

## Gateway

Use Deno 2.9.10. Run from the project root. The first dependency fetch needs network access. These tests use controlled responses and require no provider credentials or runtime network grants.

```sh
deno check --frozen --config supabase/functions/kaamdown-v3/deno.json supabase/functions/kaamdown-v3/index.ts tool/qa/edge_loopback.ts
deno test --frozen --config supabase/functions/kaamdown-v3/deno.json supabase/functions/kaamdown-v3 tool/qa/pico_provider_test.ts
```

Example change — add a synthetic negated command in [the regression suite](../supabase/functions/kaamdown-v3/review_regression_test.ts), supply a deliberately misleading provider reply and assert that no change or deletion guidance appears. Check the equivalent [Flutter review](../test/pico_review_test.dart) too. Keep deployment separate from testing.

## Troubleshooting

| Symptom | Try this |
| --- | --- |
| Dart version constraint fails | Compare `flutter --version` with the SDK above and check which Flutter executable is first on PATH. |
| Android build cannot find a toolchain | Inspect the Java and Android paths in `flutter doctor -v`. Install missing SDK components and accept Android licenses locally. |
| Hosted setup warning | Remove launch configuration defines and restart in preview mode. |
| Mic unavailable | Use typing. A physical Android device with a supported offline recognition pack is best for speech checks. |
| Alert does not ring | Check notification, exact alarm and lock-screen permissions. Verify on hardware before drawing conclusions from an emulator. |
| Installation reports a signature conflict | Use a fresh emulator. Avoid uninstalling an app that holds unsynced work. |

## Build identity

The published APK uses version overrides `--build-name=3.3.3 --build-number=30303`. The project manifest retains its development default. The checked-in [Android build file](../android/app/build.gradle.kts) signs local release-mode builds with a debug key. Only the signed release on GitHub is the distribution artifact. CI builds a debug APK and publishes no binaries.
