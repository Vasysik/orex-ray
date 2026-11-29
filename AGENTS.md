# OrexRay: Instructions for Development Agents

This file is the repository-level contract for AI coding agents. It applies to
all work in this repository. Read it before changing code. For task-specific
requirements, follow the user's current request; if a proposed change would
violate an invariant below, explain the conflict instead of silently proceeding.

**Communication:** explain plans, blockers, results, and test evidence in
Russian. Preserve the established language of source code, identifiers, tests,
Git history, and user-facing translation keys.

## 1. What OrexRay Is

OrexRay is a Flutter/Dart Xray client targeting **Android and Windows**.

It is not just a VPN toggle. The product includes:

- Android VPN (`VpnService`/TUN) and local SOCKS5/HTTP proxy modes.
- Windows system proxy, TUN, and local proxy modes.
- Xray profiles, imports/exports, subscriptions, balancers, and GeoData.
- Android per-app split routing.
- Connection lifecycle, route checks, watchdogs, diagnostics, and updates.
- Configurable light/dark themes, mascot images, glass effects, and localization.

**Primary principle:** preserve existing functional behavior and user data.
A narrow, provable fix is better than an impressive-looking rewrite.

## 2. Repository Map

Inspect actual files before assuming a responsibility has not moved.

| Area | Location | Responsibility |
| --- | --- | --- |
| Flutter application and bootstrap | `lib/main.dart`, `lib/app/` | Startup, dependency wiring, app lifecycle |
| VPN state and models | `lib/core/tunnel/` | Tunnel contracts, models, state management |
| Profiles and subscriptions | `lib/core/profiles/` | Parsing, storage, selection, subscriptions |
| Xray configuration | `lib/core/xray/` | Outbound/inbound configuration and routing |
| Connection settings | `lib/core/settings/` | User-selected modes and networking options |
| Android integration | `lib/platform/android/`, `android/` | VPN service, platform channels, Kotlin |
| Windows integration | `lib/platform/windows/`, `windows/` | Processes, routes, proxy, watchdog, native runner |
| User-facing screens | `lib/features/` | Feature UI |
| Themes and appearance | `lib/shared/theme/` | Palette, built-ins, glass, theme controller |
| Localization | `lib/shared/l10n/` | English source keys and language catalogs |
| Shared widgets | `lib/shared/widgets/` | Reusable UI components |
| Tests | `test/` | Dart/Flutter unit and widget tests |
| Build and debug scripts | `tool/` | PowerShell packaging, Android logs, support scripts |
| CI | `.github/workflows/ci.yml` | Analyzer, tests, platform builds |
| Product and release docs | `README.md`, `docs/` | Supported behavior and release procedure |

Read the relevant README and docs, especially
`docs/localization.md`, `docs/android-debugging.md`, and
`docs/release-builds.md`, before altering those workflows.

## 3. Rules of Engagement

### Before writing

1. Run `git status --short --branch` and identify the current HEAD.
2. Confirm the request's intended user-visible behavior and scope.
3. Locate the implementation, all important call sites, and relevant tests.
4. Look for existing utilities and conventions before adding new ones.
5. Identify compatibility risks and failure paths.
6. For regressions, establish the **known-good behavior** with a previous
   version, commit, test, or user-provided reproduction.

Never infer successful behavior from a passing build alone.

### While writing

- Make the smallest maintainable changes that solve the root problem.
- Avoid unrelated refactors, renaming, formatting, dependency upgrades, or
  changes to product copy.
- Respect asynchronous operations and lifetimes; check state after `await`.
- Do not hide errors with empty `catch`, arbitrary retries, or sleeps.
- Preserve stable public interfaces and serialized data by default.
- Do not replace an established architecture with a new framework or package
  unless the user explicitly requests it and trade-offs are established.
- Use targeted reads and edits. Do not dump huge generated files into context.

### Before finishing

