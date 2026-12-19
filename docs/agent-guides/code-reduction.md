# Code reduction

Goal: reduce production code by 20% while preserving behavior. Zero regressions is the acceptance target, not a claim established by a caller search or a passing build.

## Baseline

Starting commit: `6b5a540b66dc2f43a3e308b37d5b7fde713c25a3`. Measured on 2026-10-29 before the first cut:

- Production Swift: 142,441 physical lines across `Sources/**/*.swift`.
- Target: at most 113,952 lines (at least 28,489 net lines removed).
- Count all production Swift, including new helpers. Do not count deleted tests, documentation, blank-line compression, or moving code out of Sources as progress toward the target.
- Keep tests, resources, scripts, and website changes separately accounted for. They have independent behavior and packaging contracts.

Reproduce the production count with:

```sh
find Sources -name '*.swift' -exec wc -l {} +
```

## First cut

Removed four private stored properties with no reads, writes, or bindings anywhere in the repository:

- `AnalysisView.lastMessageTier` and `lastInsightPulseAt`.
- `WatchedFoldersView.selectedFolderForEdit`.
- `LocalRuleInferenceEngine.minConfidenceThreshold`, including its obsolete comment. Rule inference did not use this threshold; this cut does not change the confidence policy.

Net reduction: 6 production lines. Local builds and tests intentionally omitted for this minor change under AGENTS.md. No runtime or zero-regression claim.

Retained `AppState.helpMenuHoverHapticsController`: its initializer installs observers, so absence of direct callers does not make it dead code. Retained `MessageTier`, which still drives the analysis display.

## Finder workflow template consolidation

Replaced four copies of Automator's `document.wflow` XML with one private renderer in `ExtensionCommunication`. The four public install functions retain their shell commands, Info.plist metadata, icon selection, service refresh order, and error handling. Preview keeps its distinct action UUIDs.

