# Sorty Analytics

Website scroll depth uses PostHog's built-in numeric scroll and content measurements on `$pageview` and `$pageleave` events. The property allowlist retains the last and maximum depths in pixels and as fractions so PostHog Web Analytics can report how far visitors read. The existing `web:scroll_depth_reached` events retain the 25%, 50%, 75%, 90%, and 100% milestones. Both follow the website's analytics preference, Global Privacy Control, and Do Not Track.

Sorty uses PostHog for lightweight product analytics and Sentry for reliability telemetry across the Mac app and public website. PostHog answers which screens and features are useful; Sentry reports crashes, hangs, sanitized handled errors, and sampled performance traces. Neither service may inspect user content.

PostHog SDKs are pinned to `posthog-js` 1.447.3 for the website and `posthog-ios` 3.93.6 for the Mac app. Website deployments publish the web SDK update; the native SDK reaches users with the next app release. SDK Health can continue showing older versions while events from older clients remain in its seven-day window.

## Consent and privacy

The Mac app is opt-in. `AnalyticsManager` and `ReliabilityManager` do not initialize their SDKs until the user allows anonymous analytics after onboarding. Denial is persisted locally but never reported. Revoking consent, enabling **Block Internet Connections**, or deleting Sorty usage data closes both SDKs and clears their local queues and anonymous identifiers.

The website uses anonymous, cookieless aggregate measurement by default. The footer provides a persistent opt-out, and Global Privacy Control or Do Not Track disables capture automatically. A random identifier lives in session storage only until the browser tab closes so page views can be grouped into one visit; it uses no person profiles, session replay, heatmaps, surveys, automatic click capture, full referrers, query strings, console logs, or form text.

Both clients instruct PostHog and Sentry to discard IP addresses and avoid person profiles or default personal data. Automatic telemetry is anonymous: neither client sends a name, email address, account identifier, advertising identifier, or other information linked to a person. Neither client may automatically send file or folder names, paths, file contents, prompts, custom instructions, AI responses, API keys, user-entered text, raw handled-error messages, screenshots, view hierarchies, console logs, or session replays. The Report Bug form is an explicit exception: when the user sends to Sentry, Sorty sends their text as feedback linked to a tagged app event with `feedback_kind` and `report_area` tags. A reply email and files are sent only when the user enters or attaches them (20 MB total). For `bug` and `other` reports with "Include diagnostics" on (the default), the event also carries `os_version` and `device_arch` tags, the `window_system` context, recent breadcrumbs, and the same scrubbed diagnostic ZIP that Settings › Troubleshooting saves (AI settings, display state, log summary and timeline), plus `recent-issues.txt`: warning-and-above log lines from the last 30 minutes (newest 80) after a second scrub that replaces quoted text, `name.ext` tokens, and non-identifier context values. The form's Preview button shows that excerpt before sending; the Troubleshooting ZIP never includes it. The ZIP is skipped if it doesn't fit beside the user's files. Ideas, praise, and reports with diagnostics off strip the `window_system` context and breadcrumbs. The form is limited to 2,000 characters and requires both analytics consent and internet access. GitHub opens a separate draft that the user must submit there.

Every Sentry event, including hangs, carries a `window_system` context for triaging WindowServer stalls: display count, highest refresh rate and backing scale, visible Sorty window count, whether Sorty is active, Reduce Motion/Transparency and Increase Contrast, Low Power Mode, thermal state, and physical memory in GB. It holds counts and flags only, never window titles or display names, and refreshes when displays, the key window, power, thermal, or accessibility display settings change.

This boundary is separate from AI-provider requests. If a user explicitly enables Deep Scan with a cloud provider, content may be sent directly to that selected provider to produce an organization plan; it is never included in PostHog or Sentry telemetry.

## Internal traffic

The Mac app marks debug builds (`make now` / `make dev`) with `is_internal=true` in PostHog and Sentry, and Sentry uses `environment=development`. Release builds always use `is_internal=false` and Sentry's `environment=production`. The old `com.sorty.app internalTelemetry` preference is ignored. These markers contain no device or account identifier.

