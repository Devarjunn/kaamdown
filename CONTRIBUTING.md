# Contributing to Kaamdown

A clear reproduction, a better explanation or one small regression test is a useful first contribution. Please read the [community guidelines](CODE_OF_CONDUCT.md). Send security concerns through [private reporting](SECURITY.md).

## Start a change

1. Look at [open issues](https://github.com/Devarjunn/kaamdown/issues) and comment on the one you want to try. Discuss changes to storage, permissions, UI design, dependencies or external services before building them.
2. Fork the repository, clone your fork and create a small branch. Substitute your GitHub username in the first command.

```sh
git clone https://github.com/YOUR-USERNAME/kaamdown.git
cd kaamdown
git remote add upstream https://github.com/Devarjunn/kaamdown.git
git switch -c fix/task-review
flutter pub get
flutter run
```

3. Follow [development setup](docs/DEVELOPMENT.md) for the Android preview. Use invented tasks, dates and names. Keep the work independent of hosted accounts.
4. Pick a path through the [file map](docs/CODEBASE_MAP.md). Follow the [architecture guide](docs/ARCHITECTURE.md) when crossing a feature boundary.

| I want to… | Start here | First check |
| --- | --- | --- |
| Change Today’s layout | [TodayScreen](lib/features/today/screens/today_screen.dart) | `flutter test test/widget_test.dart` |
| Improve a scheduling phrase | [Local router](lib/features/ask/router/local_router.dart) and [vectors](test/fixtures/kaamdown_router_vectors.json) | `flutter test test/ask_router_test.dart` |
| Explain or fix a duplicate warning | [Task review](lib/features/tasks/task_review.dart) | `flutter test test/task_review_test.dart` |
| Guard against a bad model reply | [Gateway review](supabase/functions/kaamdown-v3/review.ts) | [Deno checks](docs/DEVELOPMENT.md#gateway) |

## Make it easy to review

- Write a failing example for a bug, then make the smallest change that passes. Retain typed and spoken input when a save fails. Protect owner separation and explicit confirmation.
- Keep feature code near its screen. Use the existing theme and widgets. Test narrow screens, large text, RTL, keyboard navigation, reduced motion and 48 dp touch targets for UI changes.
- Format only the Dart files you edited. Run `flutter analyze` and `flutter test` for Dart changes. Run the [gateway checks](docs/DEVELOPMENT.md#gateway) for TypeScript. Report skipped checks and any device-only gaps.
- Use synthetic examples in tests, issues, logs and screenshots. Keep tokens, account IDs, live projects, signing files, voice recordings, private prompts, dumps and device logs out of Git and CI.
- Review `git diff` and `git diff --cached`. Stage only relevant paths. Update the file map for moves or new modules. Retain asset notices.

Commit your change, push the branch to your fork and open a pull request against `Devarjunn/kaamdown:main`. Link the issue, give reproduction steps, include sanitized before/after images for UI changes and explain how you tested it. Keep unrelated refactors separate. Contributions to original code use the [MIT license](LICENSE). See [artwork terms](NOTICE.md) for design changes.