- Net reduction: 612 production lines in this batch; 618 since baseline (0.43%).
- Production total: 141,823 lines; 27,871 more lines must be removed to reach the target.
- Executed the original and shared templates in Swift for all four action variants with seven shell-command inputs, including XML metacharacters, empty text, and multiline text. All 28 outputs matched byte-for-byte and parsed as property lists.
- This verifies generated workflow contents, not Finder installation or runtime behavior. [Hosted Swift CI](https://github.com/sorty-organizer/Sorty/actions/runs/40859665068) passed security checks, the app build, and tests.

## Finder service metadata consolidation

The four Quick Action installers now share an Info.plist renderer. Each caller still selects its title, bundle identifier, icon, icon-version metadata, and accepted file types. Watch remains folder-only; Exclude and Preview retain their distinct bundle icon field.

- Net reduction: 91 production lines in this batch; 709 since baseline (0.50%).
- Production total: 141,732 lines; 27,780 more lines must be removed to reach the target.
- Eight executable Swift comparisons covered all four original metadata templates and light/dark watch variants. All generated outputs matched the original UTF-8 bytes and parsed as property lists. The comparison caught and corrected an indentation mismatch before commit.
- An independent source comparison confirmed the installation code outside the metadata extraction was unchanged. Swift parsing and diff checks passed. Finder runtime behavior remains unverified.

## Onboarding notification callbacks

Both screen-panel coordinators now use the existing `NotificationCenter.addMainActorObserver` helper for 19 callbacks. That helper registers on the main operation queue and schedules the supplied block in `Task { @MainActor in ... }`, matching the callbacks it replaces.

- Net reduction: 84 production lines in this batch; 793 since baseline (0.56%).
- Production total: 141,648 lines; 27,696 more lines must be removed to reach the target.
- Compared all 19 registrations in order: notification names, object filters, weak captures, and invoked methods match. All source outside those registrations is identical. Swift parsing and diff checks passed.
- Panel geometry, visibility, animation durations, Reduce Motion handling, observer removal, and dismissal code are unchanged. No new helper or runtime task was introduced. Hosted CI covers integration compilation; panel runtime behavior remains unverified.

## Synthesized model encoders

Removed redundant `encode(to:)` methods from `AIConfig`, `OrganizationPlan`, and `ResponseParser.FileEntry`. Their `Codable` conformances and complete CodingKeys enums remain, so Swift synthesizes their standard keyed encoders. Custom decoding, defaults, migrations, and the FileEntry snake-case wire keys are unchanged.

- Net reduction: 68 production lines in this batch; 861 since baseline (0.60%).
- Production total: 141,580 lines; 27,628 more lines must be removed to reach the target.
- Audited all 59 removed keyed writes against stored properties and CodingKeys: every property is represented once with its existing key; optional values use the same omission behavior as synthesis.
- Retained `AIProvider.encode(to:)` and `SavedSteeringPrompt.encode(to:)`; those are outside this keyed-struct cleanup, and the saved prompt CodingKeys includes a decode-only legacy key.
- No local build or tests for this minor deletion, per AGENTS.md. Hosted integration checks are still required; source equivalence alone does not prove persistence compatibility at runtime.

### Hosted CI follow-up

[The metadata/observer batch](https://github.com/sorty-organizer/Sorty/actions/runs/40860414035) compiled tests and built the app, but failed `DuplicateRestorationManagerTests.testRestoreDuplicate` with `trashedFileNotFound`. Neither that test nor its production owner changed in the batch. Attempt 2 passed the hosted app build and test suite without source changes. The first failure was not reproduced; this does not establish its root cause.

## Organizer run ownership

Six tracked operations now share synchronous run-ownership checks and task cleanup. Each `defer` remains in its original caller, so cleanup still occurs after that caller handles errors and cancellation. No task creation, await, reset, timeout, or error-propagation policy moved into the helpers.

Preview regeneration also reuses the existing `getFilesFromCurrentPlan()` traversal instead of duplicating it. Both reads occur on the main actor before any suspension, so the previously captured plan and the current plan are the same snapshot.

- Net reduction: 63 production lines in this batch; 924 since baseline (0.65%).
- Production total: 141,517 lines; 27,565 more lines must be removed to reach the target.
- Expanded the six cancellation checks and six deferred cleanup calls back to their originals and compared all surrounding source before replacing the preview traversal. They matched exactly. Helpers preserve stale-run suppression clearing and ownership-guarded task clearing.
- Retained the existing cancellation and restart tests, including `testCancelRegenerateReturnsToIdleWithoutError` and `testRegenerateWithModelWhileOrganizingRestartsAnalysis`. Hosted CI must run these against the final commit; caller comparison alone is not runtime evidence.
- Rejected a single generic tracked-task wrapper: these entry points intentionally differ in whether they consume cancellation, preserve suppression, stop timers, and record errors. Clearing the task inside an awaited helper would also move cleanup before the caller's catch block.

## Next investigations

These are candidates, not approved deletions or estimated savings:

1. Compare layer pause/resume code in `OnboardingIntroGlow`, `CompletionCelebrationBackdrop`, `CompletionParticles`, and `CompletionHero`. Preserve each animation's lifecycle, timing, and Reduce Motion behavior; consolidate only genuinely identical semantics.
2. Compare cancellation/task cleanup in `FolderOrganizer+Apply`, `FolderOrganizer+PreviewHistory`, `FolderOrganizer+Incremental`, and `FolderOrganizer+Run`. Preserve run-token ownership and cancellation/error transitions. Similar text alone is insufficient evidence for sharing implementation.
3. Review large modules for repeated implementation behind existing interfaces, starting with `LearningsManager`, `ExtensionCommunication`, and `FileSystemManager`. File size alone is not a reason to delete behavior or split files.

For each larger cut, record the removed behavior-free duplication, net size change, affected contracts, and focused validation. Run the applicable Blacksmith checks for substantive batches. Preserve native controls, persistence, undo, file safety, extension packaging, and provider behavior. Any intentional feature removal needs a separate product decision.

## Indexed dead-code review

Removed an uncalled recursive organizer batching implementation, an unused preview progress snapshot and two unused preview helpers, an unused circular progress view and its private rendering helpers, and an unused model selector row. The active batch request and adaptive retry path, progress controls, circular loader, and model picker remain. Repository-wide caller searches confirmed the removed declarations had no outside callers.

- Net reduction: 314 production lines in this batch; 1,238 since baseline (0.87%).
- Production total: 141,203 lines; 27,251 more lines must be removed to reach the target.
- An isolated Swift package rebuild and 44 existing streaming/preview tests passed. Both existing organizer cancellation tests also passed. These checks do not establish full app or Finder runtime behavior.
- Periphery findings were reviewed rather than applied automatically. Retained framework callbacks, hot-reload properties, lifetime owners, and serialization fields. The index covers SPM; Xcode-only entry points require separate caller review. Hosted integration checks remain required.

## Unused manifest and UI helpers

Removed the unused synchronous batch-manifest wrapper, the unused rename-preview overload that accepted an array, and the unused behind-window SwiftUI modifier and private backdrop view. The organizer still builds batch manifests off-main; the rename preview still uses its cached filename lookup; the fullscreen onboarding panel still owns its AppKit backdrop. Updated comments that referenced the removed helpers.

- Net reduction: 59 production lines; 1,297 since baseline (0.91%). Production total: 141,144 lines; 27,192 remain to reach the target.
- Repository-wide searches and the existing index show no callers for these helpers. No local build or tests for this minor deletion, per AGENTS.md. The preceding substantive deletion batch has 46 passing focused tests and hosted CI queued; these results do not prove runtime behavior for this follow-up.

## Onboarding layer clocks

Four retained onboarding animation views now share `OnboardingLayerClock` for pause/resume state and Core Animation timing updates. Each view still owns its clock. Hero and particle views retain their `isAnimating` pause guard; intro and backdrop views retain their broader pause policy. Visibility, Reduce Motion, animation definitions, and teardown stay in their original owners.

- Net reduction: 42 production lines, including the new helper; 1,339 since baseline (0.94%). Production total: 141,102 lines; 27,150 remain to reach the target.
- Expanded and compared the shared operations with all four original methods: guards, timestamp reads, layer writes, and their order match. A normalized source comparison also confirmed all surrounding code matches after replacing call sites and the pause-state property.
- The helper belongs to the existing SPM onboarding target, which the Xcode app consumes through its local package. No local build or tests for this small extraction under AGENTS.md. Hosted compilation is required; source equivalence does not establish animation appearance or frame timing at runtime.

### Hosted validation status

[The indexed deletion batch](https://github.com/sorty-organizer/Sorty/actions/runs/40863098068) passed security checks, compiled tests, and built the app. Its test run failed `DuplicateRestorationManagerTests.testRestoreDoesNotDependOnSurvivingDuplicate` with `trashedFileNotFound`. Both that test file and `DuplicateRestorationManager.swift` are unchanged from the reduction baseline. The test uses real macOS Trash; restore found the returned Trash path missing. The cause remains unproven, and the test is retained. [The layer-clock batch](https://github.com/sorty-organizer/Sorty/actions/runs/40863467037) passed hosted validation, including the app build and test suite. This successful later run does not establish the earlier Trash failure's cause.

## Provider organization request paths

OpenAI-compatible text and image organization now share prompt construction, request configuration, dispatch, and error reporting. Nil images retain string content and text-only error handling; an empty image dictionary retains multimodal content and image fallback handling. The vision-detail network probe still runs only for image calls. Existing URL/auth validation order, image ordering, request limits, structured-output settings, and OpenRouter fallback policies remain.

Codex text and image calls share response execution, parsing, and statistics. Prompt construction stays in each caller, and temporary images remain owned by the image caller's defer until execution and parsing finish. The shared response body matches both original paths exactly.

- Net reduction: 39 production lines; 1,378 since baseline (0.97%). Production total: 141,063 lines; 27,111 remain to reach the target.
- The final isolated rebuild and all 40 existing request-format and persona/provider tests passed. They cover captured text/image payloads, vision detail, OpenCode formats and headers, OpenRouter streaming and retry behavior, and Codex argument generation. Hosted integration validation remains required. These checks do not establish live provider behavior or a real Codex subprocess round trip.

## Quick Action installation sequence

The four Quick Action installers now share directory preparation, metadata and workflow writes, icon application, service refresh, and installation error handling. Each caller retains its workflow name, shell command, metadata, and success message. Exclude still removes its legacy workflow before replacing the current one; Watch still clears legacy service entries after icon installation; Preview retains its separate workflow identifiers. The metadata autoclosure preserves evaluation after directory creation, including Watch's current icon variant lookup.

- Net reduction: 54 production lines; 1,432 since baseline (1.01%). Production total: 141,009 lines; 27,057 remain to reach the target.
- Specialized the shared helper for all four callers and compared it with the original source. Filesystem operations, metadata expressions, shell literals, icon styles, success/error messages, and refresh ordering match. All surrounding source, including plist renderers and icon generation, also matches. Shell literal relocation performs no shell execution.
- The isolated package rebuild and all 24 existing Finder integration status tests passed. Those tests cover diagnostics and registration status, not installation. Actual workflow installation, Finder menu visibility, and runtime execution remain unverified; hosted integration checks are required.

## Uncalled hashing, Finder, and notification entry points

Removed the unused `DuplicateDetector.computeHashes` entry point; duplicate detection still uses its active bounded sample/full-hash pipeline, and directory scanning retains its own hashing option. Removed the unused Finder reveal/new-window methods and their `AutomationManager` wrappers; active selection and refresh remain. Removed unused legacy completion and batch-summary overloads; detailed notification cases and the live error convenience initializer remain.

- Net reduction: 106 production lines; 1,538 since baseline (1.08%). Production total: 140,903 lines; 26,951 remain to reach the target.
- Existing index findings plus repository-wide app, test, and documentation searches identify no callers for the deleted entry points. Finder wrappers only called the deleted Finder methods; the old batch-summary wrapper only called the deleted legacy constructor. No framework callbacks or protocol requirements were removed.
- No local builds or tests for this minor dead-code deletion, per AGENTS.md. Hosted compilation is required to confirm the app and test consumers build. This does not establish compatibility for hypothetical external users of these public Swift declarations; Sorty's repository contains no such consumer.
- Rejected a provider metadata table during review: it saved only 33 lines while making simple property lookups construct a larger value. It was discarded before committing.

## Unused presentation definitions

Removed unused design-system color, spacing, radius, and typography declarations, plus the unused AI insight category icon and string-color properties. Live insight rendering still uses `AnalysisInsightsView.categoryColor` and its category indicator. Retained `headline`, `sizeHeadline`, and `textPrimary`: the first and last are referenced by the design-system guide, and the font-size constant supports the retained method.

- Net reduction: 65 production lines; 1,603 since baseline (1.13%). Production total: 140,838 lines; 26,886 remain to reach the target.
- Reviewed index findings and namespace-qualified caller searches across app source, tests, and documentation; checked for imported aliases and inspected the active insight rendering path. Kept documented APIs and their dependencies. No model fields, enum cases, protocol requirements, UI controls, or live style values changed.
- No local build or tests for this minor unused-code deletion under AGENTS.md. Hosted compilation remains required. Source review does not establish compatibility for consumers outside this app repository.

## AI adapter and parser surface

Removed the unused delete operation from `AIKeychainStore` and its two adapters. AI clients retain read/write credential access; Settings still deletes credentials through its existing `KeychainManager.deleteAsync` adapter. No credentials were read, changed, or deleted by this cleanup. Removed two unused explicit response constructors; custom string/object decoding, CodingKeys, and encoding remain.

- Net reduction: 32 production lines; 1,635 since baseline (1.15%). Production total: 140,806 lines; 26,854 remain to reach the target.
- Repository-wide searches found no calls to the removed adapter operation or parser constructors. Indexed findings agree; the production Settings deletion path remains referenced.
- No local build or tests for this minor unused-code deletion under AGENTS.md. Hosted compilation of the final source remains required. The latest running hosted batch is allowed to finish rather than cancelling it for this small follow-up.

## Shared model-picker settings wiring

Nine picker callers now pass their existing `SettingsViewModel` to the shared overlay instead of repeating reasoning-effort read/write closures and subscription-state lookup. The overlay reads the current configuration when callbacks run and uses each caller's current provider for the subscription flag. Callers retain their original selection actions, including specialized provider-settings and onboarding authentication flows, watched-folder overrides, redo, and analysis restart. The popover, modifier, controls, focus, and animation implementations remain unchanged.

- Net reduction: 49 production lines; 1,684 since baseline (1.18%). Production total: 140,757 lines; 26,805 remain to reach the target.
- For all nine callers, verified the removed closures used the same settings object and the subscription lookup used the same provider supplied to the overlay. Normalized comparisons show all remaining caller source, including selection/auth/reset actions, matches the original.
- An isolated package rebuild and all 64 existing subscription/configuration and organizer-state tests passed. The rebuild also compiled the preceding AI adapter/parser cleanup. These tests do not establish popover runtime behavior; no computer use was performed.
- [Hosted validation for the preceding presentation cleanup](https://github.com/sorty-organizer/Sorty/actions/runs/40865054696) passed security checks, app build, and the test suite. Hosted validation of this shared-wiring commit is still required.

## Shared reference beam stroke

Scan progress, persona generation, and the instruction editor now share the same rounded reference-beam drawing. Each caller retains its timeline schedule, phase calculation, visibility and activation gates, Reduce Motion/Transparency handling, opacity, and animation. Scan/persona strokes remain one point wide; the instruction editor remains 1.2 points. The new view contains no state or timeline.

- Net reduction: 38 production lines including the shared view; 1,722 since baseline (1.21%). Production total: 140,719 lines; 26,767 remain to reach the target.
- Compared the shared drawing with all three original expressions after substituting each stroke width: gradient stops, RGBA values, locations, corner style, center, rotation, and stroke expressions match. Normalized source comparisons also confirm unchanged surrounding caller code.
- The shared view belongs to the existing SPM UI target consumed by the local Xcode package. No local build, tests, or computer use for this small extraction under AGENTS.md. Hosted compilation of the final source and visual runtime acceptance remain outstanding.

## Streaming filename resolution

Organizer progress messages and extracted AI insights now use one scanned-filename resolver in `AIInsightExtractor`. It remains synchronous and nonisolated: callers pass the filename lookup and current directory rather than reading actor or organizer state inside the helper. Unique matches resolve directly; duplicate basenames resolve only when exactly one lies beneath the current directory; unresolved ambiguity still returns nil.

- Net reduction: 15 production lines; 1,737 since baseline (1.22%). Production total: 140,704 lines; 26,752 remain to reach the target.
- Compared both original resolver bodies after whitespace normalization; they match exactly. The shared body and call arguments remain the same. Kept filename normalization and validation separate because the two streaming paths have different accepted lengths and character policies.
- No local build or tests for this small extraction under AGENTS.md. The retained `AIInsightExtractorTests.testDuplicateFilenameDoesNotPickArbitraryThumbnail` protects the collision behavior at the insight interface; it has not been rerun for this commit. Hosted compilation and tests of the final source remain required.

## Provider plan parsing and partial recovery

Anthropic streaming, OpenAI streaming, and Codex responses now share full-plan parsing, partial-result recovery, and conversion of the original parser error into `jsonDecodingError`. OpenRouter still retries without streaming only after both parsing paths fail. Generation statistics and completion/failure notifications remain in each provider's original caller.

- Net reduction: 13 production lines; 1,750 since baseline (1.23%). Production total: 140,691 lines; 26,739 remain to reach the target.
- The shared parser body matches the original Codex helper after parameter-name normalization. Reviewed Anthropic's equivalent branch and OpenAI's separate OpenRouter retry branch; error context is wrapped once, and completion is still signaled only after a plan exists.
- Rejected a general provider streaming-loop merge: protocol-specific completion events, truncation policy, retry conditions, timing statistics, and delegate notification ownership differ. Similar loop structure does not establish equivalent behavior.
- No local build or tests for this small extraction under AGENTS.md. Hosted compilation and tests of this final source remain required. [Hosted validation for the shared reference stroke](https://github.com/sorty-organizer/Sorty/actions/runs/40870528137) passed.

## Onboarding screen-panel lifetime

The edge-glow and backdrop coordinators share host-window, panel, observer, and pending-dismissal ownership through `OnboardingScreenPanelLifecycle`. Its final methods preserve observer removal, host-close handling, immediate hiding, and the existing fade-out/disposal sequence. Each coordinator retains its notification registrations, panel construction, geometry, ordering, visibility guards, and fade-in policy. Pending dismissal still retains the coordinator and checks panel identity before closing it.

The backdrop presenter moved from `SortyOnboardingUI` into `SortyUI/Windows`, beside the edge-glow presenter. Swift rejects cross-module inheritance of a non-open class, so co-locating these window primitives keeps the base package-only. An explicit package initializer preserves the backdrop's visibility and opacity arguments. The onboarding caller is unchanged. Removed unused imports from both presenters.

- Net reduction: 43 production lines, counting both the moved presenter and new base; 1,793 since baseline (1.26%). Production total: 140,648 lines; 26,696 remain to reach the target. Moving the file itself contributes no reduction.
- All six original lifecycle methods match the shared methods after panel-name normalization. Source comparisons confirm unchanged remaining presentation code, allowing only the new package visibility, explicit initializer, and unused-import removal.
- The initial build caught the cross-module inheritance restriction. After co-locating the presenters, the final `SortyOnboardingUI` target build passed, including `SortyUI`. This is compilation evidence, not runtime proof of panel ordering, fade timing, close/reopen behavior, or launch performance. No computer use was performed; hosted integration checks remain required.

## Bookmark restoration snapshots and processing

Storage locations and watched folders now share internal restoration snapshots, results, and a background resolver. The two purposes remain explicit: storage renews stale bookmarks before attempting access and canonicalizes returned paths; sandboxed watched folders acquire access before renewal and retain stale status; unsandboxed watched folders renew opportunistically without acquiring a scope. Storage's bookmarkless existence check is retained. Watched-folder snapshots still exclude bookmarkless folders before resolution.

Managers retain their original detached-task scheduling, cancellation, generation checks, persistence, and security-scope release paths. Shared result fields preserve the prior values; watched results now represent the original bookmark as optional internally, but their input construction still requires a bookmark. No persisted schema or public manager interface changed.

- Net reduction: 103 production lines including the new resolver; 1,896 since baseline (1.33%). Production total: 140,545 lines; 26,593 remain to reach the target.
- Extracted both original resolver implementations into an isolated native Foundation comparison harness. All 16 old/new scenarios matched field-for-field across valid, invalid, bookmarkless, missing, and moved/stale bookmarks with both sandbox-policy flag values. Foundation confirmed the moved bookmark was stale; six scopes acquired by the new resolver were balanced, as were the baseline scopes. Temporary fixtures were removed. Policy-flag variation is not proof of signed sandbox entitlement behavior.
- The isolated package rebuild and all 30 existing storage-reliability/startup-hydration tests passed. Source comparisons confirmed the remaining manager code is unchanged, including generation guards and scope cleanup. Hosted integration validation remains required.

## Reference-directory restoration branches

Reference-directory restoration now shares its directory existence check, stale-bookmark renewal, and success result across sandboxed and unsandboxed paths. Security access is still attempted only when sandboxed and before either operation. A denied access attempt returns the same inaccessible result. Unsandboxed results still retain the resolved URL without holding a scope. Kept this resolver separate from storage/watched-folder restoration because its directory-accessibility and URL-retention contracts differ.

- Net reduction: 19 production lines; 1,915 since baseline (1.34%). Production total: 140,526 lines; 26,574 remain to reach the target.
- An isolated native Foundation comparison matched all fields in 14 old/new scenarios: bookmarkless directories/files/missing paths, invalid data, valid directory/file bookmarks, and confirmed stale bookmarks under both sandbox-policy flag values. Acquired baseline and new scopes were balanced; the new implementation acquired three. Temporary fixtures were removed. These flag variations do not prove signed sandbox entitlement behavior.
- The final `SortyLearnings` target build passed. No profile, Keychain, or app settings were modified by the comparison. [Hosted validation of the preceding storage/watched-folder restoration batch](https://github.com/sorty-organizer/Sorty/actions/runs/40873242941) passed. Hosted validation of this follow-up remains required.

## Capability predicates

Replaced five default-based boolean switches with direct predicates: provider deep-scan support, system-image use, color-logo use, subscription-auth support, and Codex subscription usability. Each predicate retains the same selected cases and the same default for every other case. Kept associated-value pattern switches and exhaustive capability decisions unchanged. No provider metadata or authentication probing changed.

- Net reduction: 23 production lines; 1,938 since baseline (1.36%). Production total: 140,503 lines; 26,551 remain to reach the target.
- Source comparison checked each selected case set and whether it mapped to true or false, including the complement/default behavior. Both affected enums already support equality; no new conformance or helper was introduced.
- No local build or tests for this minor expression simplification under AGENTS.md. Hosted compilation of the final source remains required. This small follow-up uses skip-ci so the preceding hosted run can finish.

## Unused service bridges and wrappers

Removed the unused organizer HUD helper, its callback hook, and Core's corresponding injection. Live HUD calls still use `NotificationManager` directly. Removed the unused private Finder reveal helper, public session-invalidation wrapper, login-status refresh wrapper, custom-persona name lookup, and `ExclusionMatcher.filterFiles` convenience. The active `ExclusionRulesManager.filterFiles` implementation remains, including usage tracking. Removed the now-unused SwiftUI imports from the organizer services and main organizer files.

- Net reduction: 68 production lines; 2,006 since baseline (1.41%). Production total: 140,435 lines; 26,483 remain to reach the target.
- Reviewed indexed findings against current app, test, and documentation references. The HUD hook was only assigned by its adapter and called by the removed helper. The Finder call used during apply still targets `OrganizerAutomation`; session changes still call `invalidateInternal`; active login observation and synchronization remain. No framework callbacks were removed.
- Retained deferred-store hydration and generation safeguards: the custom-persona, naming, and steering stores have different merge/cleanup behavior, so introducing a common loading controller would add policy without a clear reduction.
- No local build or tests for this minor unused-code deletion under AGENTS.md. Hosted compilation of the final source remains required. [Hosted validation of the preceding reference-directory branch simplification](https://github.com/sorty-organizer/Sorty/actions/runs/40873938903) passed.

## Unused constructors and forwarding helpers

Removed unused explicit constructors for `LearningToolCall`, `PlanQualityAssessment`, and `PlanQualityIssue`. Stored fields, Codable conformances, legacy quality-kind cases, and computed interpretation remain. Active response/history decoding is unchanged; the deleted score-clamping constructor had no app or test caller. Removed an unused base64-cache clear method, Core's unused organize-URL helper, and two private app relocation forwarders. Active relocation calls already use `AppRelocationService` directly; Finder Sync retains its own URL builder.

- Net reduction: 49 production lines; 2,055 since baseline (1.44%). Production total: 140,386 lines; 26,434 remain to reach the target.
- Current app/test/documentation searches confirm no callers for the removed constructors or helpers. Reviewed model references, including response decoding and tool-name constants. No serialized field, decoder, encoder, enum case, or framework callback was removed.
- Retained Sparkle's update methods despite old index findings: `TrafficLightUpdateButton` has live calls to `installAvailableUpdate` and `showUpdateInFocus`; the native driver also overrides the focus callback. Index findings are candidates, not deletion authority.
- No local build or tests for this minor unused-code cleanup under AGENTS.md. Hosted compilation of the final source remains required; this follow-up allows the preceding run to finish with skip-ci.

## Hosted validation checkpoint at 01d8d517

[Current-head validation](https://github.com/sorty-organizer/Sorty/actions/runs/40876506678) passed for `01d8d51744b42d7c3f9f3543142fb3857c46f80d`: security checks, test compilation, app build, and the SPM test run all succeeded. The manual workflow also passed its pre-release script with `--skip-build --skip-tests --skip-sparkle`; that step is not independent Sparkle or release acceptance. This checkpoint covers all source changes through the unused constructor/forwarder cleanup.

Production reduction remains 2,055 lines (1.44%); the 20% target is incomplete. A review of 336 larger computed view bodies identified similar empty-state and provider-row templates, but no consolidation was applied: their interactive content and selected/disabled/help treatments differ. Runtime comparison of the accumulated model-picker, onboarding-panel, and border changes remains outstanding. The user chose code-only verification, so no computer use was performed and visual/runtime acceptance is not claimed. Work stopped at the user's request with the 20% target incomplete; further source reduction requires a resumed task.

## FS, UI window/panel/stat, prompt popover, and dead-code consolidation

Consolidated repeated implementation across `SortyFS`, `SortyCore`, `SortyLearnings`, `SortyUI`, `SortyPreviewUI`, `SortyWatchedFoldersUI`, and `SortyLib`:

- `FileSystemManager` & `DirectoryScanner`: shared `crossVolumeByIdentifier`, `restoreMovedFile`, `restoreTagOperation`, and `beginScanSession(validating:fileManager:)`.
- `FolderWatcher`: shared `forEachEligibleFile(at:exclusionMatcher:body:)` across `enumerateFiles` and `enumerateRecoveryFiles`.
- `AppState+Windows`: extracted `presentAuxiliaryWindow(...)` across all five auxiliary window presenters while retaining per-window reuse, sizing, movability, and haptic policies.
- `OnboardingScreenPanelLifecycle`, `OnboardingEdgeGlowPresenter`, `OnboardingBackdropBlur`: shared `makeOverlayPanel`, `attachHostWindow`, and `OnboardingScreenTrackingView`.
- `OrganizationResultView` & `PreviewStatsView`: extracted data-driven `NerdStatGridItem`/`NerdStatGrid` while retaining view-specific titles, units, colors, and fields.
- `PersonaPickerView`: extracted `PersonaTileLabel` shared by `CustomPersonaButton` and `PersonaButton`.
- `DirectoryHeader`, `CompactStorageLocationRow`, `StorageLocationsView`: extracted `RevealPathButton`.
- `SavedPromptsSheet`, `ReadyToOrganizeView+Instructions`, `WatchedFolderConfigView`: extracted `SavePromptPopover` and `ImproveInstructionsTool.runWithFallbackClient`.
- `SortyUninstaller`: parameterized `emptyReport(blockingFailure:)`.
- Removed verified uncalled declarations: `HapticSequenceManager` (`SortyCoreConstants`), `ExpiringFilesManager.markToExpire`, and `LearningsManager.enabledModelDirectoryPaths`.

- Net reduction: 621 production lines across these two batches (`140,216 -> 139,595`); 2,846 since baseline (2.00%). Production total: 139,595 lines; 25,643 remain to reach the 20% target.
- Local `swift build --disable-index-store --disable-sandbox` succeeded; hosted Blacksmith Swift CI validation triggered on push.

## Table-driven provider/rule/error specs and shared catalog/notification/beam helpers

Replaced scattered parallel switches and duplicated pipelines with single-source-of-truth specs and shared helpers across `SortyModels`, `SortyCore`, `SortyFileSystem`, `SortyUI`, `SortyDuplicatesUI`, `SortyOnboardingUI`, `SortySettingsUI`, and `SortyLib`:

- `AIConfig`: collapsed 13 separate `AIProvider` switches into a single `Spec` table; paired `displayName` + help/prompt copy on `OrganizationMode`, `ReasoningEffort`, `VisionBatchStrategy`, `RenameSeparatorPreference`, `RenameCaseStyle`, `RenameDatePolicy`, and `NamingStyle`; simplified `AIConfig.default` to rely on `init` defaults.
- `ModelCatalog`: extracted shared `fetchModelData` and `fetchFallbackCatalog` helpers and replaced duplicate `anthropicFallbackModels`, `geminiFallbackModels`, and `appleFoundationModels` lists with `fallbackModels(for:)`.
- `ExclusionRule`: paired `FileTypeCategory` extensions + icon and `ExclusionRule` AI tool name/icon/displayName into single switches.
- `NotificationManager`: unified the two `show(_:)` overloads behind `showNotification(_:actionHandler:)`.
- `ReliabilityManager`: collapsed repetitive `classify(_:)` switch returns into concise `(category, cause)` switch expressions.
- `ReferenceBeamStroke` / `ScanProgressView` / `AnalysisProgressView`: extracted shared `BeamProgressSurface`.
- `UserFacingError` / onboarding / settings connection tests: extracted `DecodingError.diagnosticSummary`.

- Net reduction: 489 production lines across two commits (`139,595 -> 139,106`); 3,335 since baseline (2.34%). Production total: 139,106 lines; 25,154 remain to reach the 20% target.
- Commit `f27aeb91` passed Blacksmith Swift CI ([run 50447844953](https://github.com/sorty-organizer/Sorty/actions/runs/50447844953)); follow-up commit validated on Blacksmith on push.