The website keeps its per-browser internal override. Open the public site and run `localStorage.setItem('sorty.website.internalTelemetry', 'true')` in that site's developer console, then reload. Remove that key and reload to return to the default. Private windows and other browser profiles need separate settings.

Filter PostHog events and dashboards on `is_internal=false` and Sentry views on `environment=production`. Website traffic marked internal uses Sentry's `environment=internal`. Check each dashboard tile's own filters. Older events keep their original markers; this change applies to Mac app events sent by builds containing it.

## Event taxonomy

Handled macOS errors are grouped in Sentry by sanitized feature, operation, category, and cause. AI and organization failures use typed causes, separating HTTP status codes, exhausted quota, missing credentials, malformed responses, and invalid plans. Handled events attach the capture-time stack and a versioned diagnostic dictionary containing valid HTTP status codes, allowlisted system error domains and numeric codes, or a fixed decoding-failure kind. Stack traces identify the reporting path, not necessarily the original throw site. Error payloads, arbitrary domains, decoding keys and paths, and provider response bodies stay local. Model catalog refresh operations include the provider name. These fields contain no credentials or provider responses, and they let a failed model list stay separate from an unrelated network timeout.

### Reading the Sentry issue stream

Every handled error is a readable issue built only from those fixed identifiers, with the fault as the type, then feature › operation — cause:

```
SortyError: Organize › Generate plan — HTTP 413 (request too large)
AIProviderError: Model catalog › Refresh provider groq — HTTP 503 (service unavailable)
```

The issue's culprit is `feature.operation`. Each event carries these tags:

| Tag | Values | Use |
| --- | --- | --- |
| `event_kind` | `handled_error`, `crash`, `hang`, `watchdog_termination`, `diagnostic_report`, `user_feedback`, `other` | Split the stream. SDK crashes and hangs are tagged in `beforeSend`. |
| `fault` | `sorty`, `ai_provider`, `ai_output`, `setup`, `network`, `system`, `unknown` | Who most likely needs to act. Only `sorty` and `unknown` usually need a code change. |
| `feature`, `operation` | Bounded snake_case identifiers | Where the failure was reported. |
| `error_category`, `error_cause` | Fixed classifier values | Exact cause, such as `http_413` or `json_decoding_failed`. |
| `recoverable` | `true`, `false` | Whether the workflow could continue. |

Level follows fault. Handled errors with fault `sorty` or `unknown`, and any unrecoverable error, are `error`. Provider, AI-output, setup, network, and system failures are `warning`. They are still captured; filter them out with `level:error`. Diagnostic-report markers and bug reports are `info`, grouped into one issue per marker and one per bug-report area (`User bug report: Organize`).

Useful saved searches for `environment:production`:

- Likely Sorty bugs: `is:unresolved event_kind:handled_error fault:[sorty,unknown]`
- Crashes: `is:unresolved event_kind:[crash,watchdog_termination]`
- Hangs: `is:unresolved event_kind:hang`
- Provider health: `event_kind:handled_error fault:[ai_provider,ai_output,network]`
- User reports: `event_kind:user_feedback` plus the Feedback view

Handled-error fingerprints start with `sorty.handled_error.v2`. Builds through 1.3.0 sent these errors without an exception or message, so Sentry lists them as `<unlabeled event>`. Use their `error_cause` tag. Those issues stop receiving events once users update.

A local Codex deadline produces `cli_timeout` without an HTTP status. Older builds reported that deadline as HTTP 504, so a historical 504 alone cannot identify a gateway failure. For either timeout, Sorty can split a batch of more than eight files once. Look for `split_retry` followed by the smaller requests before counting a failed run. The configured request timeout is separate from the 120–180 second per-batch resource limit.

Browsing the OpenAI or Groq catalog before adding an API key shows cached or recommended models and a setup message. No provider request is made. An attempted organization without credentials still reports a setup failure.

Codex discovery reports a missing installation as `cli_executable_missing` and an unsuccessful model-list exchange as `cli_model_list_failed`. A small batch with an invalid plan can emit `format_retry` once before the final result.

