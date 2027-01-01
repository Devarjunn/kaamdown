# Source map

[First run](DEVELOPMENT.md) · [How a request works](ARCHITECTURE.md) · [Contribution guide](../CONTRIBUTING.md)

Find a file by name or start from the behavior you want to change. Each section links to useful tests. Use these as starting points when adding regression coverage.

| Starting point | Follow the code |
| --- | --- |
| Microphone | [Today](#today) → [Capture](#capture) → [Android](#android) |
| A request has the wrong time | [Routing](#routing) → [Ask](#ask) → [Gateway](#gateway) |
| A duplicate warning is missing | [Tasks](#tasks) → [Storage and sync](#storage-and-sync) |
| Wrong appearance or reading direction | [App](#app) → [Shared UI](#shared-ui) |
| A reminder rings at the wrong time | [Preferences](#preferences) → [Android](#android) |

## App

[`lib/`](../lib/) · [`widget_test.dart`](../test/widget_test.dart) · [`hosted_auth_test.dart`](../test/hosted_auth_test.dart)

| File | Responsibility |
| --- | --- |
| [`main.dart`](../lib/main.dart) | Select preview, local debug or configured hosted startup |
| [`kaamdown_app.dart`](../lib/app/kaamdown_app.dart) | Build MaterialApp with themes, text sizing and motion preferences |
| [`feature_flags.dart`](../lib/app/feature_flags.dart) | Keep Shared workspaces opt-in at compile time |
| [`hosted_supabase.dart`](../lib/app/hosted_supabase.dart) | Validate hosted configuration and compose signed-in and guest services |
| [`hosted_session.dart`](../lib/app/hosted_session.dart) | Restore session and cached owner, retry or return to sign-in |
| [`local_planner.dart`](../lib/app/local_planner.dart) | Bind disposable local auth and task services to loopback |
| [`honey_pot.dart`](../lib/app/theme/honey_pot.dart) | Define color, text and Material theme tokens |

## Navigation

[`lib/app/navigation/`](../lib/app/navigation/) · [`widget_test.dart`](../test/widget_test.dart) · [`ui_refinement_test.dart`](../test/ui_refinement_test.dart)

| File | Responsibility |
| --- | --- |
| [`planner_shell.dart`](../lib/app/navigation/planner_shell.dart) | Coordinate mounted tabs, history, menu and capture entry |
| [`planner_tabs.dart`](../lib/app/navigation/planner_tabs.dart) | Build the tab strip and move the selected indicator |
| [`honey_shape.dart`](../lib/app/navigation/honey_shape.dart) | Define the indicator outline used to clip the tab artwork |
| [`tab_preview.dart`](../lib/app/navigation/tab_preview.dart) | Provide secondary tab content for preview states |
| [`knob.dart`](../lib/app/navigation/knob.dart) | Draw and animate the menu control |
| [`wind_up_menu.dart`](../lib/app/navigation/wind_up_menu.dart) | Handle opening and closing the menu |
| [`menu_sheet.dart`](../lib/app/navigation/menu_sheet.dart) | Lay out menu destinations and actions |

## Today

[`lib/features/today/`](../lib/features/today/) · [`widget_test.dart`](../test/widget_test.dart) · [`personal_schedule_test.dart`](../test/personal_schedule_test.dart)

| File | Responsibility |
| --- | --- |
| [`today_screen.dart`](../lib/features/today/screens/today_screen.dart) | Compose the agenda and input affordances |
| [`today_task.dart`](../lib/features/today/models/today_task.dart) | Represent a row consumed by the Today view |
| [`task_cards.dart`](../lib/features/today/widgets/task_cards.dart) | Render the featured ticket and remaining agenda items |
| [`today_header.dart`](../lib/features/today/widgets/today_header.dart) | Refresh the local date, greeting and header |
| [`voice_handover_hero.dart`](../lib/features/today/widgets/voice_handover_hero.dart) | Animate the transition from the mic into capture |

## Capture

[`lib/features/capture/`](../lib/features/capture/) · [`personal_planner_test.dart`](../test/personal_planner_test.dart) · [`task_review_test.dart`](../test/task_review_test.dart)

| File | Responsibility |
| --- | --- |
| [`capture_page.dart`](../lib/features/capture/capture_page.dart) | Coordinate note entry, draft review and save |
| [`voice_input.dart`](../lib/features/capture/voice_input.dart) | Manage recognition phases, language packs, partials and typing fallback |
| [`review_note.dart`](../lib/features/capture/review_note.dart) | Hold draft state and reviewed save values |
| [`draft_card.dart`](../lib/features/capture/draft_card.dart) | Present an editable candidate task |

## Ask

[`lib/features/ask/`](../lib/features/ask/) · [`ask_network_test.dart`](../test/ask_network_test.dart) · [`pico_review_test.dart`](../test/pico_review_test.dart)

| File | Responsibility |
| --- | --- |
| [`ask_page.dart`](../lib/features/ask/ask_page.dart) | Manage the conversation, pending choices and proposal flow |
| [`ask_widgets.dart`](../lib/features/ask/ask_widgets.dart) | Render suggestions, messages, previews, clarifications and errors |
| [`ask_models.dart`](../lib/features/ask/ask_models.dart) | Represent assistant UI state and messages |
| [`ask_client.dart`](../lib/features/ask/ask_client.dart) | Send authenticated requests and read service availability and consent |
| [`reply_review.dart`](../lib/features/ask/reply_review.dart) | Validate proposed changes and collapse equivalent reply cards |

## Routing

[`lib/features/ask/router/`](../lib/features/ask/router/) · [`ask_router_test.dart`](../test/ask_router_test.dart) · [`multilingual_routing_test.dart`](../test/multilingual_routing_test.dart)

| File | Responsibility |
| --- | --- |
| [`local_router.dart`](../lib/features/ask/router/local_router.dart) | Route a request to an answer, draft, proposal, clarification or escalation |
| [`intent_guard.dart`](../lib/features/ask/router/intent_guard.dart) | Guard against unsafe interpretations of intent |
| [`router_calendar.dart`](../lib/features/ask/router/router_calendar.dart) | Interpret date and time phrases against a supplied clock |
| [`router_lexicon.dart`](../lib/features/ask/router/router_lexicon.dart) | Collect supported words and phrase patterns |
| [`router_models.dart`](../lib/features/ask/router/router_models.dart) | Define route decisions, inputs and policy values |
| [`router_normalize.dart`](../lib/features/ask/router/router_normalize.dart) | Normalize input for matching |

## Tasks

[`lib/features/tasks/`](../lib/features/tasks/) · [`task_review_test.dart`](../test/task_review_test.dart) · [`tasks_scheduler_test.dart`](../test/tasks_scheduler_test.dart) · [`personal_schedule_test.dart`](../test/personal_schedule_test.dart)

| File | Responsibility |
| --- | --- |
| [`personal_planner.dart`](../lib/features/tasks/personal_planner.dart) | Coordinate task operations, planner state, navigation and save recovery |
| [`personal_schedule.dart`](../lib/features/tasks/personal_schedule.dart) | Derive the daily plan and next timed item, expose schedule updates |
| [`task_review.dart`](../lib/features/tasks/task_review.dart) | Compare candidate drafts, check conflicts and ask for confirmation |
| [`task_change.dart`](../lib/features/tasks/task_change.dart) | Hold the before and after values for a confirmed change |
| [`task_page.dart`](../lib/features/tasks/task_page.dart) | Present the editor and task details |
| [`task_deadline.dart`](../lib/features/tasks/task_deadline.dart) | Edit the due date and time |
| [`task_feedback.dart`](../lib/features/tasks/task_feedback.dart) | Display feedback for a task action |
| [`quick_create_sheet.dart`](../lib/features/tasks/quick_create_sheet.dart) | Collect a new task from the quick entry sheet |
| [`task_list.dart`](../lib/features/tasks/task_list.dart) | Manage task browsing and selected views |
| [`task_row.dart`](../lib/features/tasks/task_row.dart) | Present one task and its available actions |
| [`task_filter.dart`](../lib/features/tasks/task_filter.dart) | Select the visible subset for a date or filter |
| [`task_search_page.dart`](../lib/features/tasks/task_search_page.dart) | Find tasks without changing them |
| [`scheduler_views.dart`](../lib/features/tasks/scheduler_views.dart) | Render calendar and hour-based planning views |
| [`activity_heatmap.dart`](../lib/features/tasks/activity_heatmap.dart) | Draw completion activity |
| [`completion_activity.dart`](../lib/features/tasks/completion_activity.dart) | Aggregate completion records by day |

## Storage and sync

[`lib/features/tasks/`](../lib/features/tasks/) · [`local_first_v31_test.dart`](../test/local_first_v31_test.dart) · [`hosted_persistence_test.dart`](../test/hosted_persistence_test.dart) · [`task_store_channel_test.dart`](../test/task_store_channel_test.dart)

| File | Responsibility |
| --- | --- |
| [`personal_tasks.dart`](../lib/features/tasks/personal_tasks.dart) | Define tasks, drafts, repository operations and the Supabase adapter |
| [`hosted_tasks.dart`](../lib/features/tasks/hosted_tasks.dart) | Specialize task access for the hosted account |
| [`local_task_store.dart`](../lib/features/tasks/local_task_store.dart) | Persist owner-scoped snapshots, queue sync, reconcile conflicts and handle guest import |

## Preferences

[`lib/features/settings/`](../lib/features/settings/) · [`settings_test.dart`](../test/settings_test.dart) · [`profile_editor_test.dart`](../test/profile_editor_test.dart)

| File | Responsibility |
| --- | --- |
| [`settings_page.dart`](../lib/features/settings/settings_page.dart) | Organize device and app preferences |
| [`device_profile.dart`](../lib/features/settings/device_profile.dart) | Manage saved profile values and device preferences |
| [`profile_page.dart`](../lib/features/settings/profile_page.dart) | Edit identity and present account actions |
| [`profile_media.dart`](../lib/features/settings/profile_media.dart) | Bridge profile photo selection and media access |
| [`avatar_crop_page.dart`](../lib/features/settings/avatar_crop_page.dart) | Crop a selected profile image |
| [`supabase_avatar_storage.dart`](../lib/features/settings/supabase_avatar_storage.dart) | Read and write profile images in account storage |
| [`alarm_ringing_view.dart`](../lib/features/settings/alarm_ringing_view.dart) | Display the Flutter alarm experience |
| [`reminder_control.dart`](../lib/features/settings/reminder_control.dart) | Edit alert type and timing |
| [`language_examples.dart`](../lib/features/settings/language_examples.dart) | Provide sample text for language settings |

## Voice playback and languages

[`lib/features/speech/`](../lib/features/speech/) · [`settings_test.dart`](../test/settings_test.dart) · [`multilingual_routing_test.dart`](../test/multilingual_routing_test.dart)

| File | Responsibility |
| --- | --- |
| [`local_tts.dart`](../lib/features/speech/local_tts.dart) | Control text-to-speech playback on the device |
| [`spoken_language_sheet.dart`](../lib/features/speech/spoken_language_sheet.dart) | Present the speech language picker |
| [`spoken_languages.dart`](../lib/features/speech/spoken_languages.dart) | Describe supported locales and speech pack availability |

## Authentication

[`lib/features/auth/`](../lib/features/auth/) · [`hosted_auth_test.dart`](../test/hosted_auth_test.dart) · [`google_auth_test.dart`](../test/google_auth_test.dart) · [`auth_welcome_peek_test.dart`](../test/auth_welcome_peek_test.dart)

| File | Responsibility |
| --- | --- |
| [`welcome.dart`](../lib/features/auth/welcome.dart) | Present sign-in, registration and guest entry |
| [`hosted_auth.dart`](../lib/features/auth/hosted_auth.dart) | Manage authentication forms and recovery |
| [`google_auth_service.dart`](../lib/features/auth/google_auth_service.dart) | Bridge Google sign-in to account authentication |
| [`google_logo.dart`](../lib/features/auth/google_logo.dart) | Paint the Google sign-in mark |
| [`pico_auth_mascot.dart`](../lib/features/auth/pico_auth_mascot.dart) | Respond visually to sign-in form interaction |

## Pico

[`lib/features/mascot/`](../lib/features/mascot/) · [`mascot_test.dart`](../test/mascot_test.dart) · [`startup_logo_test.dart`](../test/startup_logo_test.dart)

| File | Responsibility |
| --- | --- |
| [`mascot_art.dart`](../lib/features/mascot/mascot_art.dart) | Store Pico’s drawing paths, colors and paints |
| [`mascot_widget.dart`](../lib/features/mascot/mascot_widget.dart) | Render mascot poses and motion |
| [`mascot_boot_screen.dart`](../lib/features/mascot/mascot_boot_screen.dart) | Display startup and summarizing states |
| [`startup_logo.dart`](../lib/features/mascot/startup_logo.dart) | Paint and animate the opening logo |

## Insights

[`lib/features/insights/`](../lib/features/insights/) · [`widget_test.dart`](../test/widget_test.dart)

| File | Responsibility |
| --- | --- |
| [`insight_totals.dart`](../lib/features/insights/insight_totals.dart) | Calculate summaries from real task data |
| [`insights_dashboard.dart`](../lib/features/insights/insights_dashboard.dart) | Present the derived totals |

## Shared UI

[`lib/shared/`](../lib/shared/) · [`widget_test.dart`](../test/widget_test.dart) · [`ui_refinement_test.dart`](../test/ui_refinement_test.dart)

| File | Responsibility |
| --- | --- |
| [`writing_direction.dart`](../lib/shared/writing_direction.dart) | Resolve writing direction for multilingual content |
| [`app_snackbar.dart`](../lib/shared/widgets/app_snackbar.dart) | Present transient messages |
| [`paper_button.dart`](../lib/shared/widgets/paper_button.dart) | Implement the common button and pressed feedback |
| [`paper_page.dart`](../lib/shared/widgets/paper_page.dart) | Supply the common page surface |
| [`planner_art.dart`](../lib/shared/widgets/planner_art.dart) | Share artwork and drawing helpers |

## Workspaces (disabled in Personal)

[`lib/features/workspaces/`](../lib/features/workspaces/) · [`workspaces_test.dart`](../test/workspaces_test.dart)

| File | Responsibility |
| --- | --- |
| [`workspaces_page.dart`](../lib/features/workspaces/workspaces_page.dart) | Present workspace navigation and entry points |
| [`workspace_models.dart`](../lib/features/workspaces/workspace_models.dart) | Define workspace and membership models |
| [`workspace_members_page.dart`](../lib/features/workspaces/workspace_members_page.dart) | Display members and membership controls |
| [`workspace_dialogs.dart`](../lib/features/workspaces/workspace_dialogs.dart) | Collect workspace actions and confirmations |
| [`workspace_errors.dart`](../lib/features/workspaces/workspace_errors.dart) | Turn workspace errors into user-facing feedback |
| [`workspace_logo_storage.dart`](../lib/features/workspaces/workspace_logo_storage.dart) | Access workspace logos |
| [`workspace_repository.dart`](../lib/features/workspaces/workspace_repository.dart) | Perform workspace operations |
| [`workspace_scope.dart`](../lib/features/workspaces/workspace_scope.dart) | Expose the active workspace to descendants |
| [`shared_reminders.dart`](../lib/features/workspaces/shared_reminders.dart) | Coordinate reminders for shared assignments |

## Android

[`android/app/src/main/kotlin/com/example/kaamdown/`](../android/app/src/main/kotlin/com/example/kaamdown/) · [`task_store_channel_test.dart`](../test/task_store_channel_test.dart)

| File | Responsibility |
| --- | --- |
| [`MainActivity.kt`](../android/app/src/main/kotlin/com/example/kaamdown/MainActivity.kt) | Register platform bridges and tie them to activity lifecycle |
| [`DeviceAuth.kt`](../android/app/src/main/kotlin/com/example/kaamdown/DeviceAuth.kt) | Forward authentication callback events |
| [`SessionVault.kt`](../android/app/src/main/kotlin/com/example/kaamdown/SessionVault.kt) | Store and retrieve protected session data |
| [`DeviceLocalDb.kt`](../android/app/src/main/kotlin/com/example/kaamdown/DeviceLocalDb.kt) | Implement the SQLite task store channel |
| [`DeviceSpeech.kt`](../android/app/src/main/kotlin/com/example/kaamdown/DeviceSpeech.kt) | Handle microphone access and on-device speech recognition |
| [`DeviceNetwork.kt`](../android/app/src/main/kotlin/com/example/kaamdown/DeviceNetwork.kt) | Publish network state changes |
| [`DeviceShake.kt`](../android/app/src/main/kotlin/com/example/kaamdown/DeviceShake.kt) | Detect shake gestures |
| [`DevicePhotos.kt`](../android/app/src/main/kotlin/com/example/kaamdown/DevicePhotos.kt) | Handle native photo access |
| [`DeviceReminders.kt`](../android/app/src/main/kotlin/com/example/kaamdown/DeviceReminders.kt) | Schedule and cancel Android alerts |
| [`ReminderReceiver.kt`](../android/app/src/main/kotlin/com/example/kaamdown/ReminderReceiver.kt) | Receive scheduled and system broadcasts |
| [`AlarmService.kt`](../android/app/src/main/kotlin/com/example/kaamdown/AlarmService.kt) | Manage ringing, wakeup and alarm actions |
| [`AlarmActivity.kt`](../android/app/src/main/kotlin/com/example/kaamdown/AlarmActivity.kt) | Guard title visibility during lock and unlock |
| [`AlarmMascotView.kt`](../android/app/src/main/kotlin/com/example/kaamdown/AlarmMascotView.kt) | Draw Pico on the native alarm screen |

## Gateway

[`supabase/functions/kaamdown-v3/`](../supabase/functions/kaamdown-v3/)

| File | Responsibility |
| --- | --- |
| [`index.ts`](../supabase/functions/kaamdown-v3/index.ts) | Accept requests, check auth and availability, dispatch operations |
| [`contracts.ts`](../supabase/functions/kaamdown-v3/contracts.ts) | Define request and response schemas and errors |
| [`providers.ts`](../supabase/functions/kaamdown-v3/providers.ts) | Build provider inputs and prompts |
| [`groq.ts`](../supabase/functions/kaamdown-v3/groq.ts) | Send structured requests to the primary provider |
| [`cloudflare.ts`](../supabase/functions/kaamdown-v3/cloudflare.ts) | Handle the optional fallback provider |
| [`review.ts`](../supabase/functions/kaamdown-v3/review.ts) | Validate and constrain model output against supplied context |
| [`provider_review_test.ts`](../supabase/functions/kaamdown-v3/provider_review_test.ts) | Exercise the adapter with controlled replies |
| [`review_regression_test.ts`](../supabase/functions/kaamdown-v3/review_regression_test.ts) | Protect scheduling and wording fixes |
| [`v3_contracts_test.ts`](../supabase/functions/kaamdown-v3/v3_contracts_test.ts) | Check gateway input and output contracts |
| [`deno.json`](../supabase/functions/kaamdown-v3/deno.json) | Pin imports and configure TypeScript |
| [`deno.lock`](../supabase/functions/kaamdown-v3/deno.lock) | Lock transitive dependencies |

## Database history

[`supabase/migrations/`](../supabase/migrations/) · [`local_supabase_test.dart`](../test/local_supabase_test.dart)

| File | Responsibility |
| --- | --- |
| [`20261221184723_create_personal_tasks.sql`](../supabase/migrations/20261221184723_create_personal_tasks.sql) | Create personal task storage |
| [`20261221184724_personal_task_access.sql`](../supabase/migrations/20261221184724_personal_task_access.sql) | Set up personal task access policies |
| [`20261223160000_v2_06_avatars_storage.sql`](../supabase/migrations/20261223160000_v2_06_avatars_storage.sql) | Add avatar storage |
| [`20261223160500_v2_shared_workspaces.sql`](../supabase/migrations/20261223160500_v2_shared_workspaces.sql) | Introduce shared workspaces |
| [`20261224013000_v2_delete_workspace.sql`](../supabase/migrations/20261224013000_v2_delete_workspace.sql) | Support deleting workspaces |
| [`20261228180000_v2_5_groups_logos_aliases_transfer.sql`](../supabase/migrations/20261228180000_v2_5_groups_logos_aliases_transfer.sql) | Extend groups, logos, aliases and transfer |
| [`20261229010000_v2_5_allow_open_pool_insert.sql`](../supabase/migrations/20261229010000_v2_5_allow_open_pool_insert.sql) | Adjust open-pool insert access |
| [`20261229120000_v3_groq_assistant.sql`](../supabase/migrations/20261229120000_v3_groq_assistant.sql) | Add assistant data and functions |
| [`20261229160000_v3_0_no_credits_and_cloudflare.sql`](../supabase/migrations/20261229160000_v3_0_no_credits_and_cloudflare.sql) | Update usage controls and fallback support |

## Controlled checks

[`tool/`](../tool/)

| File | Responsibility |
| --- | --- |
| [`database_checks.ts`](../tool/qa/database_checks.ts) | Exercise database access against local test identities |
| [`edge_loopback.ts`](../tool/qa/edge_loopback.ts) | Run the disposable loopback integration harness |
| [`ownership.sql`](../tool/qa/ownership.sql) | Check SQL ownership in the disposable QA database |
| [`pico_provider_test.ts`](../tool/qa/pico_provider_test.ts) | Probe the provider adapter with synthetic outputs |
| [`pico_routes.dart`](../tool/qa/pico_routes.dart) | Probe routing with conversations and the benchmark corpus |
| [`pico_safety.ts`](../tool/qa/pico_safety.ts) | Check safety behavior on constructed requests |
| [`build_corpus.py`](../tool/v32_benchmark/build_corpus.py) | Generate the synthetic benchmark inputs |
| [`corpus_240.json`](../tool/v32_benchmark/corpus_240.json) | Provide the fixture consumed by the routing probe |

## Supporting files

- [Flutter manifest](../pubspec.yaml), [lockfile](../pubspec.lock) and [analyzer rules](../analysis_options.yaml) control packages, bundled assets and static analysis.
- [Android manifest](../android/app/src/main/AndroidManifest.xml), [resources](../android/app/src/main/res/) and [Gradle configuration](../android/app/build.gradle.kts) declare device features, icons, components and SDK settings.
- [Synthetic fixtures](../test/fixtures/), [platform channel doubles](../test/test_channels.dart) and [settling helpers](../test/test_settle.dart) support [Flutter tests](../test/). See [planner scale](../test/planner_scale_test.dart), [Pico storage](../test/pico_storage_test.dart) and [Personal mode](../test/v3_personal_test.dart) for cross-feature checks.
- [Asset notices](../NOTICE.md) describe font, icon and artwork rights. [CI](../.github/workflows/checks.yml) checks pull requests and pushes to main.
- Flutter platform scaffolds live under [iOS](../ios/), [macOS](../macos/), [Linux](../linux/), [Windows](../windows/) and [web](../web/). Android is the supported release target.
