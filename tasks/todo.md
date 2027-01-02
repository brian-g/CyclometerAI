# #426 — S20 Previous Rides ↔ S15 Route links

Plan: /Users/brian/.claude/plans/precious-napping-sunrise.md
Branch: `feat/426-route-ride-links`

- [x] 1. Tests first: persistence (`fetchRides(routeId:)` title, `fetchRideStats` routeId, `fetchRouteSummary`), RideDetail route load, Rides/Routes stack pushes, App delegate
- [x] 2. Data: `RouteRideSummary.title`, `RideListSummary(_:)`, `RideStats.routeId`, `fetchRouteSummary`
- [x] 3. Shared `RideRoutePath` + `RideRoutePathView`; both tabs on it; `.detail` renames
- [x] 4. `RidesFeature.delegate.useRoute` → `AppFeature`
- [x] 5. `RideDetailFeature.route` + S15 Route section; S20 Previous Rides links
- [x] 6. Snapshot harnesses, re-record S20, new S15 cases; previews
- [x] 7. UX.md §S15/§S20
- [x] 8. Full suite, sim drive, review, PR

## Review

- **Navigation.** S15 and S20 each link to the other, so both tabs now stack one `RideRoutePath` (`.ride`, `.route`). TCA's `NavigationLink(state:)` only presents when its state type is the stack's element type, so a per-tab `Path` could not hold a link built inside the shared detail lists. `RideRoutePathView` is the one `destination:` both stacks render.
- **Use Route on the Rides tab.** `RidesFeature` forwards S20's delegate as its own `useRoute`, and `AppFeature` handles both tabs' delegate the same way. The CTA hides while a ride records, as on the Routes tab.
- **Data.** `RouteRideSummary.title` seeds S15's title. `RideStats.routeId` plus a new `fetchRouteSummary` (summary only, no polyline decode) gives S15 its route. The route arrives in the same action as the stats, so the row never turns from plain text into a link on screen. A deleted route shows its name with no link.
- **Tests.**
  - 11 new cases.
  - Full `CyclometerTests` minus the two known local hangs: exit 0, 1,790 unique passing cases. `PersistenceClientTests` (47) and `MapWidgetAccessibilityTests` (3) were run alone and passed.
- **Snapshots.**
  - Both harnesses now host the list in a `NavigationStack` with its bar hidden, and set TCA's `navigationDestinationType` (SPI). Outside any stack a link reports "not presentable" and draws dimmed. With the stack, only the two link cases moved.
  - Re-recorded S20 `no-elevation-rides`. New S15 `on-route` and `deleted-route`.
- **Sim drive** (throwaway XCUITest, deleted), with no TCA runtime issues logged:
  - Routes → S20 → Previous Rides row → S15 under the ride's title → Route → S20.
  - Rides → S15 → Route → S20 → Use Route → Start sheet on that route.
- **Found, not fixed.**
  - `RouteDetailSnapshotTests`' `elevation-rides` reference ends at Current Weather. Since #252's Summary section it never shows Previous Rides, despite its doc comment.
- **Branch.** Mid-session the checkout switched to local `main` without a command from this session. It was switched back with the work intact.

---

# #402 — Shared TrendIndicator for W1, W4, W5

Plan: /Users/brian/.claude/plans/silly-knitting-iverson.md
Branch: `feat/402-trend-indicator`

- [x] 1. `CadenceTrendTests` (written first): W5's rule, cadence vs ride average, ±5 rpm, hidden at 0/nil/no average
- [x] 2. `AppFonts.dDINCapAccessory(_:)` (shared with the widget extension); `TrendIndicator.swift` (`Trend`, view, `.trendIndicator(_:)`, `HeroNumber.heroTrend(_:)`)
- [x] 3. `HeroNumber.heroCapAccessory(_:)`, offset to follow `.baselineOffset`
- [x] 4. W1 on the shared modifier — existing references unchanged
- [x] 5. `HeartRateTrend` → `Trend`; W4 on `heroTrend`; re-record + inspect W4
- [x] 6. W5 on `heroTrend`; new trend snapshots
- [x] 7. UX.md §W1/§W4/§W5
- [x] 8. Pixel measurement (≤1pt, ≈0.25×), unit-position diff, full suite, ios-reviewer

## Review

- **Component.**
  - `UI/Components/TrendIndicator/TrendIndicator.swift` holds the one `Trend` enum (W1's private `Trend` and `HeartRateTrend` are gone) and `TrendIndicator`, the single ▲ `cyRatingGood` / ▼ `cyRatingBad` mapping.
  - It is placed with `.trendIndicator(_:)` (W1's raw `Text`) or `HeroNumber.heroTrend(_:)` (W4, W5).
- **Shared with the widget extension.**
  - `HeroNumber.swift` and `AppFonts.swift` also compile into `CyclometerWidgetsExtension` (#306), so they can't see `Trend` or `cy*` tokens.
  - The digit-top placement moved out of `SpeedWidget` into `AppFonts` as a generic `dDINCapAccessory(_:)`, which hands the accessory the digits' height. `HeroNumber` exposes it as `heroCapAccessory(_:)` and applies it only when one is set (review), so other heroes render exactly the view tree they had before.
- **Baseline offset.** `HeroNumber` lowers its digits with `.baselineOffset(-6)` (medium). That moves glyphs, not an overlay, so the first W4/W5 recording put the arrow 5.3–6.0pt above the digits (measured). The accessory now takes the same offset.
- **W5 rule (asked).** Cadence against the ride average, more than 5 rpm (`CadenceWidget.trend(cadence:average:)`). Steady at 0 rpm, nil, or no average.
- **Measured** (3× snapshots, scratchpad `measure.swift`):
  - W4 and W5: arrow top within 0.0–0.7pt of the digit tops, 0.26× their height.
  - W1 at 2×1 and 1×1: 0.7pt, 0.24×.
  - W1 at 2×2: 1.3pt below the tops of "22.0", which is D-DIN's round-glyph overshoot (1.22pt at 136pt, measured with CoreText; flat digits end exactly on the cap height).
- **Unit.** W1's references are unchanged. W4's changed pixels are confined to y 24–39pt (the arrows); "bpm" sits at y ≈ 63–75pt.
- **Tests.**
  - `CadenceTrendTests` (3) was written first and failed to compile, then passed.
  - W4: 4 references re-recorded and inspected. W5: 3 new trend snapshots.
  - Full `CyclometerTests` minus the two known local hangs: exit 0, 1737 unique passing cases. `PersistenceClientTests` (47) and `MapWidgetAccessibilityTests` (3) were run alone and passed. The run was repeated after the review fix.
- **Scheme.** The local checkout had no `Cyclometer` scheme (the xcuserdata suppressed autocreation, and the shared file never existed). A shared `Cyclometer.xcscheme` is now added and tracked (asked).
- **Not done.** VoiceOver for W5's trend (with #401).

---

# #309 — Live Activity: Lock Screen presentation

Plan: /Users/brian/.claude/plans/shimmering-leaping-flask.md
Branch: `feat/309`

- [x] 1. Tests first: `RideLockScreenSnapshotTests`, `LiveActivityContrastTests` (fail to compile)
- [x] 2. `HeroNumber` stores a `Text`; `init(_ value: Text, unit:)` — existing HeroNumber/widget references unchanged
- [x] 3. `RideLockScreenView` (shared with the extension): Sketch hierarchy, `pauseTime` timer, stale, reduced luminance, `backgroundOpacity = 0.85`
- [x] 4. `RideLiveActivity` on it: background tint, previews for every state
- [x] 5. Record + inspect references; contrast test green
- [x] 6. PRD §8.10, colors.md, TCA.md §8
- [x] 7. Build, full suite, simulator Lock Screen screenshots, ios-reviewer
- [x] 8. (asked) `HeroNumber` reports the baseline its digits are drawn on — 24 references re-recorded
- [x] 9. Simulator findings: timer slot, dark card on the Always-On display

## Review

- **View.** `RideLockScreenView` is shared with the extension (exception set, plus `Opacity.swift`). The row is the status mark, then time and distance at `.small` (distance's unit under it, Sketch's `small-hero`), then speed at `.medium` (asked: Sketch over the PRD). Stale dims values to `cyTextSecondary` and adds "Reconnecting…".
- **Timer.** One `Text(timerInterval:pauseTime:)` for riding and paused, so the frozen value is formatted like the running one. The old `.minuteSecond` read 94:34 past the hour.
- **`HeroNumber` takes a `Text`.** The `String` inits wrap with `Text(verbatim:)`, so they behave as before.
- **Baselines (asked: fix globally).**
  - `.baselineOffset` lowered `HeroNumber`'s digits but not the baseline it reported. Measured on W1 2×1: the medium hero sat at 70.0pt and the small avg/max at 74.0pt.
  - `digitBaselines(_:)` reports the drawn baseline. All three now read 70.0pt; on the Lock Screen, time and speed both read 72.0pt.
  - 24 references moved: W1, W4 and W5 at 2×1, Elevation, Directions (the street name's last line now sits on the distance baseline), and S07/S08, which draw them. Each change is confined to the stat column at x ≈ 280–384pt.
- **Card (asked).** `cyBgPrimary` at `Opacity.liveActivityCard` = 0.85. `LiveActivityContrastTests` checks both modes' text over the worst-case wallpaper: dark 4.8:1 and light 5.3:1 for secondary.
- **Simulator Lock Screen** (throwaway XCUITest, deleted).
  - `Text(timerInterval:)` took a far wider slot than it showed, pushing distance across the card. It's now laid over a hidden "0:00:00" hero.
  - With the tint dropped to `.clear` on the Always-On display (the PRD rule), iOS drew a light glass and the units nearly vanished. The Always-On card is now always the dark variant; the PRD line is struck and amended.
  - The simulator was in light appearance, but iOS rendered the activity dark on its wallpaper. The light card is covered by the snapshots, not by a Lock Screen capture.
- **ios-reviewer.**
  - Fixed:
    - D-DIN's digits are proportional (no `tnum`; "4" is 14.14pt against "0" at 13.70pt at 34pt). So "4:44:44" overflowed the "0:00:00" slot. The slot is now "4:44:44", or "44:44:44" from 9 h.
    - The contrast test now resolves the production `card(...)` and covers the Always-On case. Mutation check: at 0.67 all three cases fail.
  - Not taken:
    - "Always-On tint may not follow": the simulator showed it does (glass with `.clear`, dark after the fix).
    - Increase Contrast: no colour set has a high-contrast variant.
    - Swift 6 strict mode: project-wide, not #309.
    - Global layout change: approved.
- **Tests.**
  - New: `RideLockScreenSnapshotTests` (11, all inspected) and `LiveActivityContrastTests` (3).
  - Full `CyclometerTests` minus the two known local hangs: 1817 unique passing cases. `PersistenceClientTests` (47) and `MapWidgetAccessibilityTests` (3) were run alone and passed.
- **Not done.**
  - The light-mode ring and pause glyph (`cyPrimary`) are 1.7:1 at worst against the card, under the 3:1 non-text minimum. The shared `OpenRingProgressView` is a follow-up.
  - The Dynamic Island is still a placeholder (#310). It now shares `ElapsedTime.text` and `RideStatusMark`.
  - Device sunlight and AOD checks (#316) haven't been run for this design.

---

# #310 — Live Activity: Dynamic Island presentations

Plan: /Users/brian/.claude/plans/310-calm-starlight.md
Branch: `feat/310-dynamic-island`

Sketch "S22 - Dynamic Island" and "S22 - Expanded Dynamic Island" win over the issue (asked): compact leading is the status mark, not elapsed time; compact speed is white.

- [x] 1. Tests first: `RideDynamicIslandSnapshotTests`, island rows in `LiveActivityContrastTests`
- [x] 2. `OpenRingProgressView.showsPercent` (default on; mini-player unchanged)
- [x] 3. `RideStatusMark`: `cyclometer.rider` with no route, `showsPercent`; `RideLockScreenView.distanceLayout`; `RideIslandSpeed`
- [x] 3a. (asked) Expanded row: `Spacing.lg` island margins, unit inline with a `ViewThatFits` fallback to unit-below; padding moved out of `RideLockScreenView`
- [x] 4. `RideLiveActivity`: compact, minimal, expanded; previews
- [x] 5. Record + inspect references; re-record #309's two no-route references
- [x] 6. PRD §8.10, UX §S22, colors.md
- [x] 7. Build, full suite, simulator island screenshots, ios-reviewer

## Review

- **Frames over the issue (asked).** Sketch's new "S22 - Dynamic Island" puts the 26pt status mark in compact leading, not elapsed time. Speed is trailing, white SF Pro Medium 18 (read from the layer), with no unit. "S22 - Expanded Dynamic Island" is the Lock Screen row with distance's unit beside it (`small-hero-h`). There's no minimal frame: minimal is the status mark, as the issue says.
- **Rider glyph (asked: whole Live Activity).** `RideStatusMark` draws `cyclometer.rider` itself with no route, sized to the mark (`resizable`, `Spacing.xs` inset): at `.title3` it ran 37pt wide. #309's two no-route Lock Screen references moved; only the glyph changed.
- **Small ring (asked).** `OpenRingProgressView.showsPercent`, off in compact and minimal. The mini-player is unchanged.
- **Expanded on the simulator:**
  - The expanded row overflowed. `RideLockScreenView` padded itself 16pt inside the island's own ~18pt margins. The padding moved to the call sites; the Lock Screen references are unchanged.
  - Measured ideal row widths: inline 327pt (Sketch's values) to 359pt (4:44:44, 125.3 km, 45 km/h); unit below, 308–337pt. The island leaves ~338pt at its default margins.
  - Asked: `.contentMargins(.horizontal, Spacing.lg, for: .expanded)` (342pt), and a `ViewThatFits` that drops the unit under distance when inline doesn't fit.
  - "mph" was still cut. A red debug fill showed why: the region's bottom corners are rounded, and `HeroNumber`'s units hang below its frame. `.padding(.vertical, Spacing.sm)` fixed it.
  - Final shots: compact riding and paused, expanded riding and paused, nothing cut.
- **Stale.** Not seen on the simulator. With the app terminated for ~45s, the island still drew live styling: iOS hadn't marked it stale, or hadn't re-rendered. Snapshots cover the stale styling, as #309's do.
- **ios-reviewer.**
  - Fixed:
    - The minimal island had no VoiceOver element with no route (the glyph was hidden). Labels are now "Riding" and "Paused" (the symbol said "Pause", like a button).
    - Island speed speaks `spokenSpeed` (wide unit) plus "Reconnecting" when stale.
    - Header comment updated.
  - Not taken: none.
  - Noted:
    - On a 393pt phone (iPhone 15/16) the row gets ~333pt. Only the extreme case (337pt with the unit below) would truncate speed. Not simulated; follow-up if it matters.
    - Dynamic Type at accessibility sizes is unchecked.
- **Tests.**
  - New: `RideDynamicIslandSnapshotTests` (11, all inspected) and `LiveActivityContrastTests.islandPassesOnBlack`.
  - Full `CyclometerTests` minus the two local hangs: 1998 passed. `PersistenceClientTests` and `MapWidgetAccessibilityTests` passed alone (50).

### /code-review --fix (xhigh)

- **Kept the reviewer's 7 fixes:**
  - island speed spoken to the whole number shown (`spokenSpeed(fromMPS:fractionLength:)`);
  - `RideIslandStatusMark` extracted from five copies;
  - a metric island preview;
  - the remaining "bicycle glyph" docs (PRD, UX, `RideActivityAttributes`);
  - `Spacing.dynamicIsland` for the compact canvas;
  - the `metrics(_:)` parameter shadowing.
- **My miss:** the "337pt worst case" left out rides past 9 h, where `ElapsedTime.widest` reserves "44:44:44". Metric long rides then overflow the island (~351pt against 342) and the Lock Screen card alike; so does a 393pt phone at 4:44:44.
  - Asked: a last `ViewThatFits` fallback with speed's decimal dropped.
  - New snapshots: island 9:30 metric, island at 333pt, Lock Screen 9:30 metric. All three showed "4…" before the fix.
- **My miss:** `.font(.system(size: 18))` broke the design-system rule (no hardcoded sizes; map to the nearest text style). It's now `.body` medium, and the compact references moved.
- **Pause icon (asked):** sized to the mark, like the rider glyph, so Dynamic Type can't grow it past 26pt. On the Lock Screen it is now 40pt, filling the mark as Sketch's circle does. #309's seven paused/stale references re-recorded.
- **Not taken:**
  - Design.sketch on disk lacks the island frames (Brian to save and commit).
  - Ring track contrast on black (design).
  - Test helpers vs the system renderer.
  - `HeroNumber` reporting its drawn bounds (follow-up).
  - The `.now` timer snapshot pattern (pre-existing).

# #313 — Live Activity: S12 Show Live Activity setting

Plan: /Users/brian/.claude/plans/eager-enchanting-sonnet.md
Branch: `feat/313`

- [x] 1. `AppPreferences.isLiveActivityEnabled` (default on, `decodeIfPresent`) + test
- [x] 2. `SettingsFeature`: toggle + delegate, system setting read on `.task`/`.appBecameActive`, Open Settings + tests
- [x] 3. `LiveActivityFeature`: gate the start on the preference; `.preferenceChanged` starts/ends mid-ride; late `.started(true)` ends + tests
- [x] 4. `AppFeature`: forward scene-active to Settings, delegate to the ride + test
- [x] 5. `SettingsView`: row after Place Names, disabled when iOS is off, in-row explainer + Open Settings; previews
- [x] 6. Snapshots: re-record S12, add the iOS-off state, inspect
- [x] 7. UX.md §S12, PRD §8.10 + changelog
- [x] 8. Full suite (simulator check not done — see Review)

## Review

- **Preference.** `AppPreferences.isLiveActivityEnabled`, on by default; an older document decodes to on.
- **Gate.** `LiveActivityFeature`'s start (ride start, foreground retry) now needs S12's toggle as well as the system
  setting, through one `start(&state)` helper.
- **Mid-ride (asked).** `SettingsFeature` sends `.delegate(.liveActivityToggled)`; `AppFeature` passes it to a running
  ride as `.liveActivity(.preferenceChanged)`. Off ends the activity; on starts one. A request that lands after the
  toggle went off (`.started(true)` outside `.starting`) is ended, so nothing is orphaned.
- **System setting.** S12 reads `liveActivityClient.isEnabled()` on `.task` and on every scene-active (`AppFeature`
  forwards it), so coming back from iOS Settings updates it. Off: the toggle is disabled with its value kept (asked),
  and the row explains and links to iOS Settings (`openSettingsURLString`, as `WelcomeFeature`).
- **PR review: explainer in the row.** It moved from General's footer into the toggle's row, under it
  (`VStack` + `.caption`, as the HR override errors). Open Settings is `.borderless` so it, not the whole row, is
  the tap target. The footer is main's again. That also removed a ~7.5pt gap the first round had added above HR
  Zones in *every* state: an empty `VStack` still counts as a footer. I hadn't compared those references
  against main's, so I missed it; `testDefault` and `testHRZoneOverridesSet` are back to main's spacing (measured, 88px).
- **Placement (asked).** General, after Place Names.
- **Compiler.** `LiveActivityClient.previewValue = testValue` hit a circular-reference error once a preview used
  `testValue`; it now has an explicit type.
- **Tests.**
  - 5 `LiveActivityFeatureTests`, 3 `SettingsFeatureTests`, and 2 `AppPreferencesTests` assertions.
  - Mutation check: removing the gate, the late-start end, or AppFeature's forward turns 5 tests red.
  - S12 snapshots re-recorded, plus `liveActivitiesOffInIOS`; images inspected.
  - Full `CyclometerTests` green: 1824 unique cases passed, 0 failed.
- **Not verified.** No simulator drive with Live Activities off in iOS Settings; the explainer and link are covered by
  the snapshot and the reducer tests only.

---

# #424 — S12 wheel-circumference message under Circumference

Plan: /Users/brian/.claude/plans/ethereal-napping-pancake.md
Branch: `fix/424-circumference-message`

- [x] 1. `SettingsView`: message into the Circumference row (`VStack` + `.caption`, as Resting/Max HR); General's footer removed
- [x] 2. Previews: Custom wheel size; Custom wheel size, out of range (review: `bleCSCClient` stubbed)
- [x] 3. `SettingsSnapshotTests`: `customCircumferenceDraft` seed; `testCustomWheelCircumferenceInvalid`
- [x] 4. Run unrecorded first — only the custom reference should move
- [x] 5. Record, re-run green, compare against main's references
- [x] 6. Full `CyclometerTests` (Settings suites included)

## Review

- **Move.** The range message is a `.caption` line inside the Circumference row (`VStack(spacing: 4)`, as Resting/Max HR).
  It is still shown only for Custom: secondary colour, red while `isCustomCircumferenceInvalid`. General has no footer.
- **Nothing else moved.** Before re-recording, only `testCustomWheelCircumference` failed (plus the new test, which had no
  reference yet). `testDefault`, `testHRZoneOverridesSet` and `testLiveActivitiesOffInIOS` stayed pixel-identical.
- **Gap measured** (column x=70, 3×): General card → HR Zones card is 220px in custom, invalid and default (218px dark in
  both). On main the custom state had 304px, because of the footer. Rows above Circumference are unchanged.
- **New:** `testCustomWheelCircumferenceInvalid` (draft "900", red message). Previews: Custom wheel size, plus Custom out
  of range. The review stubbed `bleCSCClient` in `previewStore`, so committing in the canvas doesn't reach live BLE.
- **Tests.** The first full run hung on the known PersistenceClientTests × MapKit deadlock (confirmed with `sample`).
  Rerun with that suite skipped: 1778 unique cases, 0 failed. The suite alone: 47 passed. 1825 total, #423's 1824 + 1.
- **Not changed (review, left for a decision).** `Color.red` caption contrast on white (~3.55:1; `cyRatingBad` ≈4.98:1),
  shared with the HR rows. The validity of the message is shown only by its colour (pre-existing). The range copy is
  hard-coded rather than built from `WheelPreset.validRange`.

---

# #429 — S12 field errors in cyRatingBad; wheel message only when out of range

Plan: /Users/brian/.claude/plans/ethereal-napping-pancake.md
Branch: `fix/429-error-color`

- [x] 1. `SettingsView`: wheel message only while invalid; all three errors `cyRatingBad`
- [x] 2. Preview: HR overrides out of range
- [x] 3. `SettingsSnapshotTests`: HR draft seeds; `testHRZoneOverridesInvalid`
- [x] 4. Unrecorded run — only the two custom references + the new test should fail
- [x] 5. Record, re-run green, inspect against main (pixel colour check)
- [x] 6. No `Color.red` left; full `CyclometerTests`
# #433 — Absolute barometric altitude steps ~300 m mid-ride

Branch: `fix/433-altitude-step`
Approach (revised after review): **check against the relative barometer.** The first approach (a 10 m/s
rate gate) assumed 1 Hz readings through pauses. The CMAltimeter header says absolute updates arrive "whenever a
change in elevation is detected", and `CMLogItem.timestamp` is Mach time, which stops in sleep. A return step after a
gap passed the gate, so the ride stayed 97 m high for good. PR #434 is reworked on the same branch.

Now: on a phone with absolute altitude, the client also runs relative updates and attaches the barometer's latest
relative altitude to each absolute reading. The resolver compares Core Motion's change with the barometer's since
the last absolute reading. A disagreement of more than `reanchorToleranceMeters` (30 m, about 3.6 hPa, more than
weather moves a barometer in a ride stop) is a re-anchor and goes into the offset. Only the disagreement is taken
out, so real climb across a gap is kept. Timing and sleep don't matter, and slow re-anchors are caught.

- [x] 1. `AltimeterReading.absolute(meters:accuracy:barometerMeters:)`, defaulting to nil; drop `timestamp`
- [x] 2. `AltimeterSession`: relative updates alongside absolute on the same serial queue; latest attached
- [x] 3. `AltitudeResolver`: tolerance check replaces the rate gate; no barometer → pass through as on main
- [x] 4. Tests: step carried; step back after a gap cancels; lift passes; small drift passes; no barometer
      passes; ended drops offset (1473.9 m, from review)
- [x] 5. Replay without pause filling; barometer = the ride's own per-point changes minus Core Motion's jumps
- [ ] 6. UX.md §W14, doc comments; elevation suites; full suite; push to #434 and update its description

## Review

- **Client.** With absolute altitude available, relative updates run too, on the same serial queue, and the latest
  is attached to each absolute reading as `barometerMeters`. If the relative stream errors, it logs and the check
  switches off; absolute carries on as on main.
- **Resolver.** `reanchor = Δabsolute − Δbarometer` since the last absolute reading. Past 30 m it goes into
  `reanchorOffset`. Only the disagreement comes out, so real climb across a gap is kept. With no barometer value
  either side, it passes through unchanged (main's behaviour).
- **Tests** (`AltitudeResolverTests`, 6 new): step carried across (exact); step back after a 111 s gap cancels
  (the review's case); lift passes; a 5 m disagreement passes; no barometer passes; ended drops offset (1473.9 m,
  which fails if either reset is removed).
- **Replay** (no invented readings): Core Motion sends only the recorded points. The barometer is synthesized
  from the track's own changes minus Core Motion's four jumps, and the test says so. Ends within 10 m of Core
  Motion's final reading; the old rate gate would end 97 m high.
- **Mutation.** With the tolerance set to infinity (main's behaviour), `reanchorIsCarriedAcross` and
  `replayKeepsTheClimb` fail.
- **Open (not changed):** a ride killed mid-fault resumes on the wrong value and then absorbs the step back; a real
  >30 m correction after trust is rejected. Two concurrent CMAltimeter streams are device-only.
- **Full suite.** `CyclometerTests`: 2069 passed, 0 failed (TEST SUCCEEDED).

---

# #412 — Live Activity: notice when the system ends the activity

Plan: /Users/brian/.claude/plans/toasty-chasing-abelson.md
Branch: `feat/412-live-activity-system-end`

- [x] 1. Spike on the simulator: state transitions for a swipe-away and for "Don't Allow" (stop if a swipe passes `.ended`)
- [x] 2. `LiveActivityClient`: `LiveActivityEnd`, `ended()` (live: first `.ended`/`.dismissed`, logged), test value
- [x] 3. `LiveActivityFeature`: `Phase.dismissed`, `.ended(_)`, wait started on `.started(true)`, cancelled before own end
- [x] 4. Tests: feature (system end, dismissed, late signal), live client (`.default` → ended, `.immediate` → dismissed), mutation check
- [x] 5. PRD §8.10 + changelog
- [ ] 6. Full `CyclometerTests`; delete the throwaway UI test

## Review

- **Spike, iOS 27 simulator.** A throwaway launch hook plus a Lock Screen UI test, both deleted. A swipe-away and
  "Don't Allow" each go `active → dismissed` directly, never through `.ended`. After the swipe `isEnabled()` stays
  true; after "Don't Allow" it's false by the time the state arrives. `activityStateUpdates` emits the current
  state (`active`) first.
- **Client.** `ended()` waits on the showing activity's `activityStateUpdates` and returns `.ended` (the 8-hour
  limit, still on the Lock Screen) or `.dismissed` (swipe-away, "Don't Allow"). It logs each state at info level
  for #316's device check.
- **Reducer.** `.started(true)` starts the wait (`cancelInFlight`, one at a time). `.ended` → `.notShowing`,
  so the existing foreground retry requests again. `.dismissed` → new `Phase.dismissed`, which `start` and the
  tick both skip.
- **Changed from the plan.** On Finish, `ifLet` cancels the wait (`finishCancelsTheWait` proves it), so there's no
  explicit cancel there. S12's off does cancel it, as planned (restored in code review): `cancelInFlight` cancels
  only once the new wait's task runs, which leaves a gap for the old wait's dismissal to land on `.showing`.
- **Code review, asked.** "Don't Allow" no longer makes `.dismissed` permanent. A dismissal with `isEnabled()` false
  goes to `.notShowing`, so turning Live Activities back on in iOS Settings mid-ride brings the card back on the next
  foreground (`dontAllowThenReenabledComesBack`). A swipe-away (still enabled) stays `.dismissed`.
- **Tests.** 6 new `LiveActivityFeatureTests` and 2 new `LiveActivityClientTests` (real ActivityKit: `.default` end →
  `.ended`, `.immediate` → `.dismissed`). Mutation check: each of these turns a test red when removed: the phase guard,
  the dismissed mapping, the `isEnabled()` condition, and (in code review) the cancel on S12 off.
- **Full suite.** `CyclometerTests` without `MapWidgetAccessibilityTests` and `PersistenceClientTests`: 1804 passed,
  1 failed. The failure, `LocationOneShotTests/oneShotDoesNotDisturbAnActiveStream`, is a timing race outside this
  diff (4.6 s under load; 3/3 green alone at 0.3 s). `PersistenceClientTests` alone: 47 passed.
  `MapWidgetAccessibilityTests` hung twice in `Host.settle()` on a live MapKit view, as CI's skip comment says.
  It was skipped, not run.
- **Not verified.** The full reducer on a real ride in the simulator (only the client was driven); the 8-hour end
  itself; device behaviour (#316).

---

# #79 — Cadence zones: always drawn on W5, configurable in S12

Plan: /Users/brian/.claude/plans/groovy-chasing-spring.md
Branch: `feat/79-cadence-zones`

- [x] 1. Tests first: `CadenceZoneTests` (5 zones, boundaries, stepping, decoding)
- [x] 2. Model: `CadenceZone` (5 cases), `CadenceZoneBoundaries`, `AppPreferences.cadenceZones`
- [x] 3. `Ride` columns zone1…5 + migration test; persistence round-trip
- [x] 4. `CadenceFeature` classifies with shared boundaries (+ test)
- [x] 5. W5 widget: bands always drawn, configured bands/colours; detail sheet labels
- [x] 6. S12 Cadence Zones section (+ SettingsFeature tests)
- [x] 7. Compile fallout in other tests; snapshots re-recorded and inspected; previews
- [x] 8. UX.md §W5/§S12, DataModel.md §3.1/§9
- [x] 9. Full suite, review, PR (sim drive not run — see review)

## Review

- Unit suite: 1,819 passing, 0 failures (run without `PersistenceClientTests` and `MapWidgetAccessibilityTests`, which deadlock together locally). `PersistenceClientTests` on its own: 47 passing, 0 failures.
- Snapshots re-recorded: all 9 W5 references, the Add Widget catalog, and Dashboard edit chrome. Each was compared visually with main. The No Signal states now draw the bands. There is a new full-height S12 snapshot that shows the Cadence Zones section.
- Not verified: the simulator drive of S12 (step until clamped, relaunch, Reset). The throwaway test was written but never run, then deleted at commit. Stepping, clamping, persistence and reset are covered by `SettingsFeatureTests`. The detail sheet's new zone labels have no snapshot because the sheet is private.
- Follow-up: W4 `HeartRateWidget` still hides its bands until data arrives, so it is now inconsistent with W5.
- Review follow-up: zone time is now kept per whole rpm (`secondsByRPM`, `Ride.cadenceSecondsByRPMData`) and sorted into the current zones when read, as HR does. A zone change mid-ride re-sorts the whole ride's time. The old behaviour left time recorded before the change in the old zones. Zone time also now uses the rounded rpm that W5 displays.
- Not fixed (user's call): a ride resumed across the upgrade loses its zone time but keeps its coasting time, so Pedaling vs Coasting is skewed for that one ride.

---

# #411 — Serialise LiveActivityClient's start / update / end

Plan: /Users/brian/.claude/plans/enumerated-conjuring-leaf.md
Branch: `fix/411-live-activity-serialise`

- [x] 0. Spike: does `activities` list a requested activity at once; do client closures run nonsending
- [x] 1. Real-ActivityKit test `endDuringAStartLeavesNothingShowing`; confirm it fails unserialised
- [x] 2. Serial queue in `LiveActivityClient.liveValue` (start/update/end); doc comments
- [x] 3. Reducer: drop the extra `end` in `.started`; update `settingOffWhileStartingSendsNothingMore`
- [x] 4. Flake check (10× each way), LiveActivity suites, full suite
- [x] 5. Review section, PR

## Review

- **Cause.** `start` waits on ActivityKit (about 4 ms per `activity.end` in the sim) while it sweeps older ride activities, and only then requests. An `end` arriving in that window snapshots `Activity.activities` before the request lands, so it never sees the new card.
- **Fix.** `LiveActivityClient.liveValue` runs `start`, `update` and `end` through `SerialCalls`: a `Mutex`-held tail of tasks, each waiting for the one before (the `RideDataBuffer.flush` idiom). An actor alone wouldn't serialise these calls, because it's reentrant across ActivityKit's awaits. `ended` stays out of the queue, since it waits as long as the card shows. Each call runs in its own task, so a cancelled caller can't drop an `end`.
- **Spike findings.** `Activity.activities` lists a requested activity as soon as `request` returns, so the queue doesn't need to hold the `Activity`. The client's closures run on the caller's actor up to their first await (approachable concurrency, nonsending), so the queue order is the call order.
- **Reducer.** The extra `end` in `.started` for a start that was pending when the S12 toggle went off is gone. The client's ordering covers that case now. `settingOffWhileStartingSendsNothingMore` now expects one `end`. The finish path is unchanged.
- **Tests.**
  - New `LiveActivityClientTests.endDuringAStartLeavesNothingShowing`, against real ActivityKit: **failed 10/10** on the old client, each time on "nothing left showing", and **passed 10/10** with the queue.
  - Full `CyclometerTests` minus the two known local hangs: 1,821 unique cases, all passing. `PersistenceClientTests` and `MapWidgetAccessibilityTests` run alone: 50 cases, all passing.

---

# #440 — Convert store bindings to `.sending`; toggle actions take a Bool

Plan: /Users/brian/.claude/plans/jiggly-hatching-glacier.md
Branch: `refactor/440-sending-bindings`

- [x] 1. Reducers: Settings toggles + turn-by-turn → `…Changed(Bool)`; guard `liveActivityChanged`
- [x] 2. Views: SettingsView, StartSheetView, RideDashboardView → `.sending`
- [x] 3. Tests: idempotence in Settings/StartSheet; Live Activity on/off through AppFeature
- [x] 4. Greps, targeted suites, snapshots
- [x] 5. Full suite
- [x] 6. Review section, PR

## Review

- **Bindings.** Eleven `Binding(get:set:)` sites became `$store.x.sending(\.action)`: nine in `SettingsView`, one in `StartSheetView`, one in `RideDashboardView`. Five remain, all of them sites the issue excludes: `AppView.dashboardStore`, three `RoutesView` range-slider bindings, and `RoutesView`'s camera.
- **Actions.** `autoPause`, `autoDim`, `placeNameLookup` and `liveActivity` (SettingsFeature), plus `turnByTurn` (StartSheetFeature), are now `…Changed(Bool)` and set the value rather than toggling it. `Delegate.liveActivityToggled` keeps its name.
- **Guard.** `liveActivityChanged` returns early when the value is unchanged, so the delegate only fires on a real toggle. A repeat wouldn't have broken anything, because `LiveActivityFeature.start` and the off path are already idempotent. The guard is there so the delegate's name stays true.
- **Tests.**
  - Each toggle test sends the same value twice; the second send asserts no state change.
  - The Live Activity Settings test also asserts that no delegate fires.
  - `settingsToggleReachesTheRide` now turns the setting off and back on through `AppFeature`, and checks the ride's activity ends and then starts again.
  - **Mutation:** removing the guard fails `liveActivityTogglePersists`.
- **Verification.**
  - The targeted suites pass: Settings, StartSheet and LiveActivity feature tests, plus Settings and StartSheet snapshots. No reference images changed.
  - Full `CyclometerTests` minus `PersistenceClientTests`: 1,823 unique cases, all passing. `PersistenceClientTests` alone: 47 cases, all passing. The first full run hung on the known Persistence × MapKit deadlock (a sample confirmed it), so it was split.
  - No test renders `RideDashboardView`'s body, so the plan's dashboard snapshot check had no suite to run. Its `TabView` binding is covered only by compilation and the `dashboardPageChanged` reducer tests. A swipe on the simulator would confirm it.
- **#439** is still open, so the text bindings were converted in place. Whichever of the two lands second rebases `SettingsView`.

---

# #445 — Live Activity: a start's answer or end-wait can attach to the wrong activity

Branch: `fix/445-live-activity-wrong-activity`

- [x] 0. Spike (iOS 27 sim): how far `activityState` lags `await activity.end(...)`; do cases 2 and 3 reproduce
- [x] 1. Case 1 test (`LiveActivityFeatureTests`): off → on while start #1 is out; start #1's answer must not be taken. Confirm red
- [x] 2. Case 1 fix: off cancels the in-flight start effect (`CancelID.start`), so its `.started` is dropped by `Send`
- [x] 3. Cases 2 + 3: real-ActivityKit tests in `LiveActivityClientTests` (other-units replace → `ended()` waits on the new one; `end` then `start` → one showing, not adopted)
- [x] 4. Doc comments: `LiveActivityClient` (`ended`, `liveValue`) and `LiveActivityFeature` (`.started`, off) agree
- [x] 5. Delete the spike; LiveActivity suites, full suite; review section; PR

## Spike findings

- `await activity.end(nil, dismissalPolicy: .immediate)` takes 3–5 ms, and `activityState` already reads `.dismissed` when it returns: 8/8 runs, zero lag. The activity is also gone from `Activity.activities` by then.
- Case 2 (other units): right after `start` returns, the only `.active` activity is the new one, 5/5.
- Case 3 (`end` then `start`, same units): never adopted the dismissed one, 5/5.
- So with #411's queue, cases 2 and 3 don't happen on the simulator. The "3 s late" in memory is `activityStateUpdates` delivery, not `activityState`.

## Review

- **Case 1 (fixed).** S12's "off" now cancels the pending start's effect alongside the end-wait (`.cancel(id: CancelID.start)`). TCA's `Send` drops actions from a cancelled effect, so the first request's `.started` never arrives to be taken as the second's. The client still finishes the request, and the queued `end` still ends it (#411). The `phase == .starting` guard in `.started` is gone, because nothing else can leave a stale answer.
- **Cases 2 and 3 (pinned, no client change).** By decision: the sim shows no lag, so the "holds no `Activity`" design stays. Two new real-ActivityKit tests pin the assumption. `updateAll` is left as is (optional item skipped).
- **Tests.**
  - `settingOffAndOnWhileStartingTakesTheSecondAnswer`: the two starts answer `true` then `false`, so the final phase shows whose answer was taken. It **failed** on the old reducer (phase `.showing`) and **passes** with the fix.
  - `settingOffWhileStartingSendsNothingMore` no longer receives `.started`; it waits for the request to be recorded instead.
  - `endedAfterAReplacementWaitsOnTheNewActivity` and `startRightAfterEndShowsANewActivity` pass on the real client. Mutation check: with every client `end` delayed 100 ms (a simulated lag), both **fail** on the issue's symptoms: `ended()` returns the old card's `.dismissed`, and `start` re-adopts the ended activity.
  - Full `CyclometerTests` minus the two known local hangs: 1,823 unique cases passing (plus the deliberate `withKnownIssue`). `PersistenceClientTests` and `MapWidgetAccessibilityTests` run alone: `TEST SUCCEEDED`.

---

# #314 — Live Activity: unit tests

Branch: `test/314-live-activity-unit-tests`

Audit of #314's checklist against the suites #306–#313, #411, #412 and #445 shipped; test-only gap fills.

- [x] 1. Sustained throttle test: 4 Hz readings for 10 s → one update per tick, none between
- [x] 2. `pauseShowsAndStaysAlive`: assert no `.end` and `phase == .showing`
- [x] 3. Mutation checks: update on speed reading fails (1); end on pause fails (2)
- [x] 4. LiveActivity suites green; review section; PR

## Review

- **Already covered on `main`:** start / disabled / S12 off (`startShowsTheRide`, `disabledShowsNothing`, `settingOffShowsNothing`); ride end (`finishEndsTheActivity`, `finishCancelsTheWait`; `AppFeature.swift:267` is the only place `activeRide` is set to nil); `routeProgress` nil with no route (`startShowsTheRide`'s full `Content` equality); 4 KB (`RideActivityAttributesTests.worstCaseFitsTheLimit`); `#Preview(as: .content)` per state in `RideLiveActivity.swift`, with stale / Always-On in `RideLockScreenView.swift` previews and snapshots.
- **"`update` never alerts": no test, by decision.** `LiveActivityClient.update` takes no alert parameter and `AlertConfiguration` appears nowhere in the repo. A test could only grep the source, so it could never fail for a real reason.
- **Added:** `sustainedReadingsStayAtOneHertz` (4 Hz GPS for 10 s → exactly one update per tick, none between); `pauseShowsAndStaysAlive` now asserts no `.end` and `phase == .showing`.
- **Mutation checks:** an `update` on every `.gpsSpeedReceived` fails the new test (and `readingsCoalesceToTheTick`); an `end()` on `.pauseTapped` fails `pauseShowsAndStaysAlive` on the new assertion ("a pause doesn't end the activity", read from the xcresult). Both reverted.
- **Tests:** `LiveActivityFeatureTests` + `RideActivityAttributesTests`, with a fresh build in its own derivedData: 27 cases passed, both new/changed tests in the list.

---

# #391 — Warn the rider when a BLE sensor is unreliable

Branch: `feat/391-sensor-health`

Plan: verdict per physical device at ride end (lowest battery reading of the ride; worst 5-min window of CBError 6 drops), saved on `PairedSensor.lastRideHealth`; shown as a full-width footer on the Start sheet row and a "Sensors" section on S10 when flagged.

- [x] 1. `SensorHealth.swift`: log, report, thresholds (tests first: AC1, AC2)
- [x] 2. `BLEClient.linkTimeouts` + `isSupervisionTimeout` (tested)
- [x] 3. `PairedSensor.lastRideHealth` (old JSON still decodes)
- [x] 4. `SensorHealthFeature` child of ActiveRide; started with the ride
- [x] 5. Ride end writes reports to paired records
- [x] 6. Start sheet footer warning + snapshots (AC3)
- [x] 7. S10 Sensors section + snapshot (AC4)
- [x] 8. UX.md / BLE.md updates
- [x] 9. Full suite green; review section; PR

## Review

- **Pipeline.** `BLEClient.linkTimeouts()` filters the existing `events()` for `CBError.connectionTimeout`. It is an extension, not a new endpoint, so none of the 8 hand-built test clients changed. `SensorHealthFeature` (child of `ActiveRideFeature`, started on `.task`) records each paired device's lowest battery reading and worst 5-min window of drops. At `confirmFinish` the reducer writes the verdict onto every `PairedSensor` record of that device, synchronously, because `activeRide` is nil before any effect runs. A device that reported nothing keeps its previous verdict.
- **Surfaces.** The Start sheet row gets a full-width footer: "LOW BATTERY ON LAST RIDE" or "UNRELIABLE CONNECTION ON LAST RIDE — CHECK BATTERY OR MOUNT". S10 gets a "Sensors" section only when the ride flagged a device; a combo CSC device is listed once ("Speed & Cadence").
- **Deviations from the plan.**
  - Warnings are drawn in `cyRatingBad`, not `cyRatingOkay`: amber caption text is 2.5:1 on white, under AA. Red is 5.0:1 in light and 4.9:1 in dark, and matches `SensorBatteryLabel`'s low tint.
  - S10 rows drop the "· N%". One shared `SensorWarningLabel` serves both screens.
  - The S10 snapshot uses its own 1,900 pt canvas. At 1,500 pt the floating button covered the section, and the other references must not move.
  - `RideSummaryView.swift` had no previews; it now has two (rule).
- **Battery window.** The window is the whole ride, since there is no mid-ride alert. The link window is 5 min. Both are documented in BLE.md §14.5.
- **Tests.**
  - The full `CyclometerTests` suite, minus the two known local hangs: 1,849 unique cases passing, with every new test confirmed in the log. `PersistenceClientTests` and `MapWidgetAccessibilityTests` run alone: `TEST SUCCEEDED`.
  - The existing Start sheet and S10 references are unchanged.
  - The new references were checked by eye and are not blank.


### Code review follow-up

- **Applied by the review:**
  - `SensorWarningLabel.message` is a `LocalizedStringResource` made of whole sentences (#430).
  - `linkTimeouts()` is a `compactMap` over `events()`.
  - The S10 icon comes from `SensorRowStyle.device`.
  - `assets/TCA.md` §8 lists `SensorHealth/`.
- **Fixed (findings 5, 10 and 7):** the verdict is now `AppPreferences.sensorHealth: [UUID: SensorHealthReport]`, keyed by device, and `PairedSensor.lastRideHealth` is gone. S11's `apply()` rebuilds the role records and so used to drop it. It is decoded with `try?`, so a verdict that can't be read never resets the other preferences.
- **Fixed (finding 1):** a sensor reaching `.active` (HR: `pairingStatus` true) now counts as showing up for the ride. A sensor without the Battery Service is cleared by a clean ride.
- **Fixed (finding 3):** link losses count only while the ride records. `SensorHealthFeature.State.isRecording` is forwarded the way `CadenceFeature`'s is.
- **Left, by decision:**
  - Finding 2: a sagging cell that connects at 95%, drops once and never reconnects scores healthy.
  - Finding 4: the S10 Sensors section sits inside the loaded block.
- **Tests:**
  - New cases cover the paused link loss, the presence signal, a recording state forwarded through ActiveRide, legacy and corrupt `sensorHealth` decoding, and connected-only being healthy.
  - Three exhaustive ActiveRide resume tests now also expect `sensorHealth.isRecording = true`.
  - Full `CyclometerTests` minus the two known hangs: 1,851 unique cases. The only failures were those three; after the fix their suites (`ActiveRideFeatureStateMachineTests`, `ActiveRideFeatureTimerTests`) pass.
  - `PersistenceClientTests` and `MapWidgetAccessibilityTests` run alone: `TEST SUCCEEDED`.
  - Snapshot references are unchanged.

---

# #392 — Crash-resumed auto-paused ride never restarts the track recorder

- [x] 1. Failing TestStore test: a ride resumed auto-paused moves, and its tick reaches `RideDataBuffer`
- [x] 2. Auto-resume sends `.trackRecorder(.resumeRecording)` when the recorder isn't recording
- [x] 3. Full suite green; review section; PR

## Review

- **Cause, as the issue said.** `.task` leaves the recorder off for a ride that comes back `.paused` (#175), and the auto-resume in the `.speed` case set `.active` without turning it on. `TrackPointRecorderFeature`'s `isRecording` guard then dropped every `.timerTick`.
- **Fix.** The auto-resume sends `.resumeRecording` (the same action a manual Resume sends), but only when the recorder isn't already running. A live auto-pause never stops the recorder, so the live path sends nothing new.
- **Test.** `resumedAutoPausedRideRecordsAfterAutoResume` (`ActiveRideFeatureStateMachineTests`) drains the buffer after one tick. Before the fix it failed with `isRecording == false` and `recorded.count == 0`.
- **Suite.** Full `CyclometerTests`, including `PersistenceClientTests` and `MapWidgetAccessibilityTests` (no hang this time): `TEST SUCCEEDED`, 1,904 unique cases. The new test and the live auto-resume tests (`movingAgainAutoResumes`, `autoResumeOpensANewSegment`, `motionResumesAnAutoPausedRide`) are in the log and pass.

### Follow-up plan: one pause path, one resume path (review findings 1–2, prepares #267)

The auto-resume does three of the five things a resume does (state, `isAutoPaused`, `zeroSpeedSeconds`, segment) and skips the other two (recorder, checkpoint). #392 was the recorder half, review finding 2 is the checkpoint half, and #267 would add a third caller that needs all five. So the auto-resume and `.resumeTapped` should share one helper, and auto-pause and `.pauseTapped` likewise.

- [x] 1. `private func resume(_ state: inout State) -> Effect<Action>`: `.active`, clears `isAutoPaused`/`zeroSpeedSeconds`, `beginTrackSegment`, checkpoint, `.resumeRecording`. `.resumeTapped` and the `.speed` auto-resume both call it. It's a helper, not `.send(.resumeTapped)`, so the resuming reading still counts toward max speed in the same reduce.
- [x] 2. `private func pause(_ state: inout State) -> Effect<Action>`: `.paused`, checkpoint, `.pauseRecording`. `.pauseTapped` calls it; `.autoPauseTriggered` sets `isAutoPaused` and then calls it. This restores the `.task` invariant `trackRecorder.isRecording == (recordingState == .active)`, and the `if !isRecording` from the first fix goes away.
- [x] 3. Tests: the three exhaustive auto-pause tests now also receive `.pauseRecording`. The new #392 test also checks the segment index (finding 3), and a new test covers the auto-resume checkpoint (finding 2).
- [x] 4. Full suite; update the PR.

Out of scope: #267 itself (the preference, Settings row, and its open questions). After this change, #267 only has to widen the guard on the `.speed` auto-resume.

#### Review

- **Done as planned, plus auto-end.** `.autoEndTriggered` now goes through `pause` too. A rider who cancels its Finish alert used to be left paused with the recorder running, and a kill while the alert was up resumed as stale `.active`. That makes `pause` truly the only pause path, so the `.task` invariant holds everywhere.
- **No test plumbing change.** `PersistenceClient.testValue.updateRideSummary` does nothing rather than failing, so the auto-resume tests that use it needed no change, despite the review's concern.
- **Tests.** Four exhaustive tests now also receive `.pauseRecording`: `autoPauseTriggersAtThreshold`, `autoPauseTriggeredPersistsImmediately`, `autoPausePreemptsAutoEnd` and the auto-end trigger test. New: `autoResumeCheckpoints` (finding 2). The #392 test also checks `segmentIndex == summary.trackSegmentIndex + 1` (finding 3). The six pause/resume suites pass: 74 tests. Full `CyclometerTests`: `TEST SUCCEEDED`, 1,907 unique cases.

---

# #390 — Stale BLE speed when the wheel sensor flaps; a stale zero auto-pauses a moving ride

Plan (spec: PRD §8.4 "never left staring at a stale value"; issue scope is authoritative):

- [x] 1. `SpeedFeature.staleDataWindow = .seconds(4)` replaces `fallbackDelay`. Doc comment: sensors notify ~1 Hz and `CSCCalculator` stays silent for at most `zeroThreshold` (3) frames on a healthy sensor (2 duplicates → nil, 3rd → 0; the re-prime after a stop is 1 nil), so 4 s is one interval of slack over the longest legitimate gap.
- [x] 2. `.bleSpeedReceived` (re)arms the watchdog (`cancelInFlight: true`) → `.bleFallbackTimedOut` → existing `fallBackToGPS` (guarded on `.bleWheel`, unchanged).
- [x] 3. `.reconnecting` / `.active` only record `connectionState`. `.disconnected` cancels the watchdog and falls back immediately (unchanged).
- [x] 4. Banner bound: `lastFallbackBannerAt: Date?`; `fallBackToGPS` switches the source every time but shows the banner only if none was shown in the last `fallbackBannerCooldown` (5 min, wall clock via `date.now`, as `expireHeldHR` does).
- [x] 5. Tests (SpeedFeatureTests): frames stop while `.active` → GPS + banner; stop with a healthy sensor (nil, nil, 0 at 1 Hz) → no fallback; first frame after fallback promotes; repeated flap cycles → one banner per cooldown, banner again after it. Rework the connection-timer tests to the watchdog.
- [x] 6. Test (ActiveRide auto-pause suite): 2026-10-07 replay → GPS before zero-tick 10, no `autoPauseTriggered`.
- [x] 7. Full suite; review section.
- [ ] 8. Commit + PR (awaiting go-ahead).

## Review

- **Cause.** The fallback timer ran off connection state: each `.reconnecting` restarted the 5 s timer and each `.active` cancelled it, so a link flapping every 1–5 s never let it fire. The last reading (including a `0.00`) held on screen, and auto-pause, distance and Avg/Max all read it.
- **Fix.** Every `.bleSpeedReceived` re-arms a 4 s `staleDataWindow` watchdog, cancelling the old timer explicitly (`cancelInFlight` cancels late, #412). On expiry the existing `fallBackToGPS` runs. `.reconnecting`/`.active` no longer touch the timer. `.disconnected` still falls back at once and now also disarms the watchdog. Promotion back is still the first real reading.
- **Banner.** `fallbackBannerCooldown` = 5 min of wall clock (`lastFallbackBannerAt`). The source switches on every fallback; the banner shows at most once per 5 min. Brian chose this over 1 min and a stability re-arm.
- **Tests.** SpeedFeature: silent sensor on a live link, each reading restarts the window, a flapping link doesn't drive the timer, a healthy stop (2.0, –, –, 0…, –, 1.5) stays on the sensor, round trip re-arms, banner cooldown, and a disconnect disarms the watchdog. ActiveRide: a 2026-10-07 replay switches to GPS at zero-tick 7 and never auto-pauses. Four connection-timer tests were replaced. The two shared-peripheral tests also assert `lastFallbackBannerAt`.
- **Mutants.** Restoring the `.active` cancel fails the flapping-link and replay tests. A 3 s window fails the healthy-stop test. A zero cooldown fails the cooldown test.
- **Suite.** `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`: `TEST SUCCEEDED`, 1,857 unique cases. Those two suites alone: `TEST SUCCEEDED`, 49. Every new test is in the log and passes.
- **Not done.** A sensor that stops notifying while stationary (rather than repeating its counter) would fall back at every stop. The 2026-10-07 sensor repeats, so this isn't handled. BLE.md §6.2 still says "banner shown" without the cooldown.

---

# #390 follow-up — Speed stale-data window is 5 s, not 4

#455 merged with a 4 s window. The #456 code review showed the calculator's longest silence on an unbroken link is 4 s, not 3: a single wheel turn at a stop re-primes and resets the duplicate count, so 0, –, –, –, 0. A 4 s window expires as that 0 arrives, so creeping at a light could flip speed to GPS and show the banner.

- [x] 1. `SpeedFeature.staleDataWindow` = 5 s; doc comment gives the re-prime + two-duplicate case.
- [x] 2. `healthySensorStopDoesNotFallBack` includes one wheel turn mid-stop. It fails at 4 s and passes at 5 s.
- [x] 3. BLE.md §6.2 "Why 5 s" and the test-matrix row.
- [x] 4. The 2026-10-07 replay still reaches GPS before auto-pause (zero-tick 8 of 10).
- [x] 5. Full suite; PR.
# #456 — Cadence holds a stale reading when the sensor link flaps

Plan (issue scope as approved; mirrors #390 / PR #455):

- [x] 1. `CadenceFeature.staleDataWindow = .seconds(4)` replaces `reconnectGraceDelay`; doc comment justifies it from the crank calculator's 3-frame silence. `CancelID.staleDataTimer`, `.staleDataTimedOut` replace the reconnect names.
- [x] 2. Every valid `.cadenceReceived` cancels and re-arms the watchdog; expiry clears `cadenceRPM`. A negative reading already clears and arms nothing.
- [x] 3. `.reconnecting` / `.active` only record `connectionState`; `.disconnected` clears at once and disarms.
- [x] 4. Tests: silent sensor on `.active` clears; flapping link with no readings clears; coasting (nil, nil, 0, 0…) doesn't; first reading after a clear shows; disconnect disarms. Replace the four grace-window tests; drain the watchdog in exhaustive tests; give clock-less stores a `TestClock`.
- [x] 5. BLE.md §6.2; full suite; review; PR.

## Review

- **Cause, as the issue said.** `.reconnecting` restarted the 10 s grace timer and `.active` cancelled it, so a flapping link never let it fire. The last cadence reading stayed on screen and in every track point (`ActiveRideFeature.swift:1350`).
- **Fix.** Every valid `.cadenceReceived` re-arms a 4 s `staleDataWindow` watchdog, cancelling the old one explicitly, and on expiry cadence clears to "--". `.reconnecting`/`.active` only record the state. `.disconnected` clears at once and disarms. `reconnectGraceDelay`, `CancelID.reconnectTimer` and `.cadenceReconnectTimedOut` became `staleDataWindow`, `.staleDataTimer` and `.staleDataTimedOut`, because "reconnect" no longer describes them.
- **Tests.** New: a silent sensor on a live link clears, each reading restarts the window, a flapping link doesn't drive it, coasting (85, –, –, 0…, –, 80) doesn't clear, the first reading after a clear shows and re-arms, and a disconnect disarms. The four grace-window tests were replaced. Exhaustive tests that send a reading drain the watchdog through `expireStaleData`. `makeTimedStore` and one ActiveRide crash-resume test now get a `TestClock`.
- **Mutants.** Restoring the `.active` cancel fails the flapping-link test. A 3 s window fails the coasting test.
- **Suite.** `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`: `TEST SUCCEEDED`, 1,858 unique cases. Those two alone: `TEST SUCCEEDED`, 49. Every new test is in the log and passes.
- **Not done.** A cadence sensor that stops notifying while coasting (rather than repeating its counter) would now show "--" instead of 0 when coasting. That's better than the old held pedalling rpm, but the 0 is lost. The window duplicates speed's 4 s (#455); once both are merged they could share one constant on `BLECSCClient`.
- **Merging with #455.** The code and BLE.md merge cleanly with `390-speed-stale-watchdog` (dry run). `tasks/todo.md` will conflict because both append at the end; keep both sections.
- **Code review: window raised to 5 s.** 4 s equalled the calculator's real longest silence on an unbroken link, not outlasted it: the first stroke after a stop re-primes and resets the duplicate count, so one crank turn mid-coast is re-prime + two duplicates before the next 0 (0, –, –, –, 0 = 4 s). The coasting test now includes that sequence; it fails at 4 s and passes at 5 s. Speed's 4 s (#455) has the same gap.

---

## #389 — Cadence and Directions detail sheets can go stale while open (W5, W9)

Fix once in `WidgetDetailModifier`: present a wrapper whose own `body` calls the detail builder, so whatever the
builder reads invalidates the open sheet directly (#144's fix, for every widget).

- [x] `WidgetDetail.swift`: `WidgetDetailContent` wrapper; `.sheet` presents it; doc comment
- [x] `cadenceSheetFollowsTheRideWhileOpen` (card unchanged, Pedaling vs Coasting follows)
- [x] `directionsMapSheetFollowsTheRideWhileOpen` (card unchanged, orientation button follows)
- [x] Frozen-value control fails each new test
- [x] Revert loop: builder in `.sheet` again, 20 fresh invocations
- [x] Fixed loop: 20/20 fresh invocations pass
- [x] Full `CyclometerTests`
- [x] Memory `sheet-builder-reads-go-stale` updated

### Review

- **Fix.** `WidgetDetailModifier` presents a private `WidgetDetailContent` whose `body` calls the widget's builder,
  so whatever the builder reads invalidates the open sheet itself. That covers W5 and W9, and any future
  `.widgetDetail` whose builder reads store state, with no widget changes. W8 gains nothing from it, and needs
  nothing: everything its sheet shows is a `MapWidget` input, so a change redraws the card as well as re-running
  the builder. That redraw is the path that masked the bug in #144; it only went stale with the card unchanged.
  The `metrics:` closures on the RideMetrics/HR/Elevation sheets are now redundant; left as they are.
- **Tests.** `cadenceSheetFollowsTheRideWhileOpen` (Pedaling vs Coasting "—" → "50% / 50%") and
  `directionsMapSheetFollowsTheRideWhileOpen` (orientation button "Heading up" → "North up"). In both, the card
  never changes. The frozen-value control fails both at the follow step.
- **Fresh-invocation loops** (own DerivedData, no compile cache, 3 cases counted in every run):
  - Reverted (`.sheet(isPresented:content: detail)`): Cadence failed 2/60. In both, the open sheet read only
    Avg/Max Cadence for the full 6 s, never getting past its first partial build. Directions: 0/60.
  - Fixed: 0/100 for all three sheet tests.
- **What that does and doesn't show.** The revert rate here is ~1 in 30, well below #144's ~1 in 7, and two
  failures is thin evidence: by chance alone, both would land in the revert runs ~14% of the time. The fix rests
  mostly on being the same mechanism #388 proved for RideMetrics. The Directions test never reproduced the bug.
  It pins the behaviour (the frozen control fails it) but isn't evidence the bug existed there. The live map
  likely keeps the sheet's host updating on its own. [Likely]
- **Suite.** `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`: `TEST EXECUTE
  SUCCEEDED`, 1,864 unique cases, 0 failed. Those two alone: 49, 0 failed.

---

## Dashboard watermarks on a shared time axis

Plan: `~/.claude/plans/precious-stargazing-wren.md`. Branch `fix/watermark-time-axis`. From the 2026-10-24 ride
(IMG_5589): W1 drew the 11:29–11:45 stop, W5 didn't — the watermarks plot by sample index, and cadence had no
samples while its sensor slept (speed had GPS fallback).

- [x] `Watermark` helper: shared window + time buckets, runs broken at silences > 2 min
- [x] `ActiveRideFeature.State`: `watermarkWindow` + four `…Watermark` series; remove the index-bucket versions
- [x] W1 / W5 / W4 / W17–W18 charts plot against time over the window; previews incl. "Sensor gap"
- [x] Build (app target `BUILD SUCCEEDED`); hand to Brian to run on device
- [x] Tests: `WatermarkTests` (12, incl. this ride's regression); HR watermark test rewritten; the speed/cadence
      count tests removed (properties gone, covered by `WatermarkTests`); snapshot call sites on `asWatermark`
- [x] Snapshots: existing references unchanged (evenly spaced data draws the same against time); new
      `testCadenceTwoByOneSensorGap` records the break
- [x] Review follow-ups: lone points (a run of one) draw as a `Spacing.watermarkDot` dot, per Brian — Watch HR
      via HealthKit lands minutes apart and drew no trace at all; W18 reads the window only without a route
      profile (`aNewSampleDoesNotRerenderRouteElevationOnARoute` caught the redraw); new
      `testHeartRateWidgetSparseWatchReadings`
- [x] Full suite on the final tree: `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`
      `TEST EXECUTE SUCCEEDED`, 1,879 unique cases, 0 failed; those two alone `TEST EXECUTE SUCCEEDED`, 0 failed
## #406 — A resumed ride forgets it finished its route

Persist `navigation.isRouteComplete` with the ride's route progress and restore it on resume (#197's path).

- [x] `Ride.isRouteComplete` (declaration default), `RideSummaryUpdate`, `summarySnapshot`, `apply`
- [x] Checkpoint writes it; `State(resuming:)` restores it
- [x] Extend the #197 persistence, checkpoint, resume and migration tests
- [x] Pipeline: a ride killed after finishing relaunches finished, and riding past the end isn't off route
- [x] Pipeline: a ride killed mid-route still completes after the relaunch
- [x] Revert check: the new pipeline test fails without the restore
- [x] Full `CyclometerTests`

### Review

- **Fix.** `isRouteComplete` takes `routeProgressMeters`'s path: `Ride` (declaration default `false`, so older rows
  migrate as unfinished), `RideSummaryUpdate`, `summarySnapshot`, `apply`, the checkpoint, and `State(resuming:)`.
  `routeLoaded` doesn't reset it, so it survives `.task`'s reload. `nextManeuverIndex` comes back 0, but W9, its only
  reader, shows a turn only with a distance, which is nil while complete. So nothing on screen changes.
- **Tests.** The #197 persistence, checkpoint, resume and migration tests now cover the flag.
  `finishedRideRelaunchesFinished` (pipeline: real store, GPX fixture) finishes 10 m short of the end, checkpoints, is
  killed and relaunched, then rides 60 m+ past the end for six fixes. `killedRideRelaunchesStillNavigating` now also
  checks that a ride resumed mid-route starts unfinished and still finishes (AC 3).
- **Revert check** (restore line removed, fresh DerivedData, no compile cache): the new pipeline test failed on
  `isRouteComplete`, `routeProgressFraction == 1` (twice) and `isOffRoute == false`. The issue's off-route claim
  ([Likely; not reproduced]) is now reproduced. The resume unit test failed too; the mid-route test passed.
- **Suite.** `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`: `TEST EXECUTE
  SUCCEEDED`, 1,866 unique cases, 0 failed. Those two alone: 49, 0 failed.
- **Not done.** Completion is saved only at the next checkpoint (30 s) or pause, the same as progress. A kill within
  that window after finishing still relaunches unfinished. Writing a checkpoint on completion would close it.

---

## #365 — Finish slides the dashboard down (on `brian/fixSafeAreas`)

Mechanism, measured per frame on the sim (2026-10-25). A zoom dismissal with no source (the accessory goes at
Finish) scales the root `_UIHostingView` to ~0.915. `UIKitTabBarController` computes its insets in that scaled frame
(t24.3 b0) and never again. Keeping the strip up as the zoom target avoids it, but UIKit's zoom completion, and so
`onDismiss`, lands ~0.63 s after the collapse looks done, so the strip lingers. A cover-vertical dismissal scales
nothing. Setting the cover's `preferredTransition = .coverVertical` after it's on screen is honored.

- [x] `DashboardFinishTransition`: from the Finish alert on, the cover's transition is cover-vertical. Cancel restores
      the zoom. Re-applied after the cover opens, for an auto-end alert raised while minimized.
- [x] Strip back to main's rule (gone at Finish); `dismissingRide` removed
- [x] S10 still waits for `onDismiss` (`pendingRideSummary`); comments say why, without the disproved mechanism
- [x] Reducer test updated; app and test target build
- [x] ~~First device run~~: top safe area broken again. SwiftUI re-ran the cover's content closure (it read
      `finishAlert`), re-applied `.navigationTransition(.zoom)` and replaced the slide a frame later
- [x] Fix: the store is read in `DashboardFinishTransition`'s own body, so the closure never re-runs
- [x] Sim drive on the shipped code: Finish slides, nav bar 62 before/after; Finish → Cancel → Resume → minimize
      zooms into the strip, reopen, Finish slides, nav bar 62
- [x] Brian ran it on device (same two flows): "Perfect". Auto-end while minimized not driven
- [x] Tests

### Review

- **Root cause.** #365 is UIKit's zoom dismissal. With no source to zoom into, it scales the root host view, and the
  tab bar controller computes its insets in that scaled frame and never again. Finish removes the accessory, so the
  zoom has nothing to land in. Finish now dismisses cover-vertical, which scales nothing. Zoom open and drag-to-minimize
  are unchanged.
- **Why not the two earlier branches.** fix/365 heals the insets after the fact, so the stale frames show first: the
  jank. The Codex branch kept the accessory as the zoom target until `onDismiss`, but UIKit's zoom completion lands
  ~0.63 s after the collapse looks done, so the strip lingered.
- **Suite.** `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`: `TEST EXECUTE
  SUCCEEDED`, 1,864 unique cases, 0 failed. Those two alone: 49, 0 failed.
- **Not covered.** Auto-end while the dashboard is minimized (the alert is up as the cover opens) is handled by
  re-applying after the opening, but no drive or device run has exercised it. No automated test covers the
  transition. The sim drives were throwaway.

---

## #439 — Extract NumericEntryRow and split SettingsView into section views

Plan: `~/.claude/plans/streamed-wishing-sunbeam.md`. No visual, copy or behaviour change. Deviations from the issue's
API sketch (approved): the row takes `text: Binding<String>` rather than `text` + `onChange`, and `errorMessage: Text?`
so the wheel message (`LocalizedStringResource`) and the HR errors (`String`) keep their own line-wrapping (#430).
Cadence Zones (#79, after the issue was filed) gets a section too.

- [x] `NumericEntryRow` in `UI/Components/NumericEntryRow/`: owns its `@FocusState`, commit-on-blur and keyboard Done;
      previews for placeholder, valid, error (light + dark)
- [x] `SettingsView` is a thin `Form` of `GeneralSection`, `HRZonesSection`, `CadenceZonesSection`, `AboutSection`;
      no `@FocusState`
- [x] `NumericEntryRowSnapshotTests`: placeholder, valid, error × light/dark; PNGs opened
- [x] App and test target build
- [x] Brian runs it ("never seen 2 done buttons"): one Done per field; Done and tap-elsewhere commit; out-of-range caption
- [x] `SettingsSnapshotTests` zero diffs (en, and `-testLanguage de`); `SettingsFeatureTests` unchanged; full suite

### Review

- **Settings unchanged.** `SettingsSnapshotTests` 7/7 against the existing 14 references, with nothing rewritten on
  disk, in en and under `-testLanguage de -testRegion DE`. `SettingsFeatureTests` 33/33, unchanged.
- **New row.** `NumericEntryRowSnapshotTests` recorded 6 references, each opened (placeholder, valid, error; light and
  dark), then 3/3 in en and de. Added to CI's snapshot skip list (review), like every other snapshot suite.
- **Done.** Per-row keyboard toolbar gated on the row's own focus; Brian has never seen two Done buttons, so the
  screen-level fallback wasn't needed.
- **Suite.** `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`: `TEST SUCCEEDED`,
  1,884 unique cases, 0 failed. Those two alone: 50, 0 failed.
- **Not covered.** Whether removing a focused row still sends a commit wasn't checked; it's a no-op either way (the
  preset has already cleared the draft), and `SettingsFeature`'s comment no longer relies on it.

---

## #267 — Resume When Moving: let motion resume a manually paused ride

Plan: `~/.claude/plans/cached-stirring-widget.md`. Off by default. Decisions (Brian, planning): a manual pause can be
resumed by motion only after the ride has been seen stopped (≤ `stationarySpeedMPS`) since the pause, so a Pause
tapped while coasting holds; the toggle doesn't depend on Auto-pause (OQ1); label "Resume When Moving", with a
caption in the row (OQ2/OQ3).

- [x] `AppPreferences.isResumeWhenMovingEnabled` (default false, `decodeIfPresent`)
- [x] `SettingsFeature` read-through + `resumeWhenMovingChanged`; `SettingsView` row with caption under Auto-pause
- [x] `ActiveRideFeature`: `hasStoppedWhilePaused`, `.speed` guard, cleared in `resume`
- [x] UX.md §S12, DataModel.md §3.6
- [x] App builds
- [ ] Brian runs it on device — not yet; no ride at 9 PM. Walking (≥ 1.0 m/s) exercises the same path
- [x] Tests: auto-pause/resume, track segment, Settings, AppPreferences; snapshots re-recorded and opened (en + de); full suite

### Review

- **Targeted.** 121 unique cases across the auto-pause, auto-pause threshold/replay, track segment, Settings,
  AppPreferences, ride-end and Live Activity suites; 0 failed. Six new cases, all found in the log by name.
- **Mutations.** Dropping the stop check failed `pauseTappedWhileCoastingHolds` and `invalidFixDoesNotCountAsAStop`;
  ignoring the preference failed only `manualPauseHoldsWithoutThePreferenceAfterAStop`. The old
  `motionDoesNotResumeAManuallyPausedRide` passed under that mutation: it never stops first, so it couldn't tell.
- **Beyond the plan.** `invalidFixDoesNotCountAsAStop`: a nil displayed speed (negative GPS speed) doesn't arm.
  Auto-pause does count nil seconds as stopped, but it needs ten in a row. One dropout right after a Pause tapped
  while coasting would otherwise arm the resume.
- **Snapshots.** All 7 `SettingsSnapshotTests` (14 PNGs) moved as expected. Re-recorded with
  `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed`. Opened default, full height dark, Live Activities off, custom wheel
  invalid dark and HR invalid light; byte check shows none flat. 7/7 in en and under `-testLanguage de`.
- **Suite.** `CyclometerTests` without `PersistenceClientTests`/`MapWidgetAccessibilityTests`: `TEST SUCCEEDED`,
  1,888 unique cases, 0 failed. Those two alone: 50, 0 failed.
- **Not covered.** Device behaviour. The Simulator may report a fixed location as no speed, which by design never
  arms the resume [Guessing], so walk it on a phone.

---

# #452 — Delete a just-finished ride from S10

Plan: `~/.claude/plans/keen-bouncing-papert.md`. Decided with Brian: a trash button in the nav bar's leading slot, and
one rule for every delete — the ride's Health workout goes with it, from S10 or S14's swipe.

- [x] `HealthKitClient.deleteWorkout`: route, distance and energy samples, then the workout, by sync identifier; share-authorized types only
- [x] `RideHealthWorkout.deleteRide`: under `healthWorkoutGate`; Health first, then `persistenceClient.deleteRide`
- [x] `RidesFeature.deleteRecordedRide` goes through it
- [x] `RideSummaryFeature`: `deleteTapped` (loaded only) → alert → `delegate(.deleteRide)`
- [x] `RideSummaryView`: leading trash toolbar item, `cyDestructive`, disabled until loaded; "loading" preview
- [x] `AppFeature`: delegate → `rideSummary = nil` (no rename) → `rides(.deleteRecordedRide)`
- [x] UX.md §S10 / HKWorkout / §S14
- [x] Tests written: RideHealthWorkout (order, failure, no share, gate), RideSummaryFeature, presentation, RidesFeature
- [x] Brian runs it (sim/device): delete from S10; History swipe; Health shows no workout
- [x] Unit tests

## Review

- **Build.** `build` and `build-for-testing` succeed; no new warnings in the touched files.
- **Brian's run.** Looks good.
- **Suite.** `CyclometerTests` without `PersistenceClientTests`: `TEST SUCCEEDED`, 1,890 unique cases, 0 failed, the
  10 new ones among them. S10's three snapshot references passed unchanged. `PersistenceClientTests` alone: 47, 0 failed.
- **Plan correction.** The plan said toolbar items don't render in iOS 27 snapshots. They do (memory
  `snapshot-toolbar-not-rendered`). S10's snapshots render `RideSummaryList` without a `NavigationStack`, so the new item
  still can't appear there and the references shouldn't move.
- **[Likely], unverified.** `deleteObjects(of:predicate:)` succeeds with a count of 0 when nothing matches, e.g. a ride
  whose workout was skipped as another source's duplicate. The live client logs the count for each type.

### #452 review (`/code-review xhigh --fix`)

- **Fixed by the review, committed as `5d71e6c`.** S14 filters rides that are mid-delete out of every read, because a delete can wait behind a
  backfill. `deleteWorkout` treats `errorNoData` as 0 deleted. The gate comment is corrected, and an always-true check
  was dropped.
- **Fixed after, at Brian's call.** `deleteRide` no longer checks Workouts share before Health. The client already checks
  share access type by type, so distance and energy samples go even with Workouts off.
- **Skipped.**
  - The S10 delete can race that ride's thumbnail capture, which then stops the batch. History deletes already had
    this race, and the fix belongs in `RideMapThumbnail.backfill`.
  - A delete waits for a backfill's whole batch.
  - If the Health delete succeeds and the ride delete then throws, the ride comes back without its workout.
- **Suite.** 1,891 unique cases, 0 failed. `PersistenceClientTests` alone: 47, 0 failed.

---

# #476 — A ride deleted mid-capture stops the map-thumbnail backfill

Found in #452's review. `saveMapThumbnail` throws `rideNotFound` for a ride deleted while it rendered. The batch
`break`s on it, so older rides missing a thumbnail wait until the next launch or Finish.

- [x] `RideMapThumbnail.backfillNow`: a `rideNotFound` capture is logged and skipped, like `RideHealthWorkout.settle`;
  any other error still ends the batch
- [x] Test: `RideMapThumbnailTests.deletedRideDoesNotEndBatch`

## Review

- **Mutation check.** With the new `catch` removed, `deletedRideDoesNotEndBatch` fails. Restored, `RideMapThumbnailTests` passes 15/15.
- **Suite.** On `main` after #452's merge: 1,892 unique cases, 0 failed. `PersistenceClientTests` alone: 47, 0 failed.
  A plain `' passed'` count read 1,890 because two result lines were split by interleaved `IDESchemeActionSDKRecord`
  log lines. Both cases had passed. Join lines before counting.
- **Not covered.** Nothing visible to check on device: the bug only left placeholder rows until next launch.

---

# #203 — On-device route narrative (Apple Intelligence)

Plan approved. S20's Summary section gets a number-free paragraph from `FoundationModels`. It's generated at import
plus a backfill, the same way the OSM surface lookup works, and stored on `Route`. Without Apple Intelligence, S20 is unchanged.

- [x] `RouteTerrain.gradeProfile` extracted; `analyze` uses it
- [x] `RouteNarrative.swift`: input (histogram, climb positions), prompt, instructions, validator
- [x] `RouteNarrativeClient` (live `FoundationModels`; inert test/preview)
- [x] `Route.terrainNarrative`, `RouteSummary.narrative`, `saveRouteNarrative`
- [x] `RoutesFeature.resolveMissingNarratives` + `.narrativeResolved`
- [x] `RouteSummarySection` row
- [x] Docs: UX §S20, PRD §8.6 / §12 / changelog
- [x] Build; hand over to Brian to run
- [x] Tests: `RouteNarrativeTests` (sections, words, answer rules), `RoutesFeatureTests` narrative cases,
  `RoutePersistenceTests` round trip, `RouteSchemaMigrationTests` nil column, `RouteDetailSnapshotTests` reference

## Notes

- **The prompt shape changed after probing the real model.** I ran the on-device model from a macOS script over hilly, flat and punchy inputs.
  - With one gradient histogram for the whole route, it invented positions ("the final third drops gently" on a flat route) and put the hardest climb in the wrong third. The input is now **per third**, put into words in code, and a route that's the same end to end is said once.
  - Asked for a paragraph, it answered in lower case, one clause per line. The output is now `@Generable` sentences (structure only, no terrain enum), tidied and joined by `RouteNarrative.paragraph`.
  - Sampling is the default rather than greedy, because a rejected route is asked again next launch and greedy would repeat the same rejected answer.
- **Thirds became terrain sections (Brian's call, after a probe).** Thirds kept positions right but cut across climbs. A
  length-based count was considered and dropped: a fixed 2–3 sentences can't carry more sections, and the model drops
  facts when a sentence holds two. The route now splits at its climbs and the stretches between them (thirds when there
  are none), merges alike neighbours, and caps at five sections by joining the shortest neighbouring pair with its parts
  in order. The sentence count is exactly the section count, set per request with a `DynamicGenerationSchema`, because a
  static `@Generable` count let the model pad one section into five sentences.
  - End to end, with the real `RouteNarrative.swift` compiled into a macOS probe over synthetic routes (Summit Climb, back-half
    climbs, short sting, flat, climb-then-flat, six climbs, punchy), every climb was in the right place in riding order.
  - Six climbs ran to 457–690 characters, so the cap is 600 (4 of 5 runs passed); the other routes ran 42–410.
  - Folding a climb into a recomputed spread ("mostly flat, including a Cat 4 climb") made the model leave out every climb, which is why
    merged sections keep their parts.
- **Residual risk.** Wording can still drift ("the path twists"). The validator catches figures, not invented adjectives.
- **Verification.** The first full local run hung for 2 h 20 min on the PersistenceClientTests × MapKit deadlock (sampled:
  main in `MapEngine::~MapEngine`, 19 pool threads in `makeLiveClient()`). The rerun with that suite skipped passed:
  2,179 passed, 11 skipped. The suite alone then passed 47/47.

---

# #447 — Paging dots down to the ride controls' bottom edge

Plan: `~/.claude/plans/validated-zooming-sphinx.md`

- [x] `RideDashboardView`: dots and ride controls share one bottom-aligned row; the `cornerMd` offset moves onto the row
- [x] Build; hand over to Brian to run
- [x] Docs: UX §S05 Multiple pages, Structural Zones, Dashboard Paging
- [x] Tests: `CyclometerTests` (no snapshot covers this view)

## Review

- Brian checked it on the sim: the dots sit flush with the buttons' bottom edge.
- The `-cornerMd` bottom padding moved from `rideControls` onto the shared row. Negative padding shrinks the layout
  frame, so leaving it on the buttons would have lined the dots up 12 pt above the visible buttons.
- Open: there's no page cap, so about 9+ dots reach Finish while paused. The buttons draw on top and keep their
  touches. UX §S05 said the dots show "when there are multiple pages", but the code always shows them. Brian:
  code wins. UX now says always visible, one dot per page, even for one page.
- Verification: `CyclometerTests` without PersistenceClientTests passed 2,179, 0 failed. PersistenceClientTests alone
  passed 47/47.

---

# #393 — Heart Rate sheet keeps time in zone across a crash resume

Plan: `~/.claude/plans/functional-zooming-koala.md`

- [x] `HeartRateSecondsTally.add(secondsByBPM:)` — sums a histogram; exact because a Watch hold never crosses a segment
- [x] `ActiveRideFeature`: `seedElevation` → `seedFromSavedTrack` (one fetch); sends `.elevationSeeded` and new `.heartRateSeeded`
- [x] Tests: resume path matches `secondsByBPM(saved + recorded)`; a seed after live seconds adds to them
- [x] Build; hand over to Brian to run
- [x] Tests: `ActiveRideFeatureHRDropoutTests`, `ActiveRideElevationTests`

## Review

- Saved and live tallies are summed rather than replayed together: exact, since a resume always opens a new segment
  and a held Watch reading never crosses one.
- One `fetchTrackPoints` now feeds both resume seeds (`seedFromSavedTrack`), instead of reading the track twice.
- Verification: `ActiveRideFeatureHRDropoutTests` + `ActiveRideElevationTests` passed 23, 0 failed.

---

# #399 — One bucket-average helper for the dashboard series

Plan: `~/.claude/plans/greedy-launching-spring.md`

- [x] `Models/TimedSample.swift`: protocol + `buckets(to:)` + `bucketAveraged(to:)`
- [x] Conform `SpeedSample`, `AltitudeSample`, the three chart `Point`s; delete the old copies
- [x] Move `RideSpeedChart.elevationPoints`, HR/Cadence `downsampled`, `PaceTrace.runs` onto it
- [x] `TimedSampleTests`: partition 1…4000 × {60, 120}; means; prove it bites on the Cadence formula
- [ ] Build; hand over to Brian to run
- [ ] Targeted tests + chart snapshots

## Review

- Six copies, not four: Cadence's chart and `PaceTrace.runs` also sliced by hand. Cadence still had the #140
  floating-point edges and dropped the newest sample at 160 counts in 1…4000 (×{60, 120}); now fixed.
- HR and Cadence keep `downsampled` as a one-line forwarder: two call sites each, same resolution.
- Partition test failed 160× against Cadence's old formula, then passed; `TimedSampleTests` + `SpeedFeatureTests`
  24 passed, 0 failed.
- Not yet run: `RideMetricsTests`, `HeartRateMetricsTests`, `ElevationMetricsTests`, chart snapshots, AddWidgetSheet.
# #397 — Resume seed fetches only the columns it replays

Plan: `~/.claude/plans/greedy-launching-spring.md`

- [x] Measure: 18k points, full fetch vs dictionary fetch (throwaway); go only if ≥ ~1.5× faster
- [ ] `TrackSample` protocol + `TrackSampleDTO`; `TrackPointDTO` conforms
- [ ] `Seed(savedTrack:)`, `secondsByBPM`, `HeartRateSecondsTally.add` generic over `TrackSample`
- [ ] `PersistenceClient.fetchTrackSamples` (live dictionary fetch, test, mock); shared sentinel helper
- [ ] `seedFromSavedTrack` uses `fetchTrackSamples`
- [ ] `PersistenceClientTests` case: samples == full fetch mapped; unknown id empty
- [ ] Build; hand over to Brian to run
- [ ] Targeted tests

## Review

- Stopped at the gate. Simulator, Debug, 18,000 points, median of 7, three runs: full fetch 42.7 / 44.0 / 47.8 ms,
  dictionary fetch of the 6 columns 32.7 / 33.9 / 35.8 ms — **1.29–1.33×**, about 10 ms saved.
- The issue's 3 columns became 6 after #393 (HR seed reads bpm, source and timestamp too), which is most of why the
  gain is small: SQLite still reads every row, and row materialisation, not column count, dominates.
- Recommendation: close #397 as not worth a second track-point read path. Nothing below the gate was built.

---

# #398 — W14–W16 re-render only when their number changes

Plan: `~/.claude/plans/greedy-launching-spring.md`

- [x] Tests first: stopped tick and flat moving tick leave W14–W16 un-invalidated; a climb invalidates W14
- [x] Confirm the new negative cases fail on current code
- [x] `ElevationTracker` → `@ObservableState`; ascent/descent stored, set by `updateTotals()`
- [ ] Build; hand over to Brian to run
- [ ] Targeted tests + AddWidgetSheet snapshot

## Review

- `ElevationTracker` is `@ObservableState`; ascent/descent are stored, set by `updateTotals()` on a recorded or
  seeded change. An in-place mutation keeps the tracker's `_$id`, so `\.elevation` observers aren't notified;
  only changed properties are.
- New tests failed 7 ways on the old code (every card on a stopped and a flat tick, W15 on a climb); 4/4 pass after.
- Not yet run: `ElevationTrackerTests`, `AltitudeReanchorReplayTests`, `ActiveRideElevationTests`, AddWidgetSheet snapshot.

---

# #401 — W1 Speed: VoiceOver reads the trend

Plan: `~/.claude/plans/greedy-launching-spring.md`

- [x] Tests first: above (existing test's strings), below, even / no reading — at 1×1, 2×1, 2×2
- [x] Confirm above/below fail and even/no-reading pass on current code
- [x] `SpeedWidget.accessibilityValue`: "above average" / "below average" after the speed
- [x] UX.md §W1 trend bullet
- [x] W5 Cadence too (Brian): same words, its own trend rule; HR already reads "rising"/"falling"
- [ ] Targeted tests; hand over for a VoiceOver check

## Review

- W1 and W5 read their ▲/▼ as "above average" / "below average" straight after the value, from the same `trend`
  that draws it, so threshold and no-reading cases match by construction. W4 already read "rising"/"falling".
- `widgetIsOneButton` hard-coded W1's old string; its live element already read the new one.
- Above/below cases failed before the change; `WidgetAccessibilityTests` 68 passed, 0 failed after.

---

# #461 — W19 Distance Remaining and W20 ETA

Plan: `~/.claude/plans/lively-herding-pike.md`

- [x] `NavigationFeature.State.remainingDistanceMeters`, by `routeProgressFraction`'s rules
- [x] W19/W20 adapters (`RouteProgressDashboardWidgets.swift`), views with previews, catalog
- [x] ETA: `TimelineView` each second so a stop moves it; 12 h → "3:42" + "pm", 24 h → "15:42"; "—" once complete
- [x] Tests: remaining (no route, TBT off, mid, off-route hold, complete, loop wrap), arrival, clock face, VoiceOver
- [x] Snapshot suites written; UX.md §W19, §W20, §S08
- [x] Build
- [ ] Hand over to Brian to run
- [x] Targeted tests; record + look at W19/W20 references

## Review

- The second lap of a loop is only the wrap case: `isRouteComplete` is terminal, and matching stops once it is set.
  `total − progressMeters` counts the wrapped lap down with no extra logic.
- The first run caught the 24-hour face reading "9:05". `.defaultDigits` drops the leading zero a 24-hour clock keeps,
  so a 24-hour cycle now uses `.twoDigits`.
- `AddWidgetSheetSnapshotTests` leaves the Route section out (live `Map`), so its references don't move.
- 150/150 across NavigationFeature, RouteProgressWidget, WidgetAccessibility, both new snapshot suites and
  AddWidgetSheet. All 11 new PNGs checked by eye: none blank, "pm" on the digits' baseline.

### #486 review follow-up

- [x] W20 reads "—" until 60 moving seconds (`ETADashboardWidget.settlingSeconds`): the first seconds' average gave arrivals hours out
- [x] W20's `TimelineView` ticks only while there is an arrival (`EverySecondSchedule`), one schedule type so the sheet's identity holds
- [x] VoiceOver says why "—": "No route" / "Turn-by-turn off" / "No reading" (`RouteProgressReading`)
- [x] Clock face from the locale's own `jmm` pattern, day period removed: "9:05" US, "09:05" UK, "9.05" Finland — replaces the forced two-digit hour
- [x] Map-sheet duplication filed as #487
- 153/153 targeted. fr_CA's pattern turned out to be "HH:mm", not "HH 'h' mm" as I'd assumed; test dropped
- Not verified: the schedule restarting when an arrival appears while stopped — needs a look on the simulator

### #486 CI fix

- [x] CI red on 387722e: `AddWidgetSheetTests` (two hardcoded Route lists) and `DashboardLayoutTests` (factory must show
      every widget at every size) didn't know W19/W20. `main` green
- [x] Route lists updated; W19 at row 4 right and W20 at row 5 left of the Elevation showcase page (Brian chose)
- [x] Local run blocked: the simulator's launchd spawned nothing until the Mac rebooted — CI verified instead: 1803
      passed on eee5b0b, but the job hit its 30-min timeout twice (build 21 min on a slow runner)
- [x] `timeout-minutes` 30 → 45, comment updated with today's timings (Brian, option 1)

---

# #487 — One map-sheet builder for W8, W9, W19 and W20

Stacked on `feat/461-distance-remaining-eta` (#486 is open, and W19/W20 only exist there).

- [x] Move `Store.liveMapSheet` from `RouteProgressDashboardWidgets.swift` to `MapDashboardWidget.swift`, next to
      `mapSheetRoute`, internal
- [x] `LiveMapSheet.placeholder` in `MapWidgetView.swift`; W9/W19/W20 `detail` defaults use it
- [x] W9's adapter: `detail: { store.liveMapSheet }`
- [x] W8: left as is (Brian, option 1) — `MapWidget` builds its sheet from the values it already draws; #487's AC
      to be reworded
- [x] Build
- [x] `DirectionsDashboardWidgetTests`, `WidgetAccessibilityTests`, `MapWidgetAccessibilityTests`, Directions/
      DistanceRemaining/ETA snapshots: 101/101, every suite non-empty
- [ ] Hand over to Brian to run

## Review

- `LiveMapSheet(` now appears three times: `store.liveMapSheet` (W9, W19, W20), `.placeholder`, and W8's own.
- No reference image moved: the sheet is never drawn by a card, and the placeholder is the same empty sheet.

---

# #462 — W21 Time to Sunset

Brian's answers: h:mm; "—" not "--"; VoiceOver says why it's empty; showcase row 5 right on the Elevation page;
last in S08's Ride 1×1s; no Sketch check.

- [x] `Models/Sunset.swift`: NOAA solar-position sunset (zenith 90.833°, no elevation) for a coordinate and
      a calendar day, rounded to the minute as NOAA publishes it; nil for polar day/night
- [x] `Sunset.countdown(now:coordinate:calendar:)`: the earliest of yesterday's and today's sunset still ahead
      (a high-latitude sunset can fall after midnight), else `.passed`; `.noFix` without a coordinate; `.noSunset`
      at polar day/night
- [x] `ActiveRideFeature.State.sunsetFix`: the latest fix, taken at most once a minute in `.locationUpdated`,
      so W21 re-renders once a minute, not once a fix
- [x] `SunsetDashboardWidget` (id `sunset`, 1×1, `.ride`), `TimelineView(.everyMinute)` — exact because the sunset
      is minute-rounded; tap opens `store.liveMapSheet`
- [x] `SunsetWidget` view + previews (countdown, after sunset, no fix; light/dark)
- [x] Catalog line; `AddWidgetSheetTests` Ride lists; factory showcase placement
- [x] Tests written: NOAA cases (values from NOAA's own calculator JS run in node), both hemispheres, solstices/equinox,
      polar day/night; countdown across midnight and a time-zone change; reducer throttle; accessibility; 6 snapshots
- [x] UX.md §W21, §S08 Ride list, header line
- [x] Build (app + tests)
- [x] Hand over to Brian to run — "looks right"
- [x] Record the 6 snapshots (checked: "1:12", and "—")
- [x] Full `CyclometerTests` less `PersistenceClientTests` (#480): 2251 passed, 2 failed — fixed below; then Sunset,
      Sunset snapshots, S08 catalog snapshot and `PersistenceClientTests` alone: 74/74, every suite non-empty

## Review

- The Reykjavik test was wrong, not the code: at 00:04 on the 22nd the 21st's sunset has set and the 22nd's (00:04 on
  the 23rd) is ahead, so near midsummer it never reads "—". Test and UX.md now say so.
- S08's catalog reference re-recorded: the only change from main is W21 beside Grade. It reads "—" there, as W19 and
  W20 do, because the sample ride has no fix; a sample countdown would tie the reference to the wall clock.
- No other exhaustive store needed `sunsetFix`: the six that assert `coordinate` were the lot.
- NOAA values come from NOAA's own `main.js` (`calcSunriseSetUTC`, two passes, minute-rounded), run in node.


### #490 review (`/code-review xhigh --fix`)

- [x] Fixed: a day's sunset is the one whose solar noon falls on it, so Samoa/Tonga/Kiritimati (clock a day ahead of
      the sun) read "—" after sunset instead of counting to tomorrow's; the time-zone test used Tokyo and expected the
      bug, now Chicago, plus Apia; `SunsetFix.isFresh` two-sided for a clock set back; `utcMinutes` doc; W21 in
      `MapDashboardWidget`'s caller lists; VoiceOver reuses `spokenElapsed`; `Sunset/` in TCA.md §8
- [x] `SunsetTests` 23/23 (review ran it)
- Skipped: refresh `sunsetFix` by distance instead of time (design change, small saving); no-fix and after-sunset
  snapshots are identical images (kept: one per state)

### W21 sunset icon (Brian, after review)

- [x] `sunset.fill` in the lower right, `.title2`, `cyTextSecondary`, inset `Spacing.sm`; drawn in every state, hidden
      from VoiceOver by `widgetDetail`; UX.md §W21
- [x] Brian ran it: "looks good"
- [x] Re-recorded the 6 W21 snapshots and S08's catalog; the catalog's pixel diff against the last commit is only the
      icon (73×59 pt-px box, light and dark)
- [x] Sunset, Sunset snapshots, S08 catalog snapshot, WidgetAccessibility: 107/107, every suite non-empty

---

# #463 — W22 Climb: current and next climb on the route

From main (Brian), so it conflicts with #490 in the catalog, S08 lists and UX.md until that merges. Brian chose: the W5
2×1 arrangement; climbs from stored `Route.terrain`; showcase on the Elevation page, row 5. No W22 frame in Sketch.

- [x] `RouteClimb` + `ClimbReading.at(progressMeters:climbs:)` in `Models/RouteClimb.swift`
- [x] `NavigationRoute.climbs` from `detail.summary.terrain`, profiles from `RouteTerrain.gradeProfile` at load
- [x] `NavigationFeature.State.climbReading`
- [x] `ClimbWidget` view + previews; `ClimbDashboardWidget` adapter (tap → Elevation sheet)
- [x] Catalog, factory showcase (Elevation page row 5), `AddWidgetSheetTests` Route lists
- [x] Tests: `ClimbReadingTests`, `NavigationFeatureTests`, accessibility, 10 snapshots
- [x] UX.md §W22, §S08 Route list, header line
- [x] Build (app + tests)
- [x] Hand over to Brian — "looks right"
- [x] Recorded the 10 W22 snapshots (checked: profile behind, ridden darker, stats on the baseline, "—")
- [x] Full `CyclometerTests` less `PersistenceClientTests` (#480): 2246 passed, 0 failed, every new suite present;
      `PersistenceClientTests` alone: 47/47

## Review

- The S08 catalog reference didn't move: its image ends before the Route section, so W22 there is unpinned (as W19/W20).
- Climb distances need no conversion: `Climb.startMeters` is a sample index × the resample spacing, which is distance
  along the same polyline `cumulativeDistances` measures; `ClimbReadingTests` pins a climb's top to the road's elevation.
- "To climb" reaches exactly 0 at the top because the ride re-runs `RouteTerrain.gradeProfile` at load, the pipeline
  the stored climb was found on. If that pipeline changes, stored climbs would sit on a different profile until
  re-analysed; `RouteClimb` drops one that falls off the profile rather than misplacing it.

### #493 merge with main (#490 landed)

- [x] Merged `origin/main` (no rebase, so no force push). Conflicts were W21 and W22 adding a line in the same places;
      each keeps both, W21 first: catalog, Elevation showcase page (+ its comment), `WidgetAccessibilityTests`, UX.md
      (header lines, §W21 then §W22, S08's Ride and Route lists), and this file (#462's section, then #463's)
- [x] Build; S08 lists, S08 catalog snapshot, DashboardLayout, WidgetAccessibility, Sunset, Climb, NavigationFeature:
      224/224, every suite non-empty

### #493 review (`/code-review xhigh --fix`)

- [x] Fixed: climbing left measured from the climb's own profile top (`elevations.last`), not the stored
      `topElevationMeters`, so it reads 0 at the top even after a pipeline change; `RouteClimb.sample` moved into
      `ClimbWidgetView.swift` (shared by previews and tests, replacing a copy); W22 in TCA.md §8 and `ElevationSheet`'s doc
- [x] ClimbReading 8/8, NavigationFeature 57/57, WidgetAccessibility 80/80, Climb snapshots 10/10 (review ran them)
- Correction to the review above: `RouteClimb` drops a stored climb only when it falls *outside* the profile; one from a
  different pipeline that still fits would be placed as stored.
- Skipped, for Brian: analyze at load when a route has no stored terrain (pre-#252, not yet backfilled → "No climbs
  ahead" on a hilly route); `ClimbWidgetSnapshotTests` on CI's skip list. Also skipped: a loop joined after its climb
  reads "No climbs ahead" until the wrap (pinned by a test); keeping each climb's samples in the analysis instead of
  re-deriving at load; the straight-route "second lap" unit test; exact float compares; S08's sample has no route

### #493 review follow-ups (Brian: "#5, do it. #6, add to ci skip list")

- [x] No stored analysis (pre-#252, not yet backfilled): `RouteClimb.climbs` runs `RouteTerrain.analyze` at load, so W22
      finds the climbs instead of reading "No climbs ahead"; a stored analysis is still used as is. Test:
      `noStoredAnalysisIsAnalysedAtLoad`; UX.md §W22 and `NavigationRoute.climbs`' doc say so
- [x] `ClimbWidgetSnapshotTests` on CI's skip list, beside `ElevationWidgetSnapshotTests` (both draw a Swift Charts area)
- [x] ClimbReading, NavigationFeature, NavigationPipeline, ElevationDashboardWidget: 79/79, every suite non-empty

---

# #465 — W23 Active Calories widget and Calories sheet

Brian chose: showcase page 3 row 4 left; the sheet's average rate over W3 Moving Time; the chart over elapsed ride time,
whole ride. The live estimate is `RideEnergy.activeKilocalories` over an in-memory copy of the recorded track, once a
minute, with the rider built as `RideHealthWorkout.write` builds it.

- [x] `RideEnergy.Rider.init?(kilograms:dateOfBirth:sex:on:)`, used by `RideHealthWorkout.write`
- [x] `CaloriePoint`, `CalorieSeries.rebuild(track:through:rider:)` + `CalorieSeriesTests`
- [x] `ActiveRideFeature`: calorie track, rider status, minute recompute, resume seed + rebuild; TestStore tests
- [x] `CaloriesWidget` + adapter, `CaloriesSheet` + `CaloriesMetrics`, previews
- [x] Catalog, factory showcase (page 3 row 4 left), S08 sample, `AddWidgetSheetTests` Ride lists
- [x] Accessibility test; widget + sheet snapshots (sheet on CI's skip list)
- [x] UX.md §W23, "Sheet: Calories", S08 Ride list, S10 calories line, header; TCA.md §8
- [x] Build (app + tests)
- [x] Hand over to Brian. He asked for `bolt.fill` in the lower right (W21's treatment), and for the sheet's rows to
      become small hero columns, Total and Average, with the model in the section footer. Both done, and UX.md matches
- [x] Recorded 12 Calories snapshots (widget + sheet: no body mass, early, long; light + dark) and re-recorded the S08
      catalog. Opened them: none flat, W23 at the end of the catalog's Ride section
- [x] Targeted suites: Calorie/ActiveRideCalories/RideEnergy/RideHealthWorkout/RideEndFailure, WidgetAccessibility,
      AddWidgetSheet (+ snapshot), DashboardLayout, both Calories snapshot suites and every ActiveRideFeature suite:
      369/369, every suite present, no host restarts
- [x] #494 filed: the other widget sheets to the same hero columns

## Review

- **Same inputs as Health.** The live estimate runs on `calorieTrack`, filled in the same tick as the recorder, and
  `minuteSeriesMatchesHealthWorkout` runs `RideHealthWorkout.write` on what the recorder flushed and gets the same kcal.
  The CoreData round trip is exact: a negative GPS speed is already nil before it reaches the track.
- **The host crash was mine.** `ActiveRideCaloriesTests` lacked `@MainActor`, so `TestStore.init` tripped the runtime
  isolation check (SIGTRAP) and every suite running in parallel reported 0.000 s failures. Every sibling suite has it.
- **Sample fixed.** `CaloriesMetrics.sampleLong` multiplied a varying rate by elapsed minutes, so the chart dipped;
  calories never fall. It now rises everywhere and still steps where physics hands over to heart rate.
- **One existing test touched.** `zeroSpeedCounterResetsOnSpeed` is exhaustive and its tick now appends a point with a
  random `UUID()` id to `calorieTrack`. That one step runs non-exhaustive and the point's speed is checked after.
- **Not covered.** Rebuild time for a 4 h ride after a kill (≈240 recomputes, off the main thread) isn't measured.

### #495 review (`/code-review --fix`)

- [x] Fixed by the review: the sheet's Average divides each point's energy by its own moving time (`CaloriePoint.movingSeconds`);
      "No estimate yet" previews; DashboardLayout's free-cell comment
- [x] Brian: "#3 do as recommended": a resumed ride whose saved track is empty or unreadable doesn't rebuild its minutes
      before the resume (`isSavedTrackMissing`); the series starts at the resume. UX.md §W23 says so
- Not done, Brian's call: the total can fall when the model drops back to physics (#1); no extra estimate at a pause, so
  a ride ends on its last whole minute's value, not Health's (#2); #4–#7 left
- Not run: `ActiveRideCaloriesTests` after the #3 change (built only)
- [x] Run after the #3 change: the #465 suites, 189/189 passed (incl. `liveMinuteWaitsForSavedTrack`); full `CyclometerTests` not run

---

# #464 + #466 — Sensors toolbar button and Sensors sheet

Brian chose: **one** toolbar button, glyph `antenna.radiowaves.left.and.right`, shown when any paired device is missing
*or* low (≤ `SensorHealthReport.lowBatteryPercent`, 20%); its badge counts those devices. One PR closes both issues.
Placement follows the Design.sketch `Sxx - Route overlay` frame, group **sensor button**: trailing, left of Bell.

**State: `SensorHealthFeature`** (already subscribes to every status and battery stream)
- [x] `.connected(SensorRole)` becomes `.statusChanged(SensorRole, isConnected:)`; the log still records only the
      first connect. Connected means `.active` (HR: notifying), the bar #391 already used, not the Start
      sheet's `.connected`/`.active`: #464 excludes changes to the verdict
- [x] Keep each role's live status and current battery beside the log; battery clears on the client's `nil`
      only. Clearing on a status change would race the once-per-connection read, which can land before `.active`
- [x] Derived `devices`: paired sensors grouped by peripheral (combo CSC is one row with both roles), each with
      connected (every role up), battery, name; `attentionCount` = missing + connected-and-low
- [x] TestStore: ≤20 shows / >20 hides; low then disconnect stops counting as low and counts as missing;
      combo counts once; never-found counts; nothing paired → 0; no extra effects (no sound/haptic/banner)

**UI**
- [x] `SensorsButton` (internal, `Features/ActiveRide/SensorHealth/`): 52 pt glass circle like the other controls, red count badge
      as in the frame. VoiceOver "Sensors, 1 not found" / "Sensors, low battery: Radar, 18 percent" / both joined;
      hint "Opens sensor status"
- [x] `rideControls`: `[Pause | Resume Finish] · Spacer · [Sensors] [Bell]`, `controlTransition` (fade under Reduce Motion)
- [x] `SensorsSheet`: one row per device via `SensorListRowView` + `SensorRowStyle.device`, Connected/Searching
      capsule, `SensorBatteryLabel` when connected. No pair/forget. Reads live state in its body (#144 lesson)
- [x] `ActiveRideFeature`: `isSensorsSheetPresented` + tap / presentation-changed actions, as Add Widget does; TestStore
- [x] Previews for every state; snapshots of button (1 missing, 2 missing, 1 low, missing + low) and sheet, light + dark;
      accessibility label test

**Specs**
- [x] UX.md §S05 Bottom Toolbar row + button paragraph; Open UX Question glyph → `antenna.radiowaves.left.and.right`;
      new "Sheet: Sensors"; §S10 "no mid-ride alert" wording points at the quiet badge
- [x] BLE.md §14.5 "surfaced on" adds S05; TCA.md §8 tree entry; `SensorHealthFeature` header comment ("records only")
- [x] Extracted `RideControlButton` (was a private func) and `SensorStatusBadge` (was `SensorStatusRow.statusControl`)
      so the new button and sheet share their styling; `Spacing.toolbarBadge`
- [x] Build (app + tests)
- [x] Brian: no overflow (UX.md §S05 says a future button revisits it), then "complete it"

**Toolbar overflow:** Brian chose none. With one button the widest row (paused + Sensors) leaves ~13 dots' room at
402 pt and no other toolbar item is planned; UX.md §S05 says a future button has to revisit it. No issue filed.

## Review

- [x] Recorded 14 snapshots (button: 1/2 missing, 1/2 low, missing + low; sheet: missing + low, two missing; light +
      dark). Opened them: the button's first recording had no glass disc offscreen, so it snapshots in the key window
      (`drawHierarchyInKeyWindow`). Both suites on CI's skip list
- [x] Targeted run: every ActiveRideFeature suite, SensorHealth/RideEnd/RideSensorsSheet/VoiceOver suites, StartSheet
      (+ snapshot, unchanged after the badge extraction), both new snapshot suites: 228/228, every new test present
- **Not snapshotted:** "none missing / none low". The button isn't drawn then; `neverFoundIsMissing`, `nothingPaired`
  and `lowBatteryComesAndGoes` pin the empty list that hides it.
- **Not run:** the full `CyclometerTests` locally (CI runs it).

### #496 review (`/code-review --fix`)

- [x] Fixed by the review: `.finishTapped` also closes the Sensors sheet, so auto-end's finish alert can show
      (`autoEndClosesSensorsSheet`); the badge doesn't take touches (`allowsHitTesting(false)`)
- Open, Brian's call: (3) the button can flicker on a level rebounding across 20%, which needs hysteresis or a latch;
  (4) before the first status replay every paired device reads missing, so possibly a flash at ride start; (5) one
  sheet enum for the dashboard; (6) device grouping and "Speed & Cadence" title duplicated with S10
- [x] Brian: (3) latch. Low is judged on the log's ride minimum (`SensorHealthLog.minBatteryPercent(peripheral:)`), and
      the per-role current-level map is gone. The sheet shows that minimum. Departs from #464's AC ("above it again
      hides the indicator"), on BLE.md §14.5's evidence. `lowBatteryLatches`, `lowThenDisconnected` (reconnects low)
- Brian: (4) leave it unless seen on a real ride; (5), (6) not done
- [x] Run after the latch: SensorHealth, RideEnd, RideSensorsSheet (incl. `autoEndClosesSensorsSheet`), VoiceOver,
      DashboardEdit and both Sensors snapshot suites: 52/52, the new tests present
- Not run: tests after the review's fixes (built only)

---

# #471 — Auto-dim brightness slider (S12)

Plan: `~/.claude/plans/wiggly-finding-phoenix.md`. Brian chose: the slider sets the dimmed brightness (0–50%,
default 10%, sun icons), and dragging previews it on the real backlight.

- [x] `AppPreferences.autoDimBrightness` (+ decode fallback 0.1, range, shared `dimmedBrightness(from:)` clamp)
- [x] `AppFeature` dims to the preference; `AppFeature.dimBrightness` removed; leaving the app ends a S12 preview
- [x] `SettingsFeature` preview: capture → clamped write per tick → restore on end; the read is cancelled if the drag
      ends first; the restore isn't cancellable (a fresh drag would otherwise capture the dim as the rider's level)
- [x] `SettingsView` slider row under the toggle (bare `if`), `onDisappear` backstop, "Auto-dim off" preview
- [x] Tests: SettingsFeature (4 new), AppScreenPower (`dimUsesChosenLevel`, backgrounding receives the preview end),
      AppPreferences (round-trip + legacy decode)
- [x] `UX.md` §S12 row + Auto-dim paragraph
- [x] Brian runs it on device (the simulator's brightness doesn't move): "works good on initial go"
- [x] Re-record `SettingsSnapshotTests` (General gains the row), compare against main, add `autoDimOff`

## Review

- [x] Targeted run: SettingsFeature, AppScreenPower, AppPreferences, LiveActivityFeature, CadenceZone: all green, every
      new test present
- [x] Snapshots: all 14 re-recorded + `autoDimOff` (light/dark). Pixel-compared with main: `autoDimOff` differs from
      main's `default` only in the Auto-dim switch; every other reference gains one 61 pt row (183 px), with the content
      below shifted by exactly that and the HR Zones header gap unchanged. The only other differences are glyph
      anti-aliasing inside unmoved text
- [x] Full `CyclometerTests` locally without `PersistenceClientTests` (MapKit deadlock): 2340 passed; then
      `PersistenceClientTests` alone: green

---

# #491 — Symbols in the lower right of 1×1 widgets

The issue's list, as W21 Sunset and W23 Active Calories already do it (`UX.md` §W21, §W23): an SF Symbol in the lower
right, `title2`, `cyTextSecondary`, inset `Spacing.sm`, drawn in every state. VoiceOver doesn't read it:
`.widgetDetail` makes the card one element with `children: .ignore`. All 12 names exist (checked against the macOS
SF Symbols catalog).

- [x] `View.widgetSymbol(_ systemName:)` in `UI/Components/WidgetSymbol/`: W21's overlay, once. W21 and W23 move onto it.
      It takes an optional name; a multi-size widget passes nil for its other sizes. `TCA.md` §8 lists it
- [x] Applied inside each 1×1 view, before `.background`, as W21's is: W3 `stopwatch`, W6 `ruler`, W11 `hare.fill`,
      W14 `arrow.up.forward`, W15 `arrow.down.forward` (`ElevationTotalWidget` takes the symbol, as it takes the
      title), W16 `mountain.2`, W19 `point.bottomleft.forward.to.arrow.triangle.scurvepath`, W20 `alarm`
- [x] Multi-size widgets, at 1×1 only: W1 `gauge.open.with.lines.needle.33percent`, W4 `heart.fill`, W5 `tire`
- Brian: W9 skipped (its turn arrow already marks it); W2 and W12 tabled until a suitable symbol is found; W4 and W5
  draw it over their zone bands, to be judged on device
- [x] `UX.md`: the corner symbol as a widget convention with the symbol per widget; §W21 and §W23 point at it
- [x] Brian looks on device: W19 to `point.bottomleft.forward.to.arrow.triangle.scurvepath`; W6 to `ruler` (his edit)
- [x] Snapshots: re-record the 1×1 references that move, the Add Widget catalog and the dashboard showcase pages;
      pixel-compare with main, expecting only the lower-right corner to differ

## Review

- **First full run:** 44 failures, all snapshot tests of 1×1 cards, the Add Widget catalog, and Dashboard Edit chrome.
  No 2×1/2×2 reference moved. W21's and W23's 12 references passed unchanged, so moving them onto `widgetSymbol`
  draws exactly what their own overlays did.
- **Re-recorded** the 11 suites with `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed`: 47 PNGs. A separate run of the same
  suites: 72 passed.
- **Against main:** every single-card reference (588×288) differs only inside x ≥ 443, rows ≥ 185, the lower-right
  corner. The catalog and the three Dashboard Edit references differ only at 1×1 cards' corners; opened, the 2×1
  Cadence and W2 Average Speed carry no symbol.
- **Final full run:** 2,101 passed, 0 failed, 11 skipped (`LiveActivityClientTests`, as on main).
# #480 — PersistenceClientTests × MapKit deadlock

Root cause (from code + the issue's samples): `CoreDataStack.load` sets `automaticallyMergesChangesFromParent` and
`mergePolicy` on `viewContext`, a main-queue context. Set from any other thread, CoreData runs each setter through
`performBlockAndWait` on main. `makeLiveClient()` builds a stack per test on the cooperative pool, so every parallel
persistence test parks a pool thread on main. Nothing reads `viewContext` — every read and write goes through
`newBackgroundContext()` or batch requests, and `batchDeleteTrackPoints` documents that nothing merges into it — so
the configuration is dead code that only costs the hop. `.shared` pays it too, from whichever thread first resolves
`\.persistenceClient`.

- [x] Regression test first: a `@MainActor` test builds `CoreDataStack(inMemory: true)` on a separate thread while
      main waits on a semaphore. On main's code it failed at the timeout (5.008 s), so the build waits for main.
      With the fix it passed in 1.8 s alongside the other suites, so the timeout is now 30 s, as headroom against a
      spurious failure under load
- [x] `CoreDataStack`: drop the two `viewContext` setters and the unused `viewContext` accessor; `load` keeps
      `loadPersistentStores` and its `fatalError`, so `.shared`'s launch behaviour is unchanged. The fixed binary has
      no `setAutomaticallyMergesChangesFromParent:` reference; main's has one
- [x] Run the new test, `PersistenceClientTests`, `RoutePersistenceTests`, `TimeSeriesMigrationTests` (plus the other
      `CoreDataStack(inMemory:)` users: RideDataBuffer, RideDeletion, RideRename, RoutesImportIntegration,
      NavigationPipeline): 105 passed, 0 failed
- [x] Deadlock question: see Review
- [x] Three consecutive full `CyclometerTests` runs with no `-skip-testing`: all three completed; see Review
- [x] Update the `persistence-tests-mapkit-deadlock` memory and drop the skip advice

## Review

- **Reproducing it.** Six unloaded full runs on main's code (`test-without-building`, ~2.5 min each) never hung.
  With all 18 cores held by busy loops, the first run hung. Its sample had the issue's exact signature: main in
  `-[VKMapView dealloc]` → `MapEngine::~MapEngine` → `flushTileDecodeQueues` → `dispatch_sync` onto the tile-decode
  queue; that queue's task in `dispatch_semaphore_wait`; all 18 cooperative-pool threads (the pool is 18 wide here)
  in `makeLiveClient()` → `CoreDataStack.load:45` → `setAutomaticallyMergesChangesFromParent:` →
  `performBlockAndWait` on main. A second loaded run of main didn't hang: it's a race even under load.
- **Is it a true deadlock?** [Likely] yes. No thread was running whatever would signal the tile-decode semaphore, so
  its work was queued somewhere that couldn't run. The sample can't show where. It can't be main alone: then the hang
  wouldn't need the persistence tests, but every run recorded in this file that skipped only
  `PersistenceClientTests` (six, MapKit suites included) completed. So it's waiting on a worker thread that the 18 blocked pool threads keep from
  running, whether that's a Swift concurrency job or a GCD worker under the same thread limit.
- **The fix under the same load.** Three loaded full runs on the fix: none showed the signature (sampled each time
  the log went quiet). Two completed green (2,389 cases passed). The third was killed after an hour, with 2,388 cases
  passed: the one still in flight was `PermissionsClientTests/liveHealthStatus()`.
- **Found, not fixed (1): the load starves HealthKit.** `liveHealthStatus()` asks the simulator's HealthKit for a
  status. Unloaded it takes 2.7–5.6 s; with every core busy it took 351 s, 1,318 s, and over an hour. It hit main's
  second loaded run too, so it isn't from this change. It only shows under artificial load.
- **Plain full runs on the fix, back to back:** 1) 2,389 passed, 0 failed; 2) 2,388 passed, 1 failed; 3) 2,389
  passed, 0 failed (cases, counted across split log lines, as the 2340 above). None hung.
- **Found, not fixed (2): `LiveActivityFeatureTests/settingOffWhileStartingSendsNothingMore()` is flaky.** It
  failed once (plain run 2): "nothing after the start, got [start, end]". The test assumes the setting's `end` is
  recorded before the delayed `start` resumes, but its own comment says the recording client doesn't queue, so the
  order is a race. No CoreData involved; it passed in the other 11 full runs (6 on main).
- **Logs:** `Cyclometer/.build/480-*.log`; the deadlock sample is `Cyclometer/.build/480-hang-main-sample.txt`.
- [x] **(2) fixed, on Brian's call.** Cause: S12 "off" cancels `CancelID.start`, and the test's delayed start slept
      with `try? await clock.sleep(...)`. A cancelled `TestClock` sleep returns at once (swift-clocks: the stream
      ends on cancellation, then `checkCancellation()` throws), so the "late" answer was recorded right away and raced
      the setting's `end`. A probe showed it: the start was recorded with the clock never advanced. The test's start
      now waits on a gate outside the cancellation (`Task { for await … }`), as ActivityKit's request isn't cancelled
      with the effect, and the test releases it once the `end` is recorded, so the order is causal. Not a
      shielded clock sleep: one registered after `advance` would never fire. 200/200 iterations; mutation (drop the
      reducer's `.cancel(id: CancelID.start)`, own DerivedData) fails it; `LiveActivityFeatureTests` 25/25. The
      sibling `settingOffAndOnWhileStartingTakesTheSecondAnswer` uses the same sleep but its answer order is fixed
      (the first is released by the cancel, the second only by `advance`), so it's unchanged

---

## #505 — Flush buffered track points on pause and when the app leaves the foreground

Cause (ride 2026-10-30): `RideDataBuffer` is written to CoreData only every 30 s of active riding and at Finish,
so a kill loses whatever is buffered — up to 30 s. A swipe-kill from the app switcher never reaches the background:
the app goes `.inactive` and is then SIGKILLed, so the flush has to happen on leaving `.active`.

- [x] Branch `505-flush-track-points-on-pause-and-background` from `main`.
- [x] `TrackPointRecorderFeature`: `.pauseRecording` also returns `flushEffect()`. New `.appResignedActive` →
      `flushEffect()`. Update the type's doc comment (flushes every 30 s, on pause, on leaving the foreground, at end).
- [x] `AppFeature.scenePhaseChanged(isActive: false)`: with a ride in progress, also send
      `.activeRide(.trackRecorder(.appResignedActive))` — the pattern `.liveActivity(.appBecameActive)` already uses.
- [x] Tests (`TrackPointRecorderFeatureTests`): pause flushes the buffered points; `appResignedActive` flushes them;
      an empty buffer writes nothing. AppFeature: leaving `.active` mid-ride flushes; with no ride, nothing changes.
- [ ] Brian runs it on device (walking works): start a ride, walk ~1 min, open the app switcher, swipe the app away,
      relaunch at once, walk on, finish. Expected: the GPX gap ≈ the time the app wasn't running, not up to 30 s more.
- [ ] Then: `TrackPointRecorderFeatureTests`, `ActiveRideFeatureTests`, `LiveActivityFeatureTests`, `AppScreenPowerTests`.
- [ ] Commit + PR.

**CI fix.** Two older tests didn't account for the new flushes: `hrTallyMatchesRecordedTrack` read the track from the
buffer after a pause, which now writes it out (it now counts written + buffered points), and the exhaustive
`backgroundingRestoresEverything` didn't expect `.activeRide(.trackRecorder(.appResignedActive))`. The
`ActiveRideFeature*`, `AppScreenPowerTests`, `AppFeatureTests`, `TrackPointRecorderFeatureTests`,
`LiveActivityFeatureTests`, `RideRecordingTests` and `TrackSegmentTests` suites: 236 passed, 0 failed.

**CI fix 2.** `RideEndFailureTests` counted ride-end flush attempts: the pause's flush is now the first. The all-fail
test expects 3 attempts (pause, ride end, its retry). The fail-once test now fails the first two, so the ride end's
retry is still what it exercises. Full `CyclometerTests`: 2,104 passed, 0 failed. The first CI fix ran only the suites
I expected to be touched and missed this one.
## #503 — A ride resumed after a kill redraws its saved track on the map

Cause: `State(resuming:)` leaves `trackSegments` at `[[]]` by design ("a resumed ride redraws its map from empty"),
though `seedFromSavedTrack` already fetches every saved `TrackPoint` on resume for elevation, HR and W23.

- [x] Branch `503-resumed-ride-redraws-saved-track` from `main` (#505 is on its own branch, PR #507).
- [x] `seedFromSavedTrack(rideId:resumedAt:)`: from the points it already fetches, keep those timestamped before the
      resume (`.task`'s `startedAt`) — exactly the pre-kill track; any flushed since the resume are already drawn —
      split them with `TrackPointDTO.segments(of:)`, drop empty ones, send `.trackSegmentsSeeded([[Coordinate]])`.
- [x] `.trackSegmentsSeeded`: `trackSegments = seeded + trackSegments`, so live fixes that landed first stay after.
      The kill gap stays a break: the live segment has its own index (active resume bumps it; a paused resume's
      live segment is empty until `resume()` opens the next).
- [x] Update the `trackSegments` / `trackSegmentIndex` doc comments that describe the empty redraw.
- [x] Tests: reducer — seeded segments go in front of live ones; `RideRecordingTests` — kill-and-relaunch against
      live persistence: the relaunched ride's `trackSegments` hold the pre-kill track, then the post-resume one;
      a failed or empty fetch leaves `trackSegments` as the live points only.
- [ ] Brian runs it on device (walking works): start a ride, walk, kill from the app switcher, relaunch, open the
      map. Expected: the whole track so far, with a break at the kill.
- [x] Then `ActiveRideFeatureTests`, `TrackSegmentTests`, `RideRecordingTests`; commit + PR.

**Review.** The 14 `ActiveRideFeature*` suites, `TrackSegmentTests` and `RideRecordingTests`: 176 passed, 0 failed.
Device check not done before the PR, at Brian's call.

**Code review (`/code-review --fix`).** Fixed: the live-CoreData `receive` in `killAndRelaunchResumesRide` uses
`effectDrainTimeout`; new `savedTrackSeedStopsAtTheResume` pins the before-the-resume filter; the failed-read test now
draws a fix after the read; two stale `State(resuming:)` comments. Skipped: the wall-clock split (`timestamp <
resumedAt`) assumes the clock doesn't step back across a kill — splitting by segment index instead loses points when a
resume's checkpoint write fails, so it stays a design call; reusing `RideMapThumbnail.drawableSegments` (different
types). Review's run: `TrackSegmentTests` + the two `RideRecordingTests` cases, 11 passed, 0 failed.

---

## #501 — Newly added icons to 1x1 widgets are too big

The issue says "reduce the size by 80%". I read that as 80% of the current size, because cutting it to 20% would
make the symbols unreadable at about 4 pt. `widgetSymbol(_:)` draws all of them at `.title2` (22 pt). The nearest
Dynamic Type style is `.body` (17 pt, 77%), so it doesn't hardcode a size.

- [x] Branch `501-widget-symbol-size` from `main`.
- [x] `WidgetSymbol.swift`: `.title2` → `.body`; UX.md Widget Symbol Convention updated.
- [x] Brian: "Go smaller" → `.subheadline` (15 pt, 68%). `.callout` (16 pt) was too small a step to notice.
- [x] Brian: semantically a footnote → `.footnote` (13 pt, 59%).
- [x] Brian looks at it on device.
- [x] Re-record the 1×1 snapshot references (#500's 47 plus W21/W23's), check that only the lower-right corners
      moved, then run the full widget snapshot suites and `AddWidgetSheet`; commit + PR.

**Review.** Re-recorded 13 suites with `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed`: 59 PNGs, #500's 47 plus the
six each for W21 Sunset and W23 Active Calories. A separate verification run passed 83 tests with 0 failures. A
pixel diff against main found one changed region in each single-widget reference, in its lower-right corner. The
catalog has 9 regions, one for each 1×1 symbol it shows, and the edit-chrome references have one per 1×1 card.
Nothing else moved.

---

## #414 — Hero numbers in the large are being clipped

The snapshot named in the issue (`testCadenceOneByOneTrendUp`) is a **medium** hero (68 pt), not large. Its 6 ends in a
hard edge at x=161 px: black to background, no anti-aliasing, while its left edge is anti-aliased. Cause: SwiftUI clips
text to its frame, and with `.tracking(-4)` the frame counts the tracking after the last glyph too. At 68 pt D-DIN's
right side bearing is 3.2 pt (advance 26.86, ink to 23.66), so the frame ends ~0.8 pt (2.4 px) inside the last digit.
At 136 pt the bearing is 6.4 pt, so large doesn't clip. Small (34 pt) has no tracking.

- [x] Branch `414-hero-digit-clipping` from `main`.
- [x] `AppFonts.swift` `dDINCondensed`: where tracking applies (≥50 pt), a `TextRenderer` whose `displayPadding` lets
      the text draw 4 pt past its trailing edge. Layout unchanged. Below 50 pt nothing changes, so the Lock Screen's
      `Text(timerInterval:)` (small) keeps the system renderer.
- [x] Re-record the snapshot references; pixel-diff against main.
- [ ] Brian looks at it on device (skipped for now; he asked for the snapshots and the Lock Screen first).
- [x] Lock Screen drive: the Live Activity's medium speed still renders.

**Review.** Ran all 41 snapshot suites with `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed`. 128 tests re-recorded 131
PNGs in 20 suites; no other errors. A separate verification run passed 251 tests, and the full `CyclometerTests` run
passed 2406 with 0 failures.

Pixel diff against main:
- The issue's `testCadenceOneByOneTrendUp`: one column (x=162, 42 px tall) changed. It was background (237) and is now
  the 6's anti-aliased edge (85, 1, 1, 34), which mirrors its left edge. The real cut was ~1 px, not the 2.4 px I
  estimated.
- Most references: one narrow strip, 1–5 px wide, at the right edge of a value's last glyph; or, at ≤2 levels, nothing
  visible (27 PNGs).
- The large empty-state dash (`HeroNumberSnapshotTests/testEmptyState`) had lost a full 4 pt (12 px): an em dash has
  no side bearing. It now draws at its true length and ends right above where the unit starts; they don't touch.
- Speed 1×1/2×1 (the heroes with `minimumScaleFactor(0.5)`) have hundreds of faint anti-aliasing differences across
  their digits. Ink runs match main to within 1 px and the unit doesn't move: the scaled glyphs rasterize slightly
  differently through the renderer.
- Catalog and edit-chrome references: the same changes, once per widget they draw.

Lock Screen drive (throwaway XCUITest, deleted): the card draws, the elapsed timer (small, system renderer) counts,
and the 17.9 mph speed (medium, through the renderer) has an anti-aliased right edge. The first two drives showed no
card at all, because the sim still held an earlier drive's resumed ride and Live Activity state. A fresh install
fixed that.

---

## #341 — Route arrows draw over the user's location

**Plan (approved 2026-10-31).** Arrows were SwiftUI `Annotation`s, and the iOS 27 SDK has no annotation z-order control
(`_MapKit_SwiftUI.swiftinterface`). Moving `UserAnnotation()` last failed on device. Arrows become `MapPolygon`
triangles on the map plane, because overlays always draw beneath annotations, the rider's dot included.

- [x] Revert the failed `UserAnnotation()` reorder (live map, S19)
- [x] `RouteGeometry.coordinate(offsetFrom:north:east:)`: the inverse of `tangentPlaneOffset`, sharing one radii helper
- [x] `RouteDirectionMarkers`: delete `screenAngleDegrees`; add `arrowInkFraction` (0.8, the glyph's measured ink),
      `metersPerPoint(visibleBounds:mapWidthPoints:)` and `arrowTriangle(for:sizeMeters:)`
- [x] `RouteDirectionArrows` draws `MapPolygon`s; `cyMapAnnotation` font deleted
- [x] S19, S20 and the live map track their width with `onGeometryChange`; live map drops `ArrowPose`
- [x] Tests: four `screenAngle*` tests replaced by triangle/`metersPerPoint` tests; geometry round-trip test
- [x] Brian checked on device: happy
- [x] Full `CyclometerTests` green (1869 tests, 166 suites) → commit + PR

**Review.**
- The dot now draws above the arrows on every map.
- On the tilted live map, arrows lie flat on the road.
- Live-map arrow size rests on `LiveMapCamera.visibleBounds`, which is approximate; Brian accepted it on device.

---

## #341 follow-up — Arrows measured with MapProxy, constant size through gestures

**Plan (approved 2026-10-31).** On device the settled sheet drew arrows ~7× too big: the scale was estimated from
`camera.distance` (live map) or the requested region (S19/S20), and metre-sized triangles grew with a pinch. Brian chose
to measure the scale with `MapProxy` and hold the arrows' on-screen size during gestures too.

- [x] `RouteDirectionMarkers.metersPerPoint(from:to:pointsApart:)` replaces the bounds-based estimate; `quantizedScale`
      snaps to 2 % steps so only a visible size change redraws
- [x] New `MapProxy.metersPerPoint(mapSize:)`: converts two points 50 pt apart across the map's centre
- [x] `RouteMapContent` takes placed `arrows` + `metersPerPoint`; no longer walks the route per redraw
- [x] S19, S20 and the live map wrap their `Map` in `MapReader`, re-measure on every camera frame, and place arrows only
      when the viewport settles or geometry lands
- [x] Tests: bounds `metersPerPoint` tests replaced by coordinate-pair and `quantizedScale` tests
- [x] Brian checked on device: good
- [x] Full `CyclometerTests` green (1871 tests, 166 suites, 2 known issues) → commit + push to PR #511

**Review.**
- Arrows draw at 16–22 pt at rest and mid-pinch on all three maps.
- The live map measures the scale only while a route is loaded, so a free ride writes nothing.

---

## #341 follow-up — No arrows when zoomed out

Brian: at a 50-mile radius the arrows are just blocky triangles over the route.

- [x] `RouteDirectionMarkers.maximumArrowMetersPerPoint` (50 m/pt, ~20 km across a phone) + `drawsArrows(atMetersPerPoint:)`
- [x] `RouteDirectionArrows` draws nothing past it, checked against the per-frame scale, so all three maps share it
- [x] Test: `arrowsStopAtTheCutoffScale`
- [x] Brian checked on device: good
- [x] Full `CyclometerTests` green (1872 tests, 166 suites, 2 known issues) → commit + push to PR #511

---

## #492 — The bell button should have a bicycle bell sound

Plan: `~/.claude/plans/transient-stargazing-map.md`. Brian chose: synthesized, always rings through silent, rotary brrring-brrring.

- [x] Branch `492-bicycle-bell` from `main`.
- [x] `AudioClient.swift`: `ToneSegment.Kind.ring` (overlapping strikes, one-pole decay per partial, peak-scaled,
      faded); `ToneKind.bell` (two 8-strike flicks, inharmonic modes, volume 1.0, yields to a sounding
      Warning/Danger); `ringsThroughSilentMode` → `.playback` + `.mixWithOthers`; `playBell`.
- [x] `ActiveRideFeature`: `.bellTapped` → `audioClient.playBell()`; `RideDashboardView` sends it (drops the system
      "Tink" and `AudioToolbox`).
- [x] Tests written: renderer (length, peak, no clicks, dip between flicks, band, silent-mode), yields, reducer.
- [x] `Audio.md` §Bell + acceptance criteria; `UX.md` §S05 toolbar line.
- [x] Brian checked on device: rings with the silent switch on, and music keeps playing under it.
- [x] Tune by ear until approved.
  - Round 1 (Brian: rings too long, too high): fundamental 2.4 → 1.7 kHz; decay time constants halved
    (300/200/120/70 → 150/100/60/35 ms); 1,300 → 1,050 ms. Beat partner kept at ~4 Hz (×1.0024).
- [x] Run tests: full `CyclometerTests` 2412 passed, 0 failed (before rebasing onto #511/#512, which touch no
      audio or ride code). Swapped `.userInteractive` (deprecated) for `.high`, its alias.

**Review.** Brian approved the sound after round 1, and confirmed on device that it rings through the silent
switch with music playing under it. Found, not fixed: Danger's silent-mode override
calls `overrideOutputAudioPort(.speaker)` under `.playback`, which only applies to `.playAndRecord`; the override is
unreachable in MVP. With earphones connected the bell plays in them (noted in `Audio.md`).

---

## #335 — All sheets should have close in the upper-left corner of the sheet

Plan: `~/.claude/plans/temporal-chasing-dragonfly.md`. Brian chose: S10 is exempt (Delete keeps leading, #452); the
map sheet gets a transparent nav bar with the system close, so its scale and controls drop below the bar.

- [x] Branch `feat/335-sheet-close` from `main`.
- [x] Start sheet: hand-made `xmark` → `Button(role: .close)` at `.cancellationAction`.
- [x] Route filter sheet: trailing "Done" → `Button(role: .close)` at `.cancellationAction`.
- [x] `LiveMapSheet`: `NavigationStack` + `.cancellationAction` close, hidden bar background; `#Preview("Sheet")`.
- [x] `UX.md` Sheet standards S10 exception; §S05 map sheet close.
- [x] Brian runs it: Start sheet, Route filter, map sheet from W8 and a "Sheet: Map" widget.
- [x] Tests: StartSheetFeatureTests, WidgetAccessibilityTests, RoutesSnapshotTests; full `CyclometerTests` before push.
  - Targeted: StartSheetFeatureTests 20, WidgetAccessibilityTests 83, RoutesSnapshotTests 6, all passed.
  - Full `CyclometerTests`: 2417 passed, 0 failed.

**Review.** Seven sheets already used the system close; three outliers now match. S10 is the one exception, by
Brian's call. The map sheet's bar has no background, so the map still bleeds to the top edge; its controls move down
below the bar. Snapshot references didn't move because no snapshot draws these toolbars: Routes pins
`RouteFilterSheetBody`, Start pins rows, and the live map isn't snapshotted. iOS 27 does render toolbar items.

**Shared close (Brian asked, after review).**
- [x] `UI/Components/SheetCloseButton/SheetCloseButton.swift`: `.sheetCloseButton(disabled:action:)` adds the
      `.cancellationAction` `Button(role: .close)`; `dismiss` unless an action is given. Previews: Sheet, Disabled.
- [x] All 10 sheets use it; each widget sheet's now-unused `@Environment(\.dismiss)` removed. CLAUDE.md + UX.md name it.
- [x] Brian runs it: every sheet's X still closes (the helper reads `dismiss` at the stack's root, not outside it).
- [x] Full `CyclometerTests`: 2417 passed, 0 failed → commit + push to PR #514.

---

# #499 — Cap Dynamic Type on dashboard captions, units and badges

Range form `.dynamicTypeSize(...DynamicTypeSize.x)` caps the size. The single-value form would pin it, and pinned text grows even at the default Large.

- [x] `WidgetLabel`: capped at `.xxxLarge`. This covers every widget title.
- [x] `HeroNumber`: label and unit capped at `.xxxLarge`, inside the component, so no call sites change. The digits are uncapped (out of scope).
- [x] `widgetSymbol`: the 1×1 corner SF Symbol capped at `.xxxLarge` (Brian, after the first hand-over).
- [x] `SpeedWidget`: its own hero's unit is capped at `.xxxLarge`, and the GPS/BLE source badge at `.xLarge`.
- [x] `HeroNumberSnapshotTests`: added `testLargeAccessibilityDynamicTypeWithLabel` (AX5 with a label).
- [x] Brian runs it at the largest text size and at the default size.
- [x] Re-recorded the AX5 HeroNumber snapshot and added one with a label. Full `CyclometerTests`: TEST SUCCEEDED, 0 failures;
      `testAddWidgetCatalog` unchanged.
- [ ] Follow-up: at AX5 the hero digits overflow their fixed `frameSize` and draw over the label (see the WithLabel reference).
- [x] Commit + PR #518 (M10.5, closes #499).

---

## #494 — Widget sheets: readings as small hero columns

Plan: `~/.claude/plans/majestic-dazzling-ripple.md`. Branch `feat/494-reading-columns`.

- [x] `MetricReading` → value / unit / spoken (`shown` computed), moved to `UI/Components/ReadingColumn/`
- [x] `ReadingColumn` + `ReadingColumns` (equal-width, wrapping `Layout`) with previews
- [x] Calories sheet on the shared component
- [x] Ride metrics sheet: Distance · Speed (Current/Average/Max) · Pace (Current/Average) · Time (Moving/Ride)
- [x] Heart rate sheet: Heart Rate + Zone (number + dot); "No HR Source" in the footer
- [x] Elevation sheet: Current/Highest/Lowest · Ascent/Descent · Grade (3)
- [x] Cadence sheet: `CadenceList` split out; Avg/Max Cadence columns
- [x] App + test target build clean (0 warnings); test sources updated, not yet run
- [x] Brian runs each sheet — "Looks great" (Grade wraps 2 + 1, zone as number + dot, accepted)
- [x] Tests: metrics tests updated, `ReadingColumnsTests`, snapshots re-recorded (+ new Cadence suite), full suite
- [x] UX.md: the four sheet texts + W5's sheet line + Updated line
- [x] Commit + PR

### Review
- Snapshots re-recorded with record mode `failed`: Ride metrics ×3, Heart rate ×3, Elevation ×3 changed; Calories ×6
  pixel-identical (the shared layout reproduces its HStack); Cadence ×3 new (added to CI's skip list).
- Targeted run (5 sheet snapshot suites, metrics suites, `ReadingColumnsTests`, `WidgetAccessibilityTests`, AddWidgetSheet): TEST SUCCEEDED.
- Full `CyclometerTests`: TEST SUCCEEDED, 2426 passed, 0 failures.

### #494 review (`/code-review xhigh --fix`)

- [x] Fixed: the Cadence chart's axis labels format in the environment's zone and locale, as `RideTimeAxis` does,
      so `CadenceSheetSnapshotTests`' Chicago pin holds (its reference read 9:01 AM, the Mac's New York time; now
      8:01 AM); `ReadingColumns.columns` clamps before `Int(_:)`, which trapped on a stack's infinite width
      (`anInfiniteWidthFitsThemAll`), and measures natural widths once in `sizeThatFits`; the cadence demo's
      coasting predicate never matched (`i / 6 % 30` is 0–29), so `CadenceDetail.sample` now coasts from 20 to 26 min;
      the #361 doc comment back on `rowsSpeakInWords`; the Cadence snapshot helper forwards file/line
- [x] Re-recorded Cadence Active + Active Dark (opened: 8:01 AM, the coasting drop). Then the 5 sheet snapshot suites
      (the other 4 unchanged by the layout change), CadenceWidget snapshots, ReadingColumns, RideMetrics,
      WidgetAccessibility: 74/74, every suite non-empty
- Skipped, for Brian: (3) at accessibility sizes the small hero's digits overflow its fixed `frameSize` onto the label
  and the wrapped row below, where the old rows scaled (#499's open follow-up, in `HeroNumber`); (4) the zone dot sits
  ~4 pt above the digits' drawn baseline (`heroAccessory` aligns to the un-offset guide; moving it moves W9 too);
  (7) `MetricReading.shown` puts a space before "%" ("+4 %", was "+4%"), unread today; (8) Grade's wrapped readings are
  leading-aligned, against UX.md §Alignment's right-aligned rule for stacked numbers of one unit; (9) with no HR source
  VoiceOver hears "No HR source" twice, on the reading and in the footer

### Follow-ups from review (Brian, 2026-11-02)
- [x] "No HR source" read once, in the footer; UX.md alignment exception for sheet readings (pushed)
- [x] `HeroNumber` leading accessory on the digits' baseline: W9's arrow stays there (pushed)
- [x] Zone dot centred on the digits: `heroAccessory(.capCenter)`; `ReadingColumn` uses it. The cap height comes
      from the Dynamic Type-scaled point size, not a post-layout measurement, which a single-pass snapshot left at 0
- [x] Grade: "Steepest" one column, "+9 % / -8 %" (`ReadingColumn` with several readings), read "climb …, descent …"
- [x] Cadence zone rows as HR's: shared `ZoneTimeRow` + `ZoneDot` (UI/Components/ZoneTimeRow)
- [x] Steepest's label lifted over the row (`heroLabel()`), so it no longer widens the first number; "/" as small as
      the units (Brian)
- [x] Cadence ranges use an en dash, in `CadenceZone.rangeText`: Cadence sheet and Settings both (Brian)
- [x] Brian reviewed the renders: approved
- [x] Re-recorded HR live ×2, Elevation ×3, Cadence ×3, Settings ×2 (full-suite record run: only those moved);
      UX.md (Steepest pair, centred dot, zone rows with dots, en dash)
- [ ] Full suite verify, commit + push

---

### #494 second review (`/code-review xhigh --fix`, 2026-11-02)

- [x] Fixed: Cadence zone times read aloud truncated (`Int(seconds)`) while the row rounds, so 59.6 s showed
      "0:01:00" and read "59 seconds"; now rounded once through a shared `MetricReading.zoneTime(seconds:)`, which
      the HR rows use too
- [x] Fixed: `ReadingColumns` with no width proposed stacked any two readings of unequal width (it fitted them to
      their own summed width) and proposed the average width to each; now side by side at the widest, and
      `placeSubviews` follows the same path
- [x] Cleanups: `ReadingColumn` drops the `Accessory == EmptyView` type check (an empty accessory takes no room, as
      HR's absent dot shows); the "/" and the units share `heroUnit()`; the preview uses `ZoneDot`; the stale "60-69"
      in `rangeText`'s doc comment
- [x] App + test targets build clean; tests not run (Brian runs first)
- Skipped, for Brian: (2) AX-size digit overflow (#499 follow-up, known); (4) a live value gaining a digit can re-flow
  a row 3 ↔ 2+1; (5) `heartRateSheetFollowsTheRideWhileOpen` no longer checks the "No HR Source" footer reaches
  VoiceOver; (6) `.capCenter` sizes from Dynamic Type, so it would mis-centre under `minimumScaleFactor`;
  (7) "Pedaling vs Coasting" still reads "—" aloud; (8) zone rows read "Z1 …", the Zone column "Zone 3, …";
  (9) per-sibling `.offset` patches for the digits' `.baselineOffset`; (15) `ReadingColumns` re-measures with no cache

### #494 review follow-ups (Brian: "Do as recommended")
- [x] (6) `heartRateSheetFollowsTheRideWhileOpen` checks "No HR Source" is read with no source and gone once one
      connects. That second check failed 3/3: the List keeps the dropped footer, hidden, for reuse
      (`ListCollectionViewHeaderFooter hidden=true`), and the test's tree walker read hidden views. The walker now
      skips hidden views, as VoiceOver does; the app was right. `WidgetAccessibilityTests` 83/83
- Left, as recommended: (5) columns reflowing as values change width; (9) `.capCenter` vs shrunk digits, per-element
  offsets. Not done, Brian's call: (4) accessibility sizes (#499), (7) "Pedaling vs Coasting, —", (8) "Z3" vs "Zone 3"
- Deferred (Brian, 2026-11-03: "leave all of them for now"): (4) accessibility sizes (#499's `HeroNumber` rework),
  (7) "Pedaling vs Coasting, —" read as a dash, (8) zone rows "Z3 Aerobic" vs the Zone column's "Zone 3, Aerobic"
- [x] Cadence sheet: chart, Avg/Max Cadence and Pedaling vs Coasting in one section, as Heart rate's (Brian);
      re-recorded Cadence Active ×2 (No Data unchanged); UX.md; Cadence snapshots + WidgetAccessibility 86/86

---

## #517 — Add Widget sheet: categories as remembered disclosure groups (2026-11-03)

Branch `feat/517-add-widget-categories`. Plan approved (Brian): Ride, Heart, Power, Fitness, Elevation, Weather, Route;
empty categories hidden; Cadence listed only with a paired cadence sensor (power widgets will gate the same way);
Heart always shows (Watch HR has no pairing record).

- [x] `WidgetCategory`: String/Codable, 7 cases, new titles
- [x] `DashboardWidget.requiredSensor` + `isListed(pairedRoles:)`; Cadence → `.cadence`
- [x] Recategorise: Ascent/Descent/Grade/Elevation → Elevation; Calories → Fitness
- [x] `AppPreferences.collapsedWidgetCategories` (decodeIfPresent); ActiveRide computed state + action
- [x] `AddWidgetCatalog`: DisclosureGroups, heading style (headline, uppercase, cyPrimary), sensor filter, previews
- [x] Tests written: entries, sensor gate, prefs decode, TestStore action, snapshots (collapsed variant added, re-recorded; canvas 1400 → 2100 pt to fit Fitness and Elevation)
- [x] Docs: UX.md §S08, DataModel.md §3.6
- [x] App + test targets build clean
- [x] Snapshot check: the default chevron ignores `.tint` (draws `textPrimary`), so the modifier was dropped and UX.md
      says "system chevron"
- [x] Full `CyclometerTests`: 2431 passed, 1 failed — `rowsPairOneByOnes` still held the old Ride list (missed when
      updating `entriesLargestFirst`); fixed, `AddWidgetSheetTests` 4/4

### #517 review (`/code-review --fix`, 2026-11-03; Brian: "fix 3, 5, 6, 7, 8, 9")
- [x] (3) Collapsed categories decode as names and drop only unknown ones (`["route","force"]` keeps Route)
- [x] (5) `ActiveRideFeature.preferences` doc comment lists every write, #517 and #391 included
- [x] (6) Collapse test moved into the S07 suite, on its `makeStore()`
- [x] (7) UX.md's #142 paragraph points to the #517 categories
- [x] (8) "Ride Widgets" preview in production order
- [x] (9) Collapsed snapshot on its own 1400 pt canvas, re-recorded
- [x] Full `CyclometerTests`: 2432 passed, 0 failed
- Deferred (Brian, 2026-11-03: "leave 1, 2, 3, 4"): (1) 52 pt tap target on category headings; (2) `cyPrimary`
  headings at 2.4:1 in light mode; (4) VoiceOver heading trait inside the disclosure label; (10) sensor gate in
  `entries(in:)`
# #504 — Resume When Moving doesn't resume a ride paused while moving

Rule (Brian): a manual pause is eligible for Resume When Moving once the ride has read as stopped **or** 15 s have
passed since the pause. A Pause tapped while coasting still holds for 15 s (#267).

- [x] Field-case TestStore test (pause at 3.2 m/s, keep riding) — red before the fix
- [x] `ActiveRideFeature`: `manualPauseGraceSeconds = 15`, `pausedAt` set in `pause`, cleared in `resume`, lazily set in `.speed` for a restored ride
- [x] Tests: restored paused ride, Finish alert past the grace, preference off past the grace
- [x] UX.md §S12 Resume When Moving line
- [x] Field case red before the fix (with `pausedAt` declared but unused), `ActiveRideFeatureAutoPauseTests` 19/19 green after.
- [x] 13 exhaustive pause assertions in `ActiveRideFeatureTests` gain `$0.pausedAt = testDate`.
- [x] Brian runs it (walking check)
- [x] Full `CyclometerTests`: 2432 passed, 0 failed. The first run caught 7 tests whose stores lacked a `date` override
      (`pause` now reads it) or asserted a resume without `pausedAt = nil`; fixed in the tests.
- [x] Commit + PR
- [x] Verified on a real ride (Brian)

**Review.** The 15 s grace runs from the pause, stamped in `pause()`. A ride restored paused starts it at the first
reading. A stop still arms the pause immediately, so #267's behaviour after a stop is unchanged.

---

# 2026-11-03 ride (Gibsonville 23, app killed at 14:05) — two fixes

Brian, 2026-11-03: "fix both 1 and 2 (yes). Leave #3." Tone category: "Always .playback".

## A. Radar, All Clear and turn tones are silent while the app is backgrounded
Evidence: 42 × `failed to start … 561015905`, all inside the two background spells after the relaunch;
audiomxd: "AmbientSound … does not have background entitlement". `audio` was dropped from
`UIBackgroundModes` in cc3529d (#329); `.ambient` would stay silenced on lock even with it (BLE.md §13.2 Q4).
- [x] `Info.plist`: `audio` back in `UIBackgroundModes`
- [x] `AudioClient.configureSession`: every tone on `.playback` + `.mixWithOthers` (mixable, so it may start from the
      background); the Danger override branch (`.duckOthers` + speaker) unchanged
- [x] `ToneKind.ringsThroughSilentMode` goes (every tone now rings through); its test goes with it
- [x] Docs: Audio.md Silent Mode column, session code sample and acceptance items; BLE.md §13.2 Q4 resolved;
      PRD §2/§8.3 Silent Mode lines and OQ5 superseded
- [x] App builds
- [ ] Brian runs it: lock the phone, trigger a radar alert / turn tone, hear it (music keeps playing under it)

## B. A ride resumed after a kill loses W2's speed watermark and average line
`speed.speedSamples` and `averageSpeedSamples` are in-memory only; `seedFromSavedTrack` reseeds elevation, HR,
map and calories but not these, so after a kill W2 covers only the time since the relaunch.
- [x] `SpeedHistorySeed` (`Features/ActiveRide/Speed/`): from the saved track before the resume, the last
      `SpeedFeature.historyWindow` of speeds, and the running average replayed the way the tick computes it
      (distance += speed and count += 1 on points above `stationarySpeedMPS`, sample = distance / count)
- [x] `.speedHistorySeeded(SpeedHistorySeed)`: sent from `seedFromSavedTrack`; prepends to both series
- [x] Tests: seed replay (stationary points skipped from the average, window cut, only pre-resume points);
      TestStore resume test that both series come back in front of live samples
- [x] `SpeedHistorySeedTests` 5/5 and `TrackSegmentTests` 9/9 green
- [ ] Brian runs it: kill mid-ride, relaunch, W2 keeps its pre-kill shape

## Then
- [x] Targeted suites, then full `CyclometerTests`: 2439 passed, 0 failed
- [x] Branch `fix/background-tones-and-resumed-speed-history`, commit, PR (#532)

## Review follow-ups (`/code-review --fix`, 2026-11-03; Brian: "fix 1 and 2. None of 3-6")
- [x] (1) `AudioClient.stop`: stops the engine and deactivates the session, called from the ride-end teardown;
      with `audio` back, a running engine would hold the app awake after the ride. `RideEndAudioTests`, red without the call
- [x] (2) The resume seed widened the shared watermark window and crowded W4/W5/W17 to its right edge.
      `SpeedHistorySeed` → `WatermarkSeed` (`Models/`), seeding speed, average, cadence, HR and altitude together;
      `WatermarkSeedTests` 6/6
- [x] Full `CyclometerTests`: 2442 passed, 0 failed; commit, push
- [ ] Brian: finish a ride, lock the phone, app suspends; resume after a kill keeps W4/W5/W17 traces
- Deferred (Brian: "None of 3-6"): (3) W2 ramps across pauses and the kill gap; (4) replayed average can step at
  the resume; (5) elevation/HR seeds can double-count a flush since the resume; (6) Danger override's speaker
  route throws under `.playback`


---

# Route ascent under-counts against RideWithGPS (Gibsonville 23: 797 vs 992 ft)
Analysis: our 797 ft is the 3 m hysteresis floor on a smooth terrain-model profile; 1 m gives 1091 ft, 2 m 984 ft.
The barometer on the ridden route (1 m floor) read 853 ft at 17.1 mi and ~1,100 ft for the whole route. Brian: "1. Yes do this."
- [x] `RouteGeometry.routeGainNoiseMeters = 1.0` for `elevationGainLoss`; `elevationNoiseThresholdMeters` stays 3 m for GPS ride altitude, kicks, chart spans
- [x] `RouteGeometryTests` jitter fixture/threshold tests moved to the new floor
- [ ] Brian runs it: re-import Gibsonville_23.gpx; S20 gain reads ~1,091 ft
- [ ] Open: already-imported routes keep their stored gain (no re-derive pass)
- [x] Max grade 7% was a DEM artifact at mi 22.58 (DEM dip 8 m, barometer 3–4 m). Brian: "Do the 300m window"
      `RouteTerrain.gradeWindowMeters` 100 → 300 m (max grade, climb max grade, narrative grade bands);
      live W16 keeps 100 m via new `ElevationTracker.gradeWindowMeters`
- [ ] Brian runs it: re-imported Gibsonville 23 reads Max 5% grade

## Review follow-ups (`/code-review --fix`, 2026-11-04; Brian: "1. go back to 100m and fill the narrow dips… 2. go with 1.5m. 3. pass, 4. don't change.")
- [x] (1) 300 m window read a punchy route as "Max 3% grade | Punchy". Back to 100 m; `RouteTerrain.filledDips`
      (morphological closing, `dipFillWidthMeters = 100`) before smoothing. Gibsonville: Max 7.3% → 6.2% at mi 8.74,
      a real climb (barometer ~5.5–5.7%). W16 shares the 100 m window again; UX.md back to main
- [x] (2) `routeGainNoiseMeters = 1.5`: whole-metre-rounded files flipped by exactly 1 m. Gibsonville 1,010 ft (1,024 rounded)
- [x] Tests: whole-metre jitter fixture, `filledDipsFillsValleysNotHills`, kicks fixture pins max grade > 6%; build-for-testing green
- (3) Re-derive stored routes: skipped (Brian: "#3 skip"); earlier imports keep their values until re-imported
- (4) Character thresholds unchanged
- [ ] Brian runs it: re-import Gibsonville 23 → ~1,010 ft, Max 6% grade
- [x] Full `CyclometerTests`: first run 2444/2445 — `filledDipsFillsValleysNotHills` caught clamped windows levelling
      a route's first/last 50 m; windows now hang off the ends (−∞ padding). Rerun: 2445 passed, 0 failed

---

## #531 — Heart Rate sheet missing Average / Max (2026-11-04)
Brian chose: a second row, AVERAGE | MAX, under HEART RATE | ZONE in the chart's section.
- [x] `HeartRateMetrics.averageBPM` / `maxBPM` + `average` / `maximum` readings ("—" at 0), fed from `averageHeartRateBPM` / `maxHeartRateBPM`
- [x] `HeartRateList`: second `ReadingColumns` row
- [x] `HeartRateMetricsTests.averageAndMaxReadTheRide`
- [x] UX.md "Sheet: Heart rate" + header line
- [x] Brian runs it (approved)
- [x] Re-record `HeartRateSheetSnapshotTests` (3 references, viewed), run `HeartRateMetricsTests` + `WidgetAccessibilityTests`
- [x] Branch `fix/531-hr-sheet-avg-max`, commit, PR

### Review
HR snapshots + `HeartRateMetricsTests` + `WidgetAccessibilityTests`: 97 passed, 0 failed.

---

## #534 — W1 Speed option B: speed gauge 2×2 (2026-11-04)
Source: Design.sketch "W1 - Speed (2x2) option b" (`ED1F5CFC-…`), UX.md "W1 — Speed option B". A second catalog entry; W1 is unchanged.
Brian chose: (1) the scale is fixed at 0–60 km/h or 0–40 mph, with a tick every 5, and grows to the next 10 once the ride's max passes the top; (2) dark tick = average (`cyTextPrimary`), orange tick = max (`cyRatingOkay`);
(3) unit + W1's ▲/▼ trend on the hero; (4) the factory showcase gets a new page 5, with the gauge at rows 1–2.
- [x] `SpeedGaugeDashboardWidget` — id `speedGauge`, title "Speed Gauge", `[.twoByTwo]`, `.ride`; registered in `DashboardWidgetCatalog.all` after Speed
- [x] `SpeedGaugeWidget` view — corners: avg (TL), max (TR) as `HeroNumber` small with unit "avg"/"max" as drawn; distance (BL), time (BR).
      Centre: 270° arc (track `cyBgTertiary`, fill `cyPrimary`, scale ticks `cyTextTertiary`, avg/max ticks), `HeroNumber` .large + speed unit + `heroTrend`
- [x] Background: W2's speed-area + rising/falling average chart (`AverageSpeedHistoryChart`, made internal) in the lower part of the cell, as drawn
- [x] `SpeedGaugeScale` (pure enum): top of scale, tick values, fraction clamped 0…1 — unit-tested
- [x] Opens the Ride Metrics sheet; VoiceOver value as W1's 2×2
- [x] Previews: active, no reading, imperial, dark, over-scale
- [x] Factory page 5; update `AddWidgetSheetTests` Ride lists; `DashboardLayoutTests` factory coverage
- [x] UX.md "W1 — Speed option B": as built
- [x] Build-for-testing green (no tests run yet)
- [x] Brian runs it (asked for tests, commit, PR)
- [x] Tests: `SpeedGaugeScaleTests`, `AddWidgetSheetTests`, `DashboardLayoutTests`, `WidgetAccessibilityTests`, AddWidgetSheet snapshot
Not drawn: the thin horizontal rule across the mock's chart (it is in the W2 artboard too and looks like a stray image edge).

### Review
AddWidgetSheet snapshots re-recorded (3 references, viewed): the gauge's row pushed Ascent/Descent/Grade off the
fixed canvas, so `expandedHeight` 2100 → 2340, `collapsedHeight` 1400 → 1640. Full `CyclometerTests`: 2453 passed, 0 failed.

## #534 review follow-ups (`/code-review high`, 2026-11-04; Brian: "fix 1-4, 5b")
- [x] (1) `SpeedGaugeScale.top` rounds half-to-even, as the corner's number format does
- [x] (2) `Spacing.gaugeMarker` (3 pt) replaces the literal
- [x] (3) `Trend.speed(_:against:)` moved beside `Trend` in TrendIndicator.swift
- [x] (4) `SpeedWidget.spokenReading(…, size:)` + `SpeedWidget.oneDecimal` shared by W1 and the gauge
- [x] (5b) Filed #540 (M11): implausible speed readings become the ride max
- [x] (8) #350 scope extended to `plottedSeries` (W2 + gauge)
- [x] Build-for-testing green
- [x] Full `CyclometerTests`: 2453 passed, 0 failed

---

## Map a11y tests hang without location permission (2026-11-05; Brian: "fix only the tests")
Cause, proven locally: when the test host's bundle ID has no location decision on the simulator, `MapWidget`'s
`.userLocation` camera spins MapKit in a tracking-mode ↔ authorization-check layout loop forever. The rename to
`xyz.acmeapps.ride` caused tonight's local hang; a fresh CI sim is very likely the #361 "never returned".
The real app is fine: Brian checked on device that it prompts correctly. So no app change.
- [x] `MapWidgetAccessibilityTests`: fail fast with a `#require` on `CLLocationManager().authorizationStatus != .notDetermined`,
      whose message gives the `simctl` grant recipe, instead of hanging the run. Fix the suite comment's cause.
- [x] CI (`tests.yml`): after "Wait for the simulator", install the built app on `$SIM_UDID` and
      `simctl privacy grant location <ID read from the built Info.plist>`; remove the
      `-skip-testing:…/MapWidgetAccessibilityTests` line; rewrite its comment
- [x] Verify locally: reset location for the ID → the suite fails in seconds with the message; grant → 3/3 pass
- [ ] CI: verified only by a push (Brian's call)

### Review
Location reset: all 3 fail in under 0.05 s with the grant message. Granted: 3/3 pass. CI-style run (base sim, `-parallel-testing-enabled NO`,
xcodebuild reinstalling over the `simctl install`) keeps the grant: 3/3 pass. A grant made before `simctl install` is silently lost.
Rename follow-ups in the same branch: `CFBundleDisplayName` moved into Info.plist (generation is off), Overpass UA `AcmeRide/`,
old subsystem in docs; 3 test expectations + the Settings Live Activities snapshot updated. Full `CyclometerTests` minus the Map suite:
2157 passed, 3 failed (those 3, since fixed and rerun green: 29/29).

---

## #460 — Store ascent, descent and calories on the Ride; show them on S15

Plan: `~/.claude/plans/squishy-cooking-wand.md` (approved 2026-11-05).

- [x] `Ride`: `ascentMeters`, `descentMeters`, `activeKilocalories` (optional), `isFinishStatsOwed: Bool = true`
- [x] `RideFinishStats` + `RideSummaryUpdate.finish` (finalize-only, `apply` ignores it)
- [x] `finalizeRide` writes `finish` or marks the ride owed
- [x] Live finish in `ActiveRideFeature` builds `finish` when live state covers the whole ride
- [x] `RideFinishStats.backfill` from the saved track + Health rider; persistence surface; run from `backfillFinishedRides`
- [x] `RideStats` + `fetchRideStats` carry HR, ascent, descent, kcal
- [x] S15 Stats rows, hidden without data, spoken units; previews
- [x] Docs: DataModel.md §3.1/§9, UX.md §S15, `ElevationTracker.Seed` doc
- [x] Tests (plan §Tests 1–10)
- [x] Decisions (2026-11-05): 1 keep Max HR beside Avg HR; 2 hide Avg/Max Cadence without a sensor too (gps-only snapshot moves); 3 Health workout keeps its own energy estimate

### Review
Brian ran it on device: check steps 1–4 fine. Targeted suites (RideFinishStats, PersistenceClient, RideSchemaMigration,
ActiveRideFeatureStateMachine, RideDetailFeature, S15 rows, RideHealthWorkout): 128 passed. S15 snapshots: all-sensors and
gps-only re-recorded (new rows; cadence rows hidden without a sensor), verify run 4/4. Full `CyclometerTests`: 2470 passed, 0 failed.
- [x] Review (`/code-review xhigh --fix`): fixed 1–3 (Finish runs the backfill; a throwing body-mass read leaves rides owed).
  Follow-up: `fetchBodyMass` maps not-determined/denied/unavailable to nil, so a rider who never answered Health's prompt
  isn't owed forever. #4 fixed: a throwing body-mass read at ride start sets `isBodyMassReadFailed`, and the Finish leaves
  the ride owed instead of storing no calories (W23 unchanged). #6 (S15 hides rows while the backfill runs, no refresh)
  — monitor. #12 not a bug: ALL CAPS is for dashboard labels; CLAUDE.md now says so.

---

## CI snapshot failures since #542 (fixed on #460's branch)

- [x] Cause: the `xcode-27-arm64/20261104` runner image added iOS 27.2, and `resolve-simulator.sh` picked the newest runtime. On 27.2 the anti-aliased edges of arcs render differently: HR zone donuts and the Live Activity ring. That broke 8 snapshots (AddWidgetSheet catalog, 5 Dynamic Island, 2 Lock Screen route). #541's run used 27.1 on the older image and passed.
- [x] Reproduced locally: same 8 fail on an iPhone 17 Pro on iOS 27.2, all 27 pass on 27.0.
- [x] Fix: the resolver prefers `PREFERRED_RUNTIME` (27.0, the reference runtime) after the device name, then falls back to the newest. It also prints the chosen device's runtime.

---

## #536 — S15 whole-ride metric sections, with the calorie series stored at the finish

Plan: `~/.claude/plans/typed-fluttering-kahn.md` (approved 2026-11-05).

- [x] A. Calorie series: `CaloriePoint` Codable, `CalorieSeries.closing`, `RideFinishStats.calorieSeries` (live + backfill), `Ride.calorieSeriesData`, `write`, `RideStats` fields
- [x] B. Builders: `RideDetailTrack`, `ElevationTracker.replaying`, unwindowed `WatermarkSeed`, one `wholeRide` builder per metrics type
- [x] C. Shared section content views (`showsCurrent`), S15 sections in §S15 order, old Elevation/HR Profile sections removed
- [x] D. Docs: DataModel.md §3.1/§9, UX.md §S15 "As built"
- [x] Tests: CalorieSeries, RideFinishStats, PersistenceClient, schema migration, RideDetailMetrics, RideDetailFeature, a11y, snapshots
- [x] Decisions (2026-11-05): 1 rides finished since #460 keep no series (no extra backfill); 2 Distance row dropped on S15; 3 zones resolve now; 4 live finish stores the dashboard's series + a closing point

### Review

Brian ran it in the app and verified it (2026-11-05). Targeted run: every builder, series, finish-stats, migration, persistence, feature and a11y test passed. The five sheet snapshot suites and AddWidgetSheet passed **without re-recording**, so splitting the sections out changed nothing on the dashboard sheets. S15 references were re-recorded (all-sensors, gps-only, on-route, deleted-route) and no-altitude was added, on a 4,800 pt canvas. Full `CyclometerTests`: 2,483 passed, 0 failed.
- The first recording showed a calorie chart that dipped and then jumped. Cause: the fixture's summary said 4,712 s against a 1,800 s track. Minutes past the end of the track fell below the heart-rate model's 50% coverage, so they dropped to physics. The fixture now matches its track. A real ride's track covers its own recording time, so this was not an app bug.
- Found, not fixed: the Cadence sheet's "Pedaling vs Coasting" row has no explicit VoiceOver label or value, both on the sheet and on S15.

---

## Xcode Cloud versioning (option 1: repo owns the version, tag triggers the release)

Decision (2026-11-05): build numbers come from Xcode Cloud (`CI_BUILD_NUMBER`, applied by App Store Connect on upload). `MARKETING_VERSION` lives once in the repo; a `v<version>` tag starts the Release workflow, and CI fails if the tag and the repo disagree.

- [x] Move `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` from the 4 targets to the project-level build settings
- [x] Verify: `-showBuildSettings` for all 4 targets matches the baseline
- [x] `ci_scripts/ci_pre_xcodebuild.sh`: when `CI_TAG` is set, require `v<MARKETING_VERSION>`, and exactly one `MARKETING_VERSION` in the project (catches a per-target override from Xcode's General tab)
- [x] Exercise the script locally: matching tag, mismatched tag, bad tag format, no tag, a re-added target override
- [ ] Brian: Release workflow start condition = Tag Changes `v*`; App Store Connect next build number above any manual upload

### Review

`-showBuildSettings` (Release) is identical to the baseline for all 4 targets. A simulator build gives 1.0 (1) for both the app and the widget extension. The script passed with no tag (skips) and a matching tag, and failed with a clear message for: a mismatched tag, a tag without `v`, a `-beta` suffix, a 4-part version, a re-added target override, and a `[config=…]` override. The last one first exited silently under `pipefail`; fixed. Not run on Xcode Cloud yet.

---

## #537 — S15 map sheet: basemaps, event layers, route coloring (blocked on #538)

Plan approved 2026-11-05 (`~/.claude/plans/generic-mapping-catmull.md`, appendix). Start on `feat/537` from `main` once #538 merges.


#### Context
UX.md §S15's Map Details section puts three sets of controls in #538's full-screen map sheet: basemaps, event layers (vehicle passes, stops) and route coloring (speed, grade, cadence, HR). Branch `feat/537` after #538 merges.

**Decisions (Brian):**
1. #538 first.
2. Stops come from persisted pause events, not `segmentIndex`. `segmentIndex` goes up on every resume, and also when a ride killed while recording comes back (`ActiveRideFeature.swift:1776`). GPS gaps don't change it.
3. Speed uses 5 ride-relative bands on the `mapGrade1–5` ramp.
4. Descents are colored as flat (`mapGrade1`).

**Assumptions:**
- Rides recorded before the change have no pause events, so no Stops toggle and no fallback to segments.
- A pause the ride ends in is not a stop.
- Sheet choices reset on each open.
- The controls are a toolbar `Menu` plus a bottom legend. Check Design.sketch first.

#### 1. Record pauses (shared path, so the full suite runs)
- `Models/RidePause.swift`: `RidePause { startedAt: Date; endedAt: Date?; isAuto: Bool }`, Codable.
- `Ride.pausesData: Data?` plus a computed `pauses`, on the `syncRecordsData` pattern. Include it in `summarySnapshot`.
- `RideSummaryUpdate.pauses = []`, written by `RidePersistenceActor.apply`.
- `ActiveRideFeature`:
  - Add `State.pauses`.
  - `pause(_:)` appends an open `RidePause` (`isAuto: state.isAutoPaused`) before its checkpoint.
  - `resume(_:)` closes it before its checkpoint.
  - Restore `pauses` from the summary next to `trackSegmentIndex`.
- `RideStats` and `fetchRideStats` carry `pauses`.

#### 2. Pure models (`Features/Rides/`)
- **`RideMapTrack`**, built in the track-load effect: per-segment coordinate, timestamp, speed, HR, cadence and grade.
  - Grade: resample with `RouteGeometry.elevationProfile` to `RouteTerrain.sampleSpacingMeters`, then `RouteTerrain.grades`, the 100 m window.
  - No dip-fill (the altitude is barometric), and the window never crosses a pause.
- **`RideStops.stops(pauses:track:)`:** one stop per closed pause, at the last point at or before `startedAt`, with its duration and whether it was auto.
- **`RouteColoring`** (`.plain`, `.speed`, `.grade`, `.cadence`, `.heartRate`):
  - `runs(track:zones:)` gives each point a band, joins equal runs, and folds runs under a minimum length into the run before. Runs share boundary coordinates and never join across a pause.
  - `legend(...)` lists each band's color and range in the rider's units.
- **Bands:**
  - Speed: five equal bands between the 5th and 95th percentile moving speed, on `mapGrade1–5`.
  - Grade: `mapGrade1–5` at 0–3, 3–6, 6–9, 9–12 and 12+ %; descents use `mapGrade1`.
  - HR: `.hrZone(n)` against `heartRateZoneBounds`.
  - Cadence: `CadenceZone.color` via `CadenceZoneBoundaries.zone(forRPM:)`.
  - No reading or 0 rpm: `cyTextTertiary`.
  - No new tokens.

#### 3. Sheet state and UI (on #538's `RideMapSheetFeature`)
- **State:** `basemap` (`.standard`, `.hybrid`, `.imagery`, with `.realistic` elevation), `showsPasses`, `showsStops`, `coloring`, cached `coloredRuns`.
- **Actions:** `basemapSelected`, `layerToggled`, `routeColoringSelected`. Recompute the runs when the coloring changes, and on `healthProfileFetched` while HR is selected.
- **Availability:**
  - Cadence needs `store.cadence`, HR needs `heartRateMetrics`, Grade needs `elevationMetrics`.
  - The pass toggle is absent with `vehiclePassCount == nil`; the Stops toggle is absent with no stops.
- **Controls:** a toolbar `Menu` "Map Options" with an inline Picker for Map (Standard, Hybrid, Satellite), Toggles for Vehicle Passes and Stops, and an inline Picker for Color Route By.
- **Markers:**
  - Passes reuse `passLabel` and `passTint`.
  - Stops are `pause.fill` (manual) or `pause.circle.fill` (auto), labelled with the duration. VoiceOver reads "Pause, 3 minutes" or "Auto pause, 3 minutes".
- **`RideMapLegend`:** a bottom overlay when the coloring isn't Plain, one accessibility element, with previews for each coloring.
- **Docs:** UX.md §S15 Map Details "As built (#537)", including the assumptions.

#### Verification
- **TestStore pause recording:** manual and auto pauses, resume closes, a kill while paused then resume, a kill while active records nothing, finish while paused stays open.
- **Storage:** `RideSchemaMigrationTests` (an old store opens with `pauses == []`); a pauses round-trip.
- **`RideStopsTests`:** both kinds of pause; an open pause is excluded; no stop from a GPS gap or a kill.
- **`RouteColoringTests`:** each metric's bands; descents flat; speed percentiles and an all-equal-speed ride; zone edges; neutral for no reading; folding of short runs; no join across a pause; the legend in both unit systems.
- **Availability (reducer):** GPS-only, no radar, no stops.
- **Snapshots:** `RideMapLegend` per coloring, not the live Map.
- **Simulator:** basemaps, layers, every coloring on a long ride (polyline count, lag), VoiceOver.
- **Full suite**, then commit, PR and review.

- [x] 1. Record pauses (RidePause, Ride.pausesData, RideSummaryUpdate, ActiveRideFeature pause/resume/restore, RideStats)
- [x] 2. Pure models (RideMapTrack, RideStops, RouteColoring + legend)
- [x] 3. Sheet state and UI (Map Options menu, markers, RideMapLegend)
- [x] Tests, snapshots, simulator check, full suite
- [x] UX.md §S15 Map Details "As built (#537)"

---

## #538 — S15 Ride Detail redesign: map header, toolbar, Summary, section order

Plan approved 2026-11-05 (`~/.claude/plans/generic-mapping-catmull.md`). Branch `feat/538`.

Decisions (2026-11-05): 1 #538 before #537; 2 the title block's moving time is `RideStats.movingSeconds`; 3 notes show under the title block when not empty.

- [x] 0. Check Design.sketch for an S15 artboard; raise any difference before following it
- [x] 1. Data: `RideStats` gains `endedAt`, `notes`, `gpxFileURL`; `updateRideNotes` client + actor + mock hook
- [x] 2. Reducer: `Destination` (mapSheet / passes / edit), `RideMapSheetFeature`, `RideEditFeature`, save in the parent (rename, notes, GPX rewrite when the title changes), `delegate(.rideEdited)` → S14 and S20 reload
- [x] 3. View: background map header (50% screen height, 80 pt fade, no interaction, framed above the title), clear header row, `RideDetailHeaderChrome` (fade, stretch, toolbar title), title block with notes, Share + Edit toolbar, Summary `ReadingColumns`, section order, Stats removed, Vehicle Passes row + sheet, map sheet (W8 pattern)
- [x] Previews for every state
- [x] Tests: RideDetailFeature, Rides/Routes reload, header chrome, persistence, accessibility, snapshots (no-track, notes; scrolled dropped, see Review)
- [x] Hand to Brian to run; full CyclometerTests before pushing
- [x] UX.md §S15 "As built (#538)"; DataModel.md if it lists RideStats (it doesn't)
- [x] Sketch decisions (2026-11-05, "S15 - Ride Detail (Alternative)"): Share + Edit as separate buttons (not Sketch's … menu); inset-grouped List kept (not Sketch's plain page); title block's distance and moving time unlabelled, as in Sketch

### #538 Review (2026-11-06)

- **Brian's run:**
  - The route fits between the toolbar and the fade, and the title sits at the fade. Pull-to-stretch works.
  - Two fixes came out of it:
    1. **Header zoom on a loop under a mile.** The header used `RoutesMapCamera`'s 1.7 km floor. It now uses `RideMapThumbnail.headerRect` (tight, 200 m floor) plus point margins.
    2. **Toolbar title animation.** The title is now always laid out in `.principal` and fades in while rising 8 pt. Inserting it had made the bar reveal it from the centre.
- **Tests:**
  - New: `RideDetailEditTests`, `RideEditFeatureTests`, `RideDetailHeaderChromeTests`, `headerRect` cases, `updateRideNotes` and GPX-presence persistence cases, the Rides/Routes stack patch, and the AppFeature reload.
  - A11y now checks that the Summary is spoken with its units. Its host grew to 2,400 pt so the lazy list builds the zone rows.
  - Snapshots re-recorded. The map placeholder now `.ignoresSafeArea()`, as the `Map` does.
- **Deviation: no scrolled snapshot.** The first `onScrollGeometryChange` resets a seeded offset. Pinning the offset would draw a faded map over content that hasn't moved, a state the app never shows. The chrome arithmetic is unit-tested, and Brian checked it on device.
- **Full `CyclometerTests`:** passed, 2,507 cases.
- **Follow-up:** #546, the absolute GPX path (Share is hidden after a container move).

### #537 Review (2026-11-06)

- **Built as planned:**
  - pauses recorded on the ride
  - `RideMapTrack`, `RideStops` and `RouteColorScale`
  - the Map Options menu, stop and pass markers, and the legend
- **Brian's run:**
  - **Basemap didn't redraw.** It changed only after a coloring was picked: the sheet handed the map `store.state` whole, so the basemap and layer reads weren't observed. The map now gets each field read from the store. Lesson and memory recorded.
  - **The basemap is remembered** (`AppPreferences.rideMapBasemap`).
  - **Satellite** is now MapKit's hybrid style; plain imagery was dropped.
- **Not verified on device:** the pass layer, since Brian's only ride has no passes. Stops need a ride recorded on this build. The "Map" preview covers both.
- **Tests:**
  - `RidePauseRecordingTests`, `RideMapTrackGradeTests`, `RideStopsTests`, `RouteColorScaleTests`, `RideMapSheetFeatureTests`, `RideDetailMapSheetTests`
  - storage round-trip, migration, preferences decode
  - `RideMapLegendSnapshotTests` (8 references)
  - 14 exhaustive `ActiveRideFeatureTests` updated for the new `pauses` state
- **Full `CyclometerTests`:** passed, 2,565 cases.

---

## #548 — Merge Climbing and Grade into Ride Detail's Elevation section

- [x] `ReadingColumns(maxColumns:)` caps the grid; test in `ReadingColumnsTests`
- [x] `ElevationRideSection`: chart, then Highest | Lowest, Ascent | Descent, Steepest, two columns
- [x] S15 uses it; the Elevation sheet inlines its own three sections (the shared ones had no other user)
- [x] UX.md §S15 as-built note
- [x] Brian checks on device
- [x] Re-recorded 12 `RideDetailSnapshotTests` references (no-altitude unchanged); `ElevationSheetSnapshotTests` unchanged; full suite 2568 passed, 0 failed

**Review:** builds clean. Live Elevation sheet's layout is untouched by design.

---

## #547 — Pace splits in Ride Detail's Pace section

- [x] `PaceSplits.splits` replays the tick's rule on moving time; boundary seconds shared; partial last split, "0.0" leftover dropped, none under one unit
- [x] `RideDetailTrack.paceSplits` per unit system; `RideMetrics.paceSplits` (empty on the live sheet)
- [x] `PaceSplitRows`: header, 5 rows, "More" `DisclosureGroup`; pace right-aligned (Brian: no time column, collapse after 5)
- [x] `RidePaceSplitsTests`, `RideDetailMetricsTests` updates, `testRideDetailPaceSplits` snapshot
- [x] UX.md §S15 as-built note
- [x] Brian checks on device
- [x] Re-recorded 14 `RideDetailSnapshotTests` references (fixture is 6.7 mi: 5 rows and "More"); each first differs at the Pace section, nothing above it changed; 4 new `testRideDetailPaceSplits` references
- [x] Targeted suites green; full `CyclometerTests` passed, 0 failed

**Review:** splits are replayed with the odometer's rule, so they add up to the stored Moving Time (pinned in `RideDetailMetricsTests`). The live Ride Metrics sheet is unchanged: its `RideMetrics` carries no splits.

---

## #148 — WeatherClient: the WeatherKit dependency (M10.6)

Plan: `~/.claude/plans/wiggly-brewing-dawn.md`. No UI. Attribution is in scope; `testValue` returns fixtures (decided in planning).

- [x] Branch `feat/148-weather-client`
- [x] `Models/WeatherReading.swift`: `WeatherReading`, `WeatherSourceAttribution`, `WeatherCondition(_ kit:)` mapping, fixtures
- [x] `Clients/Weather/WeatherClient.swift`: `current` / `hourlyForecast` / `attribution`; live, test = preview = fixtures, `unavailable`
- [x] `com.apple.developer.weatherkit` entitlement
- [x] `WeatherClientTests` (mapping table over `allCases`, fixtures, `unavailable`)
- [x] TCA.md §8 Clients list; PRD §12 Privacy bullet + changelog row
- [x] Build; `WeatherClientTests` 39/39 (34 mapping cases); full `CyclometerTests` 2619 passed, 0 failed

**Review:** a data layer only, with no caller yet. Code and issue diverge in one place: the issue asked for `@DependencyClient`, but every client in the repo is a plain struct + `DependencyKey`, so this follows `GeocodingClient`. Only the pure condition mapping and the fixtures are unit-tested. The live WeatherKit path waits for the App Service on the App ID and first runs end to end with #149.

---

## CSC sensors never reconnect after a >3 min walk-away (ride 2026-11-09)

Ride log: speed + cadence dropped at 14:43:26, `BLECSCClient` gave up at attempt 10 (14:46:28) and released the slots; iOS's pending connect completed at 14:47:04, but `.connected` for an unknown slot is ignored, so the link sat up with no notify subscription. The radar (unbounded ladder) recovered at 14:46:38.

- [x] Branch `fix/csc-reconnect-never-gives-up` off `main`
- [x] `BLECSCClient`: drop `maxReconnectAttempts`; ladder runs until the slot leaves `.reconnecting` (match `VariaRadarClient`)
- [x] `BLECSCClientTests`: `reconnectGivesUp` → past 10 attempts the role stays `.reconnecting`, keeps connecting, and a late `.connected` restores it; `SteppedClock` doc reference
- [x] BLE.md §6.1: no attempt cap; drop the give-up banner
- [x] Brian checks on device (walk away > 3 min, come back)
- [x] Targeted `BLECSCIntegrationTests` 38/38; full `CyclometerTests` 2294 passed, 0 failed

**Review:** the speed/cadence client now handles reconnects the same way as `VariaRadarClient`. The spec's 10-attempt cap was the bug, so BLE.md §6.1 now describes the uncapped ladder. Nothing ever showed the give-up banner, so nothing else depended on it. Speed falls back to GPS based on missing readings (#390), so a long `.reconnecting` was already handled.

**Code review (`/code-review --fix`):** fixed the comment and §6.1 (a drop leaves no connect pending, because `BLECentral` connects without auto-reconnect, so the ladder's first attempt places the request); §6.1 now lists role reassignment as an exit; added a §12 row; `reconnectNeverGivesUp` now drives the late connect to `.active` and checks the ladder goes idle. The review ran `BLECSCIntegrationTests` + `BLECSCBackoffTests`: 40/40. On the count: the full run has 2626 raw `passed` lines, comparable to #148's 2619. The 2294 above was a unique-name count. Left for Brian: an interrogating (no-role) slot that drops now reconnects forever; `.connected` for a paired peripheral with no slot is still dropped; the uncapped ladder logs a `.notice` every 30 s; the two ladders could share one helper.
## #149 — Start Sheet forecast weather (S05.1)

Plan: `~/.claude/plans/wiggly-brewing-dawn.md`. Decided this session: current row + hourly strip, between Ride Setup and Sensors; strip covers the route's estimated time (past rides of the route → recent average speed → 3 h), 3 h with no route.

- [x] Branch `feat/149-start-sheet-weather`
- [x] `isDaylight` on `WeatherReading`; `RideDurationEstimate`, `CompassPoint`, condition symbols + tests. Temperature uses the locale's `.weather` unit, not `UnitSystem` (UK: mph but °C)
- [x] `StartSheetFeature`: weather + route-estimate effects, `forecastHours`; reducer tests (existing `.task` tests get the extra receive)
- [x] `UI/Components/Weather/` (`CurrentWeatherRow`, `HourlyForecastStrip`, `WeatherAttributionFooter`), sheet section, previews
- [x] Snapshots recorded, PNGs checked by eye, re-run green. First recording caught multicolor symbols vanishing in light mode → hierarchical `cyTextSecondary` (Brian's pick)
- [x] In-app privacy text, PRD §12 + changelog, UX §S05.1
- [x] Brian's review: temperature as a small `HeroNumber` (unit stays lowercase "°c", his call); strip fills the row and scrolls only when it must (`ViewThatFits`); "Legal" on the mark's baseline (mark checked tight-cropped); hero on the row's last baseline (lesson recorded)
- [x] Full `CyclometerTests`: 2661 passed, 0 failed; commit + PR

**Review:** the first screen to call WeatherKit. The live path, the real mark loading and the App Service on the App ID are still unchecked on a device: tests run on the fixture client, and `AsyncImage` can't load in a snapshot. The route-time estimate is built from moving time, so it leaves out stops.

**Review follow-ups (Brian's picks from `/code-review`):**
- [x] Location on but no fix → "Weather unavailable"; "Turn on Location" only when it's off
- [x] Route rides under 25% of the route don't count; strip capped at 12 h
- [x] Ride history read only when the route's rides can't answer (`fromRouteRides` / `fromRecentRides`)
- [x] One WeatherKit request: `WeatherClient.forecast` (current + hourly) replaces `hourlyForecast`
- [x] "Calm" for still air; mark and strip symbols scale with Dynamic Type; VoiceOver "… chance of rain"; no "-0°"
- [x] Deferred: "Now" by position, noted on #204
- [x] Full `CyclometerTests`: 2666 passed, 0 failed

---

## #150 — W10 Weather widget (wind primary) + Weather sheet

Plan: `~/.claude/plans/velvety-dancing-bubble.md`. Decided this session: 1×1 and 2×1; arrow relative to travel (up = tailwind), holding the last good course; factory page 3 only; sheet = current conditions + hourly strip; the Apple-Weather-style wind map is a new issue shared with #204.

- [x] Branch `feat/150-weather-widget`
- [x] `RelativeWind` + `RelativeWindTests`
- [x] `RideWeatherFeature` + `RideWeatherFeatureTests`, scoped into `ActiveRideFeature`; five `ActiveRideFeatureLocationTests` gain the `.weather` receives
- [x] `WeatherWidgetView`, `WeatherDashboardWidget`, catalog line, factory page 3 placements
- [x] `WeatherSheet` (readings, hourly strip, attribution); `StartSheetForecast` → `AttributedForecast` in `Models/`, with the shared `hours(within:)`
- [x] Brian runs it
- [x] Snapshots recorded and checked by eye (14 widget, 3 sheet); `AddWidgetSheetTests`, `DashboardLayoutTests`, `AppPreferencesTests`, `WidgetAccessibilityTests` updated; both snapshot suites on CI's skip-list
- [x] UX.md §W10 / §S08, PRD §12 + changelog 0.6.16, TCA.md §8, in-app privacy text ("and during a ride")
- [x] Wind-map issue filed as #561, static first (Brian: "probably not animated right now")
- [x] Full `CyclometerTests`: 2714 passed, 0 failed; commit + PR
- [x] Brian's first run: card label is "Weather" (the widget's name), not "Wind". Arrow confirmed on the simulator; hidden while walking is the 2 m/s course floor, left as is
- [x] Smart rain state (Brian's ask): `RainOutlook` — any hour within 2 h at ≥ 50% chance — swaps both sizes from wind to rain chance, symbol and start hour ("Now" / the hour); `RainOutlookTests`
- [x] 2×1 in rain (Brian's ask): rain hero on the left, the wind stepped down beside the temperature on the right

**Review:** W10 is the first surface to call WeatherKit during a ride. Differences from the plan: the factory 2×1 is on page 5 under the speed gauge, not page 3, because a page holds a widget once (Brian's "page 3 only" couldn't hold both sizes; his call where it ends up). The stale-forecast expiry runs on a location fix, so with GPS gone entirely an old reading stays. The forecast is fetched every 10 minutes of any ride, whether or not W10 is on a page. Not covered by tests: the live WeatherKit path and the real attribution mark.
- [x] `/code-review --fix`: stalled request replaced after 10 min; shared `WeatherClient.attributedForecast` and `LocationUpdate.course`; S08 sample has a forecast; PRD §12 one-minute retry. My replace-all had ticked eight earlier tasks' "Brian runs it" boxes; re-opened
- [x] Brian's picks from the review: rain "Now" and its window measured from the clock, not the fetch; "15:00" on a 24-hour clock; a forecast goes at an hour old by the clock (`forecast(at:)`, checked each minute), even with no fixes. Kept: lowercase units, fetching with W10 unplaced (#151 records it), permanent-failure retries, attribution re-fetch, .5 rounding
- [x] The review's shared fetch read `\.date` up front, failing `StartSheetFeatureTests.weatherFails` (no date provided); `now` is a closure now
- [x] Full `CyclometerTests`: 2716 passed, 0 failed

---

## #151 — S15 Ride Detail weather summary (temperature, humidity, wind split)

Plan: `~/.claude/plans/151-shimmering-moonbeam.md`. Brian's picks: capture every W10 fetch; wind as head/cross/tail share of moving time; S20 conditions left for #204.

- [x] `RideWeatherSample` replaces `RideWeather`; `Ride.weather` is a sample list in the same `weatherData` column (no schema change)
- [x] `RideWeatherFeature` keeps `samples`; threaded through `RideSummaryUpdate` → `apply` → `summarySnapshot` → `init(resuming:)`
- [x] `RideDetailTrack.movingHeadings` + `RideWindExposure`
- [x] `RideStats.weather`; S15 attribution fetch; `windExposure` on state
- [x] Sketch check: S15 has a "weather placeholder" in the title block, so Brian picked the title block + split bar over a separate section; `RideWeatherBlock` + previews; weather snapshot recorded and checked by eye (not yet approved)
- [x] Brian moved it: a standalone Weather section after Time (attribution in its footer), not the title block; snapshot re-recorded and checked by eye
- [x] Brian: attribution smaller everywhere — `Spacing.weatherMark` 16 → 12 pt, footer `.caption` → `.caption2`; Start sheet (6) and Weather sheet (2) references re-recorded, only the footer moved
- [x] Build; Brian runs it
- [x] Tests: `RideWeatherFeatureTests` (+1, four receives record the sample), new `RideWeatherRecordingTests` (6) and `RideWindExposureTests` (10), `RideDetailFeatureTests` (+3); snapshots checked by eye
- [x] UX.md §S15 as-built + Updated line, PRD §12 + changelog 0.6.17, TCA.md §8
- [x] Full `CyclometerTests`: first run 5 failures in `ActiveRideFeatureLocationTests` (its exhaustive weather receive now records a sample; helper updated); rerun 2737 passed, 0 failed
- [x] Commit → PR

**Review:** Two changes from the plan, both Brian's: the weather sits in its own section after Time, not in Sketch's title-block placeholder; and WeatherKit's footer is smaller everywhere (12 pt mark, caption2). A U-turn leaves a few seconds with no direction, or one second pointing the old way, while the 20 m baseline swings round. Not covered by tests: the live WeatherKit path, and the real attribution mark (the snapshots show the service name).
- [x] `/code-review --fix` (xhigh): S15 asks WeatherKit for its attribution only for a ride with weather, after the stats; shared `spokenWholeDegrees`; PRD 0.6.17 no longer says "no new request"; DataModel.md §3.1 / OQDM10 updated from `RideWeather`; stale comments. Skipped, for Brian: an offline attribution fallback (service name + fixed legal URL); the 0.5 m/s calm threshold vs W10's "rounds to 0"; silent decode failure and 30 s re-encode (shared with `pauses`, better fixed for every JSON column at once); `movingHeadings` kept in state
- [x] Full `CyclometerTests` after the review: 2738 passed, 0 failed
- [x] Brian's picks from the review: offline, S15 credits stored weather as "Apple Weather" with WeatherKit's fixed legal URL (`WeatherSourceAttribution.offline`, mark URLs now optional); 0.5 m/s calm kept; silent JSON decode/encode filed as #563 (M11) for every column; `movingHeadings` left as is
- [x] Full `CyclometerTests` after the fallback: 2738 passed, 0 failed

---

## #204 — S20 Route Detail weather (live conditions, hourly strip, Previous Rides conditions)

Plan: `~/.claude/plans/delegated-frolicking-babbage.md`. Brian's picks: the map's wind overlay moves to #561 (forecast at arrival time); S20 shows the hourly strip with the "Now" fix; Previous Rides conditions are in scope.

- [x] `HourlyForecastStrip` takes `now`; "Now" on the hour containing it (`isNow(_:at:)`); S05.1 and W10 pass theirs
- [x] Ride window moves to `AttributedForecast.rideHours(estimate:from:)` (constants + the min/default rule, shared by S05.1 and S20)
- [x] `RouteDetailFeature`: `RouteWeather` state, weather fetched at the route's start after `routeLoaded`, `forecastHours(at:)`
- [x] S20 view: `TimelineView` shell, `RouteWeatherSection`, previews
- [x] Previous Rides conditions: `RouteRideSummary.weather`, `prevailingCondition`, the row's second line
- [x] UX.md §S20 / §S15; edit #204, comment on #561
- [ ] Build; Brian runs it
- [x] Brian: offline says "Offline: Weather unavailable", anything else "Weather unavailable". New `NetworkStatusClient` (`NWPathMonitor`), asked only after WeatherKit throws (its `WeatherError` has no offline case); `RouteWeather.Unavailable` `.offline` / `.failed`; UX.md §S20
- [x] Brian: S05.1 and W10 too. S05.1: `StartSheetWeather.Unavailable.offline`. W10: `fetchFailed(offline:)` → `isLastFailureOffline` (cleared by the next answer); the sheet's footer says Offline only with no forecast left; the card keeps "—". UX.md §S05.1 / §W10
- [x] Tests: `RouteDetailFeatureTests` (+6 incl. arguments: weather at the start, online/offline failure, no geometry, strip by the clock and by the route's rides), `RideWeatherFeatureTests` (+3, offline threaded through the existing three), `StartSheetFeatureTests` (+1 offline), new `WeatherDisplayTests` (5: `isNow`, `prevailingCondition`), `RoutePersistenceTests` (route rides carry `weather`). `RoutesNavigationTests` needed `\.date` pinned: a pushed S20 now fetches weather. Snapshots: S20's 12 re-recorded + 6 new (loading, offline, unavailable), S05.1 and W10 offline added and checked by eye; every existing S05.1 and W10 reference passed unchanged. Targeted run: 124 passed, 0 failed
- [x] Full `CyclometerTests`: 2758 passed, 0 failed
- [x] Commit → PR

**Review:** S20's weather is live at the route's start, with the hourly strip sized by the route's own rides; Previous Rides rows carry their conditions. Changes from the plan, all Brian's: offline is named ("Offline: Weather unavailable") on S20, S05.1 and W10's sheet, through a new `NetworkStatusClient` asked only after WeatherKit fails; the ride window became one `AttributedForecast.rideHours` rather than two moved constants. The map's wind overlay moved to #561. Not covered by tests: the live WeatherKit and `NWPathMonitor` paths (whether iterating the monitor starts it is [Likely], to be seen on device in airplane mode). The narrative S20 reference is unchanged: its Weather section is below the canvas.

---

# #561 — Wind map: wind direction over the map and route

Plan: `~/.claude/plans/velvet-wandering-lampson.md` (approved 2026-11-13). Brian's calls: no route → W10's one reading drawn as an even field (no extra requests); route → 1 sample per 10 km, 2–8, the screen's existing forecast as sample 0, each at the forecast hour the rider reaches it; the map tops W10's sheet at 220 pt; mid-ride arrivals at this ride's average moving speed after 5 km, the route estimate before.

- [x] Branch `feat/561-wind-map` from `origin/main`
- [x] Pure model (`WindSample`, `WindSampling`, `WindArrowGeometry`) + `AttributedForecast` ride-window refactor, with tests
- [x] `WeatherClient.wind(at:)` + `RouteWindFeature`, with TestStore tests
- [x] `WindLayer` map content
- [x] S20 wiring + tests
- [x] Shared ride-estimate helper (S05.1 unchanged)
- [x] W10 wiring: sheet map row, `ActiveRideFeature` tests
- [x] Snapshots: placeholder map row; two new W10 references recorded and checked by eye (existing ones unchanged: no rider → no map row)
- [x] Docs: UX.md §W10, §S20, header; TCA.md §8
- [x] Hand over to Brian to run
- [x] Targeted run: 138 passed, 0 failed. First run caught floating-point noise adding a sample (a 20 km fixture measured 20 000.0001 m): fixed in the model with a 1 m tolerance (`spacingToleranceMeters`), not in the tests
- [x] Full `CyclometerTests`: 2808 passed, 0 failed
- [x] Commit → PR

**Review:** The wind map is one `WindLayer` overlay and one `RouteWindFeature` reducer, drawn on W10's sheet and S20's map. A free ride spends no extra requests; a route spends one fewer than its samples (2–8), since the screen's forecast is the first. Changes from the plan: W10 with a route frames the whole route plus the rider (the view doesn't know progress); the free-ride field uses 4 columns so no arrow sits under the rider's dot. Known gaps: with turn-by-turn off, `progressMeters` is never set, so W10 samples from the route's start; on a route, W10's own arrow sits under the rider's dot; arrow colour (`cyTextPrimary` edged `cyBgPrimary`) is unconfirmed on device; S15's recorded-weather layer is a follow-up. Not covered by tests: the live `Map` rendering and WeatherKit's live path.

**Code review (73bdc74):** the turn-by-turn-off gap above is fixed: W10 now places the rider on the route by projection. S20 clears stale arrows on a failed refetch and keeps rides on a failed read. `WeatherMap` takes only what it draws. Full suite: 2811/2811.

---

## #152 — Rain-along-route alerts during a ride (M10.6)

Plan: rain chance ≥ 50% at any route point reached within 2 h (rider's spot included, each point judged by its arrival hour), checked on every W10 refresh, shown as a silent 4 s banner in the top slot. Re-fires on each check while wet. No toggle. Never through `AlertOrchestratorFeature`.

- [x] `AttributedForecast.hour(containing:in:)`; `WindSampling.reading` uses it
- [x] `WindSampling` `toMeters:` cap (loop rule only when the end is the total)
- [x] `RainAhead` model + shared precipitation name/symbol with `RainOutlook`
- [x] `WeatherClient.forecasts(at:)` → `PointForecast`; `wind(at:)` rebuilt on it
- [x] `RideWeatherFeature`: `rainAhead`, `checkRainAhead`, `rainAheadChecked`, `rainBannerDismissed` (not via `forecastLoaded`)
- [x] `ActiveRideFeature+RainAhead`: on `.weather(.forecastLoaded)`, sample the 2 h ahead; share progress + own-speed helpers with route wind
- [x] `RideDashboardView.banner(…rain:…)`; whole-number distance on `UnitSystem`; copy "Rain 70% · 18.4 km ahead" / "· here" (reused `turnDistance`, not a new whole-number formatter: it already handles metres close in)
- [x] Docs: PRD §12 + changelog, in-app privacy text, UX.md banner slot + W10, TCA.md file map
- [x] Tests: RainAhead, WindSampling, forecasts(at:), ActiveRideRainAhead, RideBannerPriority, NavigationPipeline call site
- [x] Build + targeted suites (93/93)
- [x] Brian verified → full suite → commit → PR

**Review:** Rain along the route reuses the wind map's sampling, capped at the stretch reached within `RainOutlook.window`, and the client's per-point fan-out (`forecasts(at:)`, which `wind(at:)` now wraps). Each point is judged by the hourly entry containing its arrival, because current conditions carry no chance of rain. The banner state lives in `RideWeatherFeature` beside the forecast, and the fetches bypass `forecastLoaded` so S15 records only where the rider rode. Changes from the plan: the distance reuses W9's `turnDistance` (one decimal, metres close in) instead of a new whole-number formatter. PRD §12 now also records #561's points ahead, which were missing. Full suite: 2836/2837; the one failure was `turnByTurnOffKeepsFixesFromNavigation`, an exhaustive test with a route loaded that now also receives the rain check. Updated to expect it, and it passes. Not covered by tests: live WeatherKit answers along a real route.

**Code review (7194f10 → follow-up):** the review applied four small fixes: `reading(at:)` compares hour dates, not whole readings; the failable init moved to an extension; a "Rain here" preview; test headings reordered. Brian asked for three more. (1) No check while off route. (2) No check while no one can see the dashboard: AppFeature now copies `isDashboardVisible` into the ride on each `screenVisibilityChanged`, so paused, locked, minimised and background rides spend nothing. (3) Points within `RainAhead.hereMeters` (1 km) of the rider aren't asked about, so no "0 m ahead". VoiceOver phrasing is filed as #568. Full suite: 2839/2839.

---

## #546 — S15 share button missing: stored GPX URLs point at old containers (#358 closed as duplicate)

Root cause (device, 2026-11-14): all 10 rides store absolute `file:///var/mobile/Containers/Data/Application/<UUID>/Documents/Rides/…` URLs across **9 different container UUIDs**; every named file exists in the current `Documents/Rides/`. `RidePersistenceActor`'s stats mapping drops `gpxFileURL` when `fileExists(atPath:)` fails on the stale path, so S15's `ShareLink` is never built. Same cause breaks delete (orphans) and rename (#286).

Plan: resolve at the point of use — keep `gpxFileURL` (no migration), exports stay in `Documents/Rides/` (moving to the `Documents` root fixes nothing: it is inside the same moving container).

- [x] `GPXExporter.ridesDirectory(in:)`, used by `write`
- [x] `RidePersistenceActor.exportURL(for:)` via `@Dependency(\.gpxDocumentsDirectory)`; stats, `removeGPXFile`, `replaceGPXFile` go through it
- [x] Tests: moved-container URL → stats offer Share, delete removes the file, rename rewrites it (row keeps its URL); fixtures now lay files out under `Documents/Rides/`
- [x] Device evidence posted on #546; #358 closed as duplicate
- [x] Targeted suites 132/132; mutation check: the 3 new tests fail without the resolver
- [x] Brian verifies on device → full suite → commit → PR
- [x] Also (Brian's request): S15's Edit button is a `pencil` symbol, "Edit" as its VoiceOver label

**Review:** One resolver, `RidePersistenceActor.exportURL(for:)`, joins the stored file name to the current `Documents/Rides/` (`GPXExporter.ridesDirectory(in:)`), read from `gpxDocumentsDirectory`. S15's stats, delete and rename go through it; the sweep already compared names. No migration: rows keep the URL they were written with, and the ride-end marker needs nothing, since every reader resolves by name. Moving exports to the `Documents` root was considered and dropped: it lives in the same container, so it would not have fixed anything. Verified on device by Brian. Full suite: 2843/2843.

---

## #206 — Recover from a persistent-store load failure instead of fatalError (M11)

**Decisions (Brian, 2026-11-17):** a store that fails is moved aside only when the rider resets, not at the moment it fails; the notice goes in S14/S19's list state; Reset swaps the store in place, with no relaunch.

**Spec reconciliation.** UX.md has no screen for this; the issue says it needs a design decision, and the options above settle it. No OQ involved. Issue vs code: both `fatalError`s are as the issue describes (`SwiftDataStack.swift:42`, `CoreDataStack.swift:34` → now `load`). Nothing reads `.modelContainer(...)` on the WindowGroup (no `@Query`, no `modelContext` in views), so it gets removed rather than left pinning the fallback container.

**Hazard the issue missed.** The #346 launch sweep deletes every export no `Ride` row names. A fallback store or a freshly reset store names none, so it would delete **every GPX in Files**. And once the store opens again, an export written while it was unavailable would also be deleted. Both are handled below.

### Plan
- [x] `PersistentStoreFiles` (Clients/Persistence): move a SQLite store and its `-wal`/`-shm` files to `Application Support/Preserved Stores/<name>-failed-<yyyyMMdd-HHmmss>.<ext>`; return the new URL
- [x] `SwiftDataStack` / `CoreDataStack`: `open(storeURL:)` returns the container plus an optional `StoreFailure` (store URL, error). On failure: log, fall back to in-memory (SwiftData `isStoredInMemoryOnly`, CoreData SQLite at `/dev/null`), leave the files untouched. No `fatalError`. Test-only init takes a URL and a schema/model
- [x] `PersistenceClient.live`: actors and containers live in one `LockIsolated` box. New endpoints `storeStatus()` → `PersistentStoreStatus` (rides/routes unavailable, track detail unavailable, preserved locations) and `resetUnavailableStores()`, which moves each failed store aside, opens a fresh one, and rebuilds the box. Only the failed stack is reset; the stacks are handled separately, per the issue
- [x] Sweep guards: `fetchRideGPXFileNames` throws while SwiftData is on the fallback store (the sweep already skips when it throws). It also returns a **retained-exports list**, a JSON file outside both stores (the `RideEndIntentClient` precedent), which gets every export present at reset and every export finalized while SwiftData is on the fallback store
- [x] S14 `RidesFeature`/`RidesView`: read `storeStatus` on load. When history is unavailable, show a `ContentUnavailableView` in place of the list (what happened, that history was kept, where it goes on reset) with "Reset Ride History…" behind a confirmation dialog. When only the track store failed: the list as normal, plus a notice row that past rides' maps/tracks are unavailable, with the same reset
- [x] S19 `RoutesFeature`/`RoutesView`: the same state when SwiftData is unavailable (routes live there)
- [x] Reset is sent up as a delegate. `AppFeature` runs it only with no active or starting ride, then reloads Rides and Routes. The button is disabled during a ride
- [x] Copy and VoiceOver; previews for each state; snapshot tests for the new S14/S19 states
- [x] UX.md: add the degraded-history state to §S14/§S19 and Updated line
- [x] Tests: each stack with (a) a corrupt store file and (b) a schema that can't migrate (a new mandatory attribute with no default) → fallback + failure reported + original file still in place; reset → files moved under a timestamped name, fresh store writable; recording a ride (create → flush → finalize) works on the fallback; sweep skips while unavailable and keeps retained exports after reset; reducer tests for the S14/S19 states and the reset guard. `RideSchemaMigrationTests` / `TimeSeriesMigrationTests` stay unchanged
- [ ] Brian runs it first (simulate by corrupting the store on the sim), then full suite → commit → PR

**Progress (2026-11-17):** Built and in place: stand-ins in both stacks, `PersistentStores` (box, reset, retained exports), the client endpoints, `AppFeature`'s reset flow, the S14/S19 states, UX.md §S14. Targeted suites pass (185, on a fresh DerivedData with caching off). The mutation check confirms both GPX guards are caught: dropping either the stand-in throw or the retained list fails the two sweep tests. The full suite has not been run. That waits for Brian's run.

---

## #352 — Split up RideDashboardView and narrow what AppView observes (M11)

**Scope.** #139 already did the page-level split: `DashboardPageView` and the per-widget dispatcher. What's left is the `AppView` accessory subview and the dashboard chrome. This is a pure refactor.

**Finding.** `AppView`'s `.tabViewBottomAccessory` closure reads the ride clock, distance, speed and route progress inside `AppView.body`, so the app root re-runs every second. TCA notifies an Equatable field only on change, so nothing else in `AppView` or the dashboard body ticks at 1 Hz. The chrome split is structural, plus narrower event-driven invalidation.

### Plan
- [x] Pin the chrome first: `RideDashboardSnapshotTests`, full screen, light + dark, riding / paused + sensor / banner / edit mode, recorded on unchanged code
- [x] `AppView`: private `ActiveRideAccessory(store:onOpen:)` reads the metrics, so the root observes only presence + `recordingState`
- [x] `Dashboard/DashboardChrome.swift`: `DashboardTopBar`, `DashboardTurnOverlay`, `DashboardPageIndicator`, `RideControls`, `DashboardEditControls` (+ `RideControlButton`, `EditModeButton`), moved verbatim, previews
- [x] `RideDashboardView` keeps the pages, overlay order, presentations and `banner(...)`
- [x] TCA.md §8 + the LiveActivity comment
- [x] Build → Brian runs on device → full suite → commit → PR

**Progress (2026-11-17):** Refactor built. The new dashboard snapshots were flaky in the glass control band on *unchanged* code (6 of 12 captures). Waiting 1 s before capture (`.wait(for: 1, on:)`) fixed it: 16/16 on the baseline. After the refactor, all 8 dashboard and 16 accessory snapshot cases pass byte-for-byte. Brian's device run, the trace and the full suite are still open.

**Review:** `AppView` no longer reads ride metrics in its body. The private `ActiveRideAccessory` reads them, so the root observes only whether a ride exists, `recordingState`, and the dashboard and dim flags. The dashboard's chrome is in `Dashboard/DashboardChrome.swift`, moved verbatim. `RideDashboardView` keeps the pages, overlay order, presentations and `banner(...)`. The new `RideDashboardSnapshotTests` was recorded before the refactor and passes byte-for-byte after it. Brian ran it on device. Full suite: 2976/2976. The Instruments trace (main vs branch, `AppView` body updates) is still to be recorded on device.

**Code review (2026-11-17):** PR CI was red because `RideDashboardSnapshotTests` was missing from `tests.yml`'s `-skip-testing` list. All 8 captures ran on CI's runner and failed there, so the "full suite → PR" tick above was premature. The suite is now in the skip list. Review fixes: the snapshot helper passes `file:`/`line:` through, the page indicator reads the page once, and stale comments are updated. `RideDashboardSnapshotTests` passes 4/4 locally. `banner(...)`, the S07 controls' file and the 1 s wait were kept as planned.

**Trace (2026-11-17):** Brian recorded the Instruments SwiftUI trace on device, `main` vs branch. Good: `AppView`'s body no longer updates on each clock tick. All #352 acceptance criteria are met.

---

## #585 — Connections a pairing scan made outlive it (2026-11-18)

Branch `fix/585-pairing-scan-connections`. Plan: CSC + radar get `setRideActive(Bool)`; `endPairingScan` reaching 0 with no ride drops every connection and ladder (pairings kept); AppFeature claims the ride before releasing the Start sheet's scan.

- [x] CSC client: `rideActive`, `setRideActive`, shared drop helper, teardown in `endPairingScan`
- [x] Radar client: same
- [x] AppFeature: claim before release (start, resume); clear at `confirmFinish`; fix the wrong refcount comment
- [x] Client integration tests (drop, ladder stops, ride keeps, other holder keeps, sweep during interrogation, ride end then release)
- [x] `StartSheetPresentationTests` call-log ordering; `PairingScanBackgroundTests` end-to-end
- [x] DeviceManagement: leave mid-interrogation then return → Pair works
- [x] BLE.md §12 row + §13.3 decision 5
- [x] Revert checks; targeted suites
- [x] Full suite
- [x] Brian runs on device; then commit + PR

**Review (2026-11-18):** CSC and radar have `setRideActive(Bool)`. When the last pairing scan ends with no ride, `endPairingScan` drops every slot or target and cancels the ladders, keeping the pairings. The drop shares `dropAllSlotsLocked` / `takeConnectionLocked` + `release` with `disconnect()`. `AppFeature.handOffToRide` concatenates the ride flag before the Start sheet's release (Start Ride and resume), and `confirmFinish` clears it. The old "refcount never reaches zero" comment was wrong and is rewritten. DeviceManagement needed no change: leaving mid-interrogation drops the slot, and on return the replayed list ends `pendingPairing` (end-to-end test). Two existing CSC handoff tests now set the ride flag, as AppFeature does. Revert checks: with the drop neutralised, exactly 11 drop tests fail; with the claim removed, the end-to-end handoff test fails plus 5 call-log tests. Full suite: 2995 results, 0 failures. Not covered: a Sensors list left open while backgrounded keeps its connections (BLE.md §13.3 decision 5), and HR is untouched.

**Device (2026-11-18):** Brian verified it by hand, and the collected log agrees. Cancel logged CSC `dropped 2 connection(s)` and radar `dropped the connection`, then three transport disconnects and the radio off, with no reconnects after. On Start, `ride active` preceded the sheet's releases and nothing was dropped. CSC and radar took no ride scan (only HR's `[180D]` ran), so the ride flag alone kept them up until Finish.

### #585 follow-up from the code review (2026-11-18)

Brian: fix review findings 1 (onboarding scan leak) and 2 (late connections) in #599; leave HR.

- [x] S02 `nextButtonTapped` sends `.deviceManagement(.onDisappear)` before `.delegate(.next)`
- [x] CSC + radar `wantsConnectionsLocked` gate on `.discovered` and `setPairedSensor(s)`
- [x] Tests: onboarding balance; gate tests (CSC, radar); fix fallout
- [x] BLE.md §12 row + decision 5 additions
- [x] Targeted suites → revert checks → full suite → commit + push (Brian's device run of the follow-up still to come)

**Review (2026-11-18):** The first targeted run hung for ~90 minutes on one test. `discoveredDevicesTracksUnpair` looped on `devices.next()` until the row showed paired, and with the gate a row only holds roles once it's connected. The queued main-actor suites behind it never reported, so it looked like a mass hang. That test now opens the Sensors list's pairing scan. `discoveryWithNothingWantingConnectionsIsListedNotConnected` wrongly expected `isPaired`, but a CSC row's roles come from its slot. It now expects no roles and no connection state. Targeted suites: 253 passed. Revert check, with the gate set to `true` and the S02 send removed: exactly the 6 gate tests and the 2 S02 tests fail. Full suite: 3000 passed, 2 failed. Both failures were S02 tests outside the targeted set (`SensorPairingFeatureTests.nextDelegates`, `AppOnboardingTests.completingTheFlowPersistsAndDismisses`) that now receive `.deviceManagement(.onDisappear)`. Those suites pass on rerun (16/16). Lesson recorded in `tasks/lessons.md`.

---

## #582 — Catch-up ticks record track points milliseconds apart after a gap

**Cause (confirmed).** swift-clocks 1.1.1 `_AsyncTimerSequence.nextDeadline` (copied from
swift-async-algorithms): when the iterator is more than one interval late it returns
`last + interval·⌈(now − (last+interval))/interval⌉`, which is always in `[now − interval, now)` — in the
past — so `sleep(until:)` returns at once and one extra tick lands immediately. Reproduced with the pinned
source: a 4 s SIGSTOP gives a 4.5 s gap then a tick 0.000 s later; a consumer blocked 3.3 s gives an
immediate tick. In the app the reducer stamps `date.now` on both, so they land ms apart.

**Fix.** Guard where the timestamp is taken: `makeTrackPoint` returns nil when the previous recorded
point is under `minimumTrackPointSpacing` (0.5 s) old. A timer-level guard would miss the main-actor-busy
case (timer instants 3.3 s apart, both reducer runs at the same wall time). The tick's other accounting
(elapsed, distance) is unchanged.

- [x] `minimumTrackPointSpacing` + guard in `makeTrackPoint`
- [x] Test: back-to-back ticks after a gap record one point; normal 1 Hz records all
- [x] Existing tests that ticked several times at one fixed date advance the clock per tick
- [x] Affected suites green

**Review (2026-11-19):** The first targeted run crashed the test host. `noReadingRecordsAbsentHR` indexed
`recorded[1]` after its two fixed-date ticks recorded one point, and every later test showed 0.000 s. Five
tests had ticked more than once at one fixed date and then read the track. That is the case the guard
rejects, and no real timer produces it. They now advance the date a second per tick. Two
`RideEndFailureTests` thumbnail tests needed a drawable track (`RideMapTrack` drops segments with fewer
than 2 points), so they take the file's existing `movingClock()`. Targeted suites: 338 passed. Revert check
(guard disabled, own derived data, no compile cache): `catchUpTickRecordsNoPoint` fails, the 1 Hz test
passes. Full `CyclometerTests`: 3004 passed, 0 failed.

**Code review --fix (2026-11-19):** The guard skipped any gap under 0.5 s, negative ones included, so a
wall clock set back mid-ride would have dropped every track point until it caught up. It now skips only
`0 ≤ gap < 0.5 s`. New test: `clockSetBackKeepsRecording`. The doc no longer claims every short gap is a
catch-up tick: an on-time tick after one the main actor held up by more than 0.5 s is dropped too.
`RideRecordingTests.killAndRelaunchResumesRide` ticked 35 times at one fixed date, so it recorded one
point and its unflushed-at-kill case never happened. It now ticks a second apart. Build-for-testing is
green. Tests not run yet.

---

## #583 — A second ride's Finish overwrites an unconsumed ride-end marker

Branch `fix/583-keyed-ride-end-markers`.

- [x] `RideEndIntentClient` keyed by ride ID: `loadAll()`, `load(rideId)`, `save` (upsert), `clear(rideId)`; one lock around read-modify-write
- [x] Live file holds `[PendingRideEnd]`; still reads the pre-#583 single-marker file
- [x] `AppFeature`: close-out reads/clears only its ride's marker; sweep protects every marker's export
- [x] `ActiveRideFeature`: Finish clears only its own ride's marker
- [x] Existing tests: `load()` assertions moved to `loadAll()` / `load(rideId)` (behaviour unchanged)
- [x] New: `RideEndFailureTests.failedCloseOutsMarkerSurvivesTheNextRidesFinish` (the AC scenario, live persistence)
- [x] New: `RideEndIntentClientTests` (per-ride keep/clear, legacy file, missing file)
- [x] Builds (`build-for-testing`)
- [x] Full `CyclometerTests` run: 3009 passed, 0 failed
- [x] Commit + PR

**Review.** The single-slot marker is now keyed by ride. Trade-off: a kill between a successful finalize and its
clear leaves that ride's marker indefinitely (the next Finish used to overwrite it). Harmless — it only protects an
export the row already names — and it fails toward keeping exports.

---

## #596 / #597 / #598 — Onboarding permission gates, Motion string, Privacy Policy link

Branch `fix/596-597-598-permissions-and-privacy`. Decisions (Brian, 2026-11-19): Bluetooth and Motion both
become Optional, so Location is the only gate. Privacy Policy is a plain `Link`. The website copy changes in a
separate acmeapps.xyz PR.

- [x] `WelcomeFeature`: `requiredDomains = [.locationWhenInUse]`; one shared predicate
- [x] `OnboardingFeature`'s resume re-check uses that predicate, not its own copy
- [x] `WelcomeView`: sub-labels read the gate (`isRequired`), not a hand-written table
- [x] `DeviceManagementFeature`: track Bluetooth permission; Open Settings action
- [x] `DeviceListView`: denied/restricted → message + Open Settings in place of "Searching for sensors…"
- [x] `Info.plist` `NSMotionUsageDescription` → barometric elevation
- [x] Settings → About: Privacy Policy `Link` to the web policy; URL in one constants place
- [x] Remove `PrivacyPolicyView` and `SettingsData.privacyPolicyParagraphs`
- [x] UX.md §S01 (+ OQ answer), §S02/S11 denied state, §S12 About row
- [x] Tests: `WelcomeFeatureTests` gating table (BT/Motion denied → Next on), `OnboardingFeatureTests`,
      `DeviceManagementFeatureTests` (permission → state; Open Settings URL)
- [x] Website: getting-started.md edited on branch `ride-optional-permissions` (uncommitted)
- [x] Builds (`build-for-testing`)
- [x] Brian runs it (verified on device)
- [x] Full `CyclometerTests`; snapshots re-recorded and re-verified
- [x] Commit + PR (app and website)

**Review.** Location is the only onboarding gate. `WelcomeFeature.State.requiredDomains` drives Next, the row
labels and `OnboardingFeature`'s resume check, which used to keep its own copy of the list. The sensor list
follows Bluetooth permission live and shows Bluetooth Not Allowed with Open Settings when it's refused.
Bluetooth switched off (not refused) is not covered and still shows the searching row. Full `CyclometerTests`:
3024 passed, 4 snapshot failures, all expected (Welcome's labels, Settings' Privacy Policy row now a link).
`testDeniedBlocksNext` denied Bluetooth, which no longer blocks Next, so it now denies Location. New
snapshots: `testOptionalDeniedAllowsNext`, `testBluetoothNotAllowed`. Re-recorded with
`TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed`, each image checked; the four snapshot suites then pass (19/19).

---

## #586 — Pairing-scan stop can land after the ride's scan start

Branch `fix/586-scan-call-order`.

**Diagnosis.** All three clients (CSC, HR, radar) decide a scan start/stop under their lock, drop the lock,
then await `bleClient.startScanning/stopScanning`. Two decisions made A-then-B can reach `BLECentral` B-then-A.
22 call sites across the three clients have this shape.

**Approach (recommended): serialise each client's scan calls in decision order.** A small shared
`ScanCallSequence` (one per client, mutated under the client's lock) chains each call onto the previous one's
`Task`. The call is enqueued inside the same lock acquisition that made the decision, and the caller awaits it
after the lock, so `await client.x()` still returns once the call has landed. `BLEClient` is unchanged.

Why not a refcount/owner set in `BLEClient` (the issue's first option):
- An owner set (`csc.ambient` / `csc.pairing`) fixes this race, but not a reorder *within* an owner. Example: the
  Start sheet's last `endPairingScan` racing the Sensors screen's `beginPairingScan`, or a suspension racing
  either one. Same bug class, same window size.
- A plain refcount commutes, but `beginPairingScan` and HR's rescan-on-drop re-issue `startScanning` to restart
  the CoreBluetooth session (#98, HR reconnect). With a refcount those calls leak counts. They'd need a separate
  restart API, and every existing test that asserts "no stop while a pairing scan is open" would be rewritten.

- [x] `ScanCallSequence` (Clients/BLE/) + unit test: calls land in enqueue order even when the first blocks
- [x] CSC: route the 7 scan calls through it, enqueued inside the deciding lock
- [x] HR: same, 8 calls (incl. rescan-on-drop)
- [x] Radar: same, 7 calls
- [x] "No per-caller refcount" comments: still accurate (the guards stay), kept. BLE.md behaviour table row added
- [x] Tests: per client, gate the pairing-scan stop, run the ride start into the gap, open the gate → the
      last call is start (service still requested). Fails on `main`, passes here.
- [x] Existing CSC/HR/radar/PairingScanBackground suites pass (bounded test timeouts, per #585 lesson)
- [x] Full `CyclometerTests` (BLE clients are a shared path): 3034 passed, 0 failed
- [x] Commit + PR

**Review.** The three clients now enqueue each hardware scan call on a `ScanCallSequence` inside the lock
that decided it. Each call waits for the previous one, so calls reach `BLECentral` in decision order and
`await client.x()` still returns once its own call has landed. `BLEClient` is unchanged. New interleave test
per client: a gated `stopScanning`, the ride's start decided in the gap, the gate opened, then the modelled
requested set is checked. Revert check (main's clients, own derivedData): all three fail in 3/3 runs with
`requested → []`. The first version waited with 100 `Task.yield()`s, and the CSC and radar tests passed on main
because the start runs on another thread. A 100 ms real-time window (`allowStrayCallsToLand`) fixed that.
# #584 — Race-branch ride with a marker gets its Health workout

Branch: `fix/584-race-branch-marker-workout`

Decision (Brian, 2026-11-19): yes, a race-branch close-out with a ride-end marker gets a workout like the main path.

- [x] `AppFeature` race branch: settle only the no-marker close-out; a marker ride stays Health-owed after finalize
- [x] Test: marker ride's workout is written ending at the marker's time (`resumableRideFetchedDuringAStartUsesTheRideEndMarker`)
- [x] Test: no-marker ride is still settled (`resumableRideFetchedDuringAStartWithoutItsMarker`)
- [x] `UX.md` §HKWorkout orphan sentence + changelog line
- [x] Builds for testing
- [x] `AppFeatureTests` + `RideHealthWorkoutTests`: all pass, 0 failures. PR #605
- [x] Review fixes: `resumableRideFetched` also ignores a fetch that found the ride already under way (new test
      `resumableRideFetchedAfterItsOwnStartLanded`, caught by a mutation run); UX.md orphan sentence qualified;
      PRD §9.4 #318 note annotated (0.6.22); `orphanedRideCloseOutCapturesThumbnail` title says "with no marker"
- [x] `AppFeatureTests`, `RideEndFailureTests`, `RideHealthWorkoutTests`, `StartSheetPresentationTests`: 57/57 pass

**Review.** A race-branch close-out with a ride-end marker is no longer settled, so the backfill that follows
writes its workout from the row's start to the marker's end. The no-marker close-out is still settled. The review
also found that the launch fetch can return the ride just started (`fetchResumableRide` picks the newest non-ended
row) and land after the start, with the sheet gone. The guard caught only the mid-write order, so the race branch
finalized the live ride. That is now ignored too. Found, not fixed: the no-marker close-out's finalize and settle
are two writes, so a Finish backfill landing between them could write that orphan's relaunch-length workout. Making
them one write needs a persistence change. A marker close-out writes the row's last checkpoint aggregates, since the
marker carries no final summary, so its workout's distance can be up to one checkpoint short (the main path has
this too).

---

# #590 — One-shot stream test races a 300 ms sleep

Branch: `fix/590-location-oneshot-race`

- [x] `LocationManagerState.init(makeManager:)`: the manager factory can be injected; `shared` behaves as before
- [x] `oneShotDoesNotDisturbAnActiveStream` uses its own instance over a stub manager that never reaches
      CoreLocation, pushes a fix through the delegate, and expects the stream to deliver it. No sleep race
- [x] Also expects no `requestLocation()` while streaming (CoreLocation says it can't run alongside
      `startUpdatingLocation()`)
- [x] Location suites: 14/14 pass, 3/3 runs
- [x] Revert checks (own derivedData): one-shot calling `stopUpdates()` fails; streaming guard removed fails
- [x] Full `CyclometerTests`: 2,651 pass, 0 failures

**Review.** The race was not in the guard but in the real manager: any request draws a `kCLErrorDenied` ~2 s
later on an unauthorized simulator, and a denial finishes every stream. The test now runs where no denial can
come, so the open stream is checked by delivery rather than by a timeout. The two timeout tests still drive
`shared`; they wait only for their own 200 ms timers, which a denial would also resolve with nil.

**Code review follow-up.**
- [x] `init(makeManager:)` has no default factory: `LocationManagerState()` no longer compiles, which keeps the
      singleton deliberate as the removed `private init()` did; `shared` passes `{ CLLocationManager() }`
- [x] Stream test waits `allowStrayCallsToLand()` after the one-shot, so a stop or request set off asynchronously
      lands before the checks instead of after them
- [x] Stub counts `stopUpdatingLocation()` and the test expects none: a direct hardware stop left the stream open
      and passed before
- [x] Comments: CoreLocation documents `startUpdatingLocation()` cancelling a pending `requestLocation()`, and the
      two as not usable together, not the reverse. The stub's doc no longer claims authorization is stubbed
- [x] Revert checks (own derivedData, cache off): a fire-and-forget `stopUpdates()` fails delivery + stop count; a
      direct `stopUpdatingLocation()` fails the stop count only
- [x] Location suites: 14/14 pass, 3 iterations
# #589 — CI "Build for testing" can't find the simulator it just resolved

Branch: `fix/589-build-for-testing-destination`

- [x] Cause, from the attempt-1 logs of 43868144206, 43868308534, 43918678778: all three resolved the same iOS 27.0
      iPhone Air, started `xcodebuild` ~1 s after the background `simctl boot`, logged "Malformed bundle does not
      contain an identifier" for the 27.0 runtime's cryptex mount (`SimulatorRuntime-v24.1.434`), then waited 60 s
      and failed. The error listed every 27.1/27.2 iOS simulator and no 27.0 one. The issue's "no concrete
      simulators" was wrong: the whole runtime was missing, not every device
- [x] Passing reruns of the same runs, same device: no "Malformed" line. `xcodebuild` sat silent for 5–7 min
      before "Resolve Package Graph" (normally ~3 s), then built. A boot in flight either stalls it or hides the runtime
- [x] Fix: `build-for-testing` uses `generic/platform=iOS Simulator`; the UDID is used only by `test-without-building`,
      after `simctl bootstatus -b`. `ARCHS=arm64` keeps the generic build single-arch
- [x] CI green on the PR (run 44746910712): 2342 tests passed. "Build for testing" took 26.0 min, inside the
      16.7–28.8 min range of the last 12 green runs. xcodebuild reached "Resolve Package Graph" 2.4 s after it started

**Review.** `build-for-testing` no longer names the device, so a boot still in flight can't make the build fail.
The UDID is used only after `bootstatus -b`. Build time is inside the recent range, but one run can't show a small
change given the ~1.7× variance between runners. The passing reruns' 5–7 min stall before package resolution
didn't happen on this run. One run isn't enough to say the fix removes it.
## #591 — Radar's Bluetooth-off branch leaves a stale BLECentral owner

Branch `fix/591-radar-bt-off-disconnect`.

- [x] Radar `.poweredOff/.unauthorized/.unsupported`: take the connection with `takeConnectionLocked()` and
      `release` it (the path `disconnect()` and #585's last `endPairingScan` already share), so "radar" is
      released on `BLECentral` like CSC's #578 branch
- [x] Test `bluetoothOffReleasesTheOwner`: connected radar, Bluetooth off → one `disconnect(id, "radar")`;
      Bluetooth back + re-advertisement → `.connecting` and a new `connect`
- [x] Revert check (main's client, own derivedData, cache off): the new test fails; passes with the fix
- [x] `VariaRadarIntegrationTests` + `VariaRadarTestValueTests`: 47 passed, 0 failed.
      `PairingScanBackgroundTests` (the other live-radar suite): 10 passed, 0 failed
- [x] Commit + PR

**Review.** The branch previously cleared the target by hand and never called the transport. It now goes through
the shared take-and-release pair, which also cancels the ladder and clears battery and frame state as before.
Releasing while powered off drops `BLECentral`'s bookkeeping; CoreBluetooth ignores the
`cancelPeripheralConnection` itself and logs an API MISUSE warning, since `BLECentral.disconnect` doesn't check the
manager state. CSC has done the same since #578. No other suite drives `stateChanged` into the live radar client, so the full suite was not run.

---

# #587 — Calibration gates drop an interval from both sides

Branch: `fix/587-calibration-gate-symmetry`

Decision (Brian, 2026-11-19): one rule for every gate, suspension included. Suspension's two edges were zero-mean
noise; fixing only one would have made them a bias.

- [x] Revolutions held per interval (`intervalRevolutions`), moved into the window only by a fix that adds that
      interval's distance; every other fix discards them
- [x] A sensor or suspension gate reopening partway through an interval forgets the last fix, so the next re-seeds
- [x] Probe: counters renamed to dropped revolutions; the "doppler without gps-gate-unpaired rev" figure removed
- [x] `probeRejectedIntervalDroppedFromBoth` expects the revolutions gone; new `reconnectReseedsInterval`;
      `suspensionPauses` and `radarAlertPausesAndResumesTheWindow` pin both suspension edges
- [x] Mutation checks: restoring the rejected interval's revolutions fails `poorAccuracyPauses` and
      `probeRejectedIntervalDroppedFromBoth`; removing the re-seed fails `reconnectReseedsInterval`,
      `suspensionPauses` and `radarAlertPausesAndResumesTheWindow`
- [x] Full `CyclometerTests`: 3036 passed, 0 failed

**Review.** The GPS gate decides on an interval only when its closing fix arrives, so the fix keeps the interval's
revolutions in hand until then. GPS distance and revolutions now enter the window at the same fix, or neither does.
Windows with no dropped intervals decide exactly as before: `twoWindowsCommit`, `probeDoesNotChangeDecisions` and
the other commit tests are unchanged. Wheel quantity, thresholds and the §8.9.2 noise numbers stay with #419.

---

# #593 — Pairing-release rule can clear a pairing that's about to restart

Branch: `worktree-fix-593-pairing-release`

- [x] `pendingPairingHasConnected`: set when a CSC broadcast after the Pair tap shows the pending row holding a slot;
      the #578 release rule fires only after that, so a leftover slot's release landing around the tap is ignored
- [x] `interrogationWasReleased` (previous-list comparison) removed; the rule reads only the incoming CSC list
- [x] S02 Next releases an in-flight `pendingPairing` (unpair + clear). A backstop: Next's `.onDisappear` is normally
      the last pairing scan with no ride, and #585's drop already removes the slot; the unpair covers a scan held
      elsewhere
- [x] New tests: `staleReleaseAroundThePairTapKeepsThePairing` (the #593 ordering: prompt appears),
      `eachPairTapWaitsForItsOwnSlot`, `nextReleasesAnInFlightPairing`; #578's
      `releasedInterrogationEndsThePairing` and the S11 integration test still pass
- [x] Mutation check: arming the flag from the pre-tap list (the old rule) fails
      `staleReleaseAroundThePairTapKeepsThePairing`
- [x] Full `CyclometerTests`: 3041 passed, 0 failed

**Review.** The flag can't tell an old slot from the new one, only "seen since the tap". A leftover slot that
broadcasts a state *after* the tap and is then released still ends the pairing. That needs two of its broadcasts
still queued at the moment of the tap, and since #585 a leftover slot from S02 survives only while another
pairing scan is held. The flag's limit is now stated next to the rule.

**Code review (xhigh).** No correctness findings. Two comment fixes applied (the S02 release is a backstop behind
#585; the flag means "seen since the tap"). Not taken: Pair with Bluetooth powered off leaves `pendingPairing` stuck
until the rider leaves Sensors. That bug predates this change, and fixing it belongs in the CSC client.
# #592 — HR keeps a link it connected after its target was cleared

Branch: `fix/592`

- [x] `.connected` for a peripheral that isn't the target releases the "hr" owner (`disconnect(id, "hr")`), the
      backstop CSC and radar got in #578; logged only for HR straps (listed, or the paired one)
- [x] Test `strayConnectIsLetGo`: paired strap discovered, `disconnect()` before `.connected` → a second
      `disconnect(id, "hr")` and no service discovery
- [x] BLE.md §6.1 names `BLEHRClient` in the backstop and narrow-race paragraphs
- [x] `BLEHRClientTests` + `BLEHRIntegrationTests` pass (37/37 integration after the review's edit)
- [x] Commit + PR #616

**Review.** `BLECentral` cancels only when no owner is left, so the release does nothing to the CSC and radar
links that also reach this branch. The normal path is unchanged: `unpairDisconnectsAndDoesNotReadopt` asserts the
exact transport call list. One narrow race is accepted, as for CSC: a stray `.connected` handled just as
`setPairedSensor` re-claims the same strap cancels its fresh connect; the rescan or the next ride's scan
reconnects it. The full suite was not run; only the HR suites drive the live HR client.

---

# #607 — A ride closed out from its ride-end marker keeps its last checkpoint totals

Branch: `worktree-fix-607`

**Finding.** `finalizeRide` → `apply` overwrites every running aggregate (distance, duration, speeds, HR, cadence
tallies, sample counts, pauses, weather, route progress). The close-out passes the summary `fetchResumableRide` read
back, so *all* of those are as of the last checkpoint that landed, not just distance and moving time. `pause()` does
write a checkpoint, and Finish is only reachable from paused. But a failed finalize means SwiftData writes are failing,
so that pause checkpoint has most likely failed too.

**Plan (store Finish's summary in the marker, not rebuild from the track).** A rebuild can't give "the totals from
its Finish": live distance can come from the wheel sensor, not the GPS track.

- [x] `PendingRideEnd.summary: RideSummaryUpdate?`, set from Finish's `finalSummary` on both marker saves
- [x] `RideSummaryUpdate`, `RouteReference`, `RideFinishStats`: `Codable` (synthesized, no CodingKeys, so a new field
      can't be silently left out). `finish` is nil when the marker is written; the close-out leaves the ride owed it,
      as it does today
- [x] Tolerant decode: `PendingRideEnd.init(from:)` reads `summary` with `try?`. A marker written before #607, or a
      summary a later field addition can't decode, falls back to the checkpoint summary and never drops the marker.
      (The markers file decodes as one array, so one marker that fails to decode would lose every ride's marker.)
- [x] `finalizeEndedRide` writes `pendingEnd.summary ?? checkpoint`, on both close-out paths
- [x] Tests: `closedOutRideKeepsItsFinishTotals` (main path, end to end: checkpoint and finalize both fail, relaunch
      writes Finish's totals and the workout's distance); `resumableRideFetchedDuringAStartUsesTheRideEndMarker` now
      `× markerHasSummary` (race branch, new and old markers); `summaryRoundTrips`,
      `markerWithoutReadableSummaryReads` (no summary key / an unreadable summary, two markers kept)
- [x] Mutation check: with the close-out back on the checkpoint summary, the end-to-end test and both
      `markerHasSummary: true` cases fail, and the old-marker cases still pass
- [x] Full `CyclometerTests`: 3048 passed, 0 failed

**Review.** The marker now holds the whole summary (a few KB with weather samples and the cadence histogram), and
it's written twice per Finish, as before. The tolerant decode has a cost. If a future field is added to
`RideSummaryUpdate`, a marker written before that update decodes with no summary and falls back to the checkpoint
totals. It doesn't lose the marker. That fallback only matters for a ride whose finalize failed and that is still
pending across an app update.

**Code review (xhigh, --fix).**
- [x] The marker file's encoder and decoder now spell non-finite numbers as strings. The default encoder throws on
      NaN or infinity, which would have failed the whole write and cost the ride its marker. Test:
      `nonFiniteSummaryIsWritten`
- [x] The close-out keeps the higher of Finish's and the checkpoint's `vehiclePassCount`. The marker path skipped
      the #298 reconciliation, and a pass whose write returns after Finish is saved but missing from Finish's count.
      Test: `closeOutKeepsTheHigherPassCount`
- [x] An unreadable marker summary is now logged instead of dropped silently, and `finalizeEndedRide`'s doc says
      when the checkpoint is used
- Skipped: the marker's summary still has no `finish`, so a closed-out ride is backfilled from its track and doesn't
  get the live ascent, descent and energy. That's the documented design, not a regression
- `RideEndIntentClientTests`, `AppFeatureTests`, `RideEndFailureTests`: 52 passed, 0 failed. Full suite not re-run
# #606 — A no-marker orphan can get a relaunch-length Health workout between its finalize and settle

Branch: `fix/606`

- [x] `PersistenceClient.finalizeRideWithoutWorkout`: the launch close-out with no ride-end marker ends the ride
      (relaunch time, no export) and leaves it never owed a workout in one write, through
      `RidePersistenceActor.finalizeRide(owesHealthWorkout: false)`; the separate settle after it is gone
- [x] AppFeature's close-out racing a start (#175, #357) calls it in place of `finalizeRide` + `settleRideHealthWorkout`
- [x] `resumableRideFetchedDuringAStartWithoutItsMarker` runs a workout backfill inside the write, as a Finish
      landing there would, and expects no workout; new `finalizeWithoutWorkoutIsNeverOwed` against the live store
- [x] Affected suites (AppFeature, PersistenceClient, RideEndFailure, RideHealthWorkout, PairingScanBackground,
      StartSheetPresentation, NavigationPipeline) pass. Full `CyclometerTests`: one failure,
      `ActiveRideFeatureTimerTests.noCheckpointWhilePaused()` hitting the 120 s allowance; it passes on its own

**Review.** The orphan's row never reads as owed, so no backfill can see it, whatever order the writes land in.
A ride closed out with its marker still goes through `finalizeRide` and keeps its workout (#584).

**Code review (xhigh).** No correctness findings. Fixed: the StartSheet orphan test now records only
`finalizeRideWithoutWorkout`, so a regression to `finalizeRide` fails it; two close-out tests wait for the
`reloadRides` the effect sends after its write instead of asserting straight after `send`; the
`Ride.isHealthWorkoutOwed` comment names the exception.

---

## GPS backstop accuracy ceiling (branch `gps-backstop-accuracy-ceiling`, 2026-11-21)

The 2026-11-21 ride's first ~300 m was drawn 27–40 m off the road: #210's 10 s backstop took fixes of any accuracy (14–47 m), whose errors all leaned east. A straight line between the good fixes would have been within 7 m. Option 1 chosen: the backstop takes only fixes ≤ 20 m.

- [x] `GPSFixFilter.maxBackstopAccuracy = 20`; fixes worse than that wait for `lastResortInterval = 60` s, so an all-poor ride still records a track (#210's guarantee)
- [x] Replayed 12 rides: 21 backstop fixes > 20 m, all off the line their neighbours draw; longest new straight-line stretch 52 s / 263 m
- [x] `GPSFixFilterTests`: 10 pass, including the 11-21 start replay; revert check fails 3 of them
- [ ] Brian rides it
- [x] Full `CyclometerTests`: 3058 passed, 0 failures

**Code review (xhigh).** No defect in `isRecordable` itself. Fixed: the parameterized test's title named only the
backstop's cadence. Left open, because each needs a decision or reaches past this branch:
- The backstop clock resets on any recordable fix, including one no tick writes. That happens with a batch delivered
  back to back, or with any fix while paused. A last resort lost this way leaves a gap of 120 s or more.
- HR, cadence and speed ride on the track point. A 20–60 m stretch now keeps about 1/60 of their seconds, down from 1/10.
- A 60 s chord cuts across bends on a twisty road under cover.
- The last resort has no ceiling, so it records km-scale or reduced-accuracy fixes.

**Review follow-ups (items 1 and 2, on #624).**
- [x] Backstop clock moves on a written trusted point, not on a fix; seeded at resume, where the held fix is judged again. A batch delivered back to back records the newer fix instead of neither
- [x] Every tick writes a point: an untrusted one holds the last trusted position and keeps its HR, cadence and speed (`TrackPointDTO.isPositionTrusted`, model v4)
- [x] Saved-track readers get untrusted points on the line between trusted neighbours (`interpolatingUntrustedPositions`, applied in the live `fetchTrackPoints`)
- [x] Tests: interpolation (5), live-store round trip, v3→v4 migration, three recording tests; each fails with its piece reverted
- [x] Full `CyclometerTests`: 3070 passed, 0 failures

**Code review (xhigh), second pass.** Fixed: a run of untrusted points opening a segment took the position held
from before the pause, which drew #263's chord again; it now takes the segment's first trusted position, where the
live map starts it. `resume()` changes the gate without logging it; both sites now share `logRecordingGate`. Two
stale comments. Full `CyclometerTests`: 3070 passed, 0 failures. Left open for a decision:
- During a fix freeze each tick re-writes the frozen fix as trusted, restarting the backstop clock every second and
  recording a stop that never happened (pre-existing; the clock change makes the wait after it longer).
- An untrusted point stores the rejected fix's accuracy (possibly −1) beside a position that fix never gave; GPX
  and the Health route both carry it.
- A back-to-back batch past the backstop adds every fix to the live map, but only one is saved.
- Antimeridian interpolation: not reachable for this app's riders; dropped.

---

## #624 review leftovers: frozen fix, Health route

- [x] One fix, one trusted point: `State.hasUnwrittenFix`, set by each fix and cleared by the trusted write. Seconds with no new fix (iOS stops sending under cover, 19 s on 10-16) are untrusted, read back on the line to the next fix, and no longer restart the backstop's wait
- [x] Health route built from trusted points only: an untrusted point's −1 accuracy made its `CLLocation` invalid. The "store a negative accuracy as 0" half was dropped: the route was the only reader that took it as-is (GPX already omits ≤ 0)
- [x] Tests: `frozenFixIsNotRewrittenAsTrusted`, `routeLocationsSkipUntrustedPoints`; `vehiclePassesAgreeAcrossPersistenceAndGPX` now asserts the two fixless ticks are untrusted and compares positions at the GPX's 7 places; 7 exhaustive location sends assert the flag
- [x] Revert checks: each fix reverted fails its test
- [x] Full `CyclometerTests`: 3072 passed, 0 failures

---

## #623 Frozen wheel sensor auto-pauses a moving ride

**Log check (scope item 4).** The log has no per-fix Doppler line, only the calibration gate (opens at Doppler ≥ 2.0 m/s).
Positional speed from the GPX (accuracy 2.0–2.1 m throughout) stands in, with Doppler lagging it 1–3 s (gate-open times).

| pause | wheel ≤ 0.5 from | positional ≥ 1.0 from | Doppler ≥ 2.0 at | ticks counted with the fix |
|---|---|---|---|---|
| 11:51:43 | :34 | :38 | :40 | 4–6 of 10 |
| 12:03:24 | :15 | :20 | :23 | 5–7 |
| 12:17:47 | :38 | :43 | :48 | 5–9 (thin) |
| 12:23:53 | :44 | :52 (creeping 0.5–0.9 before) | :53 | 9 (one tick spare) |

All four would be caught; 12:17 and 12:23 only by 1–2 ticks.

**Plan.**
- [x] `ActiveRideFeature.State.lastGPSFixAt`, set in `.locationUpdated`
- [x] In `.elapsedTick`, a stopped second doesn't count when the wheel is the source and the last fix is fresh (`movingGPSFixMaxAge` = 3 s, Brian chose the bound over the scope as written), trustworthy (`GPSFixFilter.isTrustworthy`) and ≥ `movingSpeedMPS`. Count held, not reset. Distance/Avg/display untouched
- [x] Tests (`FrozenWheelAutoPauseTests`, 7 cases): 12:03 replay → no auto-pause, wheel keeps display and distance; wheel 0 + GPS stationary / 0.99 m/s / poor accuracy / invalid accuracy / no fix → auto-pause at 10; stale fix vetoes ≤ 3 s
- [x] Revert checks (own derivedData): no veto → replay + stale fail; no freshness bound → stale fails; the five "still pauses" cases pass both ways
- [x] Six exhaustive `.locationUpdated` tests assert `lastGPSFixAt`
- [x] Full `CyclometerTests`: 3078 passed, 0 failures

**Review (2026-11-22, `/code-review xhigh --fix`).** `isGPSMoving` now also requires the fix's `speedAccuracy` to pass
`MaxSpeedGate.isTrustworthy(speedAccuracy:)` (nil or invalid still passes), and treats a fix stamped after now (wall
clock stepped back) as stale rather than fresh. The `zeroSpeedSeconds` doc says how the veto holds the run. Two new tests,
`untrustworthyGPSSpeedAutoPauses` and `clockStepBackStopsVetoing`; with both guards removed, exactly those two fail.
`FrozenWheelAutoPauseTests` + the location and state-machine suites: 62 passed. Left for Brian: the veto has no cap, so a
wheel that is truly stopped while GPS moves (bike on a rack or carried) never auto-pauses or auto-ends while the sensor
keeps sending 0; and auto-resume still waits for the frozen wheel after a real auto-pause.

**Review follow-up (Brian: fix 1, file 2).** Veto capped at `maxGPSMovingVetoSeconds` = 30 stopped seconds in a row
(`State.gpsMovingVetoSeconds`, reset when the wheel reads moving), so a bike on a rack auto-pauses after 40 s instead
of never. Tests `bikeOnARackAutoPauses`, `wheelMovingRestoresTheVeto`; with the cap removed, only the first fails, and
with the reset removed, only the second. Full `CyclometerTests`: 3082 passed, 0 failures. Auto-resume on a frozen wheel
filed as #643.

---

## #648: snapshot tests isolated from simulator settings (2026-11-22, `fix/648-snapshot-device-isolation`)

**Cause (proven).** The tests ran on clones of the everyday iPhone 17 Pro. Brian set its text size to Medium in
Device Hub, and no snapshot pinned Dynamic Type: SnapshotTesting overrides only the traits a test passes, and its
window has no scene. Evidence: a fresh device passed 25/25 of the failing snapshots, and the same device with only
`content_size medium` failed 0/16.

- [x] `scripts/test-simulator.sh`: "Cyclometer Tests" (iPhone 17 Pro, iOS 27.0), erased each run. Erasing drops the
  app's location decision, which hangs `MapWidgetAccessibilityTests` and times out tests beside them, so the script
  installs the newest build and grants location (about 28 s per run). It fails if nothing is built. CLAUDE.md, the
  testing rules, the `tca-feature` skill and `stress-tests.sh` use it. `stress-tests.sh` also no longer runs
  `simctl shutdown all`
- [x] `UITraitCollection.snapshot(_:_:)`: Large text, regular weight, normal contrast, Light by default. All 192
  `assertSnapshot` calls use it. Three fixtures resolve dynamic colours with it (`RoutesSnapshotTests`,
  `RidesSnapshotTests`, `LiveActivityContrastTests`)
- [x] Probe simulator at Medium text and Dark: all 46 snapshot suites plus `LiveActivityContrastTests` passed 313/313
  against unchanged references
- [x] Known limit: with Increase Contrast on, 10 snapshots (Settings, Weather sheet) still differ. UIKit adjusts tinted
  system controls from the global setting; neither the trait nor `\._colorSchemeContrast` stops it, and no `cy`
  token has a high-contrast variant. The erased test simulator is what covers it
- [x] Full `CyclometerTests` on the test simulator: 2962 passed, 1 failed (`RidesFeatureTests/rideFinishedKeepsListWhenReadsFail`
  hit the 120 s limit under load; it passes alone, 17/17). No references re-recorded
- [x] Brian's iPhone 17 Pro untouched (still text size M)
## #645 — S10 reuses S15's Summary (2026-11-22, `feat/645-s10-summary`)

Issue: remove S10's Elevation Profile and Heart Rate Zones, and add S15's Summary. Brian chose one Summary that is
led by Distance and Time, with Route as its own section. S10 is now Map · Name · Summary · Route · Sensors.

- [x] `RideSummarySection` moved out of `RideDetailView` into `Features/Rides/RideSummarySection.swift`. It is
  store-free and generic over the passes row (S15 keeps its button). `RideStats.summaryReadings(_:)` holds S15's order
- [x] S10 view: Summary (`RideListSummary.leadingReadings` for Distance and Time), a Route section, and the
  waiting/unavailable rows. The elevation, the zone pie, `HeartRateZonePie` and `import Charts` are gone
- [x] `RideSummaryFeature`: Health zone reads, `healthProfileFetched`, zone/elevation state, and the `healthKitClient`
  and `date` dependencies are gone
- [x] Tests: `RideSummaryFeatureTests` trimmed (`zonesFollowHealth` deleted), new `RideSummaryReadingsTests`, and
  the snapshot seeding updated. The app and test targets build
- [x] UX.md §S10 and §S15 updated. Calories now show on S10
- [ ] Brian runs it: finish a ride
- [x] Re-record the 6 `RideSummarySnapshotTests` references. S15's `RideDetail*SnapshotTests` must pass unchanged
- [ ] Full `CyclometerTests` (`RideDetailView` is a shared path), then commit and open a PR

**Follow-up (Brian): Notes on S10.** The Name row is now **Title**, followed by a **Notes** section. Both are labelled
above their fields, as in S15's Edit sheet (`RideEditView`). `RideSummaryFeature` gains `notes`, `persistedNotes`
(loaded from `stats.notes`), `notesChanged` and `notesToSave` (trimmed; nil when unchanged). `AppFeature`'s
`.rideSummary(.dismiss)` writes the notes first, then the rename, which is followed by the S14 reload and GPX rewrite
only when the title changed. New tests: 3 in `RideSummaryFeatureTests` and 2 in `RideSummaryPresentationTests`. The
test build succeeds.

---

## #643 Auto-resume waits for a frozen wheel sensor

**Log check.** At 12:59 the fix accuracy was 9.5–11 m, not the 2 m the issue assumed: the recording gate flapped at
10.7–11.0 m through the pause, opened at 9.5 m at :14, and the calibration gate (Doppler ≥ 2.0, accuracy ≤ 10) opened
at :15. So `isGPSMoving` first holds at :15 at both stops (12:59 and 13:14); the wheel read moving at :19 and :18.

**Decisions (Brian).** Two GPS-moving fixes in a row, not one. The bike-on-a-rack case can't be blocked, since a car's
first seconds look like a rider pulling away, so it is shortened: a GPS resume spends #623's veto until the wheel
next reads moving, so a rack drive re-pauses after about 10 s and stays paused.

**Plan.**
- [x] `State.gpsMovingFixes`: consecutive fixes for which `isGPSMoving` holds, counted on `.speed(.gpsSpeedReceived)`
      while paused, and reset by any fix that doesn't and by `resume`
- [x] In the `.speed` case, a pause that may resume (`canAutoResume`, unchanged) also resumes when the wheel is the
      active source, `gpsMovingFixes` ≥ `gpsResumeFixCount` (2), and the veto isn't spent
      (`gpsMovingVetoSeconds < maxGPSMovingVetoSeconds`)
- [x] A GPS resume sets `gpsMovingVetoSeconds = maxGPSMovingVetoSeconds`; the wheel reading moving restores it
      (existing reset in `.elapsedTick`)
- [x] Display, distance, Avg/Max stay on the wheel
- [x] Tests (`FrozenWheelAutoPauseTests`): 12:59 replay resumes before the wheel's first reading; stays paused with GPS
      stationary / under moving speed / poor accuracy / poor speed accuracy / stale fix / one moving fix then a
      stopped one; manual pause with Resume When Moving off stays paused, on and armed resumes; rack drive resumes
      once, re-pauses after the count, stays paused
- [x] Revert checks: no GPS resume → replay fails; one fix instead of two → stray-fix test fails; no veto spend →
      rack test fails
- [x] Full `CyclometerTests`

**Results.** `isGPSResumingFrozenWheel` in `ActiveRideFeature`, plus one `auto-resume on gps` log line for field
checks. 13 new cases in `FrozenWheelAutoPauseTests` (21 in the suite); 12:59 replay resumes at :16, three ticks before
the wheel's first reading. The GPS speeds there are assumed (no Doppler in the log; the gates bound them). Revert
checks (own derivedData, caching off): no GPS resume → replay, manual and rack fail; one fix → lone-fix, replay and
manual fail; no veto spend → only rack fails. `locationContinuesWhilePaused` now asserts the count its moving fix
makes. Full `CyclometerTests`: 3095 passed, 0 failures.

---

## #643 review (`/code-review xhigh --fix`)

**Fixed.**
- [x] A Pause tapped while coasting with Resume When Moving on was undone the moment the wheel read stopped: moving fixes
      counted while the pause couldn't resume yet, and the stop that armed it found the count at 2. Fixes now count only
      while GPS could resume the pause (`canGPSResume`). Test `pauseTappedWhileRidingStaysPausedAtTheStop`.
- [x] With auto-pause off, nothing pauses a GPS resume again, so a rack drive or a walk away from the bike ran until
      auto-end. `canGPSResumeFrozenWheel` requires auto-pause on. Test `gpsResumeNeedsAutoPause`.
- [x] An auto-paused ride resumed on GPS behind the Finish alert. `canGPSResumeFrozenWheel` requires no alert. Test
      `finishAlertBlocksGPSResume`.
- [x] Two moving fixes minutes apart counted as two in a row. A fix more than `movingGPSFixMaxAge` after the last
      resets the count. Test `movingFixesAcrossAGapStayPaused`.
- [x] `locationContinuesWhilePaused` no longer asserts a count: GPS can't resume that pause (manual, on GPS).

All four new tests failed on the unfixed reducer. Full `CyclometerTests`: TEST SUCCEEDED, 0 failures.

**Open (Brian's call).**
- Walking away from the bike (~1.4 m/s, above `movingSpeedMPS`) resumes a wheel-sensor ride for about 11 s. A 2.0 m/s
  bar for the GPS resume (the calibration gate's Doppler floor) keeps walking out and still resumes the 12:59 replay
  at :16.
- A GPS resume lifts the calibration suspension while the wheel is still frozen, so GPS distance without matching
  revolutions enters the window (about 6–9 m a stop). One option: suspend while `gpsMovingVetoSeconds > 0`, which would
  cover #623's active-ride freezes too.
- The spent veto isn't persisted, so after a relaunch a rack-drive pause can resume on GPS one more time.

**Review decisions (Brian: keep 1, do 2 and 3, accept 4).**
- [x] 1 kept: GPS resumes only with auto-pause on
- [x] 2 `gpsResumeSpeedMPS` = 2.0 (the floor wheel calibration takes GPS speed from): the fixes that resume on GPS
      must reach it, so walking away from the bike (~1.4 m/s) doesn't resume the ride. A wheel reading moving still
      resumes at `movingSpeedMPS`. The 12:59 replay still resumes at :16. `pauseTappedWhileRidingStaysPausedAtTheStop`'s
      arming fix raised to 2.5 m/s, or it no longer caught finding 1
- [x] 3 `isCalibrationSuspended` also while `gpsMovingVetoSeconds > 0`: during #623's freezes and from a GPS resume
      until the wheel reads moving. Calibration's gate log line names "frozen wheel"
- [x] 4 accepted: the spent veto isn't persisted
- [x] Revert checks: bar at 1.0 → walking cases fail; no veto suspension → both replays fail; finding 1 reverted →
      the coasting test fails
- [x] Full `CyclometerTests`: 3100 passed, 0 failures

---

## #645 review (`/code-review xhigh --fix`)

Scope: the branch's own commits (`cde1111`, `393484b`). The local `origin/HEAD` is behind remote main, so
`origin/HEAD...HEAD` also pulled in #644, which is already merged and was left out.

- [x] `notesAndRename` now records both writes in order: `["notes Legs gone", "rename Hill Repeats"]`. Before, it
  passed even with the notes write deleted. `RideSummaryPresentationTests`: 9/9
- [x] `RideSummaryFeature.fetchStats` doc: a failed read no longer leaves dashes; the Summary shows Distance and Time
  alone
- [x] UX.md §S10 Delete: closes without saving the name or the notes
- [x] This file: the #645 section had no `---` before #643 (merge artifact), and its re-record item is done (`393484b`)
- [ ] **Decide (Brian):** S10's Time is `durationSeconds` (S15's "Ride Time"), but the code comment and UX.md §S10 say
  S15 shows it in its title block. That block shows moving time. Either show moving time, or label it "Ride Time" and
  fix the comment and UX text
- [ ] **Decide (Brian):** a ride finalized without live finish stats gets them from `RideFinishStats.backfill()`, which
  starts after the finalize. S10 reads its stats once, so it shows no Ascent, Descent or Calories for that ride
- [ ] **Check:** UX.md §S10 and `RideSummaryView`'s doc still say the frame's Description row isn't built. If Notes is
  that row, update both

**Review decisions (Brian).**
- Time is moving time: `RideListSummary.leadingReadings(_:movingSeconds:)`, which falls back to the ride's time without
  pauses when the stats didn't load
- Missing finish stats after a resumed ride: filed as #650
- A failed stats read shows "The rest of this ride's stats couldn't be loaded" under Distance and Time
  (`RideSummarySection.note`), with a new `testRideSummaryStatsUnavailable` snapshot
- Notes is the Sketch frame's Description row (view doc comment, UX.md §S10)
- Title row tap area: left as is
- [ ] Brian runs it
- [ ] Re-record the S10 snapshots on "Cyclometer Tests" (Time now 1:58:20; new stats-unavailable references);
  `RideDetailSnapshotTests` must pass unchanged; full `CyclometerTests` (`RideSummarySection` is shared)

---

## #570 — S20 Route Detail mirrors S15 Ride Detail (M10.9)

Plan approved 2026-11-22. Weather: ranges + wind shares, no Foundation Models summary (follow-up issue).
Elevation mirrors S15 (Ascent / Descent / Steepest; Max Grade leaves Summary). Header: route, flags, arrows; no wind.

- [x] Shared map header (`UI/Components/MapHeader/`): `MapHeaderChrome`, `.mapHeader(…)`, `MapHeaderTapRow`,
      `MapHeaderToolbarTitle`, `.tracksTitleUnderToolbar(…)`; S15 switched over
- [x] S20 layout: header, title block (name + distance hero), sections in order, toolbar chrome; Distance row gone
- [x] `RouteHeaderMap`: tight framing, flags + arrows, no interaction
- [x] `RouteMapSheetFeature` + `RouteMapSheet`: basemap (shared pref), Wind layer, Color Route By Plain/Grade, legend
- [x] `RouteColorScale.runs(bandedSegments:)`; `RouteGradeBands` from `RouteTerrain.gradeProfile`;
      `RouteMapContent.coloredRuns`
- [x] `RouteDetailFeature` wiring: `mapSheet`, `mapTapped`, open sheet's wind kept current, failure clears wind
- [x] Elevation section: chart + Ascent / Descent / Steepest heroes (via `ElevationMetrics`); Max Grade out of Summary
- [x] Weather: ranges over the strip's hours; `RideWindExposure.alongRoute` timed by `WindSample.distanceMeters`
      (new, from `WindSamplePoint`); shared `WeatherSummaryRows`
- [x] W10's wind map keeps 220 pt as `WeatherMap.height` (it borrowed `RouteDetailView.mapHeight`)
- [x] Specs: UX.md §S20 as-built, §W10/§S19 pointers, PRD §7 row + 0.6.25; follow-up #651 (FM weather summary)
- [x] App and test target build
- [x] Brian runs it ("looks great")
- [x] S20 references re-recorded on "Cyclometer Tests" and looked at (none flat); `RideDetailSnapshotTests` 9/9
      unchanged
- [x] Grade test corrected: a climb starting at the route's start reads a band shallower for its first metres (the
      100 m window is one-sided there, as for Max Grade); asserts band 4 over ≥ 90 % instead of one run
- [x] Full `CyclometerTests` after merging #649: 2726 passed, 2 failed. `RouteWindFeatureTests/loadsInRouteOrder`
      expected samples without `distanceMeters` (fixed; 9/9 on a fresh build). `testRideDashboardBanner` passed alone
      4/4 (key-window cold-start flake, untouched code)
- [x] #649 landed mid-branch: merged; `RouteDetailSnapshotTests`' shared helper now passes `.snapshot(…)`, so the new
      cases do too

---

## #570 review (`/code-review --fix`, xhigh)

- [x] One-point route (no length, one coordinate): `hasHeader = drawsMap || distanceMeters > 0`, as S15 keeps the room
      whenever it has a track
- [x] Wind shares weighed in unrounded metres (`wholePercents` takes `[Double]`): a GPX with points under 0.5 m apart
      read as calm. S15's seconds weigh 1.0, so its shares are unchanged
- [x] Non-finite wind readings skipped in `alongRoute` (a NaN direction read as tailwind), as S15 drops such samples
- [x] Header arrows keep the camera's last bounds; the route-rect seed only applies until the camera reports, so a
      return from S15 doesn't re-place them narrower
- [x] Stale doc comments: `coordinates`, `wind`, `RouteSummarySection`, `WindSample.distanceMeters`
- [x] **Decided (Brian): accepted.** A failed route read (or an undecodable polyline) keeps a blank half-screen band
      above the title for good. Recorded as an accepted gap in UX.md §S20; no follow-up issue
- [x] Targeted run on "Cyclometer Tests", fresh DerivedData: 84 passed, 0 failed (RouteWindExposure 5,
      RouteMapSheetFeature 5, RouteGradeBands 3, RouteDetailMapSheet 6, RouteDetailFeature 17, RouteWindFeature 9,
      RideDetailFeature 14, RideDetailSnapshot 9, RouteDetailSnapshot 11, MapHeaderChrome 5)

---

## #646 — a ride longer than 4 days crashed the HealthKit workout write

HealthKit raises an uncatchable Objective-C exception on a sample over its type's `maximumAllowedDuration`.
Probed on iOS 27: the workout, its route, distance and active energy are all capped at 345,600 s, so
`HKWorkoutBuilder`'s workout is capped too, not only the samples.

- [x] `HealthKitClient.checkSpan(from:to:)`: one guard for both uncatchable spans, ends-before-start and
      over-limit, read from each type's own limit (`workoutSpanTypes`). `saveWorkout` calls it before building
      anything
- [x] `RideHealthWorkout.write` runs the same check up front (replacing its ends-before-start guard), logs the
      reason and settles the ride unwritten, so the launch backfill can't crash-loop and rides behind it still write
- [x] Tests: span within / at / over the limit, ends-before-start, every written type checked; a 5-day owed ride
      settled unwritten without holding back the next
- [x] Full `CyclometerTests` on "Cyclometer Tests": 3135 passed, 0 failed
- [x] Device check on the everyday sim (that sim with the original ride was gone; seeded through a throwaway
      `PersistenceClient.liveValue` test, deleted). A finished 5-day ride owed a workout + a 30-min one behind it:
      `main` (fresh DerivedData) crashed at launch with the issue's `_HKObjectValidationFailureException`; the branch
      launched, logged "never written … 345600 s" and wrote the 30-min ride's workout
- [x] Brian: a resumed 5-day ride, Finish → S10 shows and the ride saves ("confirmed")

---

## #646 review (`/code-review --fix`, xhigh)

- [x] Boundary probed with HealthKit on macOS (same 345,600 s limits): a distance `HKQuantitySample` builds at exactly
      345,600 s and raises at 345,600.0001 s, so `checkSpan`'s `>` matches HealthKit. None of the four types has a
      minimum duration. A zero-length sample builds too, so `end > start` is stricter than HealthKit (pre-existing,
      no rider path)
- Found, not fixed (no rider path): `saveRoute` writes track points stamped with the wall clock, so a clock moved by
  days mid-ride and back could stretch the route past the limit while the ride's own span passes `checkSpan`. Not
  verified whether HealthKit raises on an over-long route or returns an error, which `saveRoute` already catches
- Found, not fixed (no effect on iOS 27): `checkSpan` lets the route, distance and energy limits veto the whole
  workout, though `saveRoute` says the route never costs it. All four limits are equal today

---

## #650 — S10 shows finish stats stored by the backfill after it opens

Approach (Brian, 2026-11-23): show the Summary as now, and fill in Ascent, Descent and Calories once the backfill
stores them.

- [x] `RideStats.isFinishStatsOwed`, read from `Ride.isFinishStatsOwed` in `fetchRideStats`
- [x] `RideSummaryFeature`: on `.loaded` with stats still owed, re-read once a second for up to
      `finishStatsWaitSeconds` (30); `.finishStatsStored(RideStats)` replaces the stats; a backfill that never lands
      leaves them as loaded
- [x] Tests: owed at load then stored; owed and never stored (stops after the limit, no hang); not owed reads once
- [x] UX.md §S10 Summary line
- [x] Build (app + tests)
- [x] Full `CyclometerTests`, commit + PR

**Review.** The full run failed 2 tests. `PersistenceClientTests.fetchRideStatsReturnsAggregates` compares a whole
`RideStats` for rides finalized without finish stats, which are now correctly reported as owed: expectation updated,
and `finalizeWithoutFinishStatsIsOwed` now checks the flag before and after the backfill's save.
`LocationOneShotTests.concurrentRequestsAllResolve` failed with no message during a heavily loaded run (every test
70–100 s, several clones failed to launch the host); it doesn't touch this change and passed on the rerun of the
three affected suites (95 passed).

---

## #625 — Strava token service (exchange, refresh, revoke, webhook)

Approach (Brian, 2026-11-23): Cloudflare Pages Functions in the acmeapps.xyz repo, with one WAF rate-limit rule.
The Strava dev app is already registered.

- [x] Checked Strava's docs: `oauth/revoke` (Basic auth, `token`, 200 with no body, found or not) matches the issue;
      `deauthorize` retires 2027-06-01. The docs don't cover secret rotation or the exact deauth event shape
- [x] acmeapps.xyz `strava-token-service`: `functions/ride/api/strava/{token,refresh,revoke,webhook}.js`,
      `lib/strava.js`, `test/strava.test.js` (12 tests, node:test, Strava faked), `docs/strava-token-service.md`
- [x] Local `wrangler pages dev`: every route checked. Real Strava refusals (fake client id) pass through. Static
      pages unaffected. Only `strava <endpoint>: <status>` is logged
- [x] PRD §12 Privacy bullet, §8.12 webhook wording, 0.6.26
- [x] Brian: set `STRAVA_CLIENT_ID`, `STRAVA_CLIENT_SECRET`, `STRAVA_WEBHOOK_VERIFY_TOKEN` (Production + Preview).
      At first they were under Production only, and Strava's callback domain had a stray space, which rejected every
      `acmeapps.xyz` redirect. Both fixed
- [x] End to end on the preview deploy: token 200 → refresh 200 (same tokens: Strava reissues only under an hour
      left) → revoke 200 (empty) → refresh 400, old access token 401, code reuse 400. `cyclometer://acmeapps.xyz/strava`
      passes Strava's redirect check
- [x] Merged (site PR #6). Webhook subscription created with `scripts/strava-webhook.sh create` (pushed to the site's
      `main` at Brian's request): Strava's validation GET → 200. Authorize, then Revoke Access on strava.com →
      Strava's `POST webhook` → 200 (seen in `wrangler pages deployment tail`)
- [x] Found on the way: Spectrum's Security Shield (CUJO) blocks `acmeapps.xyz` from Brian's network (TLS errors from
      every CLI client; `http://acmeapps.xyz:443/` redirects to a CUJO block page). Production checked via
      `acmeapps-xyz.pages.dev` and check-host.net. Brian turned the filter off; a rider on Spectrum with it on would
      have Strava connect blocked until the domain is recategorised
- [x] Brian: WAF rate-limit rule (`/ride/api/strava/`, per IP, >20 / 10 s → block 10 s). Burst check: 30th request
      → 429, static pages unaffected, cleared within 12 s. Spectrum reported; they are unblocking the domain

**Review.** #625's Done-when is met: all four endpoints work against Strava with the dev app, the webhook subscription
is validated, and deployment and secret rotation are documented in the site repo (`docs/strava-token-service.md`).
Rotation: Strava's settings have Generate New Client Secret (doc updated). Whether earlier tokens survive a new
secret is unverified; not a priority before launch.

---

## #628 — SwiftData schema 1.3: Strava caches on Ride and Route

Prerequisite for #626 (Brian, 2026-11-24). Optional columns and AppPreferences document fields only; no consumer yet.
The current store is 1.1.9 (1.1.10's `isHealthWorkoutDeferred` and 1.2 Bikes aren't built), so the Done-when's "1.2 store" means the store this build ships.

- [x] `Models/ConnectedService.swift`: `ConnectedService`, `ExternalService` (moved from `Ride.swift`, + `CaseIterable`),
      `SyncDestination` with a string raw value so the defaults map encodes as an object and drops unknown keys alone.
      `RawRepresentable` + `CodingKeyRepresentable` made the custom `encode(to:)` unnecessary: the synthesized encoder
      writes the map as an object, and only `init(from:)` decodes it as `[String: Bool]`
- [x] `AppPreferences`: `connectedServices`, `syncDestinationDefaults`; lenient decode
- [x] `Ride`: `stravaSegmentEffortsData`, `stravaSegmentsFetchedAt`; `SyncStatus.processing`; stale `RideSyncSheetFeature` comments
- [x] `Route`: `stravaRouteID`, `stravaSegmentsData`, `stravaSegmentsFetchedAt`
- [x] Tests: legacy-store tests assert the new columns nil; `AppPreferencesTests` decode/round-trip; new `RideSyncTests`
- [x] DataModel §1 / §3.7 / §3.8 / §9 / OQDM7
- [ ] Build → Brian runs → full `CyclometerTests` → commit + PR

---

## #626 — Strava sign-in

Approved plan (2026-11-24). #628 merged as #657; built on `feat/626-strava-signin`.

Decisions (Brian): #628 first; `StravaAuthClient` owns the `ConnectedService` record (connect saves, a refused refresh
flags `isDisconnected`, disconnect removes; `connect()` still returns it); the on-device "connect with/without the
Strava app; survives relaunch" check moves to #629. Strava client id `300241` (public) → `StravaConfig.clientID`.

Code vs spec: the `cyclometer` scheme isn't registered (`CFBundleURLTypes`), and the Strava-app path needs it;
`AppFeature.fileOpened` drops non-file URLs → rename `.urlOpened`, non-file URLs go to `stravaAuth.handleRedirect`;
TCA §4.15 gains `handleRedirect: (URL) -> Bool`; the forced refresh for a 401 retry is #627's.

- [x] `Clients/Keychain/KeychainClient.swift`: read/write/delete; generic password, service `xyz.acmeapps.ride.oauth`,
      update-then-add with `AfterFirstUnlockThisDeviceOnly`, missing item = nil / no-op delete; `OAuthTokens`
- [x] `Clients/Strava/StravaSession` actor (injected transport, keychain, clock, `Shared<AppPreferences>`, authorize):
      connect (state nonce, denied, scope from callback, Keychain before record), accessToken (a record whose Keychain
      item is missing → `isDisconnected`, throw `.disconnected`: the record travels in a backup and the tokens don't,
      so a restored or new iPhone gets Reconnect, not an account that silently fails (#628 review); ≥5 min left → as is;
      one in-flight refresh task; rotated token written before return; 400/401 → `isDisconnected`, transient errors
      leave it), disconnect (best-effort revoke, then Keychain, record, `clearStravaCaches()`), handleRedirect
- [x] `StravaAuthPresenter`: `strava://oauth/mobile/authorize` when `canOpenURL`, else `ASWebAuthenticationSession`
      (`.customScheme("cyclometer")`); `redirectGrace` after didBecomeActive → `.cancelled`
- [x] `AppLinks.stravaTokenService`; `Info.plist` URL type + `LSApplicationQueriesSchemes`; `.urlOpened` routing
- [x] `PersistenceClient.clearStravaCaches()` (keeps `stravaRouteID`, sync records)
- [x] Tests: `StravaSessionTests` (10 concurrent → 1 refresh; refused → disconnected; record without its Keychain
      item → disconnected, no network call; connect/disconnect paths),
      `ConnectedServiceTests` (live Keychain round-trip), `AppOpenURLTests`
- [x] TCA §4.15 / §8, DataModel §10
- [x] Full `CyclometerTests`: 3167 passed, 3 failed when simulator clones couldn't launch the host ("failed to
      launch xyz.acmeapps.ride"); all 3 pass on rerun. Commit + PR

Built differently from the plan:
- Disconnect removes the Keychain item, record and caches *before* the revoke, not after: a request made while
  the revoke is in flight then finds no record, so it can't start a refresh with the token being revoked and write
  the answer back. The revoke is still best effort, and every step runs even when one fails
- `KeychainClient.read` throws on any status but not-found. Reading before the first unlock since boot is
  `errSecInteractionNotAllowed`; read as "no item", it would mark a working account disconnected
- connect and disconnect wait out a refresh in flight (`settleRefresh`), so its tokens can't land over a new
  connection's or after the delete
- New Logger category `accounts` (sign-in, tokens, Keychain); no existing one covered it
- Cache-clear test is its own suite, `StravaCachePersistenceTests`

Verified: build clean; `StravaSessionTests`, `ConnectedServiceTests`, `StravaCachePersistenceTests`,
`AppOpenURLTests` 24/24, each test named in the output. The concurrent test fails with the join in
`refreshedTokens` removed (checked, then restored). Not verifiable before #629: no screen calls `connect()` yet,
so the presenter (Strava app and web paths, `redirectGrace`) is unexercised.

---

## #627 StravaClient: transport, models, rate limits

Plan: StravaAuthClient gains `refreshAccessToken(rejected:)`; StravaClient (8 endpoints) with bearer, one retry
after 401, rate-limit headers, 429 → `rateLimited(until:)` (quarter hour, or midnight UTC when a daily limit is spent).
Fixtures synthesized from Strava's reference (repo is public); an opt-in live test checks real answers.

- [x] `refreshAccessToken(rejected:)` on StravaAuthClient / StravaSession + tests
- [x] StravaModels (domain), StravaWire (Strava JSON → domain)
- [x] StravaRateLimit (pure) + tests
- [x] StravaGzip + tests
- [x] StravaClient live (`StravaAPI`), testValue, `+Mock`
- [x] Fixtures + StravaClientTests (decode every endpoint, 401 retry, 429)
- [x] StravaLiveTests (opt-in, env-gated)
- [x] Docs: TCA §4.15, §8; PRD §8.12 + changelog
- [x] Build, suites, mutation check of the retry, full CyclometerTests

### Review

- `StravaAuthClient.refreshAccessToken(rejected:)`: forced refresh after a 401; returns the stored token when another
  request already replaced the rejected one, so concurrent 401s rotate once.
- `StravaClient` live value is `StravaAPI`; Strava JSON lives in `StravaWire` (private DTOs → DataModel §3.8.1
  models). Route `type` passed through: undocumented values, #634 filters after the live check.
- Verified: build clean; StravaClientTests 26, StravaRateLimitTests 12, StravaGzipTests 2, StravaSessionTests 18,
  each counted in the log; StravaLiveTests 4 skipped (no token). With the 401 retry disabled, both 401 tests fail
  (checked, then restored). Full CyclometerTests: 3213 passed, 1 failed — `RideSummaryFeatureTests/
  finishStatsNeverStored` amid a host stall (neighbours all ~47 s); 31/31 when the suite reran alone.
- Live check (Brian, 2026-11-24): StravaLiveTests 5/5 against Strava. 10 routes, all type 1 / subType 1 (no run
  routes to compare, so #634 should keep `type == 1` rather than drop a guessed run value); route detail 1 segment,
  GPX 45,860 bytes; 2 bikes; an activity with 49 efforts, 0 PRs, 0 with a best (expected for a free account).
- Best time (2026-11-25): `StravaLiveTests.answerShapes` printed the key paths of real answers. Neither the
  activity's efforts (a ride with 4 PRs, visibility everyone, subscriber account) nor a route's segments carry
  `athlete_segment_stats` / `athlete_pr_effort`, whatever Strava's reference shows. `StravaWire` no longer reads a best
  time; the fixtures follow the real keys and the `-free` variants are gone. `pr_rank` decoded on the real ride (4/4).
  A first effort on a segment gets no `pr_rank` or achievement. PRD §8.12, UX S15/S20, DataModel §3.8.1 and TCA §4.15
  updated; whether `GET /segments/:id` carries the best time is left to #633.

---

## #629 — S12 Accounts and S12.1 Strava Account

Plan: UX §S12 Accounts / §S12.1, TCA §4.15 `AccountsFeature`. Rows are one per supported service (issue), not per
connected service (UX); Accounts sits after Cadence Zones; S12.1 is pushed on a Settings `StackState` so Disconnect
can pop.

- [x] `StravaClient.athlete` (+ StravaWire, mock, fixture, tests)
- [x] Drop `ConnectedService.accountDisplayName` (+ decode-old-record test)
- [x] Strava brand assets (Connect button, Powered by, row mark)
- [x] `AccountsFeature` + `AccountsView` (S12.1)
- [x] Settings path + Accounts section; AppView stack binding
- [x] AccountsFeatureTests, SettingsFeatureTests, snapshots
- [x] Docs: UX §S12/§S12.1, TCA §4.15
- [x] Build; Brian runs on device; full CyclometerTests

### Review

- Built as planned, with one change: Disconnect is confirmed on S12.1 and run by `SettingsFeature`, which pops the
  screen first. The session removes the record before it revokes, so a screen waiting on the revoke would show the
  Connect button until Strava answered (offline, until the request timed out).
- Row mark is Font Awesome's Strava glyph (`assets/icons`): Strava's download has no standalone logo, and its
  guidelines don't cover list-row icons. App Review (#288) may raise it.
- Device (Brian, 2026-11-25): connect, disconnect, reconnect, unticked scope → Permissions → Reconnect, relaunch,
  dark mode all good.
- Snapshots recorded on "Cyclometer Tests": 10 new `StravaAccountSnapshotTests`, 2 new `stravaNeedsReconnect`, and
  `fullHeight` light/dark re-recorded (the Accounts section). The other 14 Settings references were unchanged. Each
  image was checked.
- Full CyclometerTests: 3240 passed, 4 failed. Three were `AccountsFeatureTests` connect-success tests: the scripted
  `connect` wrote the record while `send(.connectTapped)` was still running, so TestStore expected the shared change
  in that step. The script now waits on a buffered `AsyncStream` gate that the test opens after `send`; 160/160 over
  10 iterations. The fourth, `RideSummaryFeatureTests/finishStatsNeverStored`, is the flake seen under #627 (reads 4
  or 8 of 31 before `finish` returns); it also failed 2 of 5 iterations with the touched suites, and it's untouched here.
- Touched suites × 5 iterations: SettingsFeatureTests 215/215, StravaClientTests 155/155, StravaSessionTests 95/95,
  AppPreferencesTests 145/145.
- Code review (/code-review, xhigh): 8 findings.
  - Fixed: the snapshot date (pinned locale and time zone; suite skipped in CI), two comments, and DataModel.md's header.
  - Fixed after Brian's call:
    - A connect's code exchange waits out a disconnect in flight, since Strava's deauthorize revokes every token for
      the athlete.
    - Once Strava redirects back, the exchange runs in an unstructured task, so leaving S12.1 can't lose the sign-in.
    - Reconnecting the same live account keeps "Connected since".
  - Tests: 4 new session tests, 115/115 over 5 iterations. Each ordering test fails with its fix removed (checked,
    then restored).
  - Open: the photo shape (Strava draws subscribers in a shield and free athletes in a circle).
- Photo shape (Brian, 2026-11-26): a circle for every athlete; Strava's subscriber shield isn't copied. Brian checked
  it on device. The 6 connected references were re-recorded; StravaAccountSnapshotTests and AccountsFeatureTests pass.

---

## #630 — Strava upload: SyncQueueFeature

Plan approved 2026-11-26. Spec: PRD §8.12 "Uploading", TCA §4.15.

- [x] `RideSyncRecord.remoteUploadId` (a `processing` record resumes polling) and `Ride.isSyncOwed`
  (the resume's predicate; records live in a blob), written together by `saveSyncRecord`
- [x] `PersistenceClient.fetchRidesOwedSync` / `saveSyncRecord`; `RideExportMetadata.notes` (the description)
- [x] `SyncQueueFeature` (`Features/Rides/`): enqueue, resume, poll 1/2/4/8 s for 2 min, `SyncFailure` error table
- [x] `AppFeature`: scoped; resume on each `.active` (not `.task`, whose `finish()` cancels) and when
  `canUploadToStrava` turns true
- [x] DEBUG "Upload Latest Ride" on S12.1, in the toolbar (iOS 27 snapshots don't draw it, so no reference
  re-records for a throwaway). #631 deletes it
- [x] Tests written: SyncQueueFeatureTests (14), PersistenceClient sync (4), migration (1); compile clean
- [ ] Brian: device upload, duplicate, kill-resume
- [ ] Test run, then commit + PR

Notes:
- Planned `Features/Sync/`; put in `Features/Rides/` instead, beside the other ride features, no new folder.
- `errorMessage` reasons are English strings in the store (`SyncReason`). #632 decides whether S15 shows
  them or maps status to its own copy.
- A ride enqueued while held (no account, no scope, 429) is written `pending` with the reason, no job.
- Device run 2026-11-26: upload works. A second tap made a second Strava activity: Strava doesn't catch the
  same GPX sent twice, so `enqueue` now reads the ride's record (`fetchSyncRecord`) — synced is skipped, owed
  carries on from its record, failed starts over. Tests +4 queue, +1 persistence.
- Open: no heart rate on the Strava activity. Diagnose from the ride's GPX before changing the exporter.
- Open: a POST whose response is lost (connection drops) leaves the record pending, and resending can make a
  second activity. Needs a lookup by `external_id` before resending, or accept the window.
- Lost-reply resend filed as #663. Activity deleted on Strava (record stays synced) noted on #632. No heart
  rate was the simulator: it had none to send.

Review (2026-11-27):
- Device: upload, notes as description, HR/cadence (on a device ride), repeat tap skipped, offline → relaunch → synced.
- Full CyclometerTests: 3271 passed, 1 failed (`finishStatsNeverStored`, #650's test: `store.finish()`'s 1 s ran
  out under load) → `finish(timeout: 30 s)`, suite green. S12.1's DEBUG trigger moved from the toolbar (iOS 27
  snapshots draw it) to a long-press on the athlete card. Queue tests advance the clock exactly instead of
  `clock.run()` (0.5 s wall budget).
- /code-review --fix: connect/Reconnect resumes the queue through S12.1's `connected` delegate (the `.onChange`
  couldn't see `StravaSession`'s write); resume sends rides one at a time, oldest first, stopping at a 429, each
  re-reading its record; a failed save after Strava has the file keeps the upload id. Skipped, open: retry only
  on `.active` (no timer for `heldUntil` or backoff), `heldUntil` not persisted across launches, default
  reason wording (#632), clock-advance race in queue tests (not seen).
- Retry timing (review #5, #6), 2026-11-27: `JobOutcome` per job. A 429 resumes the queue when it resets, and the
  hold is saved (`.stravaUploadsHeldUntil`), so a relaunch inside it stays held. Transient waits set one backoff
  resume (30 s → 15 min cap), reset when a ride settles; rider-only waits (no account or scope) set none.
  +5 tests. Clock-advance race in the queue tests deferred; wording of `SyncReason` noted on #632.
- Full suite after the retry change: 2855 passed; `finishStatsNeverStored` and `RideDashboardSnapshotTests.testRideDashboardRiding`
  failed, and fail the same way on main (checked in a scratch checkout). The 30 s `finish` timeout didn't help (13 of 31
  reads: the thread pool is starved under the full run), so it's reverted to main's version. Both are pre-existing flakes.

---

## #631 — S10 Sync To: choose a ride's destinations (2026-11-27)

Plan: capsules per Sketch "S10 - Ride Summary Sync Options"; Health becomes a destination written on close;
Strava enqueued on close after the name/notes save. Lock deferred to a new Monetization issue (Brian).
Reconnect runs `stravaAuth.connect()` in place.

- [x] Persistence: `setHealthWorkoutOwed`; `finalizeRide` takes `owesHealthWorkout`
- [x] ActiveRideFeature: remembered Health choice at finalize; no workout write at Finish
- [x] RideSummaryFeature: `syncDestinations`, rows, toggle, reconnect; Delete alert copy
- [x] RideSummaryView: Sync To capsules between Notes and Summary
- [x] AppFeature: close commits defaults → save → Health → enqueue; `serviceConnected` → resume; DEBUG case gone
- [x] Remove DEBUG upload trigger (Accounts, Settings, AppFeature)
- [x] Tests written and compiling: feature, presentation, finish, persistence (not run yet)
- [x] Brian's device run; then run suites; re-record S10 snapshots
- [x] Docs: UX §S10, TCA §4.13/§4.15/§6/§10, Monetization §4
- [x] File Monetization issue; edit #631 body

Notes (2026-11-27):
- `RideSyncSheetFeature` never existed in code; retired in TCA.md only. Lock → #667 (M12); #631 body edited.
- `finalizeRide` takes the Health choice (5th arg), read from `@Shared` inside the finish effect, so a close
  before finalize lands still wins. A Finish runs no workout backfill; the close does (`setHealthWorkoutOwed`
  then `RideHealthWorkout.backfill()`), so older owed rides retry there too.
- Close waits for finalize only when S10 hadn't loaded. Strava enqueued after name/notes save.
- Disconnected capsule: `point.3.filled.connected.trianglepath.dotted` (UX's 􁅥), unfilled; tap = Reconnect
  in place (`StravaAuthClient.connectOutcome()`, shared with S12.1). Not committed until reconnected.
- Strava mark: `stravaMark` asset (UX's `cyclometer.brands.strava-icon` doesn't exist).

Review (2026-11-27):
- Device (Brian): capsules +10 pt (subheadline, `Spacing.sm` padding), unselected outlined (`cyBorder`), Strava mark
  frame ×1.25 — `strava-mark.svg`'s glyph fills 512 of its 640-pt viewBox, so a 16 pt frame drew a 12.8 pt logo.
- Tests: `overriddenZonesAreStamped` failed first — the test's S10-close helper ran outside the ride store's
  dependencies, so it read another file storage and missed the S12 override. Helper now uses `store.dependencies`.
- Full CyclometerTests: 3294 passed, 2 failed (`finishStatsNeverStored`, known; `LocationOneShotTests/
  concurrentRequestsAllResolve`, 88 s under load). Both suites pass alone (45/45). S10 references re-recorded
  and checked by eye.
- /code-review --fix (2026-11-27): 4 fixed (name saved after finalize; cancelled connect quiet; close-out
  mock pins the Health choice; comment). Brian on the rest: services default **off** (Health on) — PRD §8.12;
  missing upload scope → validate at Strava sign-in, #669; failed Reconnect keeps an alert already up;
  a save landing >60 s after S10 closed isn't uploaded — accepted, no fix.

---

## #632 — S15 Synced To, S14 Sync swipe, S12.1 Uploads (2026-11-27)

Plan: Synced To capsules (UX §S15, #637), not the issue's Sync section. Decisions (Brian): S15 shows no
progress (in flight = filled); progress on S12.1's new Uploads section; failure = status line + Retry under the
capsules, no dialog; grey capsule tap sends at once; Apple Health capsule in scope, filled for another source's
overlapping workout. S10 swipe-down not sending → separate issue.

- [x] Persistence: `Ride.stravaSyncStatus` mirror + backfill, `deleteSyncRecord`, `fetchRidesWithStravaWork`, `RideListSummary.stravaSyncStatus`
- [x] SyncQueueFeature: `.liveStravaSyncRecords` shared, `.recordSaved`, pending on enqueue; `rideUnreadable` copy + log
- [x] StravaClient `activityExists`; HealthKitClient `workoutPresence`
- [x] Extract `SyncToCapsule` to UI/Components (S10 unchanged)
- [x] S15 Synced To row: state, taps, 404 reset, status line, previews
- [x] S14 Sync swipe
- [x] S12.1 Uploads section
- [x] AppFeature wiring: `.uploadToStrava`, `.addToAppleHealth`
- [x] Tests: snapshots (S15 Synced To ×7, S12.1 Uploads; S10 unchanged), TestStore (retry once ×3, 404, Health, live map, persistence) — (S15, S12.1, S10 unchanged), TestStore (retry once ×3, 404, Health, live map, persistence)
- [x] Docs: UX §S15/§S14/§S12.1, TCA §4.15, PRD §8.12
- [x] File S10 swipe-down issue

Notes (2026-11-27):
- No `Ride.stravaSyncStatus` mirror after all: the records blob is a few hundred bytes, kept inline in the row, so
  `fetchRides` reads `syncRecord(for: .strava)?.status` and S12.1's query narrows on `syncRecordsData != nil`.
- Live updates published by the live `PersistenceClient.saveSyncRecord` / `deleteSyncRecord` (`LiveSyncRecords`,
  `.liveStravaSyncRecords`, delete kept as a removal), not by the queue: one seam for every writer, queue tests untouched.
- S12.1 reads uploads then athlete, concatenated, so the two land in a fixed order for exhaustive tests.
- `SyncReason.rideUnreadable` → `unrecognised` ("Couldn't upload; trying again"); `recordWaiting` logs the error.
- S10 swipe-down not sending → #670.

Review (2026-11-27):
- Device (Brian): looks good.
- Snapshots: the AXXXL status line wrapped a word a line beside Retry → Retry drops under the reason
  (`ViewThatFits`), icon and text as a plain HStack (a list `Label` spaces its icon as a row's). Unfilled capsules
  show a short bar at each end in layer-rendered snapshots, S10's included: a renderer artifact, clean with
  `drawHierarchyInKeyWindow` (probe, deleted). Noted in the suite's doc comment.
- Tests: two `PersistenceClientTests` expected `RideStats` without the new `isHealthWorkoutOwed` (finalized owed) → fixed.
- Full CyclometerTests: 3352 passed, 2 failed: `finishStatsNeverStored` (known, read-count timing, see #650 notes) and
  `RideDashboardSnapshotTests.testRideDashboardBanner` (passes alone: load).
- /code-review --fix (2026-11-27): 5 fixed (Strava capsule check times out at 3 s, cancellable, no open after
  cancel; Health read and weather attribution side by side; S12.1 spinner only without a waiting reason; capsule hint
  as `Text`, fallback reason localized; `HealthWorkoutPresence.none` → `.absent`). Skipped, asked Brian: account
  switch reads old rides as deleted (needs athlete id on `RideSyncRecord`); Synced To label/capsule baseline alignment.
  Full CyclometerTests: 3354 passed, 1 failed (`finishStatsNeverStored`, known).
- Brian on the skipped findings: account switch — don't fix; baseline alignment — don't fix, centred is fine. Both
  recorded in UX §S15's as-built notes.

---

## #633 — S15 Strava segment efforts (2026-11-28)

Plan: `~/.claude/plans/cached-jumping-finch-…md`. Decisions (Brian): best time → live-check `GET /segments/:id` first;
hidden efforts filtered; S15.1 rows add distance · grade, PR `medal` + (rank), KOM separate (`crown` + (rank));
medal tokens proposed by Claude.

- [x] Step 0: `StravaLiveTests.segmentShape` (prints the segment answer's key paths) — **Brian to run with a token**
- [x] Persistence: `fetchStravaSegments` (nil past 7 days), `saveStravaSegments`, `purgeStravaCaches(fetchedBefore:)`
- [x] Expiry sweep on `.active` (AppFeature); refused refresh clears caches (StravaSession)
- [x] `StravaSegmentsFeature` + `StravaSegmentCachePolicy`; `RideDetailFeature.segments`, `stravaSegmentsSource`
- [x] Views: `StravaSegmentsRow`, `StravaSegmentsSheet`, card with `SyncedToRow` (renamed from `SyncedToSection`),
      `PoweredByStravaFooter` shared with S12.1; `cyMedalGold/Silver/Bronze` + colors.md
- [x] Docs: UX §S15/§S15.1, PRD §8.12 (0.6.31), DataModel §3.8.1, TCA §4.15
- [x] Tests: policy, feature, RideDetail source, persistence, expiry, refused refresh; snapshots (card ×4, sheet ×3);
      S15 full-screen references re-recorded (only the "Coming Soon" placeholder went)
- [ ] Brian: device run; live check result → best-time decision
- [ ] Full CyclometerTests, then commit → PR → review
- [ ] Issue #633 text (best-time bullet, fixtures done-when) — wording to Brian first

Review (2026-11-28):
- Device (Brian): processing line never cleared on S15 after a re-upload → fixed (refetch on a backoff while
  processing, a last fetch past the window, a cache older than the upload refetched); repro test first. Lesson added.
- Brian's design notes, all done: Strava rows in the Summary card; small hero time; PR and KOM badges on separate
  lines; solid symbols; rank as a badge in the award's colour, raised and tucked against it; light gold/bronze
  re-tuned twice (`#A08C00`, `#86868B`, `#C2652A`, rank text `cyMedalOn`); Strava previews on S15 and the Summary
  section. Device (Brian): good.
- Full CyclometerTests: 3398 passed, 2 failed (`finishStatsNeverStored`, known; `testRideDashboardPausedSensorMissing`),
  both pass alone.
- Open: best-time live check (`scripts/strava-live-check.sh`, `segmentShape`).
- Best time (2026-11-28): `segmentShape` showed `GET /segments/:id` carries `athlete_segment_stats.pr_elapsed_time` and
  `pr_date` (subscriber account). Brian: don't show it (one read per segment). `bestElapsedSeconds`/`bestDate` removed
  from `StravaSegmentEffort`; PRD/UX/DataModel record it. Live-check script now runs serially: on a parallel clone the
  `print` lines were lost.
- /code-review --fix (2026-11-28): 11 fixed (committed). Brian on the two skipped: a 404 clears the segments
  (saved empty, `activityGone`), and pull to refresh fetches once. Full CyclometerTests: 3408 passed, 1 failed
  (`finishStatsNeverStored`, known).

---

## #634 Strava route browser and cache (S19) — 2026-11-28

Plan approved in plan mode. Decisions: `export_gpx` only (no `GET /routes/:id`); OQ-S4 WeatherKit suppression pulled
in from #636 (S05.1, rain-ahead, route wind, S20); offline Strava tab falls back to cached rows; `PoweredByStrava`
list footer + "View on Strava" on S20; S20 refetches a stale Strava route and deletes on 404.

- [x] 1. Refactor: `MapThumbnail` + generalised `RouteRow` into `UI/Components/` (snapshots unchanged)
- [x] 2. Strava wire + helpers: `summary_polyline`, `EncodedPolyline`, v5 UUID, `StravaCachePolicy`, `privateDataScope`
- [x] 3. Persistence: library filter, Strava upsert/delete, clear deletes, purge deletes, thumbnail backfill filter
- [x] 4. `StravaRouteCache` (routeGPX → parse → save; 404 → delete)
- [x] 5. `StravaRoutesFeature` + S19 Local | Strava tab
- [x] 6. S20 Strava handling + WeatherKit suppression (S05.1, rain-ahead, route wind)
- [x] 7. Docs (UX §S19/§S20, TCA §4.15/§8, DataModel tests)
- [ ] Build; hand over to Brian to run; full CyclometerTests when asked

### Review (2026-11-28)
- Six commits on `feat/634-strava-route-browser` (refactor, helpers, persistence, Strava tab + S20, OQ-S4, docs).
- Tests run so far: RoutesSnapshotTests (12, incl. 5 new Strava references, stable over two runs), RouteDetailSnapshotTests,
  StravaRoutesFeatureTests (15), StravaRouteScreensTests (11), StravaCachePersistenceTests (12), StravaRouteHelpersTests (5),
  StravaClientTests, RoutesFeatureTests, RouteDetailFeatureTests, StartSheetFeatureTests, AccountsFeatureTests: all pass.
- Snapshot catch: a top `safeAreaInset` for the tabs hid the large title; moved to a `VStack` above the content.
- Not yet: Brian's device run; full CyclometerTests (shared persistence path); PR.


---

## #634 follow-ups (Brian's device run, 2026-11-28)

- [x] S20: View on Strava moved under the distance (title block, borderless link)
- [x] S20: Strava Segments "Coming Soon" section removed from every route (dropped from Phase 2, #635 closed)
- [x] S20: Use Route clipped under a long name (any route; the hidden principal title kept its width) → `.fixedSize()`
- [x] S19 Strava tab: distance and gain filter, on its own `RouteFilter`; shared `RouteFilterSheetBody` / `RouteFilterChips` / `RouteFilterButton`; reads on to the last page while a filter is on; `RouteFilterDomain.carrying` keeps an end thumb at the end as pages widen the range
- [x] Tests: StravaRoutesFeatureTests (+5), RouteFilterTests (+2), S20 references re-recorded + Strava route, Strava tab references (filter button) + filtered + no matches
- [ ] Brian's device run; full CyclometerTests; commit, PR
- [x] S20 map sheet: no Wind toggle for a Strava route (`RouteMapSheetFeature.State.offersWind`); OQ-S4 question posted on #288
- [x] S19 Local tab: an import or delete carries an end thumb to the new range (`RouteFilterDomain.carrying`), so a route imported past a raised minimum isn't hidden; RoutesFeatureFilterTests +1
- /code-review xhigh --fix (2026-11-28, uncommitted): 7 fixed in the Strava tab and persistence: a full page of runs stalled
  the list; pull to refresh after an offline failure swapped the list for a spinner that could stick; Try Again after a
  failed refresh resumed a stale `nextPage` and pruned live cached routes; a refresh dropped a filter beyond page 1's
  range (`carryingEnds`, end = the slider's stop); a reconnect granting `read_all` didn't re-read (`listAccount`); expired
  cached copies listed/opened before the sweep; one store's purge/clear failing skipped the other's. Also: thumbnails
  retry after a failed render, disconnect cancels in-flight opens and cache reads. StravaRoutesFeatureTests +5. Ran
  StravaRoutes/StravaRouteScreens/RouteFilter/StravaCachePersistence/RoutesFeatureFilter/RoutesSnapshot: 99 passed. Full
  CyclometerTests still to run (shared persistence path). Skipped: S20 shows an expired-but-unswept copy reached from
  S15; the cleanup can prune a live route when Strava's list shifts mid-read.
- [x] Review leftover 1: S20 never shows an expired (>7 d, unswept) Strava copy: waits on the refetch, Use Route disabled; failed refetch alerts and closes (`isAwaitingStravaRefetch`). Leftover 2 (prune after a mid-read Strava deletion): won't fix

---

## #636 — S05.2 From Strava: start a ride on a Strava route

Plan: source tabs on S05.2 (Local, Strava while connected) reusing S19's `StravaRoutesList`/`StravaRoutesFeature`
with a checkmark accessory; None moves to a toolbar button on every tab; the picker opens on the chosen route's tab
(`StravaConfig.isRouteUUID`, v5 check). Weather/turn-by-turn gating already shipped in #634.

- [x] `StravaConfig.isRouteUUID` + test
- [x] `StravaRoutesFeature.reset` shared by `RoutesFeature` and `RoutePickerFeature`
- [x] `RoutePickerFeature`: source, Strava child, open delegate → routeSelected, disconnect
- [x] `StravaRoutesList` row accessory (disclosure / selection), shared `SelectionCheckmark`
- [x] `RoutePickerView`: segmented tabs, None toolbar button, previews
- [x] UX.md §S05.2
- [x] Tests: RoutePickerFeatureTests +6, StravaRouteHelpersTests +1; S05.2 snapshots re-recorded in a stack (None drawn) + local-tabs and Strava-tab references, reviewed
- [x] Brian ran on device: verified
- [x] Targeted suites (RoutePicker, StravaRoutes, StravaRouteScreens, StravaRouteHelpers, StartSheet, StartSheetSnapshot, RoutesSnapshot): 126 passed, 0 failed
- [x] Full CyclometerTests: 3478 passed, 1 failed (`finishStatsNeverStored`, known #665; passes alone)

### Review (#636)

/code-review --fix: fixed tab switch during a fetch (control disabled), None's `.isSelected` for VoiceOver, double
row hash, snapshot docs, UX.md log order. Won't fix (Brian): a Strava route deleted (refused refresh or 404) while
S05.1 holds it rides without navigation; page 1 read on each picker open; "connect a service" copy with Strava
connected.

---

## #663 — Strava upload: don't resend an upload Strava already has

Plan: a record `uploading` with no upload id means "a POST may have landed". Before resending it, look up the ride's
`external_id` among the athlete's activities around the ride's start. Found → synced with that activity. Not found
within 10 min of the POST → wait (Strava may still be processing; was 2 min until review). After that → resend. No `activity:read_all` →
resend as today. A poll 404 goes through the same lookup.

- [x] `RideSyncRecord.uploadAttemptedAt`; `SyncStatus.uploading` doc
- [x] `StravaClient.activities(after:before:)`: model, API, wire, mock, test value
- [x] `SyncFailure.mayHaveLanded`; `upload` resets to `pending` when the POST can't have landed; `waiting()` keeps `uploading`
- [x] Poll 404 → `uploading` (lookup before the resend)
- [x] `findLanded` in `StravaUploadJob.run`, gated on `activity:read_all`; shared `settle`
- [x] TestStore tests: lost reply → synced; inside / after 2 min; never sent → no lookup; quit mid-POST; no read_all; 404
- [x] StravaClientTests: request + decode with fixture
- [x] TCA.md §4.15, PRD §8.12

Review: PR #676. Targeted suites (SyncQueueFeature, StravaClient) 61/61. Full CyclometerTests passed but for
`RideSummaryFeatureTests/finishStatsNeverStored`, starved under load (36 s; passes alone in 0.06 s; no shared code).
`external_id` form settled by `StravaLiveTests.externalIDShapes` (2026-11-29): Strava keeps `<uuid>.gpx`; the prefix
match finds both Cyclometer uploads. Fixtures and tests use that form.

---

## #669 Strava sign-in: check the granted permissions when connecting

Decision (Brian, 2026-11-29): a sign-in without `activity:write` is **not saved**. Optional scopes missing → saved, rider told.

- [x] `StravaPermission` moves to `Clients/Strava/` with `isRequired` (upload)
- [x] `StravaSession.connect`: callback scopes missing a required one → throw `StravaAuthError.requiredScopeMissing(granted:)` before the code exchange (no tokens, record untouched)
- [x] `StravaConnectOutcome`: `.connected(missing:)` + `.missingRequired(_:)`; `connectOutcome()` maps them
- [x] Shared `AlertState.stravaPermissionsMissing(_:isSaved:signInAgain:)`: Sign In Again / Not Now (Cancel)
- [x] S12.1 (`AccountsFeature`) and S10 (`RideSummaryFeature`) show it; Sign In Again starts sign-in again
- [x] Tests: session (missing upload → no exchange), S12.1 + S10 TestStore (all granted, missing upload, missing optional, retry)
- [x] PRD §8.12 + UX §S12.1 / §S10 updated
- [x] TCA.md §4 note on the outcome

Review: StravaSession, AccountsFeature, RideSummaryFeature suites 92/92 (10 new tests). Queue's `noUploadScope` guard
kept for accounts saved before #669. Brian ran it on device: all works. Full CyclometerTests 3064/3066: the two
failures, `RideDashboardSnapshotTests.testRideDashboardBanner` (6 s, first key-window snapshot) and
`RideSummaryFeatureTests/finishStatsNeverStored` (78 s under load), both pass alone; neither touches this change.

Review fix (Brian: fix 1, not 2/3): a Reconnect without uploads over a live account said "Strava Isn't Connected"
while that account still uploads. Now `StravaSignInResult` (`.connected`/`.notConnected`/`.unchanged`) words the
alert: "Strava Wasn't Updated", "Your account is still connected as before." Suites 93/93.

---

## #670 S10: only Finish Ride sends; a swipe-down closes without sending

Decision (Brian, 2026-11-30): S10 **can't be swiped away**. A swipe is a gesture, and a gesture shouldn't send the
ride or throw it away without a prompt, while prompting after a gesture is odd. The rider chooses Finish Ride or Delete.
Finish Ride still remembers the capsules, so "keep it, send it nowhere" turns them off for the next ride too: accepted.

- [x] `AppView`: S10 sheet `.interactiveDismissDisabled()`, grabber removed (it can't be dragged)
- [x] Reducer unchanged: `.rideSummary(.dismiss)` now comes only from Finish Ride; comments in `AppFeature`,
      `RideSummaryFeature` and `RideSummaryPresentationTests` say so
- [x] UX.md §S10 (sheet standards, Title/Notes, Delete, Sync To, HKWorkout), PRD §8.12 Uploading + 0.6.33, TCA.md §4.13
- [x] Issue comment: Done-when's TestStore swipe test is replaced by "S10 can't be swiped away" (a view modifier)
- [x] Brian runs it on device: swipe down on S10 does nothing; Finish Ride sends; Delete deletes

Review: Brian ran it on device: works. S10 suites (RideSummaryPresentation/Feature/Snapshot, AppFeature, RideDeletion)
106/106. Full CyclometerTests 3500/3502: `RideDashboardSnapshotTests.testRideDashboardPausedSensorMissing` (8 s) and
`RideSummaryFeatureTests/finishStatsNeverStored` (67 s under load) both pass alone; neither touches this change.

---

## #678: Acme Ride as a share target for Strava routes

Strava shares the bare URL `https://www.strava.com/routes/<id>` (checked on device). Handoff: App Group + prompt.
Short links unsupported; a pending route expires after 10 minutes.

- [x] `StravaRouteLink` parser + tests
- [x] `SharedRouteInbox` (App Group defaults) + `SharedRouteInboxClient`
- [x] `ShareRouteView` + previews + snapshots
- [x] `CyclometerShareExtension` target: `ShareViewController`, Info.plist, entitlements, project.xcproj
- [x] App entitlements gain the App Group
- [x] `StravaRoutesFeature.openSharedRoute` (shares rowTapped's open; private message without `read_all`) + tests
- [x] `AccountsFeature.reason` + S12.1 footer line + snapshot
- [x] `AppFeature`: take on `.active`, connected → S20, not connected → S12.1 → S20 + TestStore tests
- [x] UX.md, PRD.md, TCA.md
- [x] Build all targets; Brian runs on device
- [x] Tests, commit, PR (include Brian's `Info.plist` change: `ITSAppUsesNonExemptEncryption`, display-name move)

Review: Brian ran it on device: works. Full CyclometerTests 3541/3542: `RideSummaryFeatureTests/finishStatsNeverStored`
(#665) passes alone and doesn't touch this change. The share sheet's snapshots draw in the key window (the close
button is glass) on a sheet-sized canvas: on a full-screen one, under a status bar, the glass differed run to run.
Follow-up filed: #680 (open the app straight from the extension via the responder chain).
## #523 — App Intents foundation: entities, intent command bridge (M10.8)

Branch: `523-intents-foundation` from `feature/app-intents`; the PR targets `feature/app-intents`, not `main`.
M10.8 merges to `main` once, as a whole.

Reconciliation: the issue and PRD §8.11 agree. Nothing exists yet: no `import AppIntents` anywhere.
- `fetchRides` already returns finished rides only, newest first; `fetchRoutes` already excludes Strava routes (§8.12). No persistence changes.
- `PersistenceClient.liveValue` is a `static let` opened on first use, not in the scene's `.task`, so entity queries should work on a background launch as-is. The only launch work in `.task` is `storeStatus`, BLE pairings, HealthKit auth, crash recovery and backfills, and none of it is needed by a query.
- The store is built inside the `WindowGroup` closure today. It moves to `CyclometerApp`.
- Files the widget extension shares are listed in `project.xcproj` (`RideActivityAttributes.swift`). #528 adds the intent files there; #523 only adds the shared protocol file.

Plan:
- [x] `Intents/IntentCommandCenterProtocol.swift` (shared with the extension through `project.xcproj`; Foundation-only): `IntentCommand`, `IntentRideSnapshot` (status, distance, elapsed, average speed), and `protocol IntentCommandCenterProtocol: Sendable` with `@MainActor send(_:)` and `@MainActor rideSnapshot`
- [x] `Intents/IntentCommandCenter.swift`: a `@MainActor final class` holding `StoreOf<AppFeature>`, conforming to the protocol
- [x] `AppFeature.Action.intent(IntentCommand)` and its reducer case
- [x] `CyclometerApp`: `let store` built in `init`, the center registered with `AppDependencyManager.shared` in `init`, and `AppView(store: store)`
- [x] `Intents/RideEntity.swift`: display = title, date, distance, duration (rider's units); `RideEntityQuery` with by id (filtered from `fetchRides`), suggested = 10 most recent, string search on title, and `EntityPropertyQuery` on `startedAt`
- [x] `Intents/RouteEntity.swift`: display = name, distance, elevation gain; `RouteEntityQuery` with by id (`fetchRouteSummary`), suggested = all routes newest first, string search on name
- [x] Every `@Dependency` in Intents/ qualified (`Dependencies.Dependency` / `AppIntents.Dependency`)
- [x] Tests: entity queries against `PersistenceClient` mocks (by id, missing id, suggested order and limit, string search, date comparators); `IntentCommandCenter` sends `.intent` to a `TestStore`; snapshot from a seeded active and paused ride, and nil with no ride
- [ ] Device: force-quit the app, run Shortcuts' "Find Rides" (generated from the `EntityPropertyQuery`) with a date filter, then "Find Routes", and get results with no scene ever created

Decided (Brian, option 1): `IntentCommand` starts with one case, `pauseRide`, mapped to the dashboard's existing pause, with no intent or dialog yet (#524 adds those). Each later issue adds its own case, and the exhaustive switch makes the reducer handle it.

Progress: built (app and extension; the extension compiles the shared protocol file). The built app's `Metadata.appintents`
lists `RideEntity`/`RideEntityQuery`/`RouteEntity`/`RouteEntityQuery` and `startDate`. 18/18 new tests pass
(RideEntityQuery, RouteEntityQuery, IntentCommandCenter). `EntityQuerySort` has no public init, so the date-query tests drive
an `oldestFirst:` overload, and the one-line `sortedBy` mapping onto it is covered by the device check only.
By id for routes filters `fetchRoutes` (one fetch, can't return a Strava route) rather than calling `fetchRouteSummary` per id.
`RouteEntityQuery` is also `EnumerableEntityQuery`: without a property or enumerable query Shortcuts generates no
"Find Routes". 19/19 tests pass with its `allEntities()` test.
- [x] Device: Brian verified Find Rides (date filters, sort order) and Find Routes after a force-quit, and launch is unchanged

Review: Brian verified on device. Full CyclometerTests 3520/3521: `RideSummaryFeatureTests/finishStatsNeverStored` failed at
75 s under load and passes alone (0.08 s), as in the #670 run; it doesn't touch this change. PR into `feature/app-intents`.

Review (#685): untitled rides read "Ride"; fixture date fixed; TCA.md §8 lists the shared file. Brian chose whole-day date bounds
(option 4): before = before that day starts, after = after it ends, between = both days included, either order.
RideEntityQueryTests 11/11 (adds `boundsAreDays`, which fails on the instant bounds). Device: a ride on the end day of "between".

---

## #524 — Ride control intents: pause, resume, toggle, end (M10.8)

Branch: `524-ride-control-intents` from `feature/app-intents` (after #685); the PR targets `feature/app-intents`.

Plan (approved by Brian):
- [x] `ActiveRideFeature.Action.finishConfirmed`: the confirmed finish, moved out of `.finishAlert(.presented(.confirmFinish))`, which now sends it. A moving ride is marked paused inline first (pause bookkeeping only: no `.trackRecorder` send, no checkpoint write, since either could land after the ride is gone)
- [x] `LiveActivityFeature` ends the activity on `finishConfirmed`
- [x] `AppFeature` keys S10 on `.activeRide(.finishConfirmed)`. Dashboard presented → `pendingRideSummary` (#365); minimized → `rideSummary` directly
- [x] `IntentCommand`: add `resumeRide`, `toggleRidePause`, `endRide`. No ride → nothing
- [x] Intents: Pause / Resume / Toggle (toggle is `LiveActivityIntent`) / End (`[.background, .foreground(.dynamic)]`: `requestConfirmation`, then `continueInForeground`, then send). Dialogs and errors per PRD §8.11, decided and sent in one main-actor step; logic in helpers tested with a fake command center
- [x] `AppShortcutsProvider` with the pause, resume and end phrases
- [x] Tests: update the 29 `confirmFinish` uses; `TestStore` for each command with and without a ride; End from a moving, paused and minimized ride; the alert's Finish unchanged
- [ ] Device (Brian): pause while locked; Siri recognises "Acme Ride" in each phrase; declining End keeps the ride

Progress: the ride's `.onChange(of: \.isCalibrationSuspended)` also sent an action after the finish (moving → ended
flips the suspension). It now skips `.ended`, since the ride is dropped on that same action. Found by
`RideControlCommandTests/endWhileMinimized`. 9 existing tests now receive `finishConfirmed` after the alert's confirm.
New: `RideControlTests` (decisions + dialogs, fake command center), `RideControlCommandTests` (each command, no ride,
End from a moving, paused and minimized ride), `FinishFromMovingRideTests`. Intents and phrases are in `Metadata.appintents`.
`CyclometerShortcuts` is in its own file so #528 can share `RideControlIntents.swift` without it.
Brian: works but "quirky" (unspecified); asked to drop "Acme Ride". Phrases must name the app, so each control also gets
a short form: "Pause Acme Ride", "Resume Acme Ride", "End Acme Ride" (PRD §8.11 updated). All six are in `Metadata.appintents`.

Regression (Brian, on device): after a Finish, the Rides list ignored the top safe area again (#365). Cause: the alert's
confirm sent `finishConfirmed` as a second action. `DashboardFinishTransition` keeps the slide only while it sees the
alert or `.ended`; between the two actions it saw neither and put the zoom back, and the ride was ended and removed
in one action, so the view never saw `.ended`. End from Siri hit the same thing.
Brian's direction for End: open the ride on the dashboard's Finish / Cancel alert and leave the rider there.
- `finishConfirmed` removed; the alert's Finish is one action again (all its original tests unchanged). End sends
  `ActiveRideFeature.endRequested`: pause if moving + the Finish alert (shared `presentFinishAlert`), dashboard presented.
- `EndRideIntent`: no `requestConfirmation` (the alert is the confirmation); still checks for a ride before opening the app.
- Kept from the review: Resume closes a Finish alert left up (now also End's), foreground check before anything.
- PRD §8.11 scope row, intent row and AC updated. Finish and intent suites 380/380.
- [x] Device (Brian): verified — dashboard Finish slides away with the Rides list below the status bar; End from the dashboard and the accessory opens the Finish alert; Cancel/Finish; Resume from the alert

Review: Brian verified on device. Full CyclometerTests 3540/3542: `RideDashboardSnapshotTests.testRideDashboardBanner` (#666) and
`finishStatsNeverStored` (#665) pass alone. Auto-resume behind the Finish alert filed as #686 (pre-existing). PR into `feature/app-intents`.

---

## #525 — Start Ride intent (M10.8)

Branch: `525-start-ride-intent` from `feature/app-intents` (after #687); the PR targets `feature/app-intents`.

Plan (approved by Brian):
- [x] `IntentCommand.startRide(routeID: UUID?)`
- [x] `StartRideIntent(route: RouteEntity?)`, foreground; phrases "Start a ride in / on \(\.$route) in Acme Ride"
- [x] `updateAppShortcutParameters()` at launch and after route import / delete / store reset (live `PersistenceClient`)
- [x] AppFeature: resolve the id (`fetchRouteSummary`), then one decision: ride → dashboard; sheet writing → nothing;
      sheet up → `routeRequested(route)` (nil clears to None, Brian's call); else `presentStartSheet(route:)`
- [x] `presentStartSheet` refuses while S10 (or a pending S10) or onboarding is up
- [x] StartSheetFeature `routeRequested`: pops S05.2, same selection as the picker (shared `selectRoute`)
- [x] Tests: StartRideTests (TestStore), StartSheetFeatureTests, #683 name test
- [x] PRD §8.11 row
- [ ] Note on #528 (RouteEntity is app-only), with the PR
- [x] Device (Brian): verified 1–5 (no route, named route, mid-ride, sheet open, deleted route)

Progress: built clean; `StartRideIntent` and all three phrase forms are in `Metadata.appintents`. New `StartRideTests`
(14 cases: free ride, preselected, unknown id, unreadable route, ride active/paused × dashboard/accessory, sheet writing,
sheet up takes the route and closes S05.2, sheet up cleared by nil / unknown id, S10 / pending S10 / onboarding) and
`StartSheetFeatureTests` `routeRequested` + same-route. Targeted suites 88/88. `RouteEntity` reads `PersistenceClient`,
so #528's extension build needs a route-less control intent or a split entity: flagged there.
Full CyclometerTests 3557/3558: `RideSummaryFeatureTests/finishStatsNeverStored` (#665) timed out at 61 s under load and
passes alone (0.06 s), as in #524's run; it doesn't touch this change.

Review (/code-review --fix): fixed — `presentStartSheet` also refuses over the store-reset alert; the intent opens no
sheet before onboarding is finished (the preference, since the scene's `.task` can lose the race on a cold launch);
`routeLibraryChanged` deferred so a reset that throws part-way still refreshes Siri; `pause`'s doc comment back on
`pause`. Tests: `blockedByWhatIsUp` + storeReset, `onboardingNotCompleted`. Full CyclometerTests 3560/3561:
`finishStatsNeverStored` (#665) again timed out under load and passes alone. Left open (outside this diff, offered to
Brian): End Ride's alert can't show over a dashboard widget detail sheet (view-local `@State`); Start/End can't
present over a sheet inside a tab. Auto-resume behind End's alert is #686.

---

## #528 — Control Center, Lock Screen and Action Button controls

Branch: `528-ride-controls` from `feature/app-intents` (after #688); the PR targets `feature/app-intents`.

Plan (approved by Brian):
- [x] `OpenStartSheetIntent`: route-less, foreground, not discoverable, sends `.startRide(routeID: nil)` (`RouteEntity` is app-only)
- [x] Extension inclusions: `Intents/RideControlIntents.swift`, `Intents/OpenStartSheetIntent.swift`
- [x] `CyclometerWidgets/RideControls.swift`: `StartRideControl`, `PauseResumeRideControl` (kinds never change once shipped)
- [x] `CyclometerWidgetsBundle`: both controls; doc comment
- [x] TCA.md §8 extension paragraph; PRD §8.11 Controls + changelog 0.6.35
- [x] Build; no "Cyclometer" in control text
- [x] Full CyclometerTests
- [x] Device (Brian, verified after the process pinning and `openStartSheet`): gallery + Lock Screen; Action Button locked pause/resume (also app killed); no ride; Start control; app's process

Progress: built clean. Both bundles' `Metadata.appintents` carry the five shared intents; the app's alone has
`StartRideIntent`. `OpenStartSheetIntent` is `isDiscoverable: false`, `openAppWhenRun: true`. Both kind strings are in
the extension binary, and its only "Cyclometer" strings are module and file names. PRD row is 0.6.36 (0.6.35 was taken).

Start Ride control's symbol is `cyclometer.rider` (Brian asked for the app's icon; a control draws one monochrome
symbol, so the app's own symbol, as on the Rides tab and the Live Activity). Apple's docs confirm both intents perform in
the app's process (`openAppWhenRun` / `LiveActivityIntent`). Full CyclometerTests 3560/3561:
`RideSummaryFeatureTests/finishStatsNeverStored` (#665) failed under load, as in #524's and #525's runs, and passes
alone (0.08 s). Home Screen quick action for Start Ride: a new M10.8 issue (Brian's choice), drafted.

Review (/code-review --fix): fixed — all five intents the extension compiles pin `allowedExecutionTargets` to `.main`
(left to choose, the system could run one in the extension, where `commandCenter` traps); #683 test covers
`OpenStartSheetIntent`; PRD §8.11 Architecture bullet and TCA.md §8 (`project.xcproj`, Typography) corrected.
RideControlTests + StartRideTests pass. Left for Brian: the control clears a route already on an open sheet (follows
#525's nil → None); Start Ride dead after presenting over a tab's sheet (pre-existing, #525); "Pause / Resume" read
as "slash" by VoiceOver.
Brian's calls on the review's leftovers: (1) fixed — the control sends its own `IntentCommand.openStartSheet`: as
`startRide(nil)`, except a sheet already up keeps its route (4 new `StartRideTests`); (3) fixed — the control is "Pause or
Resume Ride" (kind unchanged); (2) filed as #691 (bug). Home Screen quick action filed as #692, sending `openStartSheet`.
Intent suites on a fresh `-derivedDataPath` (the shared one ran a stale test bundle with Xcode open).
Full CyclometerTests (fresh derived data) 3562/3564: `finishStatsNeverStored` (#665) and
`RideDashboardSnapshotTests.testRideDashboardPausedSensorMissing` failed under load; both pass alone, twice. Neither
touches this change.
Device: verified by Brian on 2026-12-03, after the process pinning and `openStartSheet`. All acceptance criteria met.

---

## #526 — Ride query intents: current ride, last ride, period totals (2026-12-03)

Plan (approved): `RideQueryIntents.swift` (pure `RideQueryDialog`, `RidePeriod` AppEnum, `RideTotals`, three intents),
three App Shortcuts, PRD §8.11 example fixed (speed in full) + changelog 0.6.37, `RideQueryTests`.

- [x] `RideQueryIntents.swift`: dialogs, `RidePeriod`, `RideTotals`, `RideQueryError`, three intents
- [x] `CyclometerShortcuts`: three phrases
- [x] PRD §8.11 example + changelog 0.6.37
- [x] `RideQueryTests`: dialogs (metric/imperial, rounding, no abbreviations, no "Cyclometer"), day phrases, period boundaries (Sunday/Monday week start), totals, no ride / no rides
- [x] Build
- [x] Device (Brian)
- [x] Tests when asked; full CyclometerTests (shared `CyclometerShortcuts`)

Progress: app builds clean; `Metadata.appintents` lists the three intents, `RidePeriod`, and the three phrases with
`${applicationName}`. Test target compiles (fresh `-derivedDataPath`: the shared one ran a stale module with Xcode
open). Tests not run yet: device first. `RideQuery.currentRide` is split out so the no-ride path is tested against
`RecordingCommandCenter`.

Device round 1 (Brian): without "in Acme Ride" Siri searched Files and returned ride GPX files (no app phrase can
match without the app name). With it: current stats and this-period totals correct. "What was my last ride in Acme
Ride" still returns the GPX, but the Shortcuts tile "Get Last Ride" answers correctly, so it's Siri's routing, not
the intent. Changes: `RidePeriod` gains last week / month / year (phrase "How far have I ridden \(period)",
empty past period "You didn't ride last month."); last ride gains "Tell me about…" / "How was my last ride…".
PRD §8.11 + changelog, issue #526 scope updated. App and tests compile (fresh derived data); metadata carries the
six periods and three last-ride phrases.
- [x] Device round 2: Brian signed off without it ("mostly to fill a checkbox for Apple"); the new last-ride phrases are untested by voice

Tests: RideQueryTests + RideControlTests + RideEntityQueryTests 32/32. Full CyclometerTests (fresh derived data):
3137 passed, 9 skipped, 1 failed: `RideSummaryFeatureTests/finishStatsNeverStored` (#665), the known flake under load
from #524/#525/#528; passes alone (0.06 s).

---

## #527 — GPX through Shortcuts: export a ride, import a route (2026-12-03)

Plan (approved): shared `GPXRouteImporter.route(from:fileName:)` for Files + Shortcuts; `GPXIntents.swift`
(`RideExport`, `RouteImport`, `ExportRideIntent`, `ImportRouteIntent`); `IntentCommand.routeLibraryChanged` →
reload an already-loaded Routes list; export phrase; `GPXIntentTests`.

- [x] `GPXRouteImporter.route(from:fileName:)`; drop the inline name fallback in `RoutesFeature.fileSelected`
- [x] GPX `UTType` list out of `RoutesView`
- [x] `GPXIntents.swift`: export + import intents, errors
- [x] `IntentCommand.routeLibraryChanged` → `AppFeature`
- [x] `CyclometerShortcuts`: export phrase
- [x] Tests: `GPXIntentTests`, importer data path, `AppFeature` reload
- [x] Build
- [x] Device (Brian): "works well enough"
- [x] Tests when asked; full CyclometerTests (shared import path)

Progress: app builds clean. `Metadata.appintents` lists `ExportRideIntent`, `ImportRouteIntent` and the phrase "Export my
last ride from ${applicationName}". The test target compiles (fresh `-derivedDataPath`). No tests run yet: device
first. The content types move from `RoutesView` to `GPXRouteImporter.contentTypes`. PRD §8.11 is unchanged: its
table already says "answers with a dialog", and `routeLibraryChanged` is internal.

Tests: the first targeted run failed on `dataPathNaming`. With an empty file name, `URL(filePath: "")` resolved to the
working directory and the route took a folder's name. Fixed with string path operations. Targeted suites (GPX intents,
importer, Routes, GPX types, Start Ride, ride controls) 99/99. Full CyclometerTests: 3592 passed, 9 skipped, 1 failed:
`RideSummaryFeatureTests/finishStatsNeverStored` (#665), the known flake under load; it passes alone (0.09 s).

Review (/code-review --fix): fixed — a route imported through Shortcuts into a loaded Routes list now gets its map
thumbnail (`.intent(.routeLibraryChanged)` runs `RouteMapThumbnail.backfill()` with the reload, as Routes' own import
does; a re-read renders none); `ImportRouteIntent` refuses a file too large to import from its URL's size before
`IntentFile.data` reads it into memory (`RouteImport.importRoute` takes the bytes as an autoclosure). Tests:
`routeLibraryChanged` asserts the thumbnail, `importRefusesOversizedUnread`, `declaredSize`. GPXIntentTests +
GPXRouteImporterTests 28/28 (fresh derived data). Left for Brian: `ImportRouteIntent`'s `supportedContentTypes`
doesn't reach `Metadata.appintents` (the extractor can't evaluate `GPXRouteImporter.contentTypes`, so the file
parameter's `typeSpecificMetadata` is empty and Shortcuts filters nothing); naming literal types needs a device check
that `public.gpx` files still pass. S05.2's picker, if open, doesn't show a Shortcuts-imported route until reopened.

Review fixes, full CyclometerTests: 3592 passed, 9 skipped. The run lost its host several times ("Simulator device
failed to launch"): `RideDashboardSnapshotTests` Riding and PausedSensorMissing failed, as did #665's flake. Rerun on
a fresh "Cyclometer Tests" sim, those plus GPX intents, importer and Routes: 73/73.

---

## #529 — Spotlight for rides and routes (2026-12-04)

Plan (approved): `EntitySearchIndex` actor (named `CSSearchableIndex`, serial, reads the store per operation) driven from
`PersistenceClient`'s live layer (finalize ×2, rename, delete, route import/delete, reset rebuild); launch +
`IndexedEntityQuery` rebuild; `RideEntity` / `RouteEntity`: `IndexedEntity`; `OpenRideIntent` / `OpenRouteIntent` →
`IntentCommand.openRide` / `openRoute` → push S15 / S20 (dashboard minimizes; S10, Start Sheet, tab sheets stay; nothing
before onboarding).

- [x] `RidePersistenceActor.fetchRideSummary(id:)`; `PersistenceClient.fetchRideSummary`, `rebuildSearchIndex`
- [x] `EntitySearchIndex` + `SearchIndexSink`
- [x] Live-layer hooks; reset rebuild; launch rebuild in `CyclometerApp.init`
- [x] `IndexedEntity` / `IndexedEntityQuery` conformances
- [x] `OpenRideIntent` / `OpenRouteIntent`; `IntentCommand.openRide` / `openRoute`
- [x] `AppFeature` open handling
- [x] Tests: `SpotlightIndexingTests`, `AppOpenEntityTests`
- [x] PRD §8.11 + changelog 0.6.38
- [x] Build
- [x] Device (Brian): verified 2026-12-04
- [x] Tests when asked; full CyclometerTests

Progress: the app and test target build clean on a fresh `-derivedDataPath`, with no new warnings. `Metadata.appintents`
lists `OpenRideIntent` / `OpenRouteIntent` with the OpenEntity system protocol. The reset test lives in
`StoreLoadRecoveryTests` (its helpers are private there). The tests haven't run yet: device first.

Tests: the first targeted run failed 6 of 9 `AppOpenEntityTests`. The pushes were right, but the expected screen states
were built outside the store's storage, so their `@Shared` preferences compared unequal. The tests now compare screens by
ride and route id: 9/9. SpotlightIndexingTests 6/6; StoreLoadRecoveryTests 14/14 (with the reset rebuild); entity
query, Start Ride, ride control and GPX intent suites all green. `serialized()` fails with the chain's
`await previous?.value` removed (checked, then restored).
Full CyclometerTests (fresh derived data): 3610 passed, 9 skipped, 1 failed: `RideSummaryFeatureTests/finishStatsNeverStored`
(#665), the known flake under load; it passes alone (0.07 s).

### #529 review (`/code-review --fix`, 2026-12-04)
- [x] Rebuild reads before clearing; per-id route reader drops Strava routes; doc comments split (`2a216d1`)
- [x] Store writes queue their Spotlight update instead of awaiting the chain; `waitForSearchIndex` for reindex hooks and tests; test `callsDoNotWait` (`804e41e`)
- Filed low priority: #696 (Spotlight tap over the Finish alert), #697 (cold-launch minimize dropped). End Ride over a tab sheet added to #691.
- Full suite: all pass apart from flake #665, and 14 snapshots that failed on one simulator clone and pass when rerun alone

---

## #692 Home Screen quick action: Start Ride (2026-12-04)

Plan: static `UIApplicationShortcutItems` entry → first `AppDelegate` + `SceneDelegate` → `QuickAction.perform` sends
`IntentCommand.openStartSheet` through the command center. No reducer change: `startRideFromIntent` already decides.

- [x] Info.plist: `xyz.acmeapps.ride.start-ride`, "Start Ride", icon file `cyclometer.rider`
- [x] `App/QuickAction.swift`: type → command, `perform(_:with:)`
- [x] `App/AppDelegate.swift`: scene configuration + `SceneDelegate` (cold launch and running)
- [x] `CyclometerApp`: `@UIApplicationDelegateAdaptor`
- [x] `QuickActionTests`: start-ride sends `openStartSheet`; unknown sends nothing; Info.plist entry (no "Cyclometer")
- [x] PRD §8.11 scope row + Architecture bullet + changelog 0.6.39; TCA.md §8 App/ line
- [x] Build (app + build-for-testing clean); hand over for device run (AC1–5 + GPX open, Strava OAuth, Spotlight tap)
- Note: `performActionFor` uses the completion-handler form; the `async` one warns (non-Sendable item crosses isolation).

### Review
- Device: verified by Brian (AC1–5, plus GPX open, Strava OAuth, Spotlight tap with the scene delegate installed).
- Full `CyclometerTests`: 3610 passed, 3 failed: #665 (known), `RideDashboardSnapshotTests.testRideDashboardBanner` and
  `LocationOneShotTests/concurrentRequestsAllResolve`. Both of the last two pass when rerun alone (load).

---

## #691 Start Ride / End Ride from an intent over a tab's sheet (2026-12-04)

Finding: every presentation inside the three tabs is reducer state, so AppFeature can close them itself. Inventory:
- Rides and Routes stacks (`RideRoutePath`): S15 `destination` (map, passes, Edit + its discard dialog), S15
  `segments.isSheetPresented`, S20 `mapSheet`, S20 `alert`
- Routes root: `isImporterPresented`, `isFilterSheetPresented`, `alert`; Strava: `isFilterSheetPresented`, `alert`
- Settings: `deviceManagement.roleDialog`, `.collisionAlert`; stack `AccountsFeature.alert`
- Not reducer state: S15's `ShareLink` (system share sheet) — can't be closed; noted, not fixed

Plan (closes the tab's presentations first, in the same action that opens the sheet or the cover):
- [x] `closePresentations()` on RidesFeature / RoutesFeature / SettingsFeature state (+ RideDetail, RouteDetail,
      the `RideRoutePath` stack); `AppFeature.State.closeTabPresentations()` calls the three
- [x] Called in `presentStartSheet` (after its guards) and wherever an intent sets `isDashboardPresented = true`
      (`startRideFromIntent` with a ride, `.endRide`): `openDashboardFromOutside`
- [x] Edit sheet with unsaved changes: refused, nothing held (Brian: 1.b). Same for an open sensor prompt (role
      dialog, collision alert): only its own `.dismiss` releases a half-paired sensor, so the parent can't close it
- [x] TestStore tests (`TabPresentationIntentTests`, compiled, not yet run): map sheet open → control / quick action / Siri → sheet shows, map sheet nil, one scan; then
      dismiss → toolbar Start Ride works; End Ride over S15 Edit → cover up, Edit nil
- [ ] Sim drive: S20 map sheet → Start Ride quick action → Start Sheet appears (dismiss + present in one update)
- [x] Dashboard's own sheets (Brian: ignore the action): End Ride does nothing while Add Widget, Sensors or a widget's
      detail sheet is up. `WidgetDetail` reports its `@State` sheet through `\.widgetDetailPresentation` (a store-holding
      struct, not a closure: Apple's environment guidance) → `ActiveRideFeature.isWidgetDetailPresented`
- [x] Build + build-for-testing clean; hand over for device repro (fix first, per Brian)
- [x] Device check (Brian): steps 1–5 pass. Siri step needs the phrase with "Acme Ride" (lessons.md)
- [x] PRD §8.11 End Ride / Start Ride rows + changelog 0.6.40

### Review
- `TabPresentationIntentTests`: 56/56; with StartRide, RideControlCommand, StartSheetPresentation, AppOpenEntity and
  QuickAction suites: 110 passed.
- Full `CyclometerTests`: 3668 passed, 9 skipped, 2 failed: #665 (`finishStatsNeverStored`) and
  `LocationOneShotTests/concurrentRequestsAllResolve`, both known under load; both pass rerun alone.
- Gap left: S15's `ShareLink` (system share sheet) can't be closed from the reducer.

---

## #697 Cold launch mid-ride from Spotlight or Start Ride leaves the wrong screen up (2026-12-07)

Finding: the only commands that present anything are `startRide`, `openStartSheet`, `openRide`, `openRoute`. The ride
controls (`pause`/`resume`/`toggle`/`endRide`) already refuse before the resume check (`RideControl` throws `noRide`
while `store.activeRide` is nil), and `routeLibraryChanged` needs no ride. Both races come from a presenting command
being decided before the launch knows about the recovered ride.

Plan:
- [x] `AppFeature.State.heldLaunchIntent` + a pending/done flag for the launch resume check. A presenting command that
      arrives while pending is held (latest wins: the launch came from one command), and sent once the check is done
- [x] Launch effect: `fetchResumableRide` first, no longer behind `requestAuthorization` (AC3). Then
      `.launchResumeCheckFinished(resumed:)` decides the rest in the reducer:
      - replays the held command against the recovered ride → Start Ride / control / quick action opens the
        dashboard, never the sheet (AC2)
      - asks HealthKit only when nothing is about to present (no resumed ride, no held command), then backfills;
        otherwise backfills without asking (the prompt waits for the next launch, as #250 intends anyway)
- [x] Resumed ride + held `openRide`/`openRoute`: present the ride minimized (`isDashboardPresented = false`) so the
      cover never goes up only to be dismissed mid-animation (AC1). The pushed screen shows; ride in the accessory
- [x] Tests (AppFeature launch suite): held Spotlight open → ride resumed minimized, S15 pushed; held quick action /
      control / Siri start → dashboard up, `startSheet` nil, no scan taken; HealthKit request that never returns →
      resume still lands; no held command + no ride → HealthKit asked, then backfill; existing test helpers start
      with the check done
- [x] Build, run the affected suites; hand over for the device repro (fix first)
- [x] Device check (Brian): 1, 3, 4 pass. 2 (quick action, cold) crashed: `SceneDelegate`'s `@AppDependency` read trapped
      in AppIntents (crash logs). Fixed: `CyclometerApp.init` hands the command center over (`SceneDelegate.commandCenter`)
      → re-run 2 and 2b (no ride): verified
- [x] PRD §8.11 Cold launch bullet + changelog 0.6.42

### Review
- New `AppLaunchIntentTests` (9 tests, 13 cases); `AppOnboardingTests`' HealthKit-order test now expects fetch → request;
  exhaustive launch tests receive `resumableRideCheckFinished`; intent suites' stores start past the check.
- Full `CyclometerTests`: 3693 passed, 2 failed: #665 (`finishStatsNeverStored`) and
  `LocationOneShotTests/concurrentRequestsAllResolve`, both known under load; both pass rerun alone.
- Gap left: a Spotlight ride deleted since indexing still resumes the ride minimized (the app opens on Rides).

---

## #703 ultrareview fixes 1–4 (branch `feature/search-index-launch-cost` → `feature/app-intents`)

- [x] 1. Launch Spotlight rebuild only when stale: `EntitySearchIndex` stamp (build, units, locale), cleared on enqueue, written when the queue is idle with no failures; `refreshSearchIndex` at launch.
- [x] 2. Orphaned-export sweep off the main actor (`@concurrent` helper).
- [x] 3. Units change in S12 calls `refreshSearchIndex`.
- [x] 4. `RideEntityQuery.entities(for:)` fetches each id with `fetchRideSummary`.

### Review
- Affected suites (Spotlight, Ride/Route entity queries, Settings, store recovery, launch intents): 93 passed.
- Full `CyclometerTests`: 3699 passed, 9 skipped, 1 failed: #665 `finishStatsNeverStored` (known under load); passes rerun alone.
- Skipped review items 5–7 (End Ride silent refusal, stand-in store Spotlight wipe, HealthKit re-ask) by decision.

---

## #700 Auto-end over a widget's detail sheet (branch `fix/700-auto-end-over-detail-sheet`)

- [x] 1. `.autoEndTriggered` returns `.none` while `isWidgetDetailPresented` (option 2: hold, fire on the next tick after the sheet closes).
- [x] 2. `TestStore` test `autoEndWaitsForWidgetDetailSheet`: held with the sheet up; closing it lets the next tick auto-end and raise the Finish alert.
- [x] 3. Brian ran the change; tests run.

### Review
- Not reproduced on device (decision): with the hold, auto-end never raises the alert while a sheet is up.
- Auto-end only fires with auto-pause off (auto-pause's 10 s freezes the counter first), so the bug needed auto-pause off.
- Accepted cost: a rider with auto-pause off who leaves a detail sheet open isn't auto-ended until it closes.
- Unchanged: End Ride's intent is still ignored over a detail sheet (#691).
- Full `CyclometerTests`: 3745 test cases passed (3220 tests by the xcresult's count, which counts a parameterized test once), 9 skipped, 1 failed: the new test, which built its state outside `makeStore`'s quarantined preferences (auto-pause on); fixed, `ActiveRideFeatureStateMachineTests` passes.
- Review (`/code-review --fix`): auto-end now fires only on a second that counted as stopped. A held count stays at or past 300, and a second GPS kept off it (frozen wheel, #623) would otherwise auto-end a rider pulling away just after closing the sheet. Test: `FrozenWheelAutoPauseTests.heldAutoEndWaitsOutTheVeto`.
- After the review fix: full `CyclometerTests` 3748 test cases passed, 10 expected failures, 9 skipped, 0 failed. Filed #711 (auto-end with the dashboard minimized, pre-existing).

---

## #711 Auto-end with the dashboard minimized (branch `fix/711-auto-end-minimized-dashboard`)

- [x] 1. `AppFeature`: when `activeRide.finishAlert` is raised with the dashboard down, `openDashboardFromOutside` (`.onChange`, so any way of raising it is covered).
- [x] 2. `AppFeature` keeps `ActiveRideFeature.State.isFinishAlertBlocked` in step (minimized, and a tab's unfinished work keeps the dashboard down) from a last `Reduce`; `.autoEndTriggered` holds while it's set, as for a detail sheet (#700).
- [x] 3. `TestStore` tests (in `TabPresentationIntentTests`): minimized auto-end opens the dashboard with the alert, closing a tab's sheet; over unfinished work auto-end is held; once that work closes, the next tick auto-ends and opens it.
- [x] 4. Brian ran it on device (auto-pause off, minimize, stop > 5 min: dashboard comes up on the alert).

### Review
- First full run: `autoEndWaitsOnUnfinishedWork` failed for all three cases: the blocked flag never cleared. `.onChange` wraps only the `Reduce`/`.ifLet` chain, not the tabs' `Scope`s before it, so a tab's sheet closing was already applied when the chain ran and no change was seen. The flag is now kept in step by a `Reduce` at the end of the body; the alert's `.onChange` stays (the ride is inside the chain), moved inside `isDashboardVisible`'s.
- `TabPresentationIntentTests`: 77 passed. Full `CyclometerTests`: 3764 test cases passed, 10 expected failures, 9 skipped, 0 failed.
- The unfinished-work hold wasn't tried on device (only the minimized path was).
- Review (`/code-review --fix`): `openDashboardFromOutside`'s doc names the Finish alert as a caller. Two findings declined by decision:
  - The hold (here and #700's detail sheet) keeps the ride active while blocked, so a sheet left up overnight records the night. Kept: hold, not auto-pause.
  - Share GPX (`ShareLink`) and the Strava sign-in aren't reducer state, so `openDashboardFromOutside` can't close them and auto-end over one leaves the alert off screen (End Ride's intent has had this since #691). Skipped: minimized + one left up 5+ min + auto-pause off.

---

## #706 — Local routes ordered by nearest start (S19 + S05.2)

Plan: `Route` stores its start (two optional columns + `backfillRouteStarts`); `RouteOrder.nearestStartFirst`
orders S19's and S05.2's Local lists by straight-line distance from the rider; newest first without a fix.
No sort control; Strava tabs unchanged.

- [x] `Route` start columns, `RouteSummary.start`, `backfillRouteStarts` (actor + client + mock)
- [x] `RouteOrder` (pure) + tests
- [x] S19 `RoutesFeature`: order on read, fix and import; start backfill in `.task`
- [x] S05.2 `RoutePickerFeature`: rider fix, backfill, order
- [x] Feature + persistence tests
- [x] UX.md §S19 / §S05.2, DataModel.md
- [x] Affected suites, then full `CyclometerTests`
- [ ] Hand over for device run

### Review
- Route suites plus the S05.2 and Start sheet suites: green after one fix in the new test (a non-exhaustive `TestStore` needs `skipReceivedActions()` after `finish()` before you read `state`).
- Full `CyclometerTests`: 3262 tests (3787 test cases including parameterized arguments): 3243 passed, 10 expected failures, 9 skipped, 0 failed. No snapshot references moved.
- Not run on device yet: the migration over a real store, the backfill, and the order with a live fix.
- Review (`/code-review --fix`): fixed four findings, each with a test.
  - `RouteOrder` with no fix sorts newest first instead of passing the input through. S19 hands back a list already ordered by distance when a later visit's fix times out.
  - `RouteOrder` measures across ±180° the short way round.
  - `backfillRouteStarts` gives a polyline that no longer decodes its box's centre, so the route stops matching the predicate. Before, it was decoded again on every S19 and S05.2 visit.
  - S05.2's re-read after the backfill sends only a success. A failed re-read had put the failed screen over a loaded list.
  - Skipped, needs a decision:
    - On the first visit after the update, S19's first read can queue on the route actor behind the backfill, which decodes every route's polyline.
    - A late fix reorders S05.2 under the rider's finger, and one tap there commits the route. The reorder is in the spec and tested.
    - An imported route now takes its place by distance, so a far-away import can land below the fold. That breaks the reason `AppFeature.urlOpened` pops S20 (so the inserted row shows). A rider who sees no change may import again, and imports aren't de-duplicated.

### #706 follow-up: New badge (review finding: a far-away import lands out of sight)

Brian chose (2026-12-11): routes imported in the last 30 minutes go first, newest first, with a "New" capsule in the
thumbnail's top-right corner; then by distance. On S19 and S05.2, in PR #720.

- [x] `RouteOrder.ordered` / `isNew` / `newDuration`; `newRouteIDs` in both features' state (from `date`)
- [x] `RouteRow` `NewBadge` (`cyPrimary` / `cyTextOnPrimary`, caption 2 semibold, capped at xLarge Dynamic Type)
- [x] Tests: RouteOrder, S19 import → first then by distance after 30 min, picker, `testNewRouteBadges` snapshot (to record)
- [x] UX.md §S19 / §S05.2
- [x] Brian runs it on device (verified)
- [x] Record the snapshot; full `CyclometerTests` (`date` is now read by both reducers: other suites may need it pinned)

Review: full `CyclometerTests` had 3271 tests, 3247 passed and 5 failed. Four of the failures were suites that load routes without a fixed `date`
(AppStoreRecovery ×2, RoutesImportIntegration, GPXIntent), now pinned. The fifth was `LocationOneShotTests` timing
out under load (tests took ~150 s each in that run). All four suites pass when rerun.

### #706 follow-up: S05.2 never reorders rows on screen (review finding, Brian chose option 1)

- [x] `LocationClient.currentCoordinateWithin(Duration)` (live: `currentCoordinate(timeout:)`; default nil)
- [x] Picker `.task`: one effect: read ∥ fix (≤ `fixWait`, 1 s) → fix → routes. A later fix is stored, never re-sorts. No start backfill in the picker.
- [x] Picker tests rewritten (fix first, 1 s wait, late fix, denied, no backfill); UX.md §S05.2
- [ ] Brian runs it on device (he asked for tests first)
- [x] Full `CyclometerTests`: 3272 tests, 3253 passed, 10 expected failures, 9 skipped, 0 failed; commit + push to #720

---

## Audits 2026-12-11: Strava security + architecture (read-only, nothing changed)

Performance audit deferred to Brian's instrumented indoor ride (Instruments on device).

### Strava security
Kept outside the repo (it is public). Filed: #730.

### Architecture
1. [ ] **High** (#723, fixing): four internal state files in rider-visible `Documents/` (`UIFileSharingEnabled`): `pending-ride-end.json`, `app-preferences.json`, `rider-profile.json`, `strava-uploads-held-until.json`. Deleting one wipes settings or the ride-end marker (#188). Fix: move to Application Support with a one-time migration.
2. [ ] **Medium** (#725): the ride-end save runs in `ActiveRideFeature`, which `AppFeature` nils on the same `confirmFinish`; it survives only by TCA's cancellation ordering; four pollers wait on it, and `awaitFinalized` refetches every ride each second for up to 60 s. Fix: single-row `fetchRideSummary` now; later an AppFeature-owned finalize effect that sends `.rideFinalized(id)`.
3. [ ] **Medium** (#726): `ActiveRideFeature` has 2,203 lines, 14 dependencies, about 60 actions. Fix: extract `HeartRateFeature` first (the CadenceFeature pattern).
4. [ ] **Medium** (#727): test doubles are silent no-ops (no `unimplemented`), 335 `exhaustivity = .off`. Fix: `unimplemented` on ride/route/workout write and delete endpoints only.
5. [ ] **Medium** (#728): Swift 5 mode with minimal concurrency checking; 11 `@unchecked Sendable` classes. Fix: `SWIFT_STRICT_CONCURRENCY = complete` as warnings, extensions to Swift 6 first.
6. [ ] **Low-Medium**: SwiftData schema unversioned; migration baselines per change, not per release. Fix: check in a store per release tag, plus one parameterised open test.
7. [ ] **Low** (#724, fixing): TCA.md §2 lists clients that don't exist and says `@DependencyClient`. Fix: rewrite §2.1.
- Sound: persistence actors and #206 safeguards, singletons only inside live clients, StackState/@Presents navigation, extension code shared without copies, CancelID discipline.

---

## #666 RideDashboard snapshots fail intermittently in full runs (branch `fix/666-dashboard-snapshot-flake`)

Found before any run: the references are 16-bit Display P3 PNGs (64 bits per pixel). SnapshotTesting 1.19.2's
`normalizedComponentDiff` reads the decoded bytes as 4 bytes per pixel, so `difference.png` covers only the first half
of the pixel data (the top of the screen). The ride controls and their glass are in the bottom half. An all-black
difference image is therefore no evidence that the change is sub-visible. The comparison itself (`compare`, redrawn
into 8-bit sRGB) does see the whole image.

- [x] 1. Reproduce: full `CyclometerTests` runs with `-resultBundlePath` in the scratchpad and
      `-collect-test-diagnostics never`, up to 3 runs, stopping at the first RideDashboard failure.
- [x] 2. Pull `reference.png` / `failure.png` from the xcresult; diff the full 16-bit pixels (bounding box, max and mean
      delta, how many pixels) and note which clone ran the test. Name the cause.
- [x] 3. Fix by cause:
      - visible glass difference (still settling, or flat as in the clone-1 dropout) → fix the capture, not precision;
      - sub-visible noise (a few 16-bit steps crossing an 8-bit rounding) → `perceptualPrecision` just under 1 on the
        dashboard snapshots, with a comment saying why.
- [x] 4. Verify: the dashboard snapshots pass in 3 full runs in a row; a deliberate visual change still fails them.

### Findings (re-plan needed)
- Run 1 failure (Banner light): 14,096 px inside the two glass discs one 8-bit step off, max ΔE 0.6. Looked like
  shading noise, so step 3 set `perceptualPrecision: 0.99` (`precision` 1). A 1 pt shift of the controls still fails
  all four tests (perceptual precision 0.009).
- 3 full runs with 0.99: 1 pass, 2 fails. Riding dark: library reports 12.7% of pixels over ΔE 1. Edit Mode light:
  up to 20 steps, ΔE ~3–9, in the discs' edge, where the reference shows the slot border's dashes refracted by the
  glass and the failing capture doesn't. Also 1-step deltas around Add/Done at the top. Not sub-visible noise.
- Cause: `.wait(for: 1)` (SnapshotTesting `Wait.swift`) waits *before* the view is built. The library builds the
  hosting controller, puts it in the key window and calls `drawHierarchy(afterScreenUpdates: true)` in one run-loop
  turn, so the glass is always captured on its first frame. Under full-run load that frame sometimes comes before the
  glass has sampled what's behind it. The comment's "the glass is still settling" was right about the glass, wrong
  about what the wait does.

### Option 1: settled key-window capture (`CyclometerTests/SettledSnapshot.swift`)
- `.settledKeyWindowImage(config:traits:settle:)`: the library's key-window attach and capture, with the view on
  screen 1 s before `drawHierarchy`. Replaces `.wait(for: 1, on: .image(drawHierarchyInKeyWindow: true, …))` and the
  0.99 tolerance.
- Alone: the control band now matches the references exactly. The same 3–5 pixels, each one 8-bit step off, differ in
  every test with widgets (Edit Mode's empty page passes): anti-aliased edges of the hero digits ("87" cadence,
  "3:22" pace). Deterministic, so the references hold the first frame's glyph edges. Needs a decision: re-record, or
  keep them with a tolerance.
- Brian chose re-recording. Re-recorded on the erased test simulator; 4 references changed, each by 3–5 pixels one
  step off on the digit edges. Edit Mode light came out 1 px different in the glass band (57, 848 pt) though it had
  matched in the run before, so `main`'s copy is kept.

### Review
- Suite alone: 4/4 pass. A temporary 1 pt shift of the ride controls fails all 4 (reverted).
- 3 full `CyclometerTests` runs in a row: the dashboard snapshots passed in all 3. Run 1 had one other failure,
  `WidgetAccessibilityTests/heartRateSheetFollowsTheRideWhileOpen` (a fixed `settle()` before reading the sheet); it
  ran long after the dashboard suite and passes alone. Runs 2 and 3: 3229 passed, 0 failed.
- Not changed: five other key-window glass suites still capture on the first frame (StravaSegmentsSheet,
  RideSummary, SensorsButton, ShareRoute, RideMapLegend), the ones in the clone-1 glass failures.

### Review finding: the settled capture depends on what ran before (re-plan)
- `/code-review` (xhigh): Banner.light and Paused.light keep the first-frame digit edges, the new Riding.light has the
  settled ones, for the same widgets. Confirmed by single-test runs on the test simulator:
  - Riding alone: light gets the first-frame edges, so it fails against the new reference (5 px).
  - Paused alone: light and dark fail over the whole screen (up to 67 steps, no visible change): the references'
    background has fine dither-like noise; the lone settled capture is flat.
  - Banner alone passes. On `main`, Paused and Riding alone both pass.
- So the settled capture is stable in suite order but not alone: what it draws depends on what ran earlier in the process.
- Decision (Brian): option 3, lowest risk for now. PR #719 closed unmerged; #666 stays open with these findings.
  `main` keeps the first-frame capture and its references.

---

## #714 — Reorganize the Settings page (S12)

Spec: issue #714 (narrower and newer than UX.md §S12, which still describes the zones inline). No OQ touched.

### Plan
- [x] HR Zones section → one `NavigationLink` row: title, five `ZoneDot` swatches with each zone's range. No
      Resting/Max HR, no Reset. Pushes a new **HR Zones** page holding today's section as is (Resting HR, Max HR,
      five stepper rows, Reset, Apple Health footer).
- [x] Cadence Zones section → the same summary row (HR zone colours, as §W5 uses), pushing a **Cadence Zones**
      page with today's rows and Reset.
- [x] Both pages read the existing `SettingsFeature` store: the state, actions and Health fetch stay where they
      are (no reducer change), pushed like Sensors' single-screen link. Zone colours by `Color.hrZone(_:)`.
- [x] Place Names and Show Live Activity get help text as the toggle label's subtitle (as Resume When Moving).
      Live Activity off in iOS keeps its extra line + Open Settings.
- [x] Previews for the two pages and the summary rows.
- [x] Snapshots: re-record S12 references; new references for the two pages.
- [x] `SettingsFeatureTests` unchanged (no reducer change) — run to confirm.
- [x] UX.md §S12: HR/Cadence sections become summary rows + pages; help copy; Updated line.

### Review
- Decisions (Brian): the colour-bar summary; the Names + privacy and What-it-shows help copy.
- `ZoneScale` (`UI/Components/ZoneScale/`): equal segments in the zone colours, labels placed by a small `Layout` at
  each join (first leading, a trailing-edge label trailing). Cadence's open Sprint reads "110+".
- One "Zones" section holds both rows (a header per one-row section wasted height).
- A third `Text` in a toggle label draws smaller than the subtitle, so Live Activity's help and its off-in-iOS line
  are one `VStack` subtitle.
- No reducer change beyond derived state (`HRZoneRow.rangeText`, `hrZoneScaleBoundaries`,
  `cadenceZoneScaleBoundaries`); the pages read the Settings store, pushed like Sensors.
- `SettingsFeatureTests`: 47 pass (2 new). `SettingsSnapshotTests`: 11 pass; all S12 references re-recorded on the
  erased test simulator, 3 new page references (HR editor, HR overrides set summary, Cadence editor).
- Not checked: VoiceOver on the summary rows, on device.
- Brian ran it: moved Auto-dim and its slider under Auto-pause; references re-recorded. Full `CyclometerTests`: all
  pass but `RideDashboardSnapshotTests`, a different test each run (#666 glass flake; no dashboard code touched).
- `/code-review --fix` (xhigh), 4 fixed: `HRZonesView` reads Health itself (S12's `.task` ends under a push, and a
  step from default boundaries would override Health's); it commits both HR drafts on disappear (Back with a focused
  field skipped the blur commit); the summary reference above was S12's first screen, byte-identical to
  `testDefault` (the zones are below it), so it's gone, and `hrZoneScaleBoundariesFollowOverrides` pins the bar; the
  bar's labels cap at xxxLarge, as they overlap at accessibility sizes. Settings suites pass after the fixes.

---

## #721: Check route imports for duplicates

A duplicate is a library route with the same name (ignoring case and surrounding whitespace) whose point count is
equal or within 2% of the existing route's. On a duplicate the import asks first: "Duplicate Route" / "This route
has already been imported." with **Overwrite** and **Cancel**. Overwrite keeps the existing route's id, so its
Previous Rides stay linked, and resets the surface, narrative and thumbnail. Shortcuts' Import Route asks the same.

- [x] `RouteDuplicate.match`, a pure matcher over `fetchRoutes()` (newest match wins; Strava routes skipped)
- [x] `RoutePersistenceActor.replaceRoute` (a fresh `Route` under the old id, old row deleted, one save, so every derived column comes from `init`); client endpoint + mock
- [x] RoutesFeature: duplicate check after the parse, alert (`isImporting` clears while it is up), Overwrite → `replaceRoute`, Cancel saves nothing
- [x] `ImportRouteIntent`: `requestChoice` Overwrite / Cancel
- [x] UX.md §S19, PRD §8.6 / §8.11 + changelog
- [x] Tests written: matcher, persistence replace, RoutesFeature alert flow, GPX intent, Spotlight (build-for-testing passes; not run yet)
- [x] Brian ran it on device: verified
- [x] Run the changed suites, then full `CyclometerTests`

### Review

- Changed suites: 116 cases pass, the 19 new ones among them. Full `CyclometerTests`: 3,825 passed, 9 skipped.
- Mutation check: without the `surfaceLookupsStarted` reset on Overwrite, `duplicateOverwriteReplaces` fails.
- `replaceRoute` deletes the old row and inserts a fresh `Route` under the same id in one save, rather than
  rewriting fields, so `Route.init` stays the only place derived columns are computed.
- `isImporting` clears when the alert shows, so a stuck flag can't refuse later files. A second Open in from Files
  while the alert is up imports, and its outcome replaces the alert.
- Accepted: a surface or narrative lookup still running from the first import can land on the overwritten route. A
  duplicate has the same name and nearly the same points, so the result is close.

### Code review fixes

- [x] Shortcuts' Overwrite: Routes' next read no longer carries the old file's surface and narrative onto the route,
  and drops its polyline, lookups and thumbnail (`forgetReplacedRoute`), keyed on the changed `importedAt`.
- [x] An Overwrite of a row already on screen reads its thumbnail again; it was left nil, and the row never re-appears
  to ask.
- [x] `importResponse` reads the filter domain before the overwritten row goes, so an end thumb stays at the end.
- [x] `replaceRoute` rolls back a failed save, so a later route write can't commit the Overwrite the rider was told
  failed.
- [x] Three tests: `duplicateOverwriteRereadsThumbnail`, `shortcutsOverwriteIsLookedUpAgain`,
  `overwritePastARaisedMinimumStaysInView`. All pass, with every RoutesFeature, route persistence, GPX intent and Spotlight suite.

---

## #712 — A Watch layout for the ride's Live Activity

The Watch Smart Stack showed the island's compact views. Declare `.small` and give it the Lock Screen's content in two
rows: the status mark and speed, then elapsed time and distance. CarPlay draws the same `.small` view (Brian: OK).

- [x] `.supplementalActivityFamilies([.small])`; the content closure branches on `activityFamily`
- [x] `RideSmallActivityView` in the shared `RideLockScreenView.swift`; stale, and reduced updates, dim the values
- [x] `RideSmallActivitySnapshotTests`
- [x] PRD §8.10 (+ §6 / §13, changelog 0.6.44), UX.md §S22
- [x] Build + build-for-testing pass; previews (route, stale, metric) render as agreed
- [ ] Watch Smart Stack and CarPlay on device: tile size (snapshot canvas is a provisional 170×76), tint, timer width
- [x] Brian ran it: Lock Screen verified. Watch tile not yet seen on a Watch
- [x] Run the Live Activity suites

### Review

- Live Activity suites: 36 passed (7 new `RideSmallActivitySnapshotTests`, 29 Lock Screen / island / contrast unchanged).
- The first recording caught the bottom row cutting values: "125.3 k…" on a 9 h metric ride, and time and distance at
  XX Large text. The row now steps down `.body` → `.subheadline` → `.footnote` (`ViewThatFits`), as the Lock Screen's
  speed drops its decimal; re-recorded, nothing cut.
- Open: the 170×76 canvas is a guess at the Smart Stack tile. A Watch screenshot fixes it. (CarPlay: Brian doesn't care.)

### Code review

- [ ] Downloads GPX paths in `project.xcproj`: Brian's uncommitted change, left alone (Brian: leave)
- [x] Accessibility sizes overran the tile: text, digits included, capped at `cyCaptionMax`. At the cap a 9 h+ metric
  row overruns every text style (~17pt minimum, fits ~15pt), so the footnote step may shrink to 70%.
  `testLiveActivitySmallAccessibilityText` (AX5); Live Activity suites 37 passed
- [ ] Watch colour scheme with the phone in Light: left for the device check (Brian: leave)


---

## #715 — Route flags hide when the map is zoomed out

Every saved route's start and finish flags cluttered S19's zoomed-out map. Flags now share the direction arrows'
50 m/pt cutoff, on every map `RouteMapContent` draws (S19, S20 header, S20 map sheet), per Brian: one zoom where route
detail appears. S15's ride maps are not route maps, and are unchanged.

- [x] `RouteMapContent.drawsFlags(atMetersPerPoint:)`, which is the arrows' predicate; the start and finish markers sit behind it
- [x] S19's stand-in pin, shown while geometry loads, sits behind the same check
- [x] `RouteMapContentTests`: nil, invalid and zoomed-out scales show no flags; flags match the arrows at every scale
- [x] UX.md §S19, §S20 header and changelog
- [x] Build, and build-for-testing
- [x] Brian ran it (verified): S19 opens flag-free and the flags come in with the arrows; S20 header, short vs long route; map sheet
- [x] `RouteMapContentTests`, `RouteDirectionMarkersTests`, then full CyclometerTests (shared path)

### Review

- `RouteMapContentTests` (4) and `RouteDirectionMarkersTests` pass.
- Full CyclometerTests: 3,839 passed, 2 failed: `RideDashboardSnapshotTests.testRideDashboardBanner` and
  `RideLockScreenSnapshotTests.testLockScreenRouteLight`. Neither draws `RouteMapContent`. Both pass when rerun alone,
  and in the full run they took 7 s and 23 s, against about 3 s and 0.1 s alone, so the simulator was slow.

### Code review

- [x] W10's wind map on a route drew `RouteMapContent` without `metersPerPoint`, so after #715 it lost its flags at
  every zoom. It now passes the scale it already measured, so its flags come in at the same zoom as on S19 and S20.
- [ ] Left: on a zoomed-out S19, a route whose geometry read fails draws nothing, but the map filter still lists it.
  This needs a failed read (corrupt route), and zoomed in, its stand-in pin still shows.

---

## #736: Directions to a route's start from S20

Riders load a route and then need to drive to its start. Acme Ride has no car routing (OQ12), so S20's toolbar gets an
icon that opens the rider's maps app with directions to the route's first point. Brian's choices: every route, Strava
included (a recorded exception to PRD §8.12, Policy §5.10 risk accepted); no travel mode, so the maps app uses its own;
an icon before Use Route, shown while recording.

- [x] `RouteDetailFeature.directionsURL(to:)`: the unified Maps URL `maps.apple.com/directions?destination=lat,lon`
- [x] `directionsToStartTapped` opens it through `openURL` at `coordinates.first`; nothing without geometry
- [x] Toolbar button (`arrow.triangle.turn.up.right.diamond`, "Directions to Start"), disabled until the polyline loads
- [x] Tests: opens the start, opens nothing without geometry, URL format; a Strava route opens it too
- [x] UX.md §S20, PRD §8.12 exception, §12 Privacy, revision 0.6.45
- [x] Build (build-for-testing, no new diagnostics)
- [x] Brian ran it (verified)
- [x] `RouteDetailFeatureTests`, `StravaRouteScreensTests`, `RouteDetailSnapshotTests` (references should not move)

### Review

- 48 tests pass, the 4 new ones among them. The 12 `RouteDetailSnapshotTests` references are unchanged: the harness
  hides the bar, so the toolbar isn't drawn.
- Not verified: whether `maps.apple.com/directions` reaches a default navigation app chosen in the EU or Japan.
- Code review: Directions is also off while an expired Strava copy waits on its refetch (`isAwaitingStravaRefetch`), as
  Use Route is. A return to S20 past seven days keeps the earlier load's geometry, so `coordinates` alone left it on.
  New test `s20ExpiredNoDirections`; build-for-testing passes, suites not yet run.

---

## #725: Ride-end save owned by AppFeature, announced instead of polled

Plan: the save leaves `ActiveRideFeature` as data (`.delegate(.finished(RideEnd))`). `AppFeature` tears the ride down
on that delegate and runs the save as its own effect, which announces `.rideFinalized(id, finalized:)`. The pollers on
`awaitFinalized` (S14's `rideFinished`, S10's load, S10's close) are replaced by that action.

- [x] `RideEnd.swift`: payload, `save`, `releaseDevices` (sensor disconnect + Live Activity end move too)
- [x] `ActiveRideFeature.confirmFinish` → `.delegate(.finished)`; LiveActivityFeature's finish case removed
- [x] AppFeature: delegate teardown, `rideFinalized`, held S10 close
- [x] RidesFeature `rideFinalized`; S10 loads on the announcement; `awaitFinalized` deleted
- [x] Tests: `RideEndHost` for child-only stores, retargets, teardown test + mutation check
- [x] Build; device run verified by Brian

Notes:
- `RideEndHost` (tests) keeps the ride's own State/Action, so child-only suites switch one line; it doesn't tear the
  ride down. The teardown is pinned by `AppFeatureTests.rideEndSaveOutlivesTeardown` on the composed reducer.
- S10's 60 s give-up is gone: a failed finalize shows Unavailable at once; a hung store leaves S10 waiting.
- Docs: TCA.md S10 section + file map, BLE.md ride-finish disconnect.

Review:
- Mutation check: with the save back in the ride's own effect, `rideEndSaveOutlivesTeardown` fails on
  `cancelledAtFinalize == [true]`: the teardown does cancel a ride-owned save once it is actually waiting.
- Full `CyclometerTests` (fresh derived data): 3844 passed, 2 failed, both passing or moving on rerun:
  `LocationOneShotTests.concurrentRequestsAllResolve` (wall-clock 74 s > 60 s under load; passes alone) and a
  RideDashboard glass snapshot (Riding, then PausedSensorMissing on rerun: #666).
- Code review: `.rideFinalized` was announced only after `RideFinishStats.backfill()`, so S10's load, S14's reload
  and thumbnail, and a held S10 close waited on that backfill too (HealthKit reads, a whole-track recompute for an
  owed ride), and S10's #650 re-read never ran. The backfill now runs after the announcement, in `AppFeature`'s
  save effect (and `RideEndHost`'s); `RideEnd.save` stops at `finalizeRide`. Built; suites not yet run.

---

## #726: Extract HeartRateFeature from ActiveRideFeature

Plan: heart rate becomes a scoped `HeartRateFeature` (CadenceFeature's pattern), field names kept. The 1 Hz HR sweep
and the post-track-point claim stay at the same point in `.elapsedTick`: the parent runs the child's `.tick` and
`.trackPointRecorded` inline through `HeartRateFeature().reduce(into:action:)`. The Health profile read stays in the
parent's combined effect (date of birth also feeds W23) and forwards `.heartRate(.healthProfileFetched)`.

- [x] `HeartRate/HeartRateFeature.swift`: types, constants, state, actions, helpers moved verbatim
- [x] Parent wiring: Scope, `.task`, `.elapsedTick`, recording flag, resume seed, summary, track point
- [x] Views, previews, fixtures read through `heartRate.`
- [x] Tests: `HeartRateFeatureTests` (ported), parent track-point suite retained, fixtures updated
- [x] TCA.md §3, §4.6, §6, §8
- [x] Build; HR, ride, snapshot suites; full suite; device run by Brian

Notes:
- Field and action names kept (as CadenceFeature keeps `cadenceRPM`), except `.heartRateSeeded` → `.heartRate(.seeded)`.
- `hrWatermark` and `heartRateMetrics` stay on `ActiveRideFeature.State`: the watermark window spans every sensor,
  and the sheet's metrics carry `altitudeSamples`.
- `heartRate.isRecording` is synced like `cadence.isRecording`. A test store built straight at `.active` has it false.

Review:
- Full `CyclometerTests`: 3306 unique cases passed, 0 failed. No snapshot reference re-recorded or changed.
- Test names vs `main`: none lost (one renamed, `…ExpiresOnTick`). New: 3 child-action tests, 5 wiring tests, and
  `healthKitCoverIsRecordedOnItsFirstSecond`, which pins tick-before-track-point.
- Mutation check: with the inline `.tick` moved after the track point, that test fails; restored, it passes.
- Device run with a strap: passed (Brian).

---

## #727: Test stand-ins fail on unstubbed ride-data writes and deletes

Plan: the seven write/delete endpoints' `testValue` become `unimplemented("…")`; tests that reach them get explicit
stubs. HealthKit's `liveValue` fell back to `testValue` on a device without Health, so that no-op shape moves to
`HealthKitClient.unavailable` and `testValue` is built from it.

- [x] `PersistenceClient.testValue`: `finalizeRide`, `finalizeRideWithoutWorkout`, `deleteRide`, `deleteRoute`, `replaceRideGPX`
- [x] `HealthKitClient.testValue`: `saveWorkout`, `deleteWorkout`; `unavailable` for the live fallback
- [x] Client tests: inert test drops the now-failing calls; new tests pin that each endpoint reports an issue
- [x] Full suite: stub every test that now fails
- [x] Full suite green

Review:
- First full run with the change: 10 tests failed, each on an endpoint it reached unstubbed: `finalizeRide` (4, a
  Finish), `deleteWorkout` (4, a ride delete), `saveWorkout` (2, the launch backfill after a relaunch).
- Each is stubbed in the test itself (`store.dependencies…`, `$0.…`, or `healthKitClient: .mock()` for a relaunch
  that Health should accept), not in a shared factory, so the suite's other tests still fail on a new write.
- New client tests pin that all seven endpoints report an issue (`withKnownIssue`).
- Full `CyclometerTests` after the stubs: TEST SUCCEEDED; same test names as the first run.
- Not covered: `PersistenceClient.mock` and `HealthKitClient.mock` still default these writes to no-ops; the issue
  scopes this to `testValue`.

---

## #728 — Strict concurrency checking

Baseline (complete checking, build-for-testing): 598 unique warnings — app 68 (≈63 concurrency), tests 528,
share 2 (deprecations), widgets 0. App target's Swift 6 mode split out to #741.

- [x] `SWIFT_STRICT_CONCURRENCY = complete` at project level
- [x] App warnings: CoreBluetooth/CoreData/AppIntents preconcurrency imports, GPX formatter, HealthKitClient Sendable,
      `sending` sites, DashboardWidget static facts, MapSnapshot traits, HeroNumber, preview factories `@MainActor`
- [x] `@unchecked Sendable`: drop where verifiable (PersistentStores, SwiftDataStack?, MockPermissionsBox → Mutex);
      comment the rest with their guard, checked against every access
- [x] Test warnings: CoreBluetooth imports, Sendable call enums, `@MainActor` snapshot suites, static fixtures
- [x] Widgets + Share extensions → Swift 6
- [ ] Build: zero concurrency warnings; hand over for a device run; full `CyclometerTests`

### Review

- Clean build-for-testing with complete checking: 0 concurrency warnings in all five targets (was 598). 22
  pre-existing non-concurrency warnings remain: 14 trailing-closure labels, 5 deprecations, 2 redundant `#require`,
  1 `var` → `let`.
- Widgets and Share build in Swift 6 language mode.
- `@unchecked Sendable`: app 13 → 9, tests 5 → 2. Dropped: PersistentStores, SwiftDataStack, CoreDataStack,
  MockPermissionsBox (→ `Mutex`), FailingClock, NavigationPipelineTests.Harness, NonYieldingClock (→ `LockIsolated`).
  Each one kept names its guard per `var`; every access was read against it — no data race found.
- Deviations from the plan: GPX keeps `ISO8601DateFormatter`, one per document — `ISO8601FormatStyle` truncates
  where it rounds, moving ~half of all `<time>`s by 1 ms. `SpotlightSearchIndexSink` became a stateless struct.
  The location one-shot suite runs on the main actor.
- Found by the audit, filed: #742 (an overlapping location request never returns). App target to Swift 6: #741.
- Brian verified on device before the test run.

---

## #742 — Overlapping location requests all get the answer

- [x] `LocationManagerState`: a list of waiters replaces the single `authContinuation`; only the first raises the
      prompt; the delegate answers all of them
- [x] Stub authorization in `StubLocationManager`; test two overlapping requests, one prompt, both answered
- [x] Revert check, then the full `CyclometerTests` run

### Review

- `isRequestingAuth` is gone: a non-empty waiter list is the "prompt is up" state.
- Collected answers with a deadline instead of `await task.value`, so a regression fails instead of hanging. Against
  the old code the test failed at its 30 s deadline.
- Full `CyclometerTests`: the first run failed only `LocationOneShotTests.concurrentRequestsAllResolve` on its
  elapsed-time check (88 s against a 60 s window; the values were right), under heavy contention. The rerun passed
  (3,859). That test's 60 s wall-clock window is load-sensitive whatever this change does.

---

## #730 — Strava sign-in URL scheme: `cyclometer` → `xyz.acmeapps.ride`

- [x] `CFBundleURLSchemes` and `StravaConfig.redirectScheme` → `xyz.acmeapps.ride`; host `acmeapps.xyz` and path
      `/strava` unchanged (Strava's Authorization Callback Domain matches the host)
- [x] Redirect URLs in `StravaSessionTests` and `AppOpenURLTests`
- [x] PRD §8.12; acmeapps.xyz `docs/strava-token-service.md` (separate branch there). The token service never sees
      the redirect, so no server change
- [x] Brian: device sign-in through the Strava app and through the web page
- [x] `StravaSessionTests` + `AppOpenURLTests`

### Review

- Brian signed in on device both ways; Strava accepted the dotted scheme with the Callback Domain unchanged.
- `StravaSessionTests` + `AppOpenURLTests` on "Cyclometer Tests": 28 passed.
- Nothing else in the app used the old scheme: the web session's callback, `isRedirect` and the authorize URLs all
  read `redirectScheme`.
## #753 — Zone colour on the HR Zones and Cadence Zones pages

- [x] Each zone row on both S12 pages starts with its zone colour: `ZoneDot`, the dot the Heart rate and Cadence
      sheets' Time in Zones rows use, so the editor keys to the same charts (`ZoneEditorRowLabel` in SettingsView)
- [x] UX.md §S12 pages updated
- [x] Brian runs it (verified)
- [x] SettingsSnapshotTests: re-recorded the 8 zone-page references (4 tests × light/dark), each checked; no other
      reference moved
- [x] Full CyclometerTests: 3,306 passed. Two wall-clock tests (`LocationOneShotTests.concurrentRequestsAllResolve`,
      `LocationAuthorizationTests.overlappingRequestsBothResolve`) missed their deadlines with the host at load ~250;
      both passed alone
## #747 PR B — Dashboard on iPhone Duo (items 2–4)

- [x] Reproduce item 3 on the Duo sim. On first display, page 1 sat at x = −42 and 42 pt of page 2 showed, half the 84 pt
      trailing inset (Open and Folded). The pager ignored every safe area, so it was 84 pt wider than the safe area and
      opened scrolled by half of it. Paging corrected the offset, but the grid still ran under the status column
      (item 2)
- [x] Item 2: the pager ignores only the top and bottom safe areas; the radar lane sits beside the pager, fixed, and
      draws into the trailing safe area
- [x] Item 4: `DashboardSpreads` (pure, tested): two-up when the pager is wider than tall; spreads 1–2, 3–4, odd
      last half-width; dots count spreads; a book fold (`ReservedRegion` `.division`, iOS 27.1+) splits the pages
- [x] An empty cell on a spread's second page makes that page the rider's, so S08 adds there
- [x] UX.md §S05 (two-up, side safe areas) and §W7 (fixed lane)
- [x] Deferred (Brian, 2026-12-18): Folded → Open with the dashboard open: the page cell is sized to the safe area (635 of 669 tall), so the map
      stops 34 pt short of the bottom edge until the dashboard is reopened. Main does the same (checked on its build), so
      it's not from this change. Neither ignoring every safe area with padded sides nor ignoring them inside the pages
      fixed it
- [x] Spreads keyed by their first page, and pages by their own id inside one layout, so a fold doesn't rebuild the
      first page
- [x] Brian runs it on the Duo sim (Folded / Partially open / Open): looks good
- [x] Tests: `DashboardSpreadsTests`, `ActiveRideFeatureTests`, dashboard + Add Widget snapshots unchanged, then the
      full `CyclometerTests`

### Review (PR B)

- Full `CyclometerTests` passed (3,863), with no snapshot reference changes: on iPhone 17 Pro the pager has no side
  insets, so the layout is unchanged.
- Spreads are keyed by their first page and each page by its id inside one layout, so a fold that turns two-up on
  or off resizes the rider's page instead of rebuilding it.
- `reservedRegions` is iOS 27.1+; before that a fold is never reported, and two-up splits evenly.
- Known, not fixed: editing hides the status bar, so on the Duo the dashboard widens into the status column while
  editing; partly open, the dots and grabber stay centred on the pager, not over the fold. The map close-zoom seen
  in sim drives could not be pinned to this change (a preview render shared the simulator); Brian saw nothing wrong.
- Review fixes: the book fold is read once on the pager, not in each spread (an off-screen spread saw none). Unfolding
  on page 2 or 4 landed a spread too far: two-up spreads are keyed by their first page, so the selected item vanished
  and the pager paged on. The pager now gets a new identity when two-up turns on or off (Brian chose this over
  keying the spread by the rider's page), so a fold rebuilds the widgets. Dashboard suites passed (40).

## #747 item 5 — Live Activity island on iPhone Duo: left as is

- Spiked on the Duo and iPhone 17 Pro sims: with the row in `.center`, or with a smaller top content margin, the
  expanded island still reserves ~36 pt at the top on every device (Duo Folded/Open, iPhone 17 Pro). That is the
  camera's row: on iPhone the camera sits in it, on the Duo it doesn't (Folded the camera is in a 45 pt column on the
  right; Open it isn't in the island). Only `.leading`/`.trailing` fill that row, and no API says whether the camera
  is in the island, so a single Lock-Screen-style row would need a device check (ruled out) or splitting the row
  around the camera on every phone.
- Brian (2026-12-18): leave it as is. No PR C.
## #747 — iPhone Duo layout enhancements

Three PRs, each `Refs #747`; the last closes it. Decisions (2026-12-17): one fixed radar lane outside the pager on
all phones; two-up spreads (1–2, 3–4, odd last page at half width); a placeholder detail until a row is picked.

### PR A — Rides & Routes split view (item 1)
- [x] ~~Spike~~ settled from TCA's source: its stack binding drops a same-length write
      (`NavigationStack+Observation.swift:505`), so a sidebar link can't replace the detail through `path`.
      `path = [selected]` over a placeholder root would give the detail a Back to the placeholder.
      Built instead (Brian approved the refactor): `@Presents detail` is the detail column's root, picked by
      `List(selection:)` / `NavigationLink(value: id)`; `path` holds only the cross-links over it;
      `preferredCompactColumn` follows `detail`, so Strava rows and Open Ride/Route push when folded
- [x] "Select a Ride" / "Select a Route" placeholder in the expanded detail column
- [x] Deleting a row closes its detail, or the pushed screen and what is above it (rides and routes), with tests
- [x] Rename `RidesNavigationStack`/`RoutesNavigationStack` → `RidesSplitView`/`RoutesSplitView`; UX.md §S14/§S19
- [x] Tests moved to the detail model (13 files); app + tests build
- [x] First Duo run (Brian): fixed (a) S15/S20 unloaded after a fold, since the split view runs the detail's `.task` in a copy it discards, so the reads are no longer awaited (`.ifLet`/`.forEach` own their lifetime); (b) the sidebar toggle overflowing the list toolbar, now removed with both columns pinned visible and `.balanced`; (c) Start Ride shows only its glyph on a regular-width scene (`isStartRideIconOnly`)
- [x] Brian re-ran it on the Duo ("looks good"); full `CyclometerTests` on "Cyclometer Tests": all passed except two new tests with test bugs (a hand-picked stack id, an unstubbed `deleteWorkout`), both fixed and passing on rerun; snapshot references unchanged

**Review (PR A):** Rides and Routes are `NavigationSplitView`s with a `@Presents detail` as the detail column's root and `path` for cross-links over it. TCA's stack binding drops same-length writes, so a path-only design couldn't replace the detail. On the Duo, three fixes followed Brian's run: the detail's reads are not awaited (the fold runs `.task` in a discarded copy), the sidebar toggle is removed with both columns pinned, and Start Ride is icon-only at regular width. Left for later: the 320 pt list column truncates titles when Open.
- [x] Back on a detail carried over by a fold: present on Brian's run (the simulator drive missed it)

### PR B — Dashboard (items 2, 3, 4)
- [ ] Reproduce the page-2 peek on a Duo sim; compare it with the trailing safe-area inset
- [ ] Pager ignores vertical safe areas only; radar lane moves out of the pages into one fixed lane that extends
      into the trailing safe area
- [ ] `DashboardSpreads` (pure, tested): two-up when wider than tall; dots count spreads; fold gap on a division
- [ ] UX.md §S05/§W7

### PR C — Live Activity island (item 5)
- [ ] Spike `.center` vs leading/trailing `.belowIfTooWide` on Duo and iPhone 17 Pro sims; keep the one that drops
      the Duo's blank row and leaves iPhone 17 Pro unchanged

---

## #746 — S12's Zones bars drawn to scale

Decisions (Brian, 2026-12-18): crowded labels nudge apart rather than the bar bending; Sprint (open-ended) is
drawn as wide as Zone 4.

- [x] `ZoneScale` takes each zone's width: a zone's share of the bar is its count of whole bpm/rpm, with a
      `Spacing.xs` floor so a narrow zone still shows its colour
- [x] Labels centre on their joins; a crowded run moves apart as one group, centred on where it wanted to be,
      and stays inside the bar (pure `ZoneScaleGeometry`, tested)
- [x] `SettingsFeature.State`: `hrZoneScaleWidths`, `cadenceZoneScaleWidths` (Sprint = Zone 4), tested
- [x] UX.md §S12 Zones text; Brian runs it; snapshot references re-recorded and checked

### Review

- Full `CyclometerTests` on the "Cyclometer Tests" simulator: 3893 passed, 0 failed, 9 skipped, 12 expected
  failures. The first run failed three: one geometry test compared two doubles exactly (both 101.0 on screen,
  now within 0.001), and the two S12 full-height snapshot tests, as expected.
- Re-recorded 4 references (`testSettingsFullHeight`, `testStravaNeedsReconnect`, light and dark). Each one differs from
  main's only inside the two zone bars and their labels (pixel rows 2854–3202); everything else is identical.

---

## #748 — S12 defaults

Auto-pause on, Auto-dim off, Resume When Moving on, Place Names off, Show Live Activity on. Auto-pause and Show
Live Activity were already on.

- [x] `AppPreferences`: three property defaults and their `decodeIfPresent` fallbacks flipped. A saved document
      keeps the rider's values, since every save writes all keys
- [x] Tests: SettingsFeature toggle defaults, AppPreferences round-trip and legacy decode, CadenceZone's
      survivor field now non-default, RideSummary's place-name tests seed the lookup on
- [x] UX.md §S12 rows, PRD §12 Privacy and changelog
- [ ] Brian runs it (skipped: Brian asked for tests straight away)
- [x] Full `CyclometerTests`; re-record the S12 references the two flipped toggles appear in

### Review

- Full `CyclometerTests` on the "Cyclometer Tests" simulator: 3882 passed, 8 failed. Seven were the S12 snapshots;
  the eighth, `ActiveRideCaloriesTests/pauseHoldsTheEstimate`, rides on through a manual pause, which Resume When
  Moving now resumes after the grace. It pins the preference off, as the test is about the pause holding.
- Re-recorded 14 references (7 tests × light/dark), one test per run. A 16-bit diff against main's shows each
  differs only in two 84 px bands at x 927–1115: the Resume When Moving and Place Names switches. The harness
  still pins Auto-dim on, so the slider stays covered.
- The six touched suites then pass without record mode (171 tests).

---

## #759: Clear the compiler warnings in CyclometerTests

- [x] Main-actor calls inside `#expect`: `@MainActor` on the six nonisolated suites that make them (AddWidgetSheet,
      Cadence Trend, RangeSlider thumb selection, RouteMapContent, Route progress widgets, Weather display), and on
      Sunset's one test that reads `accessibilityValue`, which leaves its NOAA `arguments:` statics nonisolated;
      `SyncRetryTests.rideId` `nonisolated` (a `Sendable` `UUID` read from a `@Sendable` mock closure)
- [x] `inout` iterator in BLECSC's and VariaRadar's `connectUnderPairingScan`: `next(isolation: #isolation)`, as
      `PermissionsClientTests` already does. Hoisting the await out of `#expect` didn't help: plain `next()` sends the
      `inout` iterator off the caller's isolation wherever it's called
- [x] Trailing-closure backward matching: label `dependencies:` (RideDetailSyncedTo) and `upload:` (SyncQueueFeature)
- [x] "Redundant" `#require` on `NavigationRoute(coordinates:maneuvers:)` (RainAhead, RouteWind): the init is failable,
      but assigning straight to the optional `activeRoute` inferred `T` as `NavigationRoute?`. Bound to a `let` first so it
      unwraps (review finding; I had first deleted it). `var` → `let` (Settings)
- [x] Clean build for testing: no compiler warnings in `CyclometerTests`
- [x] Full `CyclometerTests`

### Review

- Clean build for testing (own derived data): no compiler warnings in `CyclometerTests`. The app's one warning is #752's
  `reduce(into:)`, fixed in PR #763.
- No `nonisolated(unsafe)` or `@unchecked Sendable`. `SyncRetryTests.rideId` is plain `nonisolated` on a `Sendable` `UUID`.
- Full `CyclometerTests`: all passed except `RideDashboardSnapshotTests.testRideDashboardRiding`, which passes alone
  (glass first-frame flake on clone 1, #666); nothing in this diff reaches it.
- Review: restored the two route `#require`s as `let route = try #require(…)`. Clean build still warning-free; RainAhead
  and RouteWind suites pass (19).
## #752: Stop calling HeartRateFeature's reducer directly

A `send` effect lands after `.elapsedTick` returns, so after the second's track point: it can't keep #726's order.
Move the sweep and the claim onto `HeartRateFeature.State` as plain mutating methods instead.

- [x] Move `.tick`'s sweep and `.trackPointRecorded`'s claim (and the helpers they share with the other actions) onto
      `HeartRateFeature.State`, taking `now` in place of `@Dependency(\.date)`
- [x] `HeartRateFeature`'s actions call them; `ActiveRideFeature.elapsedTick` calls them; drop `runHeartRate`
- [x] Test pinning the order: a HealthKit reading the tick's sweep expires isn't recorded on that tick's point
- [x] TCA.md §4.6 and the data-flow diagram match
- [x] Build: no `reduce(into:action:)` warning; HeartRate + ActiveRide suites, then full `CyclometerTests`

### Review

- `HeartRateFeature.State.tick(at:)` and `trackPointRecorded(_:)` hold the sweep and the claim; the helpers they share
  with the strap/HealthKit actions moved onto `State` too, taking `now` in place of `@Dependency(\.date)`. Each step
  reads the clock once rather than once per helper, microseconds apart before.
- `ActiveRideFeature.elapsedTick` calls the two in place; `runHeartRate` is gone. The child's `.tick` and
  `.trackPointRecorded` actions stay and call the same functions, so `HeartRateFeatureTests` run unchanged.
- New `staleHealthKitReadingIsNotRecorded`: an unrecorded Watch reading that goes stale on a tick records absent HR on
  that tick's point. It would record 72 if the sweep ran after the point.
- Build: no `reduce(into:action:)` warning; no diagnostics in either source file.
- Full `CyclometerTests`: all passed except 3 location-client concurrency cases under load (~90 s each), which pass
  alone in < 0.2 s (`LocationAuthorizationTests`, `LocationOneShotTests`).

---

## #741 — App target to Swift 6 language mode

Started after #764 merged; it cleared the test target's Swift 6 diagnostics (57 concurrency, many inside `#expect`
macro buffers, plus 14 trailing-closure backward matches).

- [x] `SWIFT_VERSION = 6.0` on Cyclometer, CyclometerTests, CyclometerUITests (all five targets now on 6)
- [x] Build for testing: 0 errors. One new warning, Swift 6 only: `String(cString: [CChar])` deprecated in
      `TestSupport.openStoreFiles` → `URL(fileURLWithFileSystemRepresentation:)`
- [x] No new `nonisolated(unsafe)`, `@unchecked Sendable` or `assumeIsolated`
- [x] Runtime-isolation audit: `StravaAuthPresenter`'s web-auth completion is `@Sendable` (the docs don't name its
      queue; as a main-actor closure Swift 6 would trap off main). Clients that take framework callbacks are nonisolated.
- [x] Brian's device run: a 30-min indoor ride, cold launch + quick action, background/foreground, Airplane mode,
      Strava web sign-in, share import, an intent, fresh-install prompts. No crash.
- [x] Full `CyclometerTests`

### Review

- All five targets build in Swift 6 language mode, 0 errors, 0 Swift warnings.
- Device (Brian): a 30-min indoor ride, cold launch + Start Ride quick action, background/foreground, Airplane mode,
  Strava web sign-in, share import, an intent, fresh-install prompts. No crash. (Instruments itself crashed on
  stopping a 30-min recording, in its own analysis code; the app and ride were unaffected.)
- Full `CyclometerTests`, two runs on the Cyclometer Tests simulator:
  - Run 1: 3,876 passed, 15 failed. 13 snapshot tests on Clone 1 (#666) and `LocationOneShotTests` under load.
    The four suites passed when rerun alone.
  - Run 2: 3,888 passed. The only failure was `LocationOneShotTests.concurrentRequestsAllResolve`: 80 s against a
    60 s wall-clock bound, the same failure under load recorded on Swift 5 in earlier runs. It passes alone.

---

## #767 — Reset HR Zones to Defaults clears the resting and max overrides

Reset cleared only the four steppers. A resting or max override turns Health's zones off (#238), so after a
reset the table stayed on Karvonen, out of step with the Apple Watch.

- [x] `RiderProfile.resettingZoneBoundaries()` → `resettingHRZones()`, which also clears resting and max
- [x] `.hrZoneResetTapped` drops any resting/max draft, so the fields show their Health placeholders
- [x] Tests: `RiderProfileTests`, `SettingsFeatureTests` (Health zones come back after a reset)
- [x] UX.md §S12 HR Zones, DataModel.md §3.5
- [x] Brian's device run: Reset on the HR Zones page shows the Watch's zones
- [x] `RiderProfileTests` + `SettingsFeatureTests`

### Review

- Device (Brian): Reset on the HR Zones page clears Resting and Max HR and shows the Watch's zones.
- `RiderProfileTests` + `SettingsFeatureTests` on the Cyclometer Tests simulator: 135 passed, 0 failed.

---

## #768 — HR Zones widget keys its zones with squares; everywhere else uses a circle

W12's rows drew a 10 pt `Rectangle` per zone. Every other zone key (sheets, Settings editors, wind split,
`ReadingColumn`) already used `ZoneDot`, which was tucked inside `ZoneTimeRow.swift`.

- [x] `ZoneDot` moved to its own component, `UI/Components/ZoneDot/`, with previews
- [x] W12 rows draw `ZoneDot`; the `swatchSize` square is gone. Design.sketch "W12 - Zones" still shows squares;
  the issue overrides it
- [x] Brian: 8 pt is too small → `Spacing.zoneDot` = 10, for every zone dot in the app
- [x] Brian's device run
- [x] Snapshot references re-recorded; full `CyclometerTests`

### Review

- Device (Brian): verified good at 10 pt.
- First full run: 26 snapshot failures, 0 others. The new dot moves every reference that draws a zone dot: W12 alone
  and on the ride dashboard, the Add Widget catalog, the HR and Cadence sheets, the Settings HR/cadence zone editors,
  the ride detail's zone lists and wind split, and the route detail's wind split.
- Re-recorded with `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed`: 23 tests in one batch, the three glass
  `RideDashboardSnapshotTests` each alone. 43 PNGs.
- 16-bit diff against main, zero tolerance: every changed region is a dot, or a row's text and separator moved
  2 pt right beside one. The dashboard references differ only in W12's dot column; no glass drift.
- Full `CyclometerTests` on the Cyclometer Tests simulator after re-recording: 3,336 passed, 0 failed (9 skipped,
  12 expected failures).

---

## #766 — Drop the bottom of the scale on the HR and Cadence widgets

W4 and W5 gave zone 1 most of their watermark: cadence plotted 0–150 rpm (Z1 0–70, ~47%), HR resting–max (Karvonen
Z1 is 60% of the reserve). Brian: Z1 about as tall as the other zones; top unchanged; off-scale readings pinned to
the edge; widgets only, the sheets keep their full axes.

- [x] `ZoneWatermarkScale`: floor = Z2's start − the average Z2–Z4 width (`zone1HeightInMidZones` = 1); `pinned(to:)`
- [x] W5: `CadenceZoneBoundaries.watermarkDomain` (≈56.7–150 at the defaults); `bandRange(for:in:)` takes the domain
- [x] W4: `[ClosedRange<Int>].watermarkDomain` (125–190 on the default profile, five 13 bpm bands)
- [x] `ZoneWatermarkScaleTests`; `CadenceZoneTests` band tests take a domain
- [x] UX.md §W4/§W5
- [x] Brian's device run
- [x] Unit suites; full `CyclometerTests`; re-record the W4/W5 references (glass tests alone, 16-bit diff vs main)

### Review

- Device (Brian): looks good.
- First full run: 22 snapshot failures, every one a screen drawing W4 or W5 (the widget suites, Add Widget catalog,
  dashboard edit chrome, ride dashboard). One other: `LocationOneShotTests/concurrentRequestsAllResolve` took 77 s
  against its 60 s timer under load; the location client is untouched, and it passed in the second run.
- Re-recorded with `TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed`: 19 tests in one batch, the three glass
  `RideDashboardSnapshotTests` each alone. 28 PNGs.
- 16-bit diff against main: the dashboard references differ only in one strip, W5's bands; the glass is identical.
- Full `CyclometerTests` on the Cyclometer Tests simulator after re-recording: 3,903 passed, 0 failed (9 skipped).

---

## #651 — Weather summary in words on S15 and S20 (Foundation Models)

### Plan

One input type, one client, one validator, used by both screens. Modelled on the route narrative (#203): the app
classifies, the model only narrates, and the text is checked for figures and units before it is shown or stored.

- [x] **`WeatherNarrativeInput`** (`Models/WeatherNarrative.swift`): built from `RideWeatherSummary` (samples +
      exposure) and a tense (`.recorded` S15 / `.forecast` S20). Facts in words only, one sentence each:
  1. Sky: the conditions in time order, runs merged, placed early / midway / late ("clear, then rain late on").
  2. Feel: temperature band at the low and high (cold <5 °C, cool <12, mild <20, warm <27, hot), a trend when first→last
     moves ≥3 °C (warming / cooling); humidity only when mean <35 % (dry) or ≥70 % (humid).
  3. Wind: strength from the mean sample speed (calm <0.5 m/s = `RideWindExposure.calmMPS`, light <3.4, moderate <8,
     strong); direction from the exposure (mostly into / across / with it when one share ≥50 %, else mixed). No
     exposure (no track) → strength only.
- [x] **Shared narrative plumbing**: lift `RouteNarrative.paragraph`/`validated` and the client's dynamic schema into a
      shared helper both narratives call. The unit check gains weather units (°, degrees, Celsius, Fahrenheit, mph,
      km/h, kph, knots, m/s, percent). Route behaviour otherwise unchanged; `RouteNarrativeTests` stays green.
- [x] **`WeatherNarrativeClient`** (`Clients/WeatherNarrative/`): `isAvailable` + `narrate(input)`, live = fresh
      `LanguageModelSession` per call; test/preview value = unavailable, so no existing test or snapshot moves.
- [x] **S15 (stored)**: `Ride.weatherNarrative: String?` (optional column, lightweight migration),
      `RideStats.weatherNarrative`, `persistenceClient.saveRideWeatherNarrative`. `RideDetailFeature` writes it the
      first time S15 opens a ride with weather and none stored, once stats and track are in (the exposure needs the
      track; a failed track read skips, so an incomplete paragraph is never stored). Covers rides from before #651.
- [x] **S20 (live)**: `RouteDetailFeature.weatherNarrative: String?`, written on `.wind(.loaded)` from the strip's hours
      and the shares, cancel-in-flight per appearance; cleared on `.weatherUnavailable`.
- [x] **View**: `WeatherSummaryRows` takes an optional paragraph and shows it as the section's last row, `.subheadline`
      in `cyTextSecondary` (the #203 style). Last, so the rows above don't move when it lands. Previews for both.
- [x] **Tests**: input facts (bands, trend, runs, exposure words, tense), prompt text, the no-figures/units check incl.
      weather units, `RideDetailFeature` (writes+stores once; stored one not rewritten; unavailable → nothing),
      `RouteDetailFeature` (written on wind loaded; cleared on unavailable).
- [x] **Docs**: UX.md §S15 / §S20 "Not built" lines, PRD §8.6/§12 privacy line.

### Review

- Built on `651-weather-narrative`. Shared plumbing: `OnDeviceNarrative` (tidy + figures/units check, now also weather
  units) and `OnDeviceNarrativeModel` (session + per-call schema); the route narrative calls both, its schema wording
  unchanged. One side effect for routes: a route paragraph using "degree(s)" or "percent" in words is now rejected too.
- Wording tuned against the real on-device model (macOS harness, 5 fact sets × 3 runs per iteration). First draft,
  #203's "don't repeat the facts word for word": the model swapped facts for vaguer words that changed them (rain late
  on → "clouds arrived late", drizzle → mist, invented trees, "we/us"). Examples in the instructions were echoed
  ("rain stays rain"). Final: keep each fact's own weather words, no added effects; labels Sky / Air / Wind, because the
  model echoes the label ("The warmth was mild"). Result: every run faithful, plain in style; one run in 15 still
  added an effect ("keeping things dry"). A run that repeated itself three times was rejected on length, as designed.
- Tests: `WeatherNarrativeTests` (new), `RouteNarrativeTests`, `RideDetailFeatureTests` (+6), `RouteDetailFeatureTests`
  (+4), new snapshot `testRideDetailWeatherNarrative` (light/dark, recorded on the test sim, passes on rerun). Full
  `CyclometerTests`: 3368 passed, 0 failed, 9 skipped.
- Not yet: Brian's device check (needs an Apple Intelligence iPhone).
- Device check: "cold and warming" read as a contradiction (the trend stayed inside one band). Same-band trends now read "cold, getting warmer" / "hot, getting cooler"; "slightly" was rejected because a same-band change can be 7 °C or more. The on-device model kept the comparative in 15 of 15 runs. Snapshot re-recorded.
- Code review (--fix): a 50/50 wind split (an out-and-back along the wind) read "mostly a headwind"; "mostly" now needs the only share of half or more, else a mix (UX.md §S15 says "alone"). S20 now drops the last appearance's paragraph, and cancels a write of it, when a return's forecast lands: before, it stayed beside the new rows until the new wind landed, and for good if the model had stopped being available. `WeatherNarrativeTests` (+1 case), `RouteDetailFeatureTests` (+1), `RideDetailFeatureTests`, `RouteNarrativeTests`: 139 passed, 0 failed. Left for Brian: "warming to warm" / "cooling to cool" wording, trend wording that hides a warmer or colder middle, and S20's paragraph not following the strip past an hour boundary.
- Code review, second pass: a stats read from a return to S15 that started before the paragraph was stored replaced the stats without it, taking the paragraph off screen for the visit (it isn't asked for twice). `.statsLoaded` now keeps a paragraph already written, since the store never removes one. `RideDetailFeatureTests` (+1). The narrative suites plus every reducer suite that embeds S15 or S20 (App open/route/share/sync, Rides, Routes, Strava routes, map sheets, navigation, tab intents): 507 passed, 0 failed.
- Review leftovers (Brian): (1) trends that change band read "X, turning Y" ("warming to warm" was nonsense); (2) a trend is told only when the low and high sit in the start and end bands, else the spread ("between cool and warm"), UX.md §S15 updated. Model kept "turning" in 15 of 15. (3) Left as is: S20's paragraph isn't rewritten when the strip moves past an hour boundary while S20 stays open; fixing it needs an hour tick in the reducer.

---

## #777 — A Routes map pinch rebuilds every polyline at each 2% scale step

### Plan

`metersPerPoint` changes by a 2% step through a pinch, and every map that draws a route re-runs its `Map` content.
`RouteMapContent` takes `metersPerPoint`, so each route's polyline is rebuilt on every step, coordinates converted
again. `MapContent` is graph-based like `View` (`_makeMapContent(content: _GraphValue<Self>, …)`), so a sub-content
whose inputs are unchanged should be skipped [Likely; the trace confirms it].

- [x] `RoutePolyline: MapContent` (`UI/Components/RouteMap/`): the plain line or the colored runs. Coordinates,
      stroke and coloring; no `metersPerPoint`.
- [x] `RouteMapContent.body` draws `RoutePolyline`, then the arrows and flags (which still read the scale). S19, S20
      and the weather map get it with no call-site change.
- [x] Live map (`ActiveRideMapView`): the route line (`RoutePolyline`) and the ridden track (`RideTrackPolylines`) move into sub-content without the scale,
      so a pinch on the live map sheet stops re-converting the whole track.
- [x] Test: two `RouteMapContent`s differing only in `metersPerPoint` give an equal `RoutePolyline` (`RouteMapContentTests.scaleStepLeavesThePolyline`).
- [x] Verify: Brian's device check (arrows hold their size through a pinch, hide past 50 m/pt; S19, S20 and the
      weather map draw); a SwiftUI-template trace of the S19 pinch-and-pan against the #347 baseline. Live map sheet
      not checked on a ride (weather).

Not changing: the 50 m/pt cutoff, the 2% step, arrow geometry, the scale measurement. If the trace shows little gain,
next is keeping `metersPerPoint` out of `RoutesMapView`'s body (an `@Observable` box read only by the arrows).

### Review

Trace "Route Map" (S19 pinch, about 20–38 s) against the #347 baseline:

| | Baseline | Arrows hidden (22–26 s) | Arrows showing (26–38 s) |
|---|---|---|---|
| `RoutesMapView` updates | 552 in 32 s | 50 | 253 |
| Map content work per update | 2.0 ms | 1.2 ms | 8.2 ms |
| Polyline renderer per update | 1.27 ms | 0.6 ms | 0.6 ms |
| Hitches per second | 2.2 | 2.0 | 2.3–6.8 |

- The split roughly halves the polyline work per scale step [Likely; different gesture and routes on screen].
  Hitches while arrows are hidden barely moved.
- The baseline never showed arrows. With them showing, each step removes and re-adds every arrow overlay, and
  MapKit re-checks terrain and the Apple logo per overlay: 1.6 s of 2.1 s of map-content work. Filed as #780.
- The `@Observable` box fallback wouldn't help: the cost is MapKit's overlay churn, not SwiftUI body updates.
## #776 — Chart widgets redraw on every sample from any sensor

### Plan

The watermark inputs become stored state, written once a second instead of being worked out on every read. A chart
widget then observes only those stored values, not the raw sample arrays, so its chart redraws once a second. The big
numbers still update at the sensor's rate.

- [x] **State** (`ActiveRideFeature.State`): `watermarkWindow`, `speedWatermark`, `cadenceWatermark`, `hrWatermark`
      and `altitudeWatermark` change from computed to stored (`private(set)`). Same names, so the widget call sites
      don't change. A `mutating func refreshWatermarks()` recomputes all five from the samples, as the computed
      properties do today, and writes only what changed, so an unchanged value doesn't notify observers.
- [x] **W2 and the speed gauge** (`AverageSpeedDashboardWidget`, `SpeedGaugeDashboardWidget`): their bodies run
      `plottedSeries(speed:average:)` on the raw `speedSamples`, so they redraw at the sensor's rate too. They get stored
      `averageSpeedChartSpeed` / `averageSpeedChartAverage`, refreshed by the same call. *(Included: Brian,
      2026-12-20.)*
- [x] **When it refreshes**: in a last `Reduce` after the existing `.onChange`s, on `.elapsedTick` and
      `.watermarksSeeded`. It goes last so that second's altitude sample is in, and it runs *before* the
      `recordingState == .active` guard takes effect. While paused, the timer keeps running and sensors keep reading,
      so the charts keep moving as they do today.
- [x] **Previews and catalog**: `AddWidgetSheet`'s sample state (line ~210) sets the samples directly. It calls
      `refreshWatermarks()`, or the catalog previews and the AddWidgetSheet snapshot would draw empty charts.
- [ ] **Tests**:
  - [x] New reducer tests (`ChartRefreshTests`): speed, cadence, HR or altitude samples arriving between ticks leave the stored watermarks
    unchanged; the next `.elapsedTick` advances them; the result equals today's `Watermark.points` over the shared
    window; and they keep moving while paused.
  - `WatermarkSeedTests` (reads `watermarkWindow` after seeding) should pass as it is.
  - [x] Exhaustive `TestStore` tests that tick with samples present add `$0.refreshWatermarks()` to that tick's
    assertion. About 100 `.elapsedTick` sends across 8 suites; most have no samples, so nothing changes for them.
- [ ] **Verify** (tests done; device check and trace still to do):
  - Widget snapshot tests (the views take the arrays directly, so they shouldn't change), the `AddWidgetSheet`
    catalog snapshot, and then the full `CyclometerTests` (shared path).
  - A SwiftUI-template trace: history charts at about once a second; `HeroNumber` still at the sensor's rate.

Not changing: full-resolution samples, metrics, the sheets' charts (they read the samples and are open only on
demand), `Watermark.points` / `.window`, and the one shared window (#350).

### Review

- Full `CyclometerTests`: 3,365 passed, 8 failed, all from the change, none a regression:
  - 5 exhaustive `ActiveRideFeatureTimerTests` (their ticks change `averageSpeedSamples`, so W2's stored series
    moves): `$0.refreshWatermarks()` added.
  - `WatermarkTests.sleepingSensorLinesUpWithSpeed` and `HeartRateMetricsTests.watermarkIsBucketed` set samples and
    read a watermark directly: they now refresh first.
  - `aNewSampleDoesNotRerenderRouteElevationOnARoute` expected a bare altitude sample to redraw W17, which is what
    #776 removes. It now uses a sample plus the tick's refresh, and a new `aSampleBetweenTicksDoesNotRerenderElevation`
    pins the new behaviour at widget level.
- Rerun of those suites plus `ChartRefreshTests`: 65 passed. The `AddWidgetSheet` catalog snapshots passed unchanged.
- Still to do: Brian's device check, and a SwiftUI-template trace to confirm the charts redraw about once a second.

### Follow-up: W1's chart moved in two steps (Quick Ride trace, 2026-12-20)

Brian saw the speed chart slide left, then fill in the next second. The trace has `SpeedHistoryChart` redrawing once a
second (89 bodies in ~90 s), so it was the data, not two redraws. The window ends at the tick (altitude is sampled
on it), but speed readings land anywhere in the second and some seconds bring none. In such a second the line
stopped a second short of the edge, and the next tick closed the gap. Before #776 the fill came mid-second with the
reading, so it blended in.

- [x] `Watermark.points(…, holding:)`: while the newest reading is still on screen, the line runs flat to the window's
      end. Speed and cadence hold `staleDataWindow` (5 s), heart rate `hrHoldWindow` (5 s); altitude needs none.
- [x] W2's speed line held the same way, so it reaches the tick's average.
- [x] Tests: `WatermarkTests.holdReachesTheEnd`, `ChartRefreshTests.heldReadingReachesTheEdge` and
      `staleReadingIsNotHeld`; the `ChartRefreshTests` helper's expected values hold too.
- [x] Brian checked it on device; full `CyclometerTests`: 3,377 passed, 0 failed.

---

## #775: Stop sending every radar frame through the store

The Varia sends ~8 frames a second even with an empty road, and each one ran `.radarTargetsUpdated` through the whole
`AppFeature` chain (4.9 s main-thread per ~12 min in the #347 trace). Each write of `radarTargets` also redrew
`RadarLane`, `[]` → `[]` included (the issue's guess; it turned out not to be so, see below).

- [x] ~~`.radarTargetsUpdated` writes `radarTargets` only when it changed.~~ Dropped: `@ObservableState` already skips
      an equal write to an `Equatable` member (`shouldNotifyObservers` is `lhs != rhs`). A revert check showed the
      "doesn't notify" test passing without the guard. `RadarTargetsObservationTests` now pins the macro behaviour.
- [x] `RadarFrameThrottle` in the radar effect: every frame with a vehicle, and the first empty one after it, goes
      through at once; later empty frames at 1 Hz, enough to advance the 2 s pass grace period.
- [x] Tests: `RadarFrameThrottleTests`, `RadarTargetsObservationTests`,
      `VehiclePassDetectorReplayTests.throttledEmptyFramesStillFinalizePasses`.
- [x] Brian's device check (dots and alert on approach, lane clears, pass count), then full `CyclometerTests`.
- [ ] Brian: Time Profiler capture (≤15 min) against the 4.9 s / 12 min baseline.

### Review

- Targeted radar suites: 50 passed. Full `CyclometerTests`: 3,388 passed, 0 failed, 9 skipped.
- Not tested at the effect level: the two-line `guard` wiring the throttle into the `.task` radar loop. The throttle
  and the detector are each tested, and the replay test runs them together.
- Still to do: Brian's Time Profiler capture against the 4.9 s / 12 min baseline.
- `/code-review`: fixed a clock set back holding empty frames (negative gap now counts as time passed). Declined: the
  throttle confirms a pass ~0.1–0.4 s later, which slightly widens the existing window in which a newly picked-up car
  reuses a departed car's slot and the two merge into one pass. The cause is slot reuse in `VariaRadarClient`.

---

## #783 — Watch Live Activity draws a light grey card

- [x] Cause: `LockScreenCard` resolves `cyBgPrimary` into a fixed tint in the **phone's** scheme; the Watch resolves the
  text's asset colors in its own dark scheme. Phone in light → white text on a light grey card (Brian's photos).
- [x] Fix: the `.small` family (Watch Smart Stack, CarPlay) takes the dark scheme for both the tint and the content, as
  the island does. Lock Screen (`.medium`) unchanged.
- [x] Build passes.
- [x] Brian: checked on the Watch ("works good").
- [x] Live Activity suites (small, Lock Screen, island, contrast): 35 passed, 0 failed.
- Snapshot tests unaffected: `RideSmallActivitySnapshotTests` already draw the tile dark on black.

---

## #787 — EntitlementsClient: trial clock, StoreKit unlock, mock clients

Branch `feat/787-entitlements-client` from `feat/monetization-main`; PR targets `feat/monetization-main`.

### Plan

- [x] `Clients/Entitlements/EntitlementsClient.swift`: the §7 client (`state`, `updates`, `purchase`, `restore`,
      `recordFirstRide`) + `EntitlementState`, `Limits`, `GatedFeature`; mocks `.trial(days:)`, `.free`, `.unlocked`;
      `hasFullAccess` (trial or unlocked) is what gates read
- [x] `TrialClock` (pure): 28 calendar days, day 1 = the first ride's day; day 28 → `.trial(daysRemaining: 1)`,
      day 29 → `.free`; the AppTransaction fallback rule as a pure function
- [x] `TrialStartStore`: iCloud KVS + synchronizable Keychain item (own service, not `KeychainClient`'s
      this-device-only OAuth items); read = earliest of the two, write both, heal a missing side
- [x] Live client: StoreKit 2 `currentEntitlements` / `Transaction.updates` for `xyz.acmeapps.ride.lifetime`
      (verified, not revoked, family-shared counts); unlock wins; `updates` also fires on a KVS external change and
      at the day change. Built from injectable parts so tests run without StoreKit
- [x] `Lifetime.storekit` + scheme StoreKit configuration; `com.apple.developer.ubiquity-kvstore-identifier`
- [x] Ride history for the fallback: reuses `PersistenceClient.fetchRides` (no new query)
- [x] `AppFeature`: holds `entitlement`, one `updates` subscription; `recordFirstRide` on a fresh ride's start
- [x] `ActiveRideFeature.State.hasFullAccess`: set at ride start, upgrade-only (an unlock mid-ride applies, an
      expiry or refund waits for the next ride); a resumed ride is evaluated at its `startedAt`
- [x] Settings → Debug (`#if DEBUG`): Set trial day / Expire trial / Reset
- [x] Tests: §8's trial/unlock/refund/restore lines, mid-ride expiry, fallback (routes: see Review)
- [x] Brian: ran on device ("good", 2026-12-25)
- [x] Full `CyclometerTests`: 4,065 passed, 1 failed (`RideDashboardSnapshotTests/testRideDashboardRiding` dark, on a parallel clone; passes alone: glass flake, #666), 9 skipped, 12 expected failures

### Review

- New suites: `TrialClockTests`, `TrialStartStoreTests`, `EntitlementsModelTests`, `AppEntitlementTests`: 55 passed.
- Client API adds two closures beyond §7: `fullAccessAtRideStart` (resumed rides) and `debugSetTrialDay`.
- Not covered by tests: the live StoreKit / KVS / Keychain glue (`Sources.live`, `TrialStartStore.Slot.keyValueStore/.keychain`).
  The device run covers them.
- Routes have no gate to test yet: `GatedFeature` has no routes case and nothing in Routes reads the client.

---

## #788 — Paywall sheet (2026-12-25)

Branch `feat/788-paywall-sheet` → PR into `feat/monetization-main`.

### Plan

- [x] `EntitlementsClient.displayPrice` (StoreKit `Product.displayPrice`; never hard-coded); `restore` maps a
      cancelled sign-in to `CancellationError`
- [x] `GatedFeature+Paywall`: §5 headline per case, the "also included" rows (all cases minus the trigger)
- [x] `PaywallFeature`: price load + retry; purchase (unlocked → dismiss, cancelled → stay, pending → note,
      throw → alert); restore (unlocked → dismiss, nothing found / failed → alert, cancelled → silent); an update to
      `.unlocked` dismisses
- [x] `PaywallView`: hero + list, CTA pinned at the bottom, `.sheetCloseButton()`; previews
- [x] Settings → Debug → Show Paywall (debug builds only)
- [x] UX.md S23, TCA.md §4/§8, Monetization.md §7
- [x] Brian runs it on the sim ("looks good", 2026-12-25); AR glasses row dropped at his ask
- [x] Product name on the paywall is "Acme Ride", not §5's "Cyclometer" (Brian, 2026-12-25)
- [x] Tests: `PaywallFeatureTests`, `GatedFeaturePaywallTests`, `EntitlementsModelTests` (price), snapshot (radar)
- [x] Full `CyclometerTests`: 4,090 passed, 2 failed (`RideDashboardSnapshotTests` Riding and PausedSensorMissing: glass flake, #666; both pass alone)

### Review

- New suites: `PaywallFeatureTests` (12), `GatedFeaturePaywallTests` (14 cases), `PaywallSheetSnapshotTests` (light + dark,
  recorded alone on the test simulator); `EntitlementsModelTests` gains the price test.
- Beyond the issue: `EntitlementsClient.displayPrice` (no price read existed); a cancelled restore sign-in is silent;
  Settings → Debug → Show Paywall; product name "Acme Ride" not "Cyclometer"; AR glasses not listed (no AR support yet).
- Undoing a test purchase: Xcode → Debug → StoreKit → Manage Transactions → Refund or Delete. No in-app control.
- Not covered by tests: the live `displayPrice` / `restore` StoreKit glue (`Sources.live`); Brian's sim run covers them.

---

## #793 — Apple Health deferral and unlock backfill (2026-12-26)

Branch `feat/793-health-deferral` → PR into `feat/monetization-main`.

### Plan

- [x] Schema 1.1.10 `Ride.isHealthWorkoutDeferred`; `HealthWorkoutStatus` (none, owed, deferred) replaces the Bool on
      `finalizeRide` and `setHealthWorkoutOwed`; count and owe-all calls on `PersistenceClient`
- [x] `RideHealthWorkout.status`: owed or deferred, for the ride-end save, the launch close-out and S10's close
- [x] `AppFeature`: the offer on unlock, asked once (`AppPreferences.hasAnsweredHealthBackfillOffer`), after the
      paywall, a ride or S10 has closed
- [x] Settings → Accounts: Add N Rides to Apple Health, only with full access (Brian)
- [x] DataModel, Monetization, UX, TCA; S15's capsules added to #667 (Brian)
- [x] S10 Sync To locked while Free (from #667, at Brian's ask): lock + clear bordered capsule, tap opens the paywall,
      nothing queued
- [x] Brian runs it on the simulator ("verified", 2026-12-26)
- [x] Tests, then the full suite: 4,129 passed, 0 failed, 9 skipped (`StravaLiveTests`), 12 expected failures

### Review

- New suite `HealthBackfillOfferTests`; added cases in `PersistenceClientTests`, `RideHealthWorkoutTests`,
  `RideSummaryPresentationTests`, `RideSummaryFeatureTests`, `RideSchemaMigrationTests`; two snapshots (Settings row,
  S10 Sync To locked), light + dark, on the test simulator.
- A ride begun in the trial that runs out mid-ride is owed, not deferred, and its S10 stays unlocked.
- Known limit: with Workouts sharing off in Health, added rides stay owed until it's allowed, as before (#277).
- Still in #667: S15's capsules and S14's Sync swipe.
- `/code-review` fixes: the offer waits for a tab's sheet or alert instead of closing it, and for a delete in flight;
  Start Ride replaces it; the ride's own access decides owed or deferred, so a Finish's save never waits on
  StoreKit; a workout written later carries the calories stored at the finish.
- After the fixes: 4,135 passed, 1 failed (`testRideDashboardBanner`: glass flake, #666; its suite passes alone).

---

## #667 — Services and Apple Health locked while Free (2026-12-26)

Branch `feat/667-services-locked` → PR into `feat/monetization-main`.

### Plan

- [x] `@Shared(.entitlement)`, written by `AppFeature`, for screens no parent hands it to
- [x] S15: unsent capsules lock (Brian); a tap or Retry opens the paywall
- [x] S14's Sync swipe and S12.1's Connect, Reconnect, Sign In Again and Retry open the paywall
- [x] Strava routes behind the paywall (Brian): no Strava tab on S19 or S05.2, no link from S15; segments hidden too
- [x] A Strava route shared while Free opens the paywall, then the route once unlocked
- [x] Queued uploads finish after the trial ends (Brian), so `SyncQueueFeature` has no gate
- [x] UX, Monetization, TCA
- [x] Brian runs it on the simulator ("verified", 2026-12-26)
- [x] Tests, then the full suite: 4,180 passed, 0 failed, 9 skipped (`StravaLiveTests`), 12 expected failures

### Review

- Tests added to the existing suites for S14, S15, S12.1, S19, S05.2, the shared route, the intents and the upload
  queue; one new snapshot (S15's locked row), light + dark.
- Wider than the issue: Strava's routes and segments. Narrower: a queued upload finishes after the trial.
- A shared Strava route is dropped while Free under the Start Sheet or a sheet with unsaved edits.
- `/code-review` of #801 raised six findings, all fixed but one part: a Strava route already in the Start Sheet
  as the trial ends stays usable for that ride.
- The first full run ended with an incomplete result bundle and no app crash; the rerun passed.

---

## #790 — Radar pairing paywall (2026-12-26)

Branch `feat/790-radar-pairing-paywall` → PR into `feat/monetization-main`.

The 3-sensor limit can't be reached (one sensor per role: heart rate, speed, cadence), so it moves to a follow-up
issue (Brian).

### Plan

- [x] S11 and S02: Pair on a radar while Free opens the paywall; a paired radar shows a lock and "Unlock to use"
- [x] Presentations from outside the tab close the new paywall
- [x] "Unlimited sensors" leaves the paywall's list (Brian)
- [x] UX, Monetization (TCA.md has no per-feature entry to change)
- [x] Brian runs it: found that a purchase could leave the app Free; fixed, and his second run was good
- [x] Follow-up issue #802; #790's title and criteria trimmed
- [x] Tests, then the full suite

### Review

- A purchase left the app Free until a paywall was opened again: the state after it came from StoreKit's
  `currentEntitlements`, which can lag the purchase. `EntitlementsModel` now counts a verified unlock at once, until
  StoreKit lists it or it's refunded. This applied to every lock, not only radar.
- An incremental `build-for-testing` succeeded without recompiling the edited tests, so the first run was of the old
  ones. A build in its own derived data, without the compile cache, had them.
- `/code-review` of #805, two fixed: a resumed first ride records the trial's start if the kill came before it was
  stored, and a combo sensor's role choice no longer claims its radar while Free. One left for Brian: how a trial
  start adopted from the purchase date gives way to a real one arriving later from iCloud.

---

## #806 — A late trial start replaces the fallback (2026-12-27)

Branch `fix/806-late-trial-start` → PR into `feat/monetization-main`.

### Plan

- [x] The adopted purchase date goes in its own slot (`Sources.fallbackStart`, a this-device-only Keychain item), never in KVS
      or the synced Keychain item
- [x] A real start is read first, so it wins whenever it arrives; two real starts still resolve to the earlier
- [x] Settings → Debug (Reset or a set day) clears the stand-in
- [x] Monetization.md §3 "Fallback"
- [x] Tests: late start, later launch without a purchase date, nothing written to the synced store, Reset

### Review

- The state is also re-read as the app comes forward: iCloud Keychain delivers a start without a notification, so
  with iCloud Drive off nothing would have noticed it until the day turned.
- Until the real start arrives, a new iPhone still reads as Free. That's the fallback working as specified.
- Not covered by tests: iCloud's real delivery to a new iPhone.
- `/code-review` fix: the stand-in was in UserDefaults, which a deleted app takes with it, so a reinstall started
  the trial again. It's now a this-device-only Keychain item, as it survived a reinstall before #806.
- `/code-review` fix, from #788: a purchase StoreKit couldn't verify showed "You haven't been charged". The App Store
  has taken it by then, so it now has its own alert (UX.md §S23; the wording is new, for Brian to check).
- Full suite: 4,201 passed, 0 failed, 9 skipped (`StravaLiveTests`), 12 expected failures.
- After the `/code-review` fixes, on one simulator without parallel clones: 4,194 passed, 7 failed, all
  `StartSheetSnapshotTests` (content drawn lower than its reference); the suite passes alone.
- Rerun with yesterday's leftover simulator clones shut down, on parallel clones: 4,204 passed, 0 failed, 9 skipped,
  12 expected failures. The one "not run" is `sheetOpenClearsTheRoute`'s random `UUID()` argument, listed under an id
  that differs from the one that ran and passed. Why the seven failed on one simulator isn't confirmed.

---

## Trainer rides on Strava, and telling the rider when Strava is disconnected (2026-12-27)

Branch `fix/strava-reconnect-and-trainer` → PR into `feat/monetization-main`.

### Plan

- [x] `IndoorRide`: wheel sensor ≥ 500 m with trusted GPS inside 75 m; `trainer=1` on the upload
- [x] Alert "Ride Not Sent to Strava" when Strava refuses the account, once nothing else is up; Reconnect opens S12.1
- [x] S15's Synced To draws a ride waiting on a reconnect as unsent, with Reconnect
- [x] Finish Ride with Strava already disconnected queues the ride when the last choice was to send
- [x] PRD.md §8.12, UX.md §S10 and §S15
- [x] Brian ran it on the phone: worked
- [x] Full `CyclometerTests`, new snapshot references recorded
- [x] `/code-review`: five findings fixed, and "Don't Send" on the alert for a rider who revoked access on purpose (Brian)

### Review

- Full suite, before the review fixes: 4,233 passed, 0 failed, 9 skipped (`StravaLiveTests`), 12 expected failures.
- Full suite with "Don't Send": 4,243 passed, 1 failed, 9 skipped, 12 expected failures. The failure,
  `testRideDashboardBanner` in light, passed when its suite was rerun; its image wasn't kept, so the cause isn't confirmed.
- "Don't Send" drops only `pending` rides. One Strava may already have keeps its record, which stops a second copy.
- The rider disconnecting Strava themselves mid-upload raises no alert; only Strava dropping the account does.
- Rides already on Strava aren't changed: Indoor Cycling is ticked there by hand.

---

## #791 — Dashboard pages beyond 1 are obscured while Free (2026-12-28)

Branch `feat/791-obscured-pages` → PR into `feat/monetization-main`.

### Plan

- [x] `obscuredPageIDs` from the ride's `hasFullAccess`; the layout is never touched
- [x] `ObscuredDashboardPage`: the page blurred under the offer
- [x] Paywall from the offer's Unlock, S07's Add on an obscured page, and S08's Empty page (over S08)
- [x] Auto-end waits for the paywall; End Ride counts it as a dashboard sheet
- [x] UX.md §S05, §S07, §S08, §S23; Monetization.md §4; TCA.md
- [x] Simulator: blur over the live map, all three paywall routes, pages back mid-ride
- [x] Handed to Brian to try: "Looks good"
- [x] Full `CyclometerTests`

### Review

- Full suite (with `CyclometerUITests`): 4,257 passed, 0 failed, 9 skipped (`StravaLiveTests`), 12 expected failures.
- The blur stays at Sketch's 14 pt, where a 2×2 speed number is still just readable.
- `accessibilityHidden` on the blurred page didn't hide its cells: each cell sets its own `false`, and that wins. The
  cells read `isDashboardPageObscured` instead, and a test pins it.
- Not checked: Reduce Transparency, iPhone Duo two-up, text above AX3, a real purchase mid-ride.
- `/code-review` fix: with two pages side by side, Add opened the paywall when the rider had been on page 2 before
  unfolding. It now goes to page 1, the live one. Not tried on an iPhone Duo simulator.
- `/code-review`, open for Brian: with the ride minimized, auto-end closes a paywall opened from a tab, even
  mid-purchase. That was so before #791; UX.md §S23 now says it.
- Full suite after the fix: 4,259 passed, 0 failed, 9 skipped, 12 expected failures.

---

## Auto-end waits for a purchase in a tab's paywall (2026-12-28)

Branch `fix/auto-end-tab-purchase` → PR into `feat/monetization-main`. From #811's review; Brian chose to hold
only while a purchase or restore is running.

### Plan

- [x] `PaywallFeature.State.isBusy`: a purchase or restore running, or its alert still up
- [x] `isFinishAlertBlocked` counts a busy paywall on any tab; an idle one still closes
- [x] Tests for all eight places a tab can show the paywall; UX.md §S23
- [x] Brian ran it: works
- [x] Full `CyclometerTests`

### Review

- Full suite (with `CyclometerUITests`): 4,268 passed, 0 failed, 9 skipped (`StravaLiveTests`), 12 expected failures.
- The alert counts because auto-end tries again every second: it would close the alert as it appeared.
- A purchase waiting on Ask to Buy doesn't hold auto-end: approval can take days, and the unlock arrives by itself.
- Siri's End Ride still closes the paywall, even mid-purchase: the rider asked for it.
- `/code-review` found nothing in the auto-end change, and three bugs in #809's "Ride Not Sent to Strava" alert, fixed here:
  - Siri's Start Ride with a route, at a cold launch with the alert due, left the Start Sheet set but not showing, and
    Start Ride dead until a relaunch. The alert now waits until the sheet has closed.
  - While Free, a route shared from Strava was lost under the alert. It now waits for the answer.
  - The alert could show with no ride waiting. It now checks the queue first.
- Full suite after the fixes: 4,275 passed, 0 failed, 9 skipped, 12 expected failures.

---

## #792: Radar and weather locked while Free (2026-12-28)

Branch `feat/792-radar-weather-locks` → PR into `feat/monetization-main`. Brian chose: one locked row on S05.1 and
S20; Weather not listed in S08; S15 keeps recorded weather; the radar's rows in S05.1 and the Sensors sheet lock too.

### Plan

- [x] UX.md, Monetization.md §4 and §5, TCA.md
- [x] Ride: weather, radar alerts, passes and link-loss haptic gated on the ride's `hasFullAccess`
- [x] W7 and W10 locks; S08 listing; Sensors sheet and button
- [x] S05.1, S20 and S15: no WeatherKit call while Free; locked rows and paywall
- [x] Tests, snapshots, previews
- [x] Simulator run: replaced by Brian's run on his iPhone, with the Varia
- [x] Handed to Brian to try: the locks pass. Unlocking from Pair in Settings → Sensors didn't pair the radar
- [x] An unlock from Pair finishes the pairing (S11, S02)
- [x] Brian tries Pair → unlock again: works
- [x] Full `CyclometerTests`

### Review

- One gate on the ride's location fixes stops its weather calls: rain ahead and the wind map need a forecast first.
- Outside a ride, each WeatherKit call asks `EntitlementsClient.state()` first. The shared entitlement is a guess at launch.
- If a resumed ride turns out to be Free, the next radar frame clears the car and stops its tone. Danger would otherwise repeat for good.
- Unlocking from Pair now pairs the radar (Brian: an unlock finishes the action that opened the paywall). It waits for the
  sheet to be gone, so the replace-or-cancel alert can show. Five other triggers still need the second tap: #814.
- Known limit: a Free ride killed and relaunched has full access until the entitlement answers, so a fix in that gap can
  fetch one forecast and up to 8 route points.
- Full suite: 4,331 run, 0 failed, 9 skipped, 12 expected failures.
- `/code-review` found two bugs, both fixed:
  - With another radar paired and a ride waiting for Apple Health, the Health alert opened as the paywall closed, over the
    "replace?" alert. Neither showed, and Start Ride stayed dead until a relaunch. The Health alert now waits for the pairing.
  - A resumed Free ride could be saved with 0 passes instead of no radar.
- Full suite after the fixes: 4,318 passed, 0 failed, 9 skipped, 12 expected failures.

---

## #814: An unlock finishes the action that opened the paywall (2026-12-29)

Branch `fix/814-unlock-finishes-action` → PR into `feat/monetization-main`. The rule is Brian's; #792 did Pair and weather.

### Plan

- [x] S12.1, S14, S15, S10, S07 and S08: remember the tap, finish it once the paywall has closed on an unlock
- [x] App alerts wait for the remembered tap and for Strava's sign-in; the Health question doesn't count a ride S15 just added
- [x] UX.md, Monetization.md §5
- [x] Tests for each trigger, unlocked and closed without unlocking
- [x] Brian tries it on his iPhone: works
- [x] Full `CyclometerTests`

### Review

- Each screen remembers the tap that opened its paywall, and asks `EntitlementsClient.state()` once the paywall has closed.
  The shared entitlement can still say Free then, so finishing the tap doesn't go back through the gate.
- Closing without unlocking forgets the tap, so a later unlock doesn't revive it.
- S10 turns the tapped destination on for the ride even if it was last left off.
- Known limit: if S10's unsaved-track alert appears as the paywall closes, Strava's sign-in isn't opened over it. The
  capsule reads Reconnect.
- Full suite: 4,370 run, 0 failed, 9 skipped, 12 expected failures.
- `/code-review` found three timing bugs, all fixed:
  - Finish Ride tapped on S10 before the unlock's answer left the ride unsent.
  - Auto-end could fire as the dashboard's paywall slid away, and its Finish alert forgot the Add.
  - With the ride minimized, auto-end could drop a tab's tap, or open the dashboard under Strava's sign-in.
- Full suite after the fixes: 4,380 run, 0 failed, 9 skipped, 12 expected failures.

---

## #789: Trial UI — Settings row, Rides banner, day-29 sheet (2026-12-29)

Branch `feat/789-trial-ui` → PR into `feat/monetization-main`. Brian chose: the row stays while Free; the paywall's
headline is "Get everything in Acme Ride"; the banner is pinned under the title.

### Plan

- [x] Paywall with no trigger
- [x] Settings row, Rides banner, S24
- [x] UX.md, Monetization.md, TCA.md
- [x] Simulator run
- [x] Brian tries it on his iPhone
- [x] Tests and snapshots
- [x] Full `CyclometerTests`

### Review

- Full run: 4,408 passed, 3 failed, all in `RideSummaryPresentationTests`, which check every state change and didn't
  expect `isSummaryClosing` on a plain S10 close. Expectations updated; that suite then passed 29 of 29.
- Existing snapshot references unchanged. 11 new ones.

---

## #800: Starting a ride leaves the app's navigation where it was (2026-12-26)

- [x] `presentActiveRide` no longer selects the Rides tab
- [x] What the tab switch was hiding: Settings entries commit at ride start; the S20 on screen reloads after S10;
      the Routes map stops tracking, and pairing scans stop, under the dashboard
- [x] Tests: tab kept from all three tabs, Settings entries, S20 reload, scans under the dashboard
- [ ] On device: map dot and following come back on minimize; minimize and finish animations from Routes and Settings

**Review.** Full suite: 4,015 passed, 2 failed, 1 without a result. The failures were `RideLockScreenSnapshotTests`' live
timer drawn at 0:01 instead of 0:00 on a slow render. Both suites involved passed when rerun (34 tests).
Opening a ride from Spotlight still shows the Rides tab, on purpose (#529).

---

## #797: Dashboard buttons in the side column on iPhone Duo

- [x] `RideControlsColumn` (pure): the side safe area, when a button fits in it; otherwise the bottom row
- [x] `RideControls` stacks vertically there; Finish above Resume, so Resume takes Pause's place
- [x] Edit mode keeps the status bar there, so the grid no longer widens into the column (Brian: "edit mode should not
      take that space"; the known gap left by #747 PR B)
- [x] UX.md §S05
- [x] Add and Done move into the column too, above the ride controls (Brian)
- [x] Brian ran it on the Duo simulator (looks good)
- [x] Full suite: 4,020 passed, 0 failed, 9 skipped, 12 expected failures; no snapshot reference changed
- [x] Review fix: another app's Live Activity pushes the status icons down the column, onto Add when editing while paused
      with a sensor missing. The stack's gaps now tighten when the full ones don't fit (`DashboardSideControls`)
- [x] Review: Sensors showing or hiding moved Pause, Resume and Finish. Its place is now always kept (Brian's choice)
- [x] Full suite after the review changes: 4,023 passed, 0 failed, 9 skipped, 12 expected failures

---

# #655: App Store screenshots from a replayed ride

The real app on a simulator, fed the hero ride in `assets/app-store/ride/`, captured by a script. Output is raw
captures; Sketch adds frames and captions.

- [x] Sync `main` into `feat/monetization-main` (#824)
- [x] Replay code in `Cyclometer/Cyclometer/Replay/`, simulator Debug builds only
- [x] First `cruise` capture on iPhone, page 1
- [x] Map heading-up: a replay-only camera, as the simulator has no compass
- [x] `cruise` moved to 7568 s: level road, zone 2
- [x] iPhone Duo: fold state, both displays, image sizes
- [x] `radar`, `climb`, page 2, then Add Widget, Start, Ride Details, Route Details
- [x] `scripts/app-store-screenshots.sh`, iPhone then Duo
- [x] Brian approved the screens and moments
- [x] Page 2: Ascent and Descent instead of a second Heart Rate Zones (Brian); Distance Remaining takes Ascent's old place
- [x] Unit tests (`ReplayTests`), Release build free of replay code and GPX, `assets/TCA.md` §8
- [x] Replay time moves with the main thread: on a busy Mac, two ride ticks landed at once and a zone lost 2 s
- [x] Full suite: 4,437 passed, 1 failed, 10 skipped, 12 expected failures. The failure, `testRideDashboardObscured`
      (light), is off by at most 2 of 255 and passes when rerun (#666 likely). No reference changed
- [ ] PR, merged with a **merge commit**: #824 was squashed, so `feat/monetization-main` has `main`'s changes but not its
      history. This branch carries the real merge

---

## #813: Rides list grouped by date (2026-12-30)

- [x] `RideListSections.swift`: period boundaries from `RidePeriod`, sections derived from the flat list
- [x] `RidesFeature`: `periods` set by each read, and again on `appBecameActive` from `AppFeature`
- [x] `RidesView`: a `Section` per group
- [x] UX.md §S14, TCA.md §8
- [x] Tests written: `RideListSectionsTests`, `RidesFeatureTests`, `AppFeatureTests`, snapshot fixture
- [x] No line under a group's last ride (Brian)
- [x] Brian approved the look
- [x] Re-recorded `populated` and `tracks-unavailable`; `empty` and `history-unavailable` unchanged
- [x] Full suite: 3,414 passed, 0 failed, 9 skipped, 12 expected failures (parameterised tests counted once)
- [ ] VoiceOver reads the headers as headings: expected from the system header, not checked
- [x] After this reaches `feat/monetization-main`: re-record `trial-banner` there. Full suite after the merge: 4,454
      passed, 10 skipped, 12 expected failures; the only failure was `trial-banner`, which passes re-recorded
- [x] Review: a list left open past midnight kept the old day's groups under rows that had moved on. `dayChanged` regroups it

---

## #818: Ride stats on `RideEntity` (2027-01-01)

- [x] `RideListSummary`, `listSummary`, `RideEntity`: eight new values, nil when not recorded
- [x] `saveRideFinishStats` reindexes the ride
- [x] PRD §8.11, §8.12 OQ-S6, §12
- [x] Tests written: `RideEntityQueryTests`, `PersistenceClientTests`, `SpotlightIndexingTests`
- [x] Brian checked it on device
- [x] Full suite: 4,458 passed, 0 failed, 9 skipped, 12 expected failures
- [x] Review: Max Speed was 0, not nil, on a ride whose every max reading was refused. Fixed, with a test

---

## #819: Siri's ride cards show only a title (2027-01-01)

- [x] Cause: the framework indexes an entity's subtitle as `kMDItemSubtitle` and leaves `contentDescription`, the line
      Spotlight draws, empty. Routes too
- [x] `RideEntity`, `RouteEntity`: `attributeSet` sets `contentDescription`; a ride's subtitle gains elevation
- [x] Map thumbnail as the image: lazy for live reads. Indexing doesn't run the lazy closure, so `EntitySearchIndex`
      reads the image itself, 50 rides at a time
- [x] `saveRideMapThumbnail` reindexes the ride
- [x] Index entries expired after a month, and a launch doesn't rebuild an index whose stamp matches. Written as
      items with `expirationDate = .distantFuture`; both delete calls still remove them (checked on the simulator)
- [x] PRD §8.11, §12
- [x] Brian checked it on device: Spotlight, Siri, Shortcuts, a tap, a new ride, a delete
- [x] Rebuild on Brian's library: 23 rides in 0.28 s, 0.004 s of it reading images. Timing code removed
- [x] Tests: seven new. Full suite: 4,467 passed, 1 failed, 10 skipped, 12 expected failures. The failure,
      `testRideDashboardBanner` (light), is invisible by eye and passes when rerun (#666 likely). No reference changed
- [x] Cause recorded in the issue. No Feedback needed: Siri shows the subtitle once it's indexed this way
- [x] Review: an index lost in a restore, or built from history's stand-in (#206), kept a matching stamp and was never
      rebuilt. A launch now also rebuilds when the last full rebuild is over a week old. Five new test cases.
      Full suite: 4,473 passed, 0 failed, 10 skipped, 12 expected failures

---

## #820: Elevation in ride totals (2027-01-01)

- [x] `RideTotals`: ascent summed over the rides that recorded it, and how many did
- [x] `GetRideTotalsIntent`: `metric` parameter, default summary, so saved shortcuts are unchanged
- [x] Dialogs for distance, time and elevation gain; rides without altitude disclosed
- [x] `CyclometerShortcuts`: "How much have I climbed <period> in Acme Ride", preset to elevation gain
- [x] PRD §8.11
- [x] Tests written: `RideQueryTests`
- [x] Brian checked it on device: the new phrase, all six periods in Shortcuts, Pause / Resume / End / Start phrases
- [x] Full suite: 4,481 passed, 0 failed, 10 skipped, 12 expected failures

---

## #831: Indoor rides show an icon, not a map, in the Ride list (2027-01-01)

- [x] `Ride.isIndoor`, nil until checked; `IndoorRide.backfill` after a Finish and at launch
- [x] `RideRow`: `figure.indoor.cycle` instead of the map thumbnail
- [x] Ride Detail: no map header for an indoor ride, so the page starts under the toolbar (Brian)
- [x] Ride Summary: no map row for an indoor ride (Brian)
- [x] Ride Detail and Ride Summary: no Ascent, Descent, Vehicle Passes or Route for an indoor ride (Brian), nor
      Ride Detail's Elevation section and the elevation shading behind its charts
- [x] UX.md §S10, §S14 and §S15, DataModel.md §3.1 and §9
- [x] Brian checked it on device
- [x] Tests: `IndoorRideTests`, `PersistenceClientTests`, `RideSchemaMigrationTests`, `RidesFeatureTests`,
      `AppFeatureTests`, `RidesSnapshotTests`, `RideDetailFeatureTests`, `RideDetailEditTests`,
      `RideSummaryFeatureTests`
- [x] Review fix: Siri's climbing total leaves indoor rides out (`RideTotals`, `RideQueryTests`, PRD §8.11)
- [x] Spotlight, Siri and Shortcuts: `RideEntity` has no elevation, route or vehicle passes for an indoor ride, and it is
      indexed again once found to be indoor (Brian)
- [x] Full suite: 4,498 passed, 0 failed, 10 skipped, 12 expected failures

---

## #770: The 2×1 Heart Rate widget shows the zone (2027-01-02)

- [x] `HeartRateWidget`: a "Zone" small hero with its colour dot (Brian) left of Avg at 2×1, "—" with no reading
- [x] UX.md §W4
- [x] Previews checked: live, no reading, largest text size
- [x] Zone gives way at text sizes too large to fit it, rather than truncating the heart rate
- [x] Brian checked it
- [x] References re-recorded: `HeartRateWidgetSnapshotTests` (4, and 1 new for the largest text size),
      `AddWidgetSheetSnapshotTests` (2)
- [x] Full suite: 4,499 passed, 0 failed, 10 skipped, 12 expected failures