Codex process failures use `cli_execution_failed` (or `cli_executable_missing` for exit 127) and numeric `cli_exit_code`, never `http_status`. CLI diagnostics remain local and are not included in automatic telemetry. Generation, model discovery, and authentication share a launch environment that adds the launcher directory, resolved installation directory, and standard tool directories to `PATH`, so GUI launches can find required runtimes. This mitigates missing-runtime failures; exit 127 alone does not identify which executable was missing.

### Root-cause context

The readable exception titles, fault classification, levels, and v2 fingerprints
remain the error style. Diagnostic details live in event extras and breadcrumbs;
successful or retried requests do not create additional issues.

Generation, same-configuration preview regeneration, and configured model-catalog refresh errors
can include an immutable `AIRequestDiagnosticContext`. This snapshot discards
credentials, prompts, model IDs, endpoint URLs, and file metadata when created.
It reports only the following facts:

| Field | Meaning |
| --- | --- |
| `ai_provider` | Selected provider enum, also available as an event tag. |
| `endpoint_kind` | `provider`, `local`, `custom`, or `on_device`, also an event tag. It never contains a host or path. |
| `model_family` | `gpt`, `claude`, `gemini`, `llama`, `qwen`, `deepseek`, or `other`. Exact model names stay local. |
| `configured_authentication` | Configured auth-method enum. It does not probe credentials or establish that authentication succeeded. |
| `organization_mode` | Organize or rename mode. |
| `streaming_enabled`, `vision_enabled` | Configuration switches, not proof that images were attached. |
| `configured_timeout_seconds`, `output_token_limit` | Bounded configured request budgets. |
| `file_count_bucket`, `attachment_count_bucket` | Existing count buckets. Attachment counts are available on batch breadcrumbs. |

Event extras describe the initial workflow configuration. Batch breadcrumbs
describe each actual batch client's configuration, including adaptive halves.
Model-catalog calls without a supplied configuration omit the request snapshot.
The provider remains identifiable in their operation name.

Diagnostics version 2 recognizes a fixed allowlist of structured provider error
codes, such as `model_not_found`, `unsupported_parameter`, and
`context_length_exceeded`. Unknown codes, messages, parameter values, request
IDs, and response fields are discarded. JSON failures get fixed hints for
invalid JSON, missing fields, unknown file references, empty completions,
invalid envelopes, and incomplete streams when the client retains a recognized
internal reason. Other decoding contexts become `unknown`. These hints do not
change fault classification or grouping.

Sentry breadcrumbs add recent context to later errors, native crashes, and hangs:

- `sorty.ai_request` records `started`, `succeeded`, `split_retry`, `format_retry`, or `failed`,
  with a random ID for that one batch attempt, batch index, adaptive depth,
  monotonic elapsed milliseconds, request facts, and sanitized error causes.
  Pair the ID's start and terminal entries when examining concurrent batches.
  These describe adaptive batch retries; they do not count transport retries
  hidden inside a client. Expected cancellation produces no failure breadcrumb.
- `sorty.workflow` records allowlisted workflow, stage, and outcome triples,
  including duplicate scanning and manual organization stages.
- `sorty.navigation` records only known main screens and Settings section names.

All three categories require active Sentry, granted analytics consent, and
internet access under the privacy policy. A separate budget of 120 breadcrumbs
per minute and 2,000 per process prevents them from consuming the handled-error
capture budget. Sentry's bounded breadcrumb history and this rate limit can
truncate a long or retry-heavy workflow. Missing terminal entries alone do not
prove that a request hung. Context from different windows can coexist in the
same process history. No per-file or per-stream-token breadcrumb is emitted.

Use `ai_provider:gemini endpoint_kind:provider` alongside the existing event-kind
and fault filters, then inspect diagnostic extras and preceding request entries.
For HTTP 404, distinguish a recognized `model_not_found` code from a custom
endpoint or a model-list failure. For JSON errors, inspect the decoding hint,
streaming setting, and adaptive retries. For hangs, use recent navigation and
workflow entries to identify the workload before collecting a system trace.
This context assists diagnosis; it does not turn a sampled stack into proof of
causation or supply details missing from older builds.

