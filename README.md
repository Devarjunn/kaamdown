<p align="center">
  <img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" alt="Pico">
</p>

<h1 align="center">Kaamdown</h1>

<p align="center">
  <strong>Say what’s on your mind. Choose what goes on your calendar.</strong><br>
  An Android planner for voice notes, daily tasks and reminders, built with Flutter.
</p>

<p align="center">
  <a href="https://github.com/Devarjunn/kaamdown/releases/download/v3.3.3/Kaamdown-3.3.3.apk"><img src="docs/images/download.svg" width="220" alt="Download Kaamdown 3.3.3 for Android"></a><br>
  Android 7+ · Personal edition · <a href="https://github.com/Devarjunn/kaamdown/releases/tag/v3.3.3">v3.3.3 release notes</a>
</p>

<p align="center">
  <a href="#install-on-android">Install</a> · <a href="#your-data">Privacy</a> · <a href="#run-locally">Run locally</a> · <a href="docs/CODEBASE_MAP.md">Source map</a> · <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <a href="docs/images/welcome.png"><img src="docs/images/welcome.png" width="23%" alt="Welcome screen with offline access"></a>
  <a href="docs/images/today.png"><img src="docs/images/today.png" width="23%" alt="Today with the microphone and one of two tasks complete"></a>
  <a href="docs/images/ask.png"><img src="docs/images/ask.png" width="23%" alt="Ask showing the guest sign-in prompt and typed request"></a>
  <a href="docs/images/tasks.png"><img src="docs/images/tasks.png" width="23%" alt="Tasks with week navigation and completion history"></a>
</p>

## From a thought to a task

> Pick up the sketchbook tomorrow at 5 PM. Oh, and bring a pencil.

1. Tap the mic on **Today**, or choose **Type instead**. Review the wording, date and alert before saving.
2. Open **Tasks** to see your day as a list, browse by hour or plan the month. Undated ideas live in **Later**.
3. Sign in to **Ask** for help with scheduling. A proposed change waits for your confirmation. You can still edit it or go back.

**New in [3.3.3](CHANGELOG.md)** — matching open tasks trigger a warning. Go back to keep editing or choose **Save another** for an intentional copy. Existing tasks are left alone. The update also improves time clarification and hides alarm details while the phone is locked.

## Install on Android

Download the [signed APK](https://github.com/Devarjunn/kaamdown/releases/download/v3.3.3/Kaamdown-3.3.3.apk) and [SHA256SUMS](https://github.com/Devarjunn/kaamdown/releases/download/v3.3.3/SHA256SUMS) from the same release. Private downloads require repository access. On a computer, compare the APK hash with the published value before opening it.

```sh
# Linux
sha256sum -c SHA256SUMS
# macOS
shasum -a 256 -c SHA256SUMS
# PowerShell
Get-FileHash ./Kaamdown-3.3.3.apk -Algorithm SHA256
```

`a946756c493bde8bb13819c462a4d37faad15b8894d72f24649cba20cc78de70`

Open the APK on Android. Grant installation permission to the app opening it if needed, then turn that permission off. The signing key matches v3.3.2. Preserve local tasks before uninstalling any conflicting debug build. Uninstalling removes device data.

## Your data

- **Offline** — choose **Continue offline** in the signed app. Guest tasks stay on the device. Signed-in tasks can queue for sync.
- **Voice** — Android needs a supported on-device speech recognizer and language pack. Kaamdown does not retain or upload recordings. Typing remains available.
- **Cloud assistance** — eligible requests send text to the gateway. Groq is primary. Task context, conversation summaries and Cloudflare fallback have separate opt-ins. Connectivity and service capacity affect availability.
- **Alerts** — check notification and alarm permissions. Shared workspaces are disabled in this edition.

## Run locally

Use Flutter **3.50.3** with Dart **3.14.3**, JDK 17, Android SDK 36 and an emulator or development phone. From a clone of this repository, run the following at the project root.

```sh
flutter doctor -v
flutter pub get
flutter devices
flutter run
```

With no configuration, the app opens a **UI preview** on Today. Account sync, durable guest storage and cloud assistance belong to configured builds. For development use the preview and test doubles. See [development and troubleshooting](docs/DEVELOPMENT.md).

## Under the hood

| Directory | What happens here |
| --- | --- |
| [lib/app](lib/app/) | App startup, session setup, tab navigation and the Honey-Pot Material 3 theme |
| [lib/features](lib/features/) | Today, voice capture, Ask, local routing, task review, scheduling and settings |
| [lib/shared](lib/shared/) | Reusable widgets and writing direction |
| [android](android/app/src/main/) | Kotlin platform channels, SQLite, speech recognition, alarms and session storage |
| [supabase](supabase/) | SQL migrations, access policies and the Deno/TypeScript AI gateway |
| [test](test/) · [tool/qa](tool/qa/) | Flutter tests, synthetic conversations and controlled probes |
| [assets](assets/) | Bundled fonts, icons, imagery and attribution |

Start with [main.dart](lib/main.dart). Follow [a request through the system](docs/ARCHITECTURE.md) or [look up a specific file](docs/CODEBASE_MAP.md). Android is the release target. Other Flutter platform folders are scaffolding.

## Contribute

Start with [a small issue](https://github.com/Devarjunn/kaamdown/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22good%20first%20issue%22) or [suggest an improvement](https://github.com/Devarjunn/kaamdown/issues/new/choose). The [contribution guide](CONTRIBUTING.md) walks through a first change, a focused test and a pull request.

[Community guidelines](CODE_OF_CONDUCT.md) · [Report a security issue privately](SECURITY.md) · [MIT license for original code](LICENSE) · [Artwork and third-party notices](NOTICE.md)
