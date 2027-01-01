---
name: tca-feature
description: This skill should be used when the user asks to add a new TCA feature, scaffold a reducer, create a "<Name>Feature", wire a new sensor or widget into ActiveRideFeature or another parent feature, or add the accompanying tests for one. Encodes the actual reducer/view/test scaffold this codebase uses — as built in CadenceFeature and its siblings. Covers the "how" of building a feature; pair with the spec-first skill for the "what".
---

# TCA Feature Scaffold

This skill encodes the real pattern already living in `Features/ActiveRide/Cadence/CadenceFeature.swift` and its companion files — the most complete, currently-accurate example in the repo (a BLE-backed sensor feature with a stale-data watchdog, a widget view, its dashboard adapter, reducer tests, and snapshot tests). For where files go, `assets/TCA.md` §8 is the map of the source tree.

## File placement

Flat grouping: `Cyclometer/Cyclometer/Features/<Area>/<Name>Feature.swift` and `<Name>WidgetView.swift` (or `<Name>View.swift` for a non-widget screen) live side by side in the matching area folder under `Features/`. Inside `ActiveRide/`, a feature and its widget go in a capability subfolder — see `assets/TCA.md` §8. `PBXFileSystemSynchronizedRootGroup` is already configured in the `.xcodeproj` — any new `.swift` file under `Cyclometer/Cyclometer/` is picked up automatically. Never hand-edit the `.xcodeproj` file to add a source file.

## Reducer

Copy `assets/FeatureTemplate.swift.txt` and fill in the placeholders. Key shape, straight from `CadenceFeature`:

