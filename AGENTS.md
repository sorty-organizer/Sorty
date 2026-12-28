# Sorty

- Native SwiftUI macOS 15+ folder organizer, Swift 6, SPM plus `Sorty.xcodeproj`.
- Fast loop: `make dev` builds debug without tests; `make now` builds debug and launches; `make harness[-settings|-organize]` launches targeted harnesses.
- For minor changes, do not run local verification such as `make now` or `make dev`.
- Local `make ci`, `make test`, and `make test-full` must not be used to skip Blacksmith checks for commit, push, PR, or release confidence.
- Before publishing a release, review Sparkle download sizes and reduce avoidable bundle changes as described in the [release guide](CONTRIBUTING.md#release-process).
- Tests are valuable when they are focused. Avoid endless smoke tests, low-signal coverage, and regression tests whose only purpose is preserving behavior that has been deliberately deleted.
- Always prefer frequent small commits and pushes on `main` over large local-only batches. After each coherent change or fix or thread, commit with a clear message.
- Use `[skip ci]` generously unless otherwise specified
- If more work remains after a push, keep going in follow-up commits on the same branch instead of waiting for a perfect final batch.
- Propose bold ideas when they can meaningfully improve the product or workflow; do not limit recommendations to conservative changes.
- Be careful with destructive actions that the user did not explicitly request, and confirm the intended scope before taking them.
- No repo `swiftlint`/`swiftformat` command exists; do not invent one—use compiler warnings, focused diagnostic tests.
- Xcode: open `Sorty.xcodeproj`, run `Sorty`; build `SortyFinderSync` separately when changing Finder integration or target membership.
- Targets and layering (`Sources/`):
  - Leaf targets: `SortyFileSystem` (file/path primitives), `SortyModels` (data models/history/undo; depends only on `SortyFileSystem`; unified logging + injected analytics hooks), `SortyAI` (AI clients/prompts; depends on `SortyFileSystem` + `SortyModels`; injected keychain/vision/file-prep hooks), `SortyLearnings` (preference learning; depends on those three; injected keychain/telemetry/session-locking adapters), `SortyFS` (file system services; depends on `SortyFileSystem` + `SortyModels`; injected telemetry adapter), `SortyOrganizer` (organization workflow; depends on those leaf targets; Core injects logging/analytics/notifications/Finder services).
  - App/UI targets: `SortyCore` (shared product logic), `SortyUI` (shared UI components/AppState/auxiliary windows), independent feature UI modules (`SortyPreviewUI`, `SortyHistoryUI`, `SortyRulesUI`, `SortyDuplicatesUI`, `SortyWatchedFoldersUI` [also depends on `SortyHistoryUI`], `SortySettingsUI`, `SortyOnboardingUI`), `SortyLib` (app shell views, resources, re-exports every UI module), `SortyApp` (entry/window glue only), `SortyFinderSync` (extension), `SortyWidgets` (widgets).
  - Keep feature UI modules independent so editing one view only re-emits that module's interface; push code shared by two features into `SortyUI`, use `package` access (plus explicit `package init`s) across modules, and keep Xcode target membership in sync for new app/extension/widget files.
- Architecture is MVVM plus services: `View -> Manager/ViewModel -> FolderOrganizer -> AIClientProtocol -> OrganizationPlan -> preview/apply`.
- Important APIs: `FolderOrganizer`, `AIClientProtocol`/`AIClientFactory`, `PromptBuilder`, `ModelCatalog`, `DeeplinkHandler`, `ExtensionCommunication`, `LearningsManager`, `SecurityManager`.
- `FolderOrganizer` owns state transitions: `idle -> scanning -> organizing -> ready -> applying -> completed`; preserve cancellation/error transitions.
- Persistence is file/defaults based, not database-backed: `UserDefaults`/`@AppStorage`, security-scoped bookmarks, app-group IPC `group.com.sorty.app`, Keychain/security services, and app data files.
- Managers should be `@MainActor ObservableObject`s created as `@StateObject` in `SortyApp` and injected via `.environmentObject`.
- AI providers must implement `AIClientProtocol`, register in `AIClientFactory`, and keep provider auth/network details inside the client layer.
- Imports: one per line, Apple frameworks first (`Foundation`, `AppKit`, `SwiftUI`, `Combine`), local/test imports last; remove unused imports.
- Naming/style: `UpperCamelCase` types, `lowerCamelCase` members/tests/enum cases, predicate-style booleans, typed `LocalizedError` enums with clear user-facing descriptions.
- Prefer Swift 6 concurrency (`async/await`, `Task { @MainActor in ... }`) and mutate UI state only on the main actor.
- Tests use XCTest in `Tests/SortyTests`; prefer `MockAIClient`, temp dirs in `setUp()`, cleanup in `tearDown()`, and keep `accessibilityIdentifier`s on interactive UI.
- UI polish is required: subtle hover feedback, compact spacing, short `.spring()`/`.easeInOut` transitions, and `HapticFeedbackManager.shared` (`selection`, `light`/`tap`, `success`, `error`), as well as UI consistency with the rest of the app.
- Keep launch-path initializers free of store decoding, bookmark resolution, credential/process probes, and service startup. Before changing app/window initialization or persisted-state loading, read [Startup performance](docs/agent-guides/startup-performance.md). Preserve hydration gates and reset safety; measure first visible frame and usable controls separately before claiming a launch-time improvement.
- Comments should describe how code is used, especially for functions, and should move with the code they explain. Do not annotate every line of behavior.
- Users run Sorty all day and notice dropped frames, misleading spinners, and stale labels. Avoid animations that repaint continuously without a clear purpose, since they can keep the GPU busy on high-refresh displays. Use motion deliberately for feedback and state changes, and make sure loading and displayed state stay accurate.
- If a rule here fights the task in front of you, say so loudly and get a human sign-off before breaking it.
- Liquid-glass UI must use `systemLiquidGlassBackground(...)` and `.systemLiquidGlassPopover(cornerRadius: 12)` only; never fake it with materials, blur, gradients, or clear-popover hacks.
- Feature flags: `defaults write com.sorty.app <key> -bool true`; detailed guides live in `docs/agent-guides/`.

## Motion preferences

- Use the website’s **Download for Mac** button as the reference for polish (`website/components/mac-download.tsx` and `.download-content` in `website/app/globals.css`). In one 300 ms transition, the Apple mark narrows and blurs away, the label glides across in sharp focus, and the arrow comes into focus. Keep the button’s size fixed and let the motion reverse smoothly when the pointer leaves.
- Choreograph entrances in reading order. A short spring can open a panel, followed by a small icon pop and closely staggered text or rows. Keep exits quicker. For expanding help, ease the height and gently bring the new content into focus. Keep existing text and artwork crisp.
- Give icons motion that fits their meaning. Good examples include the hand-drawn install arrow, the Done checkmark, the OpenMacApps wink, the AlternativeTo arrow swap, and the Donate heart growing. Preserve these touches when simplifying surrounding UI.
- Keep routine controls quiet. Let a disclosure icon grow on hover without shrinking on press. Animate a feature’s illustration while its title stays still. Avoid blanket icon tilts, bouncing buttons, and movement on every file or navigation link. Reserve coordinated effects like neighboring icons fanning out for deliberate comparisons.
- Apply these preferences across pages and adapt them to native controls. Respect Reduce Motion, preserve clear feedback without animation, and keep keyboard focus and hit targets stable. For broad motion changes, offer a replayable, side-by-side review so the user can choose individual effects.

## Agent skill routing

- Project-specific skills live in `.agents/skills/` (`sorty`, `sorty-release`, `test-audit`); shared Swift, writing, and Ponytail skills live globally in `~/.agents/skills/`.
- See [agent skill routing](docs/agent-guides/skill-routing.md) for invocation and UI refinement rules.