- Review **every changed file**, `git diff --check`, and `git status`.
- Run relevant tests and the analyzer; run platform builds when applicable.
- Compare observed behavior against the original reproduction and invariants.
- Clearly distinguish verified results, unverified assumptions, and open risks.
- Report changed files, behavior, test commands, results, and unresolved issues.

## 4. Git Safety and Scope

**No automatic commits or remote operations.**

- Do not `git commit`, `git push`, create releases, open PRs, force-push, rebase,
  reset, delete branches, or rewrite history without explicit user permission.
- Do not use `git reset --hard`, `git clean`, destructive checkout, or delete
  untracked files without explicit informed permission.
- Do not change branches or Git worktrees unless directed by the user.
- Never include unrelated user changes, credentials, local device dumps, or
  screenshots in a commit.
- Stage only files belonging to the task, and only when committing is
  authorized.
- Preserve original line endings for unrelated files. Format only files that
  were intentionally changed.
- For a requested rollback, first identify the exact base and tip, preserve a
  recoverable reference, and explain its impact on local and remote history.

A coding task can finish with uncommitted, tested changes. That is preferable
to an unauthorized commit.

## 5. Non-negotiable Product Invariants

### User data and upgrades

Do not silently destroy, reset, or overwrite:

- Saved profiles, subscriptions, group and balancer memberships.
- Selected route, selected VPN mode, and connection preferences.
- Credentials and subscription metadata.
- User-created themes, colors, images, theme selection, and UI settings.
- Language choice and user-configured update/background behavior.

Treat on-disk representations and `SharedPreferences` keys as compatibility
contracts. Before changing their schema, inspect old readers/writers, provide
a migration, and test data from the previous released version. Invalid
individual entries should not erase otherwise valid saved data.

Never reset real device data or clear application storage to make tests pass.

### VPN and connection lifecycle

The following operations must remain safe and deterministic:

- Start, stop, cancel, and rapid repeated taps.
- Switch selected profile while connected.
- Reject VPN permission or close its dialog.
- Lose the network, change the active interface, and reconnect.
- Crash/terminate Xray, fail config validation, exhaust a timeout.
- Enter the background, reopen, and stop/exit the application.

Give each asynchronous connection attempt a coherent lifetime. Ignore stale
completion events; release only resources owned by the affected attempt.
Restore Windows system-proxy settings when appropriate, without overwriting
a third-party change. Stop Android foreground services when the tunnel stops.
Avoid restart loops and orphaned Xray processes.

Do not alter security-sensitive routing, TLS/REALITY, DNS, IPv6, profile
validation, firewall exposure, or proxy listening addresses as a side effect
of UI work.

### What counts as a working VPN

**A visible “Connected” state, Xray PID, `tun0`, nonzero counters, or
successful ICMP ping is not proof that user traffic traverses the intended
proxy.**

Distinguish the following evidence:

1. Xray/service process started.
2. TUN/proxy interfaces and routes exist.
3. A test request completes.
4. The request is demonstrably routed through the **selected outbound**.
5. Stop/failure restores the expected network state.

For a SOCKS5 outbound, verify a TCP request and proxy-side or equivalent
authoritative Xray evidence. ICMP does not itself demonstrate SOCKS5 CONNECT.
Check DNS and IPv4/IPv6 behavior separately. Never claim evidence level 4
based only on evidence level 2 or 3.

Use only user-authorized test endpoints, low-volume traffic, and non-sensitive
test data. Do not expose private profiles or credentials in logs or reports.

## 6. Flutter UI and Theme Contracts

### Visual preservation

- Existing appearance is a functional specification, not disposable styling.
- Do not rename, expand, shorten, or rephrase established interface labels
  unless the task explicitly calls for copy changes.
- Preserve small-screen layouts, accessibility, meaningful focus states,
  responsive behavior, and touch targets.
- Do not introduce new color roles or screen-specific styling when an
  existing theme role can express the same meaning.

### Color sources