| Event | Surface | Purpose |
|---|---|---|
| `$pageview` | Website | Visits to each public route, using a stable page name, sanitized path, and previous public route |
| `$pageleave` | Website | Consent-gated page-exit timing for more accurate session duration |
| `web:section_viewed` | Website | Meaningfully visible named homepage sections |
| `web:scroll_depth_reached` | Website | Bounded 25%, 50%, 75%, 90%, and 100% scroll milestones for each sanitized page |
| `web:not_found_viewed` | Website | Explicit 404 visits without retaining the unknown requested path |
| `web:download_clicked` | Website | Download-button clicks as a dedicated conversion event, with the bounded CTA location so PostHog can show unique users clearly |
| `web:download_notice_viewed` | Website | The installation and quarantine-removal notice shown after a download click |
| `web:terminal_command_copied` | Website | Success or failure when copying the fixed `xattr` command, without capturing the command text |
| `web:sponsor_clicked` | Website | GitHub Sponsors conversion clicks, broken down by a bounded website location |
| `web:privacy_policy_clicked` | Website | Navigation clicks to the Privacy Policy, broken down by a bounded website location |
| `web:route_clicked` | Website | Clicks between known public routes, using normalized source and destination paths |
| `web:interaction` | Website | Important links, downloads, fixed-command copy outcomes, modal exits, navigation, stable FAQ opens and closes, menu toggles, preference controls, legal-section choices, and bounded recovery actions |
| `$web_vitals` | Website | Consent-gated PostHog Web Vitals for LCP, INP, and CLS |
| `App Opened` | Mac | An opted-in app analytics session, including launch-to-main-window time for returning opted-in users |
| `Daily Active` | Mac | Sent once per local calendar day on the first event of that day, so DAU/WAU/MAU stay accurate when Sorty is left open overnight |
| `$screen` | Mac | PostHog's native screen view. `$screen_name` is readable (`Settings › Advanced`); `screen`, `section`, and `previous_screen` keep the raw identifiers for path funnels |
| `<Subfeature> <Action>` | Mac | Feature actions, e.g. `Health Check Completed`, `Custom Personas Selected`, `Cleanup Move To Trash Failed`. Raw `feature`, `subfeature`, `action`, and `outcome` remain properties |
| `Setting Changed` | Mac | Any settings toggle, with `control`, `subfeature` (section), and `outcome` (`enabled`/`disabled`) |
| `<Workflow> <Stage>` | Mac | Workflow stages, e.g. `Organize Started`, `Organize Plan Ready`, `Organize Applied`, `Undo Completed`, `Duplicate Scan Completed`. Failed, cancelled, empty, and unavailable outcomes are appended (`Organize Plan Generation Failed`) |
| `App Moved` / `App Move Failed` / `App Move Cancelled` | Mac | Move-to-Applications flow, plus `App Move Suggested`, `App Move Started`, `App Move Not Now`, and `App Move Dismissed`. Failures carry a fixed `failure_reason` (`not_authorized`; `replace_blocked` or `replace_failed` when the copy already in Applications cannot be set aside, usually App Management; `source_blocked`, `move_failed` or `source_missing` when the running copy cannot be moved; `permission_denied` and `script_failed` for unattributed failures; `launch_failed`); cancelling the password prompt is `App Move Cancelled`, not a failure |
| `App Deleted` / `App Delete Failed` | Mac | Sent and flushed before the uninstaller runs, with `source` `uninstall_command` or `moved_to_trash`. Uninstalls by deleting the app while Sorty is closed cannot be observed |
| Sentry mirror of the two rows above | Mac | Each stage is a `sorty.app_lifecycle` breadcrumb and a `sorty.app.lifecycle` metric (`stage`, `outcome`). Failures are handled-error issues `AppLifecycleError: App › Move to Applications — <failure_reason>` or `App › Uninstall — unknown`, tagged `feature:app`, fault `setup` for authorization/permission/missing-source causes and `unknown` otherwise |
| `<Button> Clicked` | Mac | The small allowlist of decision-critical buttons |