- `@Reducer struct <Name>Feature`, `@ObservableState struct State: Equatable`, `enum Action: Equatable`.
- Dependencies via `@Dependency(\.xClient) var xClient` — never import `CoreBluetooth`/`CoreLocation`/etc. directly in a reducer; go through the `@DependencyClient` in `Clients/`.
- A `.run { [xClient] send in ... }` effect subscribing to the client's `AsyncStream`, `.merge`d with a second `.run` for connection-state if the client exposes one separately (see `CadenceFeature.startListening`, which merges a cadence stream and a connection-state stream).
- Stale-data timeouts use a private `enum CancelID { case staleDataTimer }`. Each reading restarts the watchdog by merging an explicit `.cancel(id: CancelID.staleDataTimer)` with a `clock.sleep` `.run` marked `.cancellable(id: CancelID.staleDataTimer, cancelInFlight: true)`, because `cancelInFlight` alone leaves room for the old timeout to land. Non-terminal connection-state changes leave the watchdog alone; a terminal `.disconnected` clears the reading immediately and cancels the timer (see `CadenceFeature`'s `.cadenceReceived` and `.bleConnectionChanged`).
- `static let` constants for tunables (history window, stale-data window) live on the reducer type itself, not scattered magic numbers.

## Composing into a parent

In the parent feature's `body`, add a `Scope` **before** the `Reduce`:

```swift
Scope(state: \.<name>, action: \.<name>) {
    <Name>Feature()
}
Reduce { state, action in ... }
```

Parent `State` gets `var <name> = <Name>Feature.State()`; parent `Action` gets `case <name>(<Name>Feature.Action)`. Start the sub-feature's stream alongside the parent's other effects — in `ActiveRideFeature` every sub-feature is kicked off in one `.merge(...)` inside the `.task` action handler (`.send(.cadence(.startListening))` sits next to the speed/calibration/timer/HR effects).

## View

A widget view takes **plain value parameters**, never a `Store` — `CadenceWidget` takes `cadence: Int?`, `cadenceHistory: [WatermarkPoint]`, `watermarkWindow`, `averageCadence: Int`, `maxCadence: Int`, `zones`, a `detail:` closure for its detail sheet, and `size: WidgetSize`. This keeps it independently previewable and snapshot-testable without a TCA harness.

The store is read by a separate `<Name>DashboardWidget` adapter beside the view (see `CadenceDashboardWidget.swift`): it conforms to `DashboardWidget` (`id`, `title`, `supportedSizes`, `category`, plus `requiredSensor` if it needs a paired sensor and `gatedFeature` if it is locked while Free), reads the fields off `store.<name>` and passes them down. `gatedFeature` only keeps a locked widget out of S08's picker; one already on a page is the adapter's job, so its `body` must draw `LockedWidget` when `store.hasFullAccess` is false (see `WeatherDashboardWidget.swift`). A widget is placeable only once its adapter is listed in `DashboardWidgetCatalog.all` (`Features/ActiveRide/Dashboard/DashboardWidget.swift`). Never rename an existing `id` — saved layouts reference it.

Rules that apply to every widget view in this codebase:

- Design-system tokens only: `cy`-prefixed colors (`Color.cyBgSecondary`, `Color.cyTextPrimary`, …), `Spacing`/`Opacity` constants, shared components (`HeroNumber`, `WidgetLabel`) — never a hardcoded hex, point size, or opacity literal.
- Layout branches on `size: WidgetSize` (`.oneByOne`/`.twoByOne`/`.twoByTwo`) with a dedicated `oneByOneContent`/`twoByOneContent` computed property per variant.
- Include `#Preview` blocks for the realistic-data case and the "no signal" / empty-state case, at every grid size the widget supports (`.claude/rules/previews.md` has the full preview rules) — follow the `// MARK: - Previews` block at the bottom of `CadenceWidgetView.swift`.

## Tests

Two files, mirroring `CadenceFeatureTests.swift` and `CadenceWidgetSnapshotTests.swift`:

**`<Name>FeatureTests.swift`** — Swift Testing, not XCTest. Copy `assets/FeatureTests.swift.txt`:
- `@MainActor @Suite("<Name>Feature") struct <Name>FeatureTests`, a private `makeStore(...)` helper that installs `withDependencies` (fake client, `TestClock`, pinned `date`).
- `await store.send(.action) { $0.field = expected }` for direct state mutations; `await store.receive(\.action) { ... }` for effect-produced actions.
- Cover the stale-data watchdog explicitly if the feature has one: readings stopping while the link stays `.active` clear the value; each reading restarts the window; a flapping link neither restarts nor cancels it; the first reading after a clear shows again and re-arms it; a terminal disconnect clears immediately and disarms it. These cases are the regression surface for every BLE sensor feature in this app — see `CadenceFeatureTests`' "Stale-data watchdog" section.

**`<Name>WidgetSnapshotTests.swift`** — XCTest + `swift-snapshot-testing`. Copy `assets/WidgetSnapshotTests.swift.txt`:
- Fixed-size canvas matching the widget's actual grid slot in points (e.g. 393×96 for a 2×1 row, 196×96 for a 1×1). Look up the real slot size from a sibling widget at the same `WidgetSize` rather than guessing.
- One case per (size × active/no-signal × light/dark) combination that's visually distinct — not every permutation needs its own case if e.g. no-signal renders identically in light and dark.
- **Never** snapshot against ambient environment values (`.accentColor`, `.primary` where the token matters) — pass the explicit `cy*` token, or the reference silently encodes whatever the host bundle resolved at record time.
- These suites are recorded against a local simulator, and CI skips only the ones named in the `-skip-testing` list in `.github/workflows/tests.yml`. Decide whether CI should run the new suite, and if not, add its name there; glass or key-window suites always go on the list. Always look at the recorded PNG after recording (not just "it passed on the second run") — a blank/solid-color reference is a test that can never fail again.

## Verification

```
xcodebuild build -project Cyclometer.xcodeproj -scheme Cyclometer \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.0'
xcodebuild test  -project Cyclometer.xcodeproj -scheme Cyclometer \
  -destination "id=$(../scripts/test-simulator.sh)" -only-testing:CyclometerTests
```
Run from `Cyclometer/`. Tests run on the erased "Cyclometer Tests" simulator, never a personal one (#648). Every snapshot passes `traits: .snapshot(…)`. Snapshot tests need a first local recording pass before they can assert — `swift-snapshot-testing` records on first run when no reference exists; re-run once to confirm the second run is green against the recorded reference, and open the recorded PNGs to confirm they're not blank.
