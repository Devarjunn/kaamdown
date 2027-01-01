# How Kaamdown works

[File map](CODEBASE_MAP.md) · [Run a local preview](DEVELOPMENT.md) · [Contribute](../CONTRIBUTING.md)

## Boot and navigation

[main.dart](../lib/main.dart) selects an unconfigured preview, a debug-only loopback client or a validated Android hosted build. The hosted path restores a saved session or offers authentication and guest access. [KaamdownApp](../lib/app/kaamdown_app.dart) supplies the theme and accessibility preferences. [PlannerShell](../lib/app/navigation/planner_shell.dart) coordinates Today, Ask, Tasks and the menu. Browsing a date or switching tabs must never write to a task.

## Follow a request

```mermaid
flowchart TD
    A[Microphone] --> B[Android on-device speech]
    B --> C[Transcript]
    D[Keyboard] --> E[Capture or Ask]
    C --> E
    E -->|Capture| F[Editable drafts]
    E -->|Ask| G[Local router]
    G -->|Read| H[Answer]
    G -->|Draft or proposal| F
    G -->|Eligible escalation| I[Authenticated gateway]
    I --> J[Provider and reply validation]
    J --> K[Flutter review]
    K --> H
    K --> F
    F --> L[Duplicate and schedule checks]
    L -->|Edit or clarify| F
    L -->|Confirm| M[Personal planner]
    M --> N[Owner-scoped SQLite and outbox]
    N -->|Signed in and online| O[Supabase with row policies]
    M --> P[Android reminders]
```

**Speech and typing.** [VoiceInput](../lib/features/capture/voice_input.dart) combines live phrases and completed segments. The Android channel is `kaamdown/device_speech`. A missing language pack or recognition failure must leave a typing route. Raw audio stays out of storage and network requests.

**Routing.** For “move my call from 2 PM to 4 PM”, the [local router](../lib/features/ask/router/local_router.dart) uses supplied time and task context. If the source time conflicts, keep the proposed change open for clarification. A read-only question should produce an answer without a mutation.

**Provider boundary.** [AskClient](../lib/features/ask/ask_client.dart) handles availability and authenticated requests. The [gateway](../supabase/functions/kaamdown-v3/index.ts) checks contracts and service availability. Server-side credentials stay there. Task context, summaries and fallback are separately controlled. The [server review](../supabase/functions/kaamdown-v3/review.ts) and [Flutter review](../lib/features/ask/reply_review.dart) constrain replies before the user sees them. A provider response alone cannot authorize a save.

**Confirmation.** [Task review](../lib/features/tasks/task_review.dart) checks matching open tasks and other pending drafts. A normalized title alone is insufficient. Notes, date or instant and alert details must agree. Ignore the row under edit. Keep intentional copies behind **Save another** and allow **Go back** without losing the draft. Preserve input when saving fails.

## Storage and privacy

[LocalFirstTasks](../lib/features/tasks/local_task_store.dart) writes owner-scoped records to SQLite through `kaamdown/local_db`. Guest writes stay local. Account edits can queue in an outbox. Reconciliation preserves conflicts and deletion markers. Guest import requires explicit confirmation. [Hosted tasks](../lib/features/tasks/hosted_tasks.dart) access the account backend under database row policies. Sign-out must separate local data and alerts by owner.

Task dates follow the local calendar. Keep a date-only task distinct from an exact time when comparing, editing and rendering. [Reminder configuration](../lib/features/settings/reminder_control.dart) crosses into Android scheduling. Notifications use generic text. The ringing activity must check lock state and discretion before showing a title. Notes stay hidden.

## Boundaries for changes

Keep reusable UI in [shared](../lib/shared/), feature state beside its screen and device APIs behind Flutter channels. [Shared workspaces](../lib/app/feature_flags.dart) are disabled in Personal builds. Avoid changing database policies, platform identifiers or build settings to work around a test. The [development guide](DEVELOPMENT.md) explains how to test each side independently.