Mac event names are generated by `AnalyticsEventName` from the bounded snake_case identifiers each call site passes, so call sites stay unchanged and every name reads as plain English. Every Mac event carries `event_category` (`session`, `screen`, `feature`, `workflow`, `button`); filter on it to rebuild the old grouped views. Builds through 1.3.x sent `app:session_started`, `app:screen_viewed`, `app:feature_used`, `app:workflow_progressed`, and `app:important_button_clicked`; insights spanning the rename should include both names.

### Daily active users and country

- **DAU/WAU/MAU:** Trends → `Daily Active` → Unique users, interval day/week/month, filtered `is_internal = false`. The anonymous installation ID is the unit, so one Mac counts once per day.
- **Country:** every Mac event carries `country_code`, the two-letter ISO code from the Mac's **Region** setting (`Locale.current.region`), or `unknown`. It is not derived from the IP address: PostHog GeoIP stays disabled, so no city, subdivision, or coordinates are ever computed. The dashboard uses a world map of `Daily Active` unique users broken down by `country_code`. Small countries such as Singapore may be hard to see at dashboard scale; hover over a country for its count. Older events without `country_code` cannot be assigned a country retroactively. A user travelling or using a foreign region setting reports that setting.

Do not create a new event for every button or state. Prefer an existing canonical event with low-cardinality `feature`, `subfeature`, `action`, `stage`, `outcome`, `screen`, `control`, `selection_kind`, or `button` properties. Counts must use `AnalyticsManager.countBucket`; timed Mac workflows use `durationProperties` for a broad bucket and rounded milliseconds. Paths, identifiers, persona names or contents, model names, and free text are not acceptable dimensions.

## Implementation map

- Mac PostHog setup, consent, allowlists, bucketing, and feature flags: `Sources/SortyCore/Analytics/AnalyticsManager.swift`
- Mac Sentry setup, consent, privacy policy, crash/hang capture, rate limiting, and handled-error classification: `Sources/SortyCore/Analytics/ReliabilityManager.swift`
- Mac settings toggles, notification previews, automation controls, and persona inventory: `Sources/SortyLib/Views/Settings/SettingsComponents.swift`, `Sources/SortyLib/Views/Settings/AutomationSettingsView.swift`, and `Sources/SortyLib/Views/PersonaPickerView.swift`
- Mac one-time permission UI: `Sources/SortyLib/Analytics/AnalyticsConsentView.swift`
- Website PostHog initialization, sanitization, and product events: `website/lib/analytics.ts`
- Website Sentry initialization, privacy policy, sampled tracing, and error classification: `website/lib/reliability.ts`
- Website route/section/action listeners and preferences UI: `website/components/analytics-provider.tsx`
- Website client bootstrap: `website/instrumentation-client.ts`
- Completed PostHog project, dashboard, and release handoff: `posthog-setup-report.md`

## Configuration and releases

The website reads `NEXT_PUBLIC_POSTHOG_PROJECT_TOKEN` and `NEXT_PUBLIC_POSTHOG_HOST`. GitHub repository variables provide both values to the Pages workflow. The Mac app contains the public project token and fixed ingestion host; `SORTY_POSTHOG_PROJECT_TOKEN` and `SORTY_POSTHOG_HOST` are debug-only overrides, and release builds ignore the launch environment so opted-in telemetry cannot be redirected to another collector.

The pinned PostHog dashboard measures first-time Mac app-session retention at daily D1–D30 and weekly W1–W12 intervals. The daily view highlights D1, D7, D14, and D30 over a 90-day cohort range; the weekly view highlights W1, W4, W8, and W12 over 180 days. Both use `App Opened` (`app:session_started` in builds through 1.3.x) as the entry and return event with strict calendar periods. Website retention is intentionally excluded because the website's session-only anonymous identifier cannot link a visitor across days.