Use `OrexPalette.of(context)` or `Theme.of(context).colorScheme` for
theme-dependent colors. Check all resolved Material 3 states:

- selected/unselected
- enabled/disabled
- pressed/hovered/focused
- foreground/background/border/checkmark/avatar

A nominal `onAccent` color is **not** necessarily readable against a
transparent or blended accent container. Evaluate effective colors and
contrast, including in light themes. Tests must reject unreadable combinations,
not merely assert that a color equals the implementation's chosen constant.

Preserve intentional non-theme colors: imagery, color picker previews, and
documented status semantics. Do not mass-replace `Colors.*` blindly.

### Themes and mascots

The supported theme JSON format and user-exported files are compatibility
surfaces. Built-in themes come from assets; editable user copies must remain
independent.

- No hardcoded migrations for individual preset names.
- No overwriting customized themes during updates.
- Handle missing, empty, corrupt, and outdated cached mascot paths distinctly.
- Avoid repeated decoding and writing of large embedded images.
- A background refresh must not race with select, edit, copy, delete, save,
  or `dispose`; synchronize writes and check state after awaits.
- Failed migrations must preserve previous usable settings.
- Test both first migration and repeated/steady-state launches.

If adding preset revision checking, verify both directions: real content
changes invalidate the cache, and harmless checkout LF/CRLF conversion does
not. A matching content-hash file alone is not evidence that the revision
was incremented; verify that relationship when required.

## 7. Localization Is a User-visible API

English literals in source code are translation keys. Catalogs live in
`lib/shared/l10n/`; missing entries intentionally fall back to English.

**Never bulk-translate, paraphrase, or “improve” existing labels on your own.**
Prefer the vocabulary and UI wording already present in the previous
working release, including short labels used by Android users. Technical
correctness is insufficient if the product's established wording regresses.

For any locale change:

1. Compare the key-to-value mapping, **not just a formatted textual diff**.
2. Report every added, deleted, and value-changed key.
3. Preserve exact English source keys and argument placeholders.
4. Check `{}` count and ordering; preserve embedded newlines and escaping.
5. Check plural categories, Russian/Polish forms, Arabic forms, and RTL with
   mixed URLs, numbers, hostnames, and ports.
6. Check small screens and enlarged text when labels change.
7. Do not introduce untranslated text in a supported primary workflow.
8. Keep unrelated locale files untouched.
9. Run `test/orex_l10n_test.dart` and relevant UI tests.

Do not call a catalog “complete” merely because many entries were added.
Report exact coverage, missing keys, and fallback behavior.

For a localization regression, reconstruct and restore the original
user-facing phrase unless the user explicitly approves a change.

## 8. Android Rules

- Always specify `adb -s <authorized-serial>` when multiple devices exist.
- Never guess which attached device belongs to the task.
- A connected device is not automatically authorized for installs,
  `adb push`, `pm clear`, uninstall, reboot, or global settings changes.
- Use a user-authorized test device and package. Debug and release package
  IDs can differ (`ru.orex.ray.debug` versus `ru.orex.ray`).
- Protect user settings, installed builds, logins, and existing VPN profiles.
- Avoid changing VPN permission, always-on, battery optimization, or
  network/system settings without a task-specific need and authorization.

### Screenshots on Windows

Windows PowerShell 5.1 may corrupt binary stdout when redirected with `>`.
Do not use `adb exec-out screencap -p > screenshot.png` there.

Instead:

```powershell
adb -s <authorized-serial> shell screencap -p /sdcard/orexray-debug.png
adb -s <authorized-serial> pull /sdcard/orexray-debug.png .\orexray-debug.png
```

Check the PNG signature and decodeability before using an image. If the
active model or local inference server fails when given image attachments,
keep testing with text-based logs and commands; **do not repeatedly attach
problematic images to the same session**.

Logs and screenshots can contain private data. Redact before sharing.

## 9. Windows Rules