`SENTRY_AUTH_TOKEN` is a GitHub Actions secret used only by Sentry CLI. The website workflow publishes a commit-addressed Sentry release, injects and uploads source-map identifiers under the `/Sorty` Pages prefix, then removes every map from the public artifact. Website commit hashes identify distinct deployments, not Mac app versions. The workflow archives each website release right after finalizing it, so the active release list stays focused on Mac app versions; archived releases still accept events and keep their source maps. The Mac release workflow publishes `com.sorty.app@version+build`, links the GitHub release, attaches the commits since the previous `v*` tag (`.github/scripts/sentry-set-release-commits.py`, not `set-commits --auto`, which diffs against the last Sentry release and can pick up a local candidate), uploads dSYMs without source files, and records a production deployment. The release fails if an existing version tag points somewhere other than the commit being built, so the tag, GitHub release, and Sentry commits always match the shipped binary. Debug builds use `com.sorty.app.dev@version`, with individual build numbers retained in `dist`, so local rebuilds share one development release per version. Keep one active production entry per published version, matching the build in that tag’s public `appcast-v2.xml`. Archive local candidates and superseded builds without deleting their events; production activity alone does not mean a build is the current public artifact. Validation-only runs retain a `release-symbols` artifact but skip the Sentry publish step. If a candidate is installed for testing, upload its matching dSYM separately with `sentry-cli debug-files upload --org sorty-z1 --project sorty-macos --type dsym --no-sources --id <missing-image-uuid> --require-all <dSYM-path>`. Confirm the UUID with `dwarfdump --uuid` first; rebuilding the same source does not recreate the original debug identifier. Release scans reject PostHog personal keys and Sentry auth tokens while allowing the public PostHog token and public Sentry DSNs.

PostHog project settings keep automatic exception and click capture, recordings, console capture, performance attribution, heatmaps, surveys, and dead-click tracking disabled. The website uses consent-gated `$pageleave` events for session duration and PostHog's lightweight `$web_vitals` capture for LCP, INP, and CLS. Sentry receives sanitized errors, the small set of manually bounded traces, structured semantic logs, and custom reliability metrics; automatic network, file-I/O, user-interaction tracing, screenshots, view hierarchies, console forwarding, replay, profiling, and raw MetricKit payloads remain disabled. Both Sentry projects have server-side IP scrubbing enabled, and the website project accepts events only from the public GitHub Pages origin and localhost development.

Sentry has separate `sorty-macos` and `sorty-website` projects, high-priority issue notifications, and focused dashboards for unresolved errors and the bounded `operation` or `surface` tags. Expected cancellations and internet-privacy blocks remain workflow outcomes rather than Sentry issues, and handled errors are represented by a sanitized category/cause/operation error instead of the original message.

The Mac PostHog client accepts at most 120 events per minute and 10,000 events per process, while the website accepts 60 events per minute and 2,000 per session. Mac Sentry accepts at most 30 handled-error or transaction capture calls per minute and 500 per process. Website Sentry accepts at most six handled-error capture calls, 12 error envelopes, and 30 transactions per minute, with session ceilings of 100, 200, and 500 respectively. These limits bound accidental loops and UI automation against the shipped SDK queues, while the browser-safe `phc_` project token and public Sentry DSNs still require service-side quotas and anomaly monitoring to contain fabricated direct-ingestion traffic.

The browser-safe `phc_` token identifies the PostHog project but grants no read, query, configuration, or source-map access. Because any public ingestion token can be copied and used to submit fabricated events, the PostHog project must also restrict authorized web origins to `https://sorty-organizer.github.io` (and any explicitly approved preview origin), reject unexpected event names and properties through the ingestion allowlists where available, and use anomaly or volume alerts to contain deliberate event spam. Client-side checks protect privacy and data quality for the shipped app; they are not an authentication boundary against a modified client.

The static GitHub Pages export cannot host a request-forwarding reverse proxy. PostHog requests continue to use `NEXT_PUBLIC_POSTHOG_HOST` directly until Sorty has a custom domain where a managed PostHog proxy can be provisioned with a neutral subdomain and DNS CNAME.

The Mac app also uses consent-gated PostHog feature flags to populate **Settings → Experimental**. Enabled flags whose keys begin with `labs-` appear there; an optional JSON payload may provide bounded `title`, `description`, and `system_image` strings. Reloads are limited to once every five minutes, at most 20 flags are rendered, flag evaluation events remain disabled, and flags are cleared from the UI when analytics consent is revoked or internet connections are blocked.

The Sorty skill installer is available in Settings → Features → Sorty Skill without a feature flag. It reports `Codex Skill Installer <Action>` events with `feature=experimental`, `subfeature=codex_skill_installer`, bounded `card_viewed`, `install`, `replace`, and `uninstall` actions, and availability, conflict, success, failure, or unavailable outcomes. When the matching skill is already installed, the card-view event may include the standard rounded duration properties based on the local installation creation date. It never captures the Codex home path, skill contents, filenames, prompts, or other user data.

### Sorty Labs telemetry

Labs features report in more detail than stable features while they are experimental. All events come from `LabsTelemetry` (`Sources/SortyCore/Analytics/LabsTelemetry.swift`) with `feature=labs`, and each one also leaves a `sorty.workflow` Sentry breadcrumb, so a crash or handled error shows the Labs steps before it. None of them include file names, paths or folder names.

| Event | When | Properties |
| --- | --- | --- |
| `Expiring Files Scan Completed` | A scan whose result changed, or at most every 30 minutes | `count_bucket`, `installer_count_bucket`, `archive_count_bucket`, `screenshot_count_bucket`, `finished_count_bucket`, `unreadable_folder_count` (0–3), `finished_detection`, `scan_duration_ms`; outcome `partial` when a folder couldn't be listed |
| `Expiring Files Review Opened` | Clean Up popover or menu bar list opened | `source` (`watched_folders`, `menu_bar`), `count_bucket` |
| `Expiring Files Move To Trash` | Move to Trash finished | `source`, `count_bucket` (trashed), `selection_kind` (`all`, `subset`), `result_kind` (`age_only`, `finished_only`, `mixed`), `failure_reason` (`changed_since_scan`, `trash_failed`, `changed_and_trash_failed`); outcome `partial` or `failed` |
| `Expiring Files File Kept` | Keep pressed | `source`, `result_kind` (the file's kind, e.g. `installer`, `app_installed`) |
| `Expiring Files Age Changed` | Age menu changed | `selection_kind` (`7_days` etc., or `custom`) |
| `<Feature> Opened From Settings` | Labs shortcut in Settings used | `source=settings` |
| `Remote Experiments Card Viewed` | In Testing card loaded, once per visit | `count_bucket`; flag keys are not sent |

The Labs switches and Spot Finished Downloads report through `Setting Changed`. Sentry receives sanitized handled errors for `labs` operations `expiring_files_scan` (usually a missing Files and Folders permission) and `expiring_files_trash`. When a feature leaves Labs, drop the per-kind properties and scan event, and move what remains into the normal taxonomy.

The website uses the same `labs-` key prefix through the typed hooks in `website/lib/feature-flags.ts`. Components should use `useLabsFeatureEnabled`, `useLabsFeatureVariant`, or `useLabsFeaturePayload`; the hooks read cached assignments without emitting feature-flag exposure events, and payloads are limited to bounded `title`, `description`, and `system_image` values. Denying website analytics clears the rendered Labs state and stops further flag use or exposure events.

## Adding instrumentation

1. Confirm the question cannot already be answered with an existing event and property.
2. Add only bounded, documented property values. Never pass a URL, file object, `Error.localizedDescription`, prompt, provider response, or user-entered string. The explicit Report Bug feedback form above is the sole exception for user-entered text.
3. Capture intent at the important UI control and capture the outcome at the manager or workflow boundary.
4. Send expected cancellations as workflow outcomes, not exceptions.
5. Update the event catalog and this guide if the event namespace or privacy boundary changes.
6. Verify Swift compilation, website lint/type-check/build, and the relevant PostHog or Sentry dashboard query.