Preserve all connection modes, single-instance behavior, tray lifecycle,
Xray process supervision, and system-proxy restoration.

- Do not assume a TUN route is correct only because the adapter exists.
- Diagnose the actual route and selected physical outbound.
- Keep Windows process cleanup narrowly scoped to the managed executable.
- Avoid deleting other applications' processes or proxy settings.
- Check cancellation, network changes, elevation, and exit/error paths.
- A compiled `.exe` is not a runtime or installer verification.

## 10. Security, Privacy, and Dependencies

Treat everything returned from network endpoints or imported profile files
as untrusted input. Retain size, protocol, URL, path, and format validation.
Prevent diagnostic logs from exposing UUIDs, tokens, subscription URLs,
passwords, private keys, headers, or raw security-sensitive configuration.

- No secrets in source, tests, logs, screenshots, Git, or final responses.
- Never disable certificate validation or weaken security as a workaround.
- Do not alter cryptographic or VPN behavior without explicit scope.
- Avoid new dependencies unless unavoidable; explain why and validate the
  pinned Flutter/Dart/platform versions.
- Do not download or execute untrusted binaries/scripts as a shortcut.
- Do not change release signing or Android package IDs incidentally.

Review relevant content in `THIRD_PARTY_NOTICES.md` and release documentation
when changing bundled components or licenses.

## 11. Required Validation

Start with focused tests, then run the broader quality gate for nontrivial
changes.

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
git diff --check
```

For modified Dart files, format **only the touched files**:

```sh
dart format path/to/changed_file.dart
```

Use the project's existing build scripts and documentation for distribution
artifacts rather than inventing parallel release procedures:

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_debug.ps1 -Platform android
powershell -ExecutionPolicy Bypass -File tool\build_debug.ps1 -Platform windows
```

Builds are not necessary for a one-line documentation edit, but changes in
native integration, packaging, dependencies, update logic, or platform UI
generally require platform-specific build verification.

When applicable, validate:

| Change | Additional required evidence |
| --- | --- |
| Saved state or migrations | Prior-release fixture; repeated load/save |
| Theme or color | Widget tests with dark, light, and custom palettes |
| Localized copy | Exact key-value diff; plural, placeholder, RTL tests |
| Import/export | Round-trip, malformed input, unsupported formats |
| VPN lifecycle | Start/stop/cancel/reconnect/failure, platform logs |
| Proxy/TUN route | Actual application traffic through selected outbound |
| Android native or Kotlin | Android build; authorized device test |
| Windows native or C++ | Windows build; process/route/proxy restoration |
| CI, packaging, scripts | Exercise the exact new command in its target OS |
| Version/installer | Upgrade from the previous public release |

Report exact executed commands, pass/fail counts, platform/device, and any
environmental limitations. Do not infer that a test passed because it exists.

## 12. Definition of Done

A task is done only when all of the following hold:

- The requested behavior works as verified, not merely assumed.
- Existing user-facing behavior outside scope remains unchanged.
- Compatibility and persisted data have been protected.
- Relevant regression tests cover both success and failure cases.
- Necessary automated checks were actually executed and passed.
- The final diff contains no accidental edits, secret data, or noise.
- Unverified cases and remaining risks are explicitly identified.

If blocked, stop the blocked operation, preserve the current work, and report
the exact failure. Do not fabricate completion or restart the whole task.

## 13. Reporting and Session Handoffs

Respond in Russian with:

1. What changed, grouped by subsystem.
2. Why it fixes the reported behavior.
3. What **exactly** was tested and observed.
4. What was not tested, with reasons.
5. Changed files and pending diffs.
6. Risks or remaining work.

When a session needs to be continued by another agent, produce a short
text-only handoff with branch/HEAD, `git status`, task state, tests and output,
known issues, and next safe actions. Do not store local device serials,
private proxy addresses, tokens, or logs in this shared file.

**Never mistake volume of code, number of commits, or a green analyzer for
proof of a safe and useful change.**
