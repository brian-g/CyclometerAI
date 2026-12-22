# Lessons

Patterns to avoid repeating. Added after a correction from Brian.

---

## Don't grow scope into UI the issue didn't ask for (2026-08-17, #96)

**What happened.** Issue #96's title said "manual entry", so I proposed adding max/resting HR entry
fields to the S12 Settings screen. Brian: "Why is the scope increasing to include resting and max
heart rates into the UI? These are not needed now at all."

**Why I was wrong.** The issue body said "Blocks the S12 HR Zones section" and a separate issue
(#103) owned that section. "Manual entry" described where the *values come from* — manually sourced
rather than read from HealthKit — not a screen to build. Checking the specs would have settled it:
UX.md §S03, the only screen that ever collected these, is marked **Cut**, and §S12's actual controls
are steppers on zone boundaries, not HR fields.

**Rule.** Before proposing UI for a foundation issue, find the issue that owns the screen. If one
exists, the seam is already drawn — build to it, don't cross it. Read the phase/status line of any
UX screen before assuming it's a place to put things.

---

## Framework-owned data should be read, not copied (2026-08-17, #96)

**What happened.** I planned to persist resting HR, max HR and date of birth per the spec. Brian:
"My assumption is that none of these need to be stored by this app. They should only be read as
needed from HealthKit."

**Why he was right, and where it needed qualifying.** Resting HR and date of birth are genuine
HealthKit types, and resting HR is rewritten daily by an Apple Watch — an app-owned copy is stale by
construction. But **HealthKit has no max-heart-rate type**, so that one field genuinely needs local
storage. The answer was neither "store everything" nor "store nothing": store *overrides only*, and
resolve `override ?? framework ?? default` at read time.

Two things I should have caught before writing the plan: PRD §8.5 had said "app-stored values are
always considered overrides" since v0.2 — the DataModel entity shape had never matched its own PRD —
and I had already read `HealthKitClient.fetchMaxHeartRate` without asking what it would query.

**Rule.** When a spec says to persist something a system framework also owns, check what the
framework actually exposes *before* planning the schema — a stub named `fetchMaxHeartRate` is not
evidence the API exists. Then ask which side owns the truth. Prefer resolution at read time over a
synced copy. And when two specs disagree, the one describing *behaviour* (PRD) usually caught the
intent that the one describing *shape* (DataModel) lost.

---

## When a sweep test fails, fix the model, don't narrow the sweep (2026-08-17, #96)

**What happened.** A round-trip test over every valid HR profile failed at heart-rate reserves ≤ 7,
where the zone arithmetic collapses two boundaries onto one bpm. The easy fix was to restrict the
sweep. The right fix was a validation rule (`minimumHRReserve = 8`) making those profiles
unrepresentable, with the sweep then derived from what validation admits.

**Rule.** A property test failing at an edge is evidence about the model, not about the test. Fix the
model so the edge is unreachable, then tie the test's range to the model's own constraint — so
widening it later fails loudly instead of silently re-admitting the bug.

---

## A per-test deadline can't guard against the thing that trips it (2026-08-18, #98)

**What happened.** CI went red on #98 and Brian flagged it — "once again". It was not #98's fault:
`main` and `feat/97` were already failing the same way. Three runs, three *different* arbitrary tests
from `VariaRadarIntegrationTests`, each dying at exactly 60.000s — the `.timeLimit(.minutes(1))` that
#97 had added to the BLE integration suites a few hours earlier. The last green `main` predates that
merge.

**Why the obvious fix was wrong.** My first instinct was to raise the limit to 5 or 10 minutes. The
repo had already disproved that: #117 left a note in `PermissionsClientTests` recording a stalled CI
simulator clone where `isGranted()` — a pure enum switch with no I/O — took 90s once and **544s on a
passing run**. No threshold survives that. A deadline evaluated inside the run is subject to the exact
contention it is meant to guard against, so it kills tests that were merely delayed.

Worse, Swift Testing **aborts the whole run** when one case trips a `.timeLimit`, so every test
scheduled after it silently never runs. That bit me twice locally the same day: I read a green-looking
list that simply hadn't executed the tests I cared about, and nearly concluded a fix was verified when
its test hadn't run at all.

**Rules.**
- Don't bound a test with a deadline when the thing that could stall it is the runner, not the code.
  Put the bound where it has no coupling to the contention — a CI job `timeout-minutes`.
- A `.timeLimit` is only defensible when a hang can come *from the code alone*, and even then ask what
  it buys over a hang that is obvious locally in a second.
- Before trusting a green test list, check the tests you care about are actually *in* it. `grep` for
  them by name. An aborted run looks like a passing one if you only read the summary.
- Before reaching for a fix on a CI failure, check whether `main` is already red. Three commands —
  `gh run list`, then `--log-failed` on your branch and on `main` — separate "my regression" from
  "pre-existing" and stop you debugging your own diff for nothing.


---

## A blank snapshot reference is a test that can never fail (2026-08-19, #100 follow-on)

**What happened.** I added a full-screen snapshot suite for the Start sheet, recorded it, and the run
"succeeded" — six PNGs on disk, second run green. The references were solid white rectangles. Nothing was
being pinned, and the suite would have stayed green through any change to the screen.

**Why.** `StartSheetView`'s `.toolbar` renders blank inside a `UIHostingController`. A ladder settled it in
one run: a plain `NavigationStack` + `List` renders; adding the sheet's `.topBarLeading` /
`.topBarTrailing` items blanks the entire image. Not a bug in the change under test — a limit of the
harness. The fix was to snapshot the row that actually changed (`SensorStatusRow`, made internal) rather
than the screen around it.

**Rules.**
- After recording a new snapshot reference, **look at the image**. "It recorded and the second run passed"
  proves the render is *stable*, not that it rendered anything. A cheap programmatic guard is the count of
  distinct bytes in the decompressed IDAT — 1 means one flat colour.
- When a snapshot comes out empty, bisect the view with a ladder in a single run rather than theorising
  about the harness. Two or three `assertSnapshot` calls of progressively fuller views name the culprit
  immediately.
- Prefer snapshotting the component that changed over the screen that contains it. It renders more
  reliably, it fails for the right reason, and it matches how the rest of this repo's suites are built.


## `-only-testing` with a Swift Testing function name silently runs nothing (2026-08-19)

**What happened.** To prove a new regression test actually caught the bug, I reverted the fix and ran
`-only-testing:CyclometerTests/BLEHRIntegrationTests/batteryReadRefreshesTheDeviceList`. It exited **0** in
seconds. For a moment that read as "the test passes without the fix, so it proves nothing". The truth was
worse and better: the filter matched no test at all, `xcodebuild` ran zero cases, and zero failures is a
successful run. Filtering to the whole suite instead reproduced the hang immediately.

**Rules.**
- A filtered `xcodebuild test` that exits 0 proves nothing until you check the case *count*.
  `grep -cE '^Test case' <log>` — zero means the filter, not the code.
- Verify a regression test by reverting the fix, not by reasoning about it. Both directions need the same
  count check.

## Ask what a constraint costs before offering it as an option (2026-08-19)

**What happened.** The Start sheet showed no status for paired sensors. I found that nothing scans while the
sheet is open, and offered Brian three ways to word a badge that would therefore always read "not connected"
— with "make the sheet scan" as one option among them. He picked a wording, and the result was a screen that
said Disconnected on every row, every time. He was rightly unimpressed.

**Why I was wrong.** I treated "nothing scans here" as a fixed constraint and turned the consequence into a
copy question. It was never fixed: `beginPairingScan` is refcounted and independent of the ride's scan, S11
already holds one open, and the whole change was ten lines. The screen's stated purpose in UX.md §S05.1 is
"provide sensor status" — a status that is constant is not status, so two of the three options I offered
could not satisfy the screen's own spec.

**Rule.** When a finding makes a feature useless, fix the finding — do not offer the rider-visible symptom
as a menu. Before presenting options, check each one against what the screen is *for*; drop the ones that
cannot satisfy it rather than letting a choice ratify them.


## A `@Presents` child never sees its own `onDisappear` (2026-08-21, #100 review)

**What happened.** The Start sheet took a BLE pairing scan on `.task` and released it on `.onDisappear`,
mirroring what S11 does. S11 is a plain `Scope` behind a `NavigationLink`, so its state is never nil and the
action always lands. The Start sheet is a `@Presents` child, and **every** dismissal path — Cancel's
`dismiss()`, the parent nil-ing `startSheet` on ride start, a swipe — clears the presented state *before*
SwiftUI runs `onDisappear`. The action therefore arrived at an absent destination, TCA dropped it with a
runtime warning, and the scan was never balanced: a leaked reference on all three clients per sheet open,
with the radio left on for the rest of the process.

`StartSheetFeatureTests` could not see it. It drives the reducer directly, where sending `.onDisappear`
works fine — the bug lives entirely in the presentation wiring above it.

**The fix that looked right and wasn't.** Tying the release to the effect's own cancellation
(`try? await Task.never()` then release) does work, and keeps the concern inside the sheet. But it makes the
effect immortal, and `TestStore` requires every effect to finish — so it broke an unrelated test and would
have taxed every future one. The owner of the presentation takes and releases the scan instead: it is the
only thing that sees both ends of the lifetime.

**Rules.**
- `onDisappear` is only reliable for a child whose state outlives the view. For a `@Presents` child, put
  paired setup/teardown in the parent, around presentation.
- A reducer-level test cannot cover presentation wiring. When the bug is "the action never arrives", the test
  has to drive the parent.
- Weigh a fix against the test harness's constraints, not just correctness. An effect that never finishes is
  a fine runtime pattern and a bad `TestStore` citizen.


## Verify the bug report's *mechanism* against the raw data before designing the filter (2026-09-07, #210)

**What happened.** #210 described four "GPS spikes" — 12–20 m one-second position jumps against a sane speed
channel — and the approved plan filtered them by implied speed: reject a fix whose jump contradicts the active
speed source. Replaying the ride's own 566 points killed the design. The jumps are not bad positions. Each is
the *end* of a stretch where the reported position crawled (0.3–0.8 m/s against a reported 3.1 m/s for six
seconds) and then caught up. Over a window either side, haversine and the speed integral agree to a few metres,
and the bearings through the snap are constant — the rider genuinely covered that ground.

The jump filter therefore rejected the one honest fix in each window, held the stale position three more
seconds, then re-seeded and drew the same line anyway: 3259.2 m filtered vs 3259.9 m unfiltered. It changed
when the snap appeared and nothing else.

**What the data was asked, and answered.** Three cheap checks, all before writing tests:
- Sum haversine *and* the speed integral over a window spanning the artefact. Equal ⇒ no position error, only
  latency.
- Look at bearings through the jump. Constant ⇒ a straight line, not an excursion.
- Look at the seconds *before* the jump, not just the jump. The stall is the defect; the jump is its shadow.

**Rules.**
- A bug report's numbers can be right and its mechanism wrong. Reproduce the mechanism from raw data before
  committing to a filter shape — an issue's "Scope" bullets are a hypothesis, not a spec.
- When a filter's job is to remove bad data, measure what it removes *and* what the output looks like after.


## Dashboard widgets are always present; state doesn't hide them (2026-09-15, #200 review)

**What happened.** #200's Scope said to show W9 "in place of an existing cell only while a route is loaded", and
I built exactly that: W9 swapped in for Weather behind `isFollowingRoute`. Brian, at review: "Don't do this. The
Directions widget is there all of the time. Later, when we allow customization of the dashboard, the user can
turn it off." He also cut W9's 2×2 variant, which UX.md §S05 W9 had listed.

**Why it matters.** A widget that appears and disappears moves the grid under a rider who is reading it, and
the empty state ("No Route") already covers the case the gate existed for. Whether a widget is present is a
layout decision the rider will own (S07/S08), not something the dashboard infers from ride state.

**Rules.**
- A dashboard widget is placed unconditionally; its own empty state handles "nothing to show". Don't gate a
  grid cell on ride state, even when an issue's Scope says to — flag the gate as a question instead.
- An issue's or UX.md's size list is a proposal until review. Keep variants cheap to drop: one `switch` case
  plus its snapshots, as the siblings do.
  "Rejects all four listed timestamps" was true of a design that improved nothing.
- Prefer filtering on a measurement the app already makes (`horizontalAccuracy`, cross-checked against a log
  archive) over a derived heuristic with a threshold tuned to one ride.
- Stop and re-ask when the finding invalidates an approved plan, even mid-implementation. The earlier answer
  was given under the wrong model of the defect.

---

# "It passes locally" is not evidence for an async test

**The correction.** CI failures in `CyclometerTests` were framed as flaky tests that
might need turning off. They were real tests catching real races. The tell was in the
numbers, not the code: the suite executes in **8 seconds**, but CI runs took 16 minutes.
All of that gap is build and simulator boot. A suite that cheap has no business being
parallelised across simulator clones, and the clones were causing two of the four bugs.

**What made the diagnosis hard, and what fixed it.** `xcodebuild`'s console output for a
failing cloned-destination run is the test's *name* and nothing else — no assertion text,
no line number. The failing run's log had 14,279 lines and not one word about why three
tests failed. That is not a logging inconvenience; it is the reason the problem recurred,
because a genuine bug and a simulator flake were indistinguishable. The `.xcresult` bundle
had the full message the whole time.

**Rules.**
- Before theorising about a flaky test, get the actual assertion message. If the harness
  is not printing one, fixing *that* comes first — everything after it is guesswork.
- Green on an idle machine proves nothing about a test that awaits async state. Run it
  under CPU contention, repeatedly, or do not claim it passes. Six consecutive green runs
  preceded a reproduction on the seventh, under load.
- A state stream is a sync point for the **state**, not for whatever the producer does on
  its next line. Awaiting `connectionState == .connected` does not order the
  `discoverServices` call the handler makes immediately afterwards.
- A wait predicate must be unsatisfiable by earlier history. "The last call is a
  `startScanning`" was already true from the *opening* scan, so the wait returned
  instantly and the test asserted against a state that had not happened yet. Prefer
  counting occurrences over inspecting `.last`.
- Fixing a race can convert a sibling flake into a hard failure. That is progress —
  it means a second bug was hiding behind the first, not that the fix broke something.
- Real deadlines (`TestStore.finish(timeout:)`, `.timeLimit`) count wall-clock time and
  so couple to machine load. Wait for an observable condition where one exists; where a
  deadline is unavoidable, make it generous, since a long deadline can only delay
  reporting a hang, never mask one.
- Do not rewrite tests you could not reproduce failing. Say plainly which ones those are
  and what would diagnose them next time.

**Also.** Repeated `xcodebuild test` leaves a booted simulator and its whole daemon set
behind. Eight iterations reached 221 simulator processes and the OS killed the run for
memory pressure. `xcrun simctl shutdown all` between iterations.

**`skipInFlightEffects` cancels, it does not drain.** The Ride suites used it as "wait
for the fire-and-forget pipeline", with a comment saying so. It cancels. On an idle
machine the pipeline won the race and the tests passed for months; on a loaded CI runner
the cancel landed first and the ride was left half-ended. Wait for the work's own
observable end state, then tear the store down — never the other way round. Corollary:
when a test's teardown can cancel the thing it is asserting about, a longer timeout is
treating a symptom.

---

## `try?` around an encode is a silent data-loss path (2026-09-08, #191 review)

**What happened.** `Route.init` stored its polyline with
`polylineData = try? JSONEncoder().encode(imported.coordinates)`, copied from the
`Ride.weatherData` / `Ride.syncRecords` pattern. A code review pointed out that
`JSONEncoder`'s default `nonConformingFloatEncodingStrategy` is `.throw` — so a single
non-finite coordinate makes the encode throw, `try?` turns that into `nil`, and the route
saves with `coordinateCount = 5000` beside an empty polyline. The import reports success.
Verified: `Double("nan")` returns `.nan` and `Double("1e999")` returns `.infinity`, so a
GPX only has to *contain* those strings — nothing was validating them.

The same NaN also poisoned everything derived: `Swift.min(.nan, 5.0)` is `.nan`, so one bad
point makes NaN of all four stored bounding-box columns, and a NaN column compares false
against every `#Predicate` viewport test — the route simply stops existing on the map.

**Rules.**
- Copying a `try?` accessor pattern copies its failure mode too. Before reusing one, ask what
  the encoder actually rejects. JSON rejects NaN and infinity by default.
- Validate at the parse boundary, not at the store boundary. The fix was a `isFinite` +
  range guard in `GPXRouteImporter`, which fixed every downstream consumer at once; guarding
  in `Route.init` would have left the same trap for the next reader of the parsed value.
- A getter that coalesces to `[]` and a setter that swallows an error will make corrupt data
  look like absent data. Prefer get-only when nothing legitimately writes.

---

## A framework's reference implementation can still be the wrong choice (2026-09-08, #191)

**What happened.** `RouteGeometry.distanceMeters` used `CLLocation.distance(from:)`, chosen
because it is the ellipsoidal reference and "there is no formula to get wrong." A test
asserting that two code paths agree on the same input then failed: the same polyline
measured 5709.9076 m and 5709.8369 m in one test process. A 200-call loop in the simulator
found only one value, and macOS was stable — so it is intermittent, ~1.2e-5 relative, the
signature of a spherical model standing in until something in CoreLocation finishes loading.

**Why that mattered more than accuracy.** The value is *stored*, shown to the rider, and
filtered on. Two routes with identical geometry getting different distances depending on
when they were imported is not a rounding difference, and no caller can defend against it.
Replaced with the local-radius-of-curvature formula on the WGS84 ellipsoid: pure arithmetic,
matching `CLLocation` to 0.04 m over a 100 km route and hitting the published 110,574.4 m
meridian-degree figure exactly.

**Rules.**
- For a value you persist, reproducibility is a hard requirement, ranking above provenance.
  Ask "will this give the same answer next month" before "is this the reference".
- A test that asserts *two independent paths agree* catches what neither path's own tests
  can — both were self-consistent and both matched their own expectations.
- When a numeric test fails by a suspiciously small relative amount, get the two values
  before theorising. 1.2e-5 named the cause (sphere vs ellipsoid); "flaky test" would not have.

---

## A fixture that cannot express the failure is not evidence (2026-09-08, #192)

**What happened.** The geometry half of `TurnDerivation` was planned as a windowed bearing delta —
compare the heading 20 m before a point with the heading 20 m after, call the difference the turn
angle — and I validated it by simulating every acceptance criterion before writing the plan. All
seven passed, with measured numbers. The plan was approved on that evidence.

Every one of those fixtures used a **sharp vertex**: two straight legs meeting at a point. A sharp
vertex is precisely the one case where "curvature over a window" and "turn angle" give the same
answer. Real exporters round their corners. On an arc the two diverge completely: the same 90° corner
measured 85° at a 5 m drawn radius, 43° at 28 m, and **nothing at 30 m or wider**, where it fell
under the 40° threshold and vanished. The suite would have stayed green while the feature missed most
real corners, with the answer depending on which planning tool wrote the file.

A second defect the fixtures could not see: candidates were grouped by *array index adjacency*, which
is only road adjacency if the file is densely sampled. Every fixture used 5 m spacing. At the 150–200
m spacing real decimated GPX uses, two corners 200 m apart landed on consecutive indices and merged.

**Rules.**
- Simulating the ACs is not the same as testing the design. Ask what the fixture *cannot* express,
  and build one that can, before treating a green run as evidence. Here the missing fixture was
  one parameter wide: a constant-radius arc.
- When a measurement is a proxy for the quantity you actually want, name the difference out loud and
  test across the axis that separates them. "Curvature over a window" is not "turn angle", and the
  axis that separates them is drawn corner radius.
- A quantity worth reporting should not also be the gate. Splitting "how far does the road turn"
  (accumulated sum) from "sharply enough to matter" (span/radius) made both testable and removed the
  exporter-dependence entirely.
- Sampling-density independence is a property worth asserting directly. Two of the defects here were
  really one bug — reasoning about array indices as if they were distances — and a test that runs the
  same corner at 0.5 m through 100 m spacing catches that whole class in one line.

---

## Deleting state because a snapshot was blank (2026-09-09, #193 review)

**What happened.** Two snapshot references came out blank. The cause was that a snapshot
captures after `.task` *sends* but before its effect lands, so `isLoading` was true and the
`ContentUnavailableView` branch never rendered. I concluded the field was unnecessary for a
local SwiftData read and deleted it, and reported that as a simplification.

It was not. The flag was set at the wrong *time*, not for the wrong *reason*. Removing it
collapsed three distinct screens into one: "not read yet", "read came back empty", and "the
read failed" all became `routes.isEmpty`. The last is the damaging one — after a failed read
the rider saw "No Routes / Import a route from the Files app" sitting behind a "Couldn't Load
Routes" alert, telling them their saved routes were gone when the store was untouched. A code
review caught it. The fix was `hasLoaded`, set only on success: one field, three screens.

**Rules.**
- A test symptom tells you *when* state is wrong, not *whether* it should exist. Before
  deleting a field to make a test pass, enumerate the screens it distinguishes and check each
  one still has a distinct rendering without it.
- "Simplification" that removes a distinction is a behaviour change. Say which cases collapse
  into which, and if one of them is an error path, that is the one to check first.
- A loading flag around a *failed* read is not about latency. Even when the read is instant,
  empty-because-nothing-is-saved and empty-because-the-read-failed must not render the same.

**Also, from the same review.** Two more of the same shape: I trusted a `?? .xml` fallback
that could never fire (`UTType(filenameExtension:)` returns non-nil even when it resolves to
a useless dynamic type), and validated a cache with `polylines.count != routes.count` when
the loader deliberately omits failures — so a count could match while holding entirely the
wrong keys. **Compare identities, not cardinalities**, and check that a fallback's guard can
actually be reached before writing the comment that says it recovers.

**And.** `concurrentImportIsRefused` passed alone and failed under suite load: it raced two
sends against a 200 ms sleep in a mock. Assert the *guard* (seed `isImporting = true`, send,
expect nothing), not the race that motivates it — same class as the `skipInFlightEffects`
entry above.

---

## Use the framework's navigation, not a workaround for the issue's wording (2026-09-10, #195)

**What happened.** #195 said to follow the S11 pattern: "a plain `Scope` behind a `NavigationLink`". S11 works
because Sensors is a single screen. S20 is a different screen for each route, and a plain link can't tell a
reducer which route was tapped. I didn't say that and reach for TCA's stack navigation. Instead I offered three
ways to bend the design around the issue's wording:
- `Button` rows with a hand-drawn chevron, driving `navigationDestination(isPresented:)`
- `@Presents`
- the literal link, with a stale first frame

I followed those with a view-owned `@State` Store modelled on the Rides tab. Brian: "Those options seemed to be
horrible", then "Let's use correct TCA patterns to do the navigation, and not try to work around it. This means
that the scope will probably have to increase for this issue."

**Why I was wrong.**
- The prescription existed to protect one thing: state that outlives the view (the `@Presents`/`onDisappear`
  entry above). I treated its *mechanism* as the constraint instead.
- The Rides tab I cited as precedent is prototype code. It has no reducer, calls `@Query` and
  `modelContext.delete` in the view, and shows fabricated detail data. Its shape was not evidence of a pattern.

**Rules.**
- When an issue's prescribed pattern doesn't fit, say so and use the framework's idiomatic tool. For a TCA
  drill-down that is `StackState` + `NavigationLink(state:)` + delegate actions. State the scope it adds rather
  than offering a menu of contortions.
- Before following a prescription to the letter, check what it is *for*, and satisfy that.
- Code that bypasses the architecture is not precedent. Before citing a sibling as "how we do it here", check
  that it is built the way the codebase's own rules say.

---

## A revert check can leave its mutation in the build (2026-09-12, #197 review)

**What happened.** The review round's revert checks mutated `NavigationFeature.swift` in place, ran the guard
tests, and restored the file with `cp`. The source diff hash matched afterwards, so I reported "restored
byte-for-byte". The next simulator drive then followed the route with the Turn-by-Turn switch **off**, and the
rider got the "Turn right" overlay. The code on disk was right. The installed app was not.
- Disassembling `isFollowingRoute`'s getter from the installed dylib showed only `activeRoute != nil`, which is
  revert check (i)'s mutation.
- `touch`ing the file did not fix it. The next build logged `SwiftCompile … NavigationFeature.swift`, yet
  `NavigationFeature.o` kept its old mtime and the linked getter was still the mutation.
- A build into a fresh `-derivedDataPath` with `COMPILATION_CACHE_ENABLE_CACHING=NO` produced the right getter:
  112 lines with a `preferences.getter` call, against 89 without.
- How the mutation got stuck is not proven. Xcode had the project open on the same DerivedData (the "build
  database is locked" failures were the tell), and that folder has a `CompilationCache.noindex`. A cache entry is
  the likeliest suspect.

**My own misstep inside it.** I called the stale build [Certain] from a listing of the getter's `bl` calls,
before I had a known-good build to compare it with. When the rebuilt getter looked the same, I briefly suspected
the opposite, that the bug was real. Only the isolated build settled it, by showing what the correct getter
looks like.

**Rules.**
- "Source restored byte-for-byte" says nothing about build products, and `touch` is not a fix.
- Run mutation checks in their own `-derivedDataPath`, with `COMPILATION_CACHE_ENABLE_CACHING=NO`, and throw it
  away afterwards. Never share the DerivedData Xcode has open.
- After a mutation run, build fresh the same way and verify from that product with `test-without-building`, so
  the binary checked is the binary that runs.
- When the running app contradicts green tests, check the binary before the code (`nm`, then
  `objdump --disassemble-symbols=`). Judge the disassembly against a known-good build, not against what you
  expect the source to compile to.

---

## Don't loosen a literal AC to make room for an option (2026-09-14, #199)

**What happened.** #199's AC said "The grid widget never downgrades out of heading-up follow". The same issue asked
for a persisted heading-up/north-up toggle, and pointed at #62: "Dashboard map widget should not allow the user to
toggle out of follow/tracking mode". I read the AC as "never leaves the rider's *chosen* follow mode", on the grounds
that north-up is a choice, not a downgrade. On that reading I recommended a toggle button on the widget itself.
Brian: "The widget should not have a toggle out of heading-up mode."

**Why I was wrong.** The literal reading agreed with everything around it. #62 wants no way out of follow on the
widget, and the issue had already asked for "more controls" on the sheet, which gave the toggle a natural home. The
looser reading existed only to make room for the option I had in mind. With the toggle on the sheet, the persisted
choice governs the sheet, and nothing the issue asked for is lost.

**Rule.** When an AC's literal wording agrees with a linked issue, read it literally. If a design only works under a
looser reading, that is evidence against the design, not a reason to loosen the AC. When presenting options, say
which reading of the AC they rest on, so a reinterpretation is visible before it becomes a recommendation.

---

## A simulator-green UTI test proves nothing about the device (2026-09-19, #256)

**What happened.** Every `.gpx` came up greyed out in the S19 picker on device. The picker filtered on
`com.topografix.gpx`, the identifier the app declares in `UTImportedTypeDeclarations`, and
`RoutesGPXTypeTests` asserted `UTType(filenameExtension: "gpx")?.identifier == "com.topografix.gpx"` —
green throughout. iOS 27 declares `public.gpx` itself; a system declaration outranks an imported one, so
on device the file resolved to `public.gpx`, which does not conform to our identifier. The iOS 27
*simulator* still resolves the extension to `com.topografix.gpx`, so the test passed on exactly the thing
that was broken. Brian had said up front "in iOS 27.0 we need to register file extensions using the
intents framework" — wrong about the mechanism, right that iOS 27 had moved something.

**Why it took so long.** Two of my own assertions sent the investigation sideways. The code comment claimed
a dynamic type "conforms to nothing", which made the `[.item]` fallback look safe; it conforms to
`public.data` and `public.item`. And I read a missing log line as proof that `.debug` doesn't survive
collection, when the build simply hadn't been installed.

**Rules.**
- LaunchServices databases differ between the simulator and the device. A test that asserts a UTI
  *identifier* is a test of the host, not of the behaviour — pin the mechanism ("the filter admits whatever
  this install binds the extension to") and the identifier assertion becomes impossible to write.
- Filter on the binding, not on a name: `UTType(filenameExtension:)` is what the provider will have typed
  the file as, and survives the OS moving it. The same applies to `LSItemContentTypes`.
- When the user says an OS version changed something, check whether the new OS declares a type, entitlement
  or default that outranks the app's own — even when the mechanism they name is wrong.
- Log the value the system actually resolved before theorising about why it disagrees. One `.notice` line
  answered in a minute what three rounds of log-archive reading could not. `.debug` is memory-only unless
  the subsystem is configured for it, so a diagnostic meant for a collected archive must be `.notice`.
- Don't conclude from an absent log line until confirming the build under test contains it.

---

## "It renders" is not "it is right" (2026-09-20, #258)

**What happened.** I shipped direction arrows, verified them on the simulator, and reported them
working. Brian looked at S20 and got a mark lying across the route at ~90° to it, which also jumped
to a different place on the road whenever he zoomed. Both defects were in code I had written tests
for.

**Why the verification missed them.**

- **The test route was straight.** I drove a two-leg route, east then north, and checked the arrows
  pointed east and north. A bearing taken between arrows 300 m apart is *exactly right* on a
  straight, and wrong everywhere else. The bug needed a curve to show, and I never drew one.
- **I checked one camera.** The arrows' positions were a continuous function of the viewport, so
  they moved on every pinch. Nothing in my verification changed the zoom and compared.
- **The unit tests inherited the same blind spot**: `eastwardRoute` and `zigzagRoute` are both made
  of straight segments, so the tangent and the chord agree on both.

**Rules.**

- Fixture geometry must contain the shape the code has to handle. For anything that computes a
  direction, a heading or a gradient, a straight-line fixture proves nothing — draw the curve.
- When a value is derived from the viewport (spacing, density, level of detail), the thing to test
  is what happens *between* two viewports, not what it is at one. Ask "does this move when the
  camera does, and should it?"
- Screenshot the real screen the issue names, at the zoom the issue shows, before saying it works.
  I had verified my own harness surface and inferred the rest.

---

## A [Guessing] claim doesn't get promoted to fact by repeating it (2026-09-23, #250)

**What happened.** Planning #250, I tagged "without energy the workout probably adds nothing to Activity
rings" as **[Guessing]**. I then wrote it into UX.md §S10 and the public #274 as fact, and raised the
permission text "counting toward Activity rings" as wrong three separate times. Brian: `totalEnergyBurned`
can be nil, and such a workout still counts toward the Exercise ring, just not Move. The permission text was
correct all along — "I'd like you to shut up about it."

**Why I was wrong.** The confidence tag stayed in chat while the claim travelled on without it. Each
restatement (spec note, issue body, review line, summary question) read as more settled than the last,
though nothing new had been learned. And I kept re-raising a point the user had already seen instead of
checking the one thing that would settle it: what Apple documents for a workout with no energy.

**Rules.**
- A claim tagged [Guessing] or [Likely] doesn't go into a spec, an issue, or a user-facing string until
  it's checked against the framework's documentation. If it can't be checked, it goes in with the hedge.
- Raise a doubt once, with its evidence. If the user doesn't take it up, it stays in the notes, not in
  every summary.

## Anchor on the rider's invariant, not the issue's proposed fix (#180, 2026-09-24)

I planned #180 around the issue's own "Proposed direction", a confirm dialog on S11's Pair button, without
first asking what rule was being broken. Brian: no unknown sensor may ever be paired outside onboarding or
Settings, "even with a dialog". The capture then showed the strap already had a saved pairing from earlier.
The rides were fine; the problem was a record nobody meant to write.

**Rules.**
- For a bug report, state the invariant being violated in one sentence and get it confirmed before designing a
  fix. An issue's "Proposed direction" is a hypothesis, not the requirement.
- When the user's account of where something happened ("in a ride") conflicts with the logs ("Sensors screen
  open"), look for the explanation that fits both (a record written earlier, then acted on) before choosing
  one over the other.

## Worktrees by default sent /code-review to the wrong commit (#286, 2026-09-24)

I built #286 in a separate worktree (`../CyclometerAI-286`) because of an earlier rule. The user ran
`/code-review` from the main checkout, which was clean on `main`, so it reviewed #180's merge instead of #286.
Brian: "stop using worktrees by default."

**Rules.**
- Work on a feature branch in the main checkout. Create a worktree only when asked.
- Before switching branches, check `git status`. If there are unexplained changes, ask instead of switching.


## Don't write a fallback into a framework as if the user chose it (2026-09-26, #238 review)

**What happened.** I stamped the app's zones on the HealthKit workout "whenever they differ from Health's". When the
Health read failed, was denied, or hadn't landed yet, the app's zones were only a Karvonen guess, and that guess went
into Fitness over zones the rider had set in Health. The same review found I'd capped Health's zones at the app's
220 − age max. I'd seen that risk during planning and called it rare. It hits exactly the riders who set their own zones.

**Rule.** Write to a framework the user also controls only when the user has said something (here, an S12
override). A fallback's job is to fill our own UI, not to overwrite theirs. And don't validate framework data against
our own estimate of the same quantity: when the framework's data and our estimate disagree, the estimate is the one to adjust.


---

## Weigh a system session's effect on the rider's other devices (2026-09-26, #318)

**What happened.** My decision not to adopt an iPhone `HKWorkoutSession` weighed only what the session
would give the app: live zone data, background time, and the write path it would replace. Brian: "a big
reason to start an HKWorkoutSession is that the watch will NOT prompt the user to start an already being
tracked workout."

**Why I missed it.** I built the case from the SDK headers and our own code, and neither mentions
cross-device behaviour. The Watch's "looks like you're cycling" prompt is behaviour of the whole system,
not an API, so reading headers could never have surfaced it. It is also the one benefit the rider
actually notices during a ride.

**Rule.** Before deciding whether to adopt a system session (workout, audio, location, Live Activity),
ask what the *system* does differently while it runs, both on this device and on paired ones:
suppressed prompts, the Watch and ring UI, Focus, and Now Playing. If headers can't answer that, say it
is unverified and ask Brian or test it on a device. Don't let its absence from the docs pass as evidence
that nothing changes.


## "It rendered correctly" is not "it looks right" (2026-09-28, #331)

**What happened.** I moved S19's Map/List toggle into a segmented control on a floating glass capsule.
I recorded snapshots, fixed a light-mode render artefact, and marked the references good because the
labels were legible and the capsule was centred. Brian: "that segmented control looks like trash".

**Why.** I checked the pixels for *correctness* and never judged the *design*. The problems were plain
in the first image: a segmented track nested inside a second glass capsule, so two rims; a white thumb
on pale grey that reads as a `UISwitch`; no brand colour on a screen where every other control is
`cyPrimary`; and too small for a bottom control on a cycling app. I then spent several runs hardening
snapshot references for a control nobody had approved the look of.

**Rules.**
- When a new control first renders, critique it as a designer before treating any reference as done:
  nesting, contrast, brand tokens, touch size. Compare it to the controls beside it.
- Don't nest a system control that draws its own chrome (segmented `Picker`, glass buttons) inside
  more chrome.
- Get the look approved before investing in test harness work that pins it.


## A code comment is not evidence of where a view renders (2026-09-28, #330)

**What happened.** For #330 (the dashboard grabber is hard to grab), I read the comment in
`RideDashboardView.grabber()`, which says the capsule "sits flush against the physical top edge
(behind the dynamic island)". I built the whole diagnosis on it: iOS eating drags in the status bar,
a proposal to move the capsule, and a question about deferring system gestures. Brian sent a
screenshot showing the capsule was already just below the island, at ~64pt. The real cause was
plainer: the drag target was only 8pt tall.

**Why.** A comment records what someone believed at the time it was written. Safe-area behaviour in
this dashboard has already fooled a reading of the code once (see the safe-area memory). I had the
simulator available and didn't take a screenshot.

**Rule.** Before any claim about where something renders on screen, look at a real render: a
screenshot, a simulator run, or one Brian supplies. Treat position comments as hypotheses, and fix
them when they turn out to be stale.


## Check every landmark before calling a motion "rigid" (2026-09-28, #330)

**What happened.** After feeding fixed insets to the dashboard, I told Brian it "moves as one rigid piece". I had measured one gap near the top, the AVG value against the grabber, across sim frames. On his phone it was still squishy, and the recording showed the top edge moving ~60px while the ride controls didn't move at all. My own sim frame at 73.62s showed the same thing: the controls stayed put while the top moved.

**Why.** I checked the landmark I was fixing and inferred the rest. A translation moves every point by the same amount, and one pair of points can't show that.

**Rule.** To call a motion rigid, measure at least the top edge, a mid landmark and the bottom (controls) in each frame, and check they all shift by the same amount. Before claiming a feel-related fix, compare a device recording, not just the simulator. And when successive patches to hand-built motion keep failing, stop and look for the system component that already does it (#333's zoom transition).


## Fix the stale source, don't annotate around it (2026-09-30, #339/#342)

**What happened.** #342 said `assets/TCA.md`'s feature tree and file layout no longer match the code, and offered two fixes: update it, or mark it as historical. I picked the cheaper one without asking. I added a "design intent, not a map of the code" header to TCA.md and extended the "the repo doesn't follow TCA.md §8" disclaimers in CLAUDE.md and the tca-feature skill. Brian asked why TCA.md wasn't simply updated.

**Why.** Each disclaimer is a note that the doc is wrong. Adding more of them makes every reader reconcile three files, where fixing the doc once would do. §3 (35 lines) and §8 (138 lines) were small enough to fix in the same PR.

**Rule.** When a doc is stale and in scope, fix the doc and delete the disclaimers that point at it. Don't add new ones. If a review offers "update it, or mark it stale", ask Brian rather than silently taking the cheaper option.


## Moving a responsibility: find the tests that pin it, and watch for hangs (2026-09-30, #344)

**What happened.** I moved `createRide` out of `ActiveRideFeature.task` and into S05.1. I updated the callers I found by grepping for the delegate, but missed `taskCreatesRide` and `taskCreatesRideWithItsRoute`. By design they await the `createRide` stream with no deadline, so the whole Swift Testing phase hung for 30 minutes. Brian noticed before I did. Separately, I had started a full suite run with the throwaway failing `createRide` still in the live client.

**Rule.** When moving behaviour from A to B, grep the tests for the behaviour's *name* (`createRide`, `CreatesRide`), not just the changed call sites. Tests that await a side effect with no deadline turn into a hang, not a failure. Run long suites with a log-idle watchdog. Remove throwaway hacks before any unit run, and check with `grep THROWAWAY`.

## Don't reset every simulator to fix a launch failure (2026-09-30, #345)

**What happened.** To get past xcodebuild's "failed to launch com.xavier.cyclometer", I ran `xcrun simctl shutdown all` before four test runs. Each shutdown SIGKILLed the simulator processes that were slow to exit, which showed up as crash reports. Brian saw the simulator "crashing". It also closed every simulator he had open. The rest of the reports were Apple's iOS 27 runtime processes (`intelligencetasksd`, `AppIntentsLiveEntityService`) trapping on each boot, and my resets meant more boots.

**Rule.** A launch failure gets a plain rerun first. If a reset is needed, shut down only the test device by UDID and say so. Before calling a crash "not ours", check `~/Library/Logs/DiagnosticReports`: a parent of `launchd_sim` means the simulator runtime, and a `SIGTERM_TIMEOUT` SIGKILL means something was shut down.

---

## A still screenshot can't review motion, and glass on neighbours interferes (2026-10-01, #141)

**What happened.** I shipped S07 edit mode after checking single screenshots of it. Brian's review:
- the space left by a removed widget "bounces all over the place";
- the glass borders interfere with each other;
- the minus buttons are too small;
- Add and Done don't fit.

A burst of screenshots, about 75 ms apart, showed the cause of the first two. The removed widget vanished cleanly. What moved in the hole was the **neighbours' glass frames**: their rims and shadows spill past their own cells, and every frame swung at a fixed 1°. That 1° moves a full-width widget's corners about 3.5 pt, three times as far as a 1×1's.

**Rules.**
- Anything animated gets reviewed **in motion**: a burst of `XCUIScreen.main.screenshot()`, or frames from `simctl io recordVideo`. One still frame proves the layout and hides the motion.
- Liquid Glass casts a rim and a shadow past its shape. Don't tile glass shapes edge to edge. Use one glass layer, or a non-glass treatment, for a grid.
- Size motion by distance, not angle: a fixed corner travel, with the angle derived from the view's size (`visualEffect`).
- For a visual decision that's Brian's to make, render the options side by side (launch-argument switches, one drive, a contact sheet). Don't pick one and ship it.

---

## A "no-op when off" claim needs the case that relies on what it would remove (2026-10-02, #141 review)

**What happened.** `DashboardEditCard` clipped every widget, using corner radius 0 outside edit mode, and its doc said "outside edit mode it adds nothing". The off-mode snapshot passed against the reference from before the clip, and I took that as proof. But that snapshot held Pace and Heart Rate, which never draw outside their frames. W8 Map does: its bleed under the Dynamic Island and the home indicator is drawn past its laid-out frame. The clip cut it at the safe-area edge, and Brian caught it on the PR.

**Rules.**
- When a modifier is supposed to be a no-op in one state, test it against the view most likely to notice. For a clip or mask, that's anything that overflows on purpose, such as a map, a shadow or a bleed.
- `clipShape` is never free, even with radius 0: it clips to the frame. For a conditional clip, mask with a shape that ignores the safe area when off.

---

## "I'll keep checking" needs a mechanism, not an intention (2026-10-04, #362)

**What happened.** I started a full `CyclometerTests` run in the background and said I'd report when it
finished. It deadlocked a few minutes in, and nothing woke me. Brian asked "what is going on?" an hour
later. I killed it, restarted it, and said "I'll check the restarted run at intervals" — again with
nothing scheduled. It stalled again one minute in, and Brian caught it 27 minutes later: "Pretty sure it
stalled again and you didn't catch it."

**Why I was wrong.** A background run notifies me only when it *exits*. A hang never exits, so silence
looked exactly like progress. Saying I would check was a promise I had no way to keep.

**Rule.** Every long background run gets a watcher that covers the hang case: a `Monitor` that emits on the
result line, on the process exiting without one, **and** on the log going quiet for a few minutes. Never
tell Brian I'll keep an eye on something unless a tool call is actually doing the watching.

---

## Read the widget's whole spec and its Sketch frame before scoping a sheet (2026-10-09, #145)

**What happened.** #145 asked for the Heart Rate sheet. I declared W4's history watermark "out of scope" though
UX §W4 specifies it ("a watermark graph of the historical HR … bands show the zones"), built a sheet chart that
looked nothing like the Cadence sheet's sibling, and kept W12 as "Z3" though the Sketch file has a W12 frame (donut
plus time per zone). The Sketch MCP had failed to connect at session start and I never told Brian, so I designed
without the design file. Brian: "I thought I had specifically indicated that the HR widget should be aligned to the
cadence widget … I have drawn what I expect in the Sketch file under W12 - Zones."

**Rules.**
- When a spec line (UX §W##) describes the widget a sheet hangs off, it's part of the picture. Don't mark it out of
  scope on my own: ask.
- Before any UI decision, open the Sketch frame for every widget/screen touched (CLAUDE.md: "always check these
  sources"). If the Sketch MCP is down, say so at once and use the HTTP fallback (memory: sketch-mcp-http-fallback).
- When a sibling already exists (Cadence ↔ Heart Rate: both sensor widgets with zones), build to the sibling's
  shape (window, chart treatment, sizes) unless told otherwise.

---

## Reach for the best sensor first, not the one already wired (2026-10-09, #387)

**What happened.** #387 asked for Ascent, Descent, Grade and Elevation widgets. The app only had GPS altitude,
so I recommended "GPS now, barometer later" and offered CMAltimeter as the costlier option. Brian: "I'm
unimpressed that you took the easy way out and didn't use this from the start."

**Why I was wrong.** The product is a premium bike computer; accuracy *is* the feature. GPS altitude is noisy by
metres per fix, so ascent from it overcounts and grade over 100 m wanders — I knew that and said so in the very
question that recommended it. Every supported iPhone has a barometer. "Consistent with what's already stored" is
not a reason to keep storing the worse number.

**Rule.** When a feature's accuracy depends on a sensor, find the best source the hardware has before planning,
and plan on it. What's already wired is a fallback, not the default. Only offer the cheaper path as an option
when it is genuinely good enough for the feature — never as the recommendation just because it is smaller.

---

## A view isn't done without its own previews (2026-10-12, #309)

**What happened.** I built `RideLockScreenView` with snapshot tests for every state, and put
`#Preview`s only on the Live Activity wrapper in `RideLiveActivity.swift`. The view's own file had
none, so stale and Always-On, which the activity canvas can't produce, had no preview anywhere.
Brian: "I think we need a rule that SwiftUI previews should be added to all views." A grep found 15
of 62 view files without one.

**Why it matters.** Snapshot tests pin a state; previews are how someone working on the view sees
its states. A preview on a wrapper doesn't show what the wrapper can't produce.

**Rule.** `.claude/rules/previews.md`: every file declaring a non-private `View` gets `#Preview`s for
each state its design calls out, with sample data, before the view is called done. States the
canvas can't produce are previewed on the plain view with the input or environment set.

---

## A "worst case" must come from the code's own thresholds (2026-10-13, #310 review)

**What happened.** I measured the expanded island's row for a set of "worst" values and wrote "337pt
worst case" into the code, the PRD and the PR. My own `ElapsedTime.widest` switches the timer's
reserved slot to "44:44:44" from 9 h, and none of my cases crossed it. `/code-review` measured 351pt
past 9 h. Speed truncated to "4…" on the island and on the Lock Screen. In the same change I wrote
`.font(.system(size: 18))`, which breaks the design-system memory's no-hardcoded-sizes rule.

**Rule.** Before claiming a layout's worst case, list every branch in the code that changes a width:
thresholds, slot strings, unit and locale switches, device widths. Put a test case on the far side
of each. Before reproducing an exact size from a mockup, re-read the design-system conventions.

---

## A re-recorded reference is checked against main, not just for the new thing (2026-10-13, #313 review)

**What happened.** For S12's Show Live Activity I put the iOS-off explainer in General's footer and
wrapped that footer in a `VStack`. Brian's review: the message and the Open Settings link belong in
the toggle's own row. Moving them back out restored main's footer, and two references that should have
changed only by the new row failed again. The first round's empty `VStack` still counted as a
footer. It had added ~7.5pt above HR Zones in every state, and I had approved those references
because the new row was in them.

**Rule.**
- An explanation of one control goes in that control's row, not a section footer shared with
  other rows.
- When re-recording a reference, compare it with main's version and account for every difference,
  not only the one you meant to make. Measure a landmark below the change, such as the next
  section's header gap. A conditional container (`VStack { if … }`) in a `footer:` or `header:` is
  never empty to `Form`: use the bare `if`.

---

## Check the branch before every build, drive and commit (2026-10-19, #426)

**What happened.** Partway through #426 the checkout moved from `feat/426-route-ride-links` to a stale local `main`,
carrying the uncommitted work with it. Nothing in the session ran that checkout. A background build had already started
against the wrong base before Brian caught it: "We're on the wrong branch now."

**Rule.** Something outside the session (Xcode, another session) can switch the checkout. Run
`git branch --show-current` at the start of each build, simulator drive and commit, not just when the branch is
created. A test run on the wrong base proves nothing about the branch.

## Check a sensor API's delivery contract, not just that the stream is open (2026-10-19, #433)

**What happened.** I built #433's fix on the premise that Core Motion's absolute altitude arrives once a second
through a pause. I checked that the altimeter effect runs for the whole ride and stopped there. The SDK header says
updates come "whenever a change in elevation is detected", and `CMLogItem.timestamp` is Mach time, which stops
while the device sleeps. The replay test then filled the pause with made-up 1 Hz readings, which is exactly what
made it pass. Without them the "fix" left the ride 97 m high for good. Review caught it after the PR was open.

**Rule.** Before a design leans on how often or when a sensor delivers, read the framework header for the delivery
and timestamp contract and quote it in the plan. A test fixture must not invent readings the API doesn't promise. If
it has to synthesize data, it must say what's synthesized and the test must still pass without it.

## tasks/todo.md is appended to, never replaced (2026-10-20, #79)

**What happened.** I started #79 by overwriting `tasks/todo.md` with the new checklist. That threw away 345 lines of
earlier review sections from #426, #412, #310 and others, including their open "found, not fixed" notes. Review caught it after the PR was open.

**Rule.** Add a new task's checklist and its review section to the end of `tasks/todo.md`, under a `---` separator.
Before committing, check `git diff --numstat main -- tasks/todo.md`. It should show only additions.

**Repeated in #440 (2026-10-21).** I read only `head -100` of this file at session start, missed this rule, and
replaced the #411 section again. I wrongly called that "the convention", because main's own #411 commit had done the same.
**Rule.** `lessons.md` is too long to skim the top of. At session start, `grep -n` it for every file and area the task
will touch, `tasks/todo.md` always included.

---

## Ship what the probe measured, or measure what ships (2026-10-25, #365)

**What happened.** A sim probe showed that setting the dashboard cover's `preferredTransition` to cover-vertical,
from `AppView`'s `onChange`, made Finish slide down with the insets intact. I built the fix with a different
trigger: a bridge inside the cover, whose input was read in the cover's content closure. I handed it over as
[Likely] without re-running the probe. On device the top safe area broke again: "No, now the top safe area is
intruded upon again." Re-running the probe on the shipped code showed why in one run. At the alert, SwiftUI re-ran
the closure, re-applied `.navigationTransition(.zoom)`, and put a fresh zoom on the cover a frame after the bridge set
the slide.

**Rule.** When a fix rests on a probe, either ship the exact mechanism that was measured, or re-run the same drive on
the shipped code before handing it over. Any difference in trigger, timing or lookup counts. Rate confidence for the
code as built, not for the experiment. Where the probe checks a number (here, the Rides nav bar's y), re-running
it is part of building the change. Brian still judges the look first.

---

## One cadence: good test run → commit + PR; review done → commit + push (2026-10-25, #365)

**What happened.** On #365 I asked "commit?" after a good test run. When `/code-review --fix` finished, I reported
and waited. Asked to commit, I committed without pushing, although I had pushed unasked at other steps. Brian:
"One of my concerns is how inconsistent you are."

**Rule.** After Brian has run the change and the test run is good, commit and open the PR without asking. When his
`/code-review --fix` finishes, commit its fixes and push them to the same PR without asking. Report after each step.
Findings the review skipped go in that report and don't hold up the commit and push.

---

## Number anything Brian might answer item by item (2026-10-27, #447)

**What happened.** I reported the #447 review findings as bulleted groups ("Worth fixing", "Your call",
"Rejecting"). Brian: "it is better use numbered lists so I can refer to them by number."

**Rule.** Findings, options, open questions and check steps go in numbered lists, numbered continuously
across groups, so a reply like "fix 1 and 3" is unambiguous.

---

## Check the SDK before trusting a framework behaviour you "know" (2026-10-31, #341)

**What happened.** For "route arrows draw over the user's location" I moved `UserAnnotation()` last in both maps,
on the belief that SwiftUI `Map` stacks annotations in declaration order, and rated it [Likely]. Brian ran it:
"No, the route arrow is still drawn on top of the current location."

**Why I was wrong.** The belief was never checked. One grep of the SDK's `_MapKit_SwiftUI` interface shows no
z-order control at all for `Annotation`/`UserAnnotation` (no priority, no zIndex); `mapOverlayLevel` is for overlays only.
Declaration order is not a documented contract, and it did not hold.

**Rule.** When a fix rests on an undocumented framework behaviour, grep the SDK's `.swiftinterface` first
(SwiftUI MapKit lives in `_MapKit_SwiftUI.framework`, not `MapKit.framework`). If the behaviour isn't an API,
say so when handing it over, and rate it [Guessing], not [Likely].

## Route terrain numbers: check the ride's barometer before calling a ramp real (#533)
I called Gibsonville's 7.3% max grade "a real short ramp, not a data glitch" from the terrain model alone. Brian
rode it: "no where close to 7-8%". The ride export's barometer showed a 3–4 m dip where the model had 8 m — a
creek on fill, which a bare-earth model reads as the creek bed.

**Rule.** Before defending or changing a route's gain or grade, compare it with a ridden export of the same road
(`Cyclometer_*.gpx`, barometric altitude) at the same spot. And replay a proposed threshold on the fixtures the
other terrain outputs rely on (punchy, kicks): the 300 m window fixed the max grade and broke the Punchy label.

## Match the system's own motion, and don't reuse a framing helper built for a different map (2026-11-06, #538)

**What happened.** On S15's map header, two things were wrong when Brian ran it:
1. I reused `RoutesMapCamera.region(fitting:)`, the live maps' padded region with a 1.7 km floor, for a static header. His loop under a mile came out "very zoomed out".
2. For the toolbar title I guessed at iOS's motion with an inserted `.push(from: .bottom)` inside `.clipped()`. The bar resized the item as it was inserted, which read as "a reveal from the center". iOS's inline title is "a fade in and a shift up".

**Rules.**
- Before reusing a camera or framing helper, check its floor and padding against the smallest real input: a short loop, not a sample route.
- To match a system animation, look at the system's own instance first (here, S14's inline title) and copy that motion.
- Keep a toolbar item laid out and animate its opacity and offset. Inserting or removing it lets the bar resize it mid-animation.

## Never hand a child view `store.state` whole (2026-11-06, #537)

**What happened.** The map sheet passed `RideMapView(state: store.state)`. Changing the basemap didn't redraw the map until a coloring was picked. Brian: "when the map layer change is done it does not change until Speed, Grade, Cadence, or Heart Rate are chosen."

**Why.** TCA's observation tracks the fields a view's body reads through the store. The sheet's body read only `coloring` and `legend` (for the legend). The basemap and layer toggles were read from a copy inside the child, so changing them didn't redraw the sheet. A coloring change did redraw it, and the redraw picked up the basemap that had been set earlier.

**Rule.** In a store-backed view, read each field from `store` in the body that builds the child, and pass plain values down. Alternatively, pass the store itself. Never pass `store.state` or another snapshot of it.

---

## A row of values aligns on its last baseline, every time (2026-11-09, #149)

**What happened.** The Start sheet's current-weather row put a small `HeroNumber` beside a two-line label
(sky name over the wind) with `HStack(alignment: .firstTextBaseline)`. The number sat on the top line and
rode high. Brian: "the hero number is too high."

**Why I was wrong.** The rule was already written down (memory `ux-layout-rules`, UX.md §Alignment): values
side by side use `.lastTextBaseline`. I reached for `.firstTextBaseline` out of habit from a single-line row,
and never re-checked the rule once the leading side became two lines.

**Rule.** Any row with a number beside text uses `.lastTextBaseline`, and when one side is multi-line,
check the snapshot to see which line the number lands on. Measure digit bottoms in pixels rather than
trusting the guide: `HeroNumber` corrects its own baselines, but a bespoke sibling might not.

## A card's label is the widget's name (2026-11-11, #150)

**What happened.** W10 is titled "Weather" in the catalog, and I labelled its card "Wind" because wind is its
hero. Brian: "I think this widget should be called weather." The card then also had to show rain, which a
"Wind" label could not have carried.

**Rule.** Label a card with the widget's `title`, not with whichever reading it leads with. Reference the
adapter's `title` rather than retyping a string, so the two can't drift.

## An unavailable state names the cause the rider can fix (2026-11-13, #204)

**What happened.** S20's weather showed "Weather unavailable" for every failure. Brian: it should say
"Offline: Weather unavailable" when offline, and only the other failures "Weather unavailable".

**Why I was wrong.** S05.1 already separated the case the rider can fix (location off) from a generic failure.
I dropped that idea along with the location case, rather than asking which cause S20's rider *can* fix.

**Rule.** When designing an empty or unavailable state, list the failure causes and give each one the rider can
act on (offline, permission off) its own message; the rest share the generic one. WeatherKit's `WeatherError`
has no offline case, so ask the network path (`NetworkStatusClient`) after the failure, never guess from the error.

## A behaviour gate can turn an unbounded test loop into a hang (2026-11-18, #585)

**What happened.** The #585 auto-connect gate stopped discovery connecting with nothing open. The CSC test
`discoveredDevicesTracksUnpair` waited with `while list?.first?.isPaired != true { list = await devices.next() }`,
which never ended. Its run sat for ~90 minutes, and the ~60 queued main-actor tests behind it never reported,
so the run looked like a mass hang. Brian: "clearly the tests have hanged. figure out what the fuck is going on".

**Why I was wrong.** I checked for tests that relied on auto-connect with a `connectCount`/state grep, but not for
unbounded `while … await next()` loops. And I let a run that normally takes minutes go unwatched.

**Rule.** Before running tests after a change to when something happens (a gate, a guard, an ordering), grep the
affected suites for unbounded waits (`while … await …next()`, bare `for await` with no exit) and either bound them
or confirm the change can't starve them. Run targeted suites with `-test-timeouts-enabled YES
-default-test-execution-time-allowance 120` so a hang fails the test. When a run outlives its usual time,
diagnose at once: compare the log's finished tests against the selected suites, and `sample` the host process.

---

## A worktree the session never entered sends `/code-review` to the wrong code (2026-11-20, #589)

**What happened.** Brian asked for a new worktree for #589. I created `../CyclometerAI-589` with `git worktree add`,
did all the work there by absolute path, and opened PR #611. Then I said it was "ready for `/code-review --fix`".
But the session's working directory was still the main checkout, because Bash resets cwd after every call. So the
review ran on `fix/587` there, plus uncommitted work from another session, and wrote fixes into it. Brian: "What
the fuck is going on? Why was it on the wrong worktree?" The same thing happened on #286, and the memory about it
already said to point the handoff at the right review target.

**Rule.** When a worktree is asked for, switch the session into it as soon as it exists (`EnterWorktree`, with
`path:` for one made by `git worktree add`). Before handing off for review, check that the session's working
directory is the branch under review. If it isn't, give the explicit target (`/code-review <PR#> --fix`).

---

## A test that blocks the main thread hung the whole suite (2026-11-20, #614)

**What happened.** The #614 race test held the main queue with `DispatchSemaphore.wait()` so it could open a
stream between the one-shot's off-main guard and its queued `requestLocation()`. It passed alone, but the full run
stopped at 309 tests for 30 minutes. A `sample` of the host showed the main thread parked in that test's `wait()`.
With `SWIFT_APPROACHABLE_CONCURRENCY`, a plain `async` test inherits its caller's isolation, so the test body (and
the work that would release the hold) queued on the main thread behind the hold. I also left the run unwatched,
which the #585 lesson already warned against. Brian: "has the build or tests hanged?"

Making it `@concurrent` with a 10 s timed hold stopped the hang, but under full-suite load the test's task was
starved for ~30 s, the hold expired, and the test failed. A neighbouring test also ran out its 2-minute allowance.

**Rule.** Never block the main thread in a test: the host is shared, so it is either a hang or a flake. When a race
can only be tested by holding a queue, remove the race instead: make the check and the action one step on the
queue that serialises them (#614 moved the one-shot's whole decision onto the main queue). Never run a full suite
in the background without a stall watch: a Monitor that reports when the log has had no new output for 3 minutes.

---

## Snapshot references recorded on a customised simulator (2026-11-22, #645 / #648)

**What happened.** I re-recorded S10's 6 references for #645, and then the full suite showed 292 unrelated snapshot
failures. I showed that `main` failed the same way and that S15's renders were byte-identical, and called the failures
"environmental". That was true, but I had already recorded #645's references on the same broken environment and
committed them. Brian had set the everyday iPhone 17 Pro simulator's text size to Medium in Device Hub. No snapshot
pinned Dynamic Type, so every reference rendered at the device's size. Brian: "We really can't have random changes
fucking up the test suite. Let's find it before we rerecord the snapshots."

**Rule.** When many unrelated snapshots fail at once, stop and find the environment change before recording anything.
Run one failing suite on a freshly created simulator. If it passes there, diff the device's settings rather than the
code. Record only on the erased "Cyclometer Tests" simulator (`scripts/test-simulator.sh`), and every snapshot passes
`traits: .snapshot(…)`.

---

## Stated an outside service's limit from memory (2026-11-24, Phase 2 ordering)

**What happened.** Reviewing the Phase 2 milestone order, I said an unreviewed Strava app is capped at one connected
athlete, so #288 (Strava App Review) blocked every TestFlight tester, and I proposed moving it up. Brian: "Strava
allows 10 to connect right now." The cap I quoted was out of date, and I recommended a reorder based on it.

**Rule.** Check a third-party limit (quota, cap, rate limit, review rule) against the service's current docs or the
app's dashboard before a recommendation rests on it. If I can't check, say the number is unverified and don't build a
change on it.

---

## Repeated a workaround after its cause was gone (2026-11-24, #627)

**What happened.** I told Brian twice to use the pages.dev address for the token service because acmeapps.xyz was
blocked on this Mac. Brian: "acmeapps.xyz is NOT BLOCKED ON THIS MAC ANY LONGER". The block was a memory from earlier
the same day. I passed it on as current without checking it.

**Rule.** A memory that describes the environment (a block, an outage, a flaky host) is a snapshot. Before building
instructions on it, check it with one request. If I can't check, say how old the note is rather than presenting it as
current.

---

## The PRD states requirements, never UX (2026-11-25, #636, #637)

**What happened.** Revising PRD §8.12 for Strava's API terms, I wrote how the screens present Strava routes: "a
Strava section" on S19, and S05.2 listing them "alongside library routes, marked as Strava's, so the choice at ride
start is one list". Brian's Sketch frames draw tabs instead. Brian: "The PRD should not indicate any specific UX".

**Why I was wrong.** Layout is UX.md's and Design.sketch's. A layout line in the PRD duplicates them, goes stale the
moment the design moves, and here contradicted the design before it was finished.

**Rule.** In the PRD, write what the product must do and why (which screens have it, what the rider must be able to
tell, what data and rules apply), and point to UX.md for how it looks. No sections, tabs, lists, rows, placement or
markings in the PRD. Layout goes in UX.md, following Design.sketch.

---

## A default that sends data out is a consent question (2026-11-27, #631)

**What happened.** #631 said Sync To's defaults were "first ride on", and I applied that to every destination.
The review caught that a rider who connects Strava and swipes S10 away uploads a ride they never chose to send.
Brian: services off, only Apple Health on.

**Why I missed it.** The spec agent had flagged the gap (no doc said what an unchosen *service* defaults to), and
PRD §8.12 says "Nothing uploads without the rider's choice", with OQ-S1 resolved against automatic uploads. I took
the issue's shorthand over the PRD's rule without naming the conflict.

**Rule.** When a default makes data leave the device (an upload, a share, a write to another app), check it against
the PRD's consent rules before choosing it, and raise any conflict in planning. Defaulting to "off" for an outward
action is the safe reading of shorthand like "first ride on".

---

## A state shown on screen needs a way out while the screen is open (2026-11-28, #633)

**What happened.** The spec said an empty segments answer within ten minutes of the upload is "retried the next time
S15 appears", and I built exactly that. On the device Brian re-uploaded a ride from S15 and watched "Segments appear
once Strava has processed the ride" stay up until he left and came back. Expected: the segments show on S15 as soon
as Strava has them.

**Why I missed it.** I took "next appearance" as the whole rule, and never asked how the processing line ends for a
rider who stays on the screen, which is the common case right after an upload from S15.

**Rule.** For any transient state a screen displays (processing, pending, loading), name what ends it while the
screen stays open (a poll, a push, a timer) and test that exit with the screen open. A spec's "on the next
appearance" covers a cache, not a message the rider is looking at.

---

## A device check that needs split-second timing isn't a check (2026-11-29, #663)

**What happened.** To confirm the form Strava keeps an upload's `external_id` in, I asked Brian to turn on airplane mode
in the instant after the POST left and before its answer came back. Brian: "there is no way I can time that manual
check." The fact was already on Strava: the rides he uploaded while testing #630 carry it. `StravaLiveTests` read it
in one run (`<uuid>.gpx`, which a bare-UUID match would have missed).

**Rule.** Before handing over a device check, ask what fact it proves and whether existing data or the live test
harness (`scripts/strava-live-check.sh`) can read that fact directly. Ask Brian to recreate a fault on device only
when the fault itself is under test, and only with steps a person can actually do: no timing windows under a second
or two.

---

## A new snapshot suite needs a CI decision (2026-11-30, #678)

**What happened.** I added `ShareRouteSnapshotTests` (a glass close button, drawn in the key window), recorded its
references on the local test simulator, and pushed. CI ran it and both images failed on the runner.

**Why I missed it.** The testing rule says snapshot suites are skipped in CI, and I took that as automatic. It isn't:
`.github/workflows/tests.yml` lists each skipped suite by name, and some snapshot suites (AddWidgetSheet's) run
there on purpose.

**Rule.** When adding a snapshot suite, decide whether CI runs it, and if not, add it to the workflow's
`-skip-testing` list in the same commit. Glass or key-window suites go on the list.
## Splitting an action across a `.send` changes what the view sees in between (2026-12-01, #524)

**What happened.** For End Ride I moved the ride's finish into a new action, `finishConfirmed`, and had the Finish alert's
confirm *send* it rather than run the finish itself. All 3500 tests passed. On device, Brian found the #365 bug back:
after a Finish, the Rides list sat under the status bar. `DashboardFinishTransition` keeps the slide-away close only
while it sees `finishAlert != nil || recordingState == .ended`. The confirm cleared the alert in one action and the
finish came in the next, so the view rendered a paused ride with no alert and put the zoom back. The ride was then
ended and removed in a single action, so `.ended` never reached the view at all.

**Why I missed it.** I checked the reducers that keyed on the old action (AppFeature, LiveActivityFeature) and the
tests. I didn't look for *views* reading the state that the split changed. `confirmFinish` ending the ride in the
same action that closes the alert was load-bearing, and only a view depended on it.

**Rule.** Before moving work behind a `.send` (or splitting one action into two), grep the views for every state field
the original action changed in one step, and ask what they render in the gap. Pin a one-action property with a test
comment where it matters (the alert-finish test in `ActiveRideFeatureTests` now says why it's one action). And when
the issue's proposed shape ("the alert sends the new action") conflicts with an invariant like this, keep the
invariant and say so.

---

## A Siri check names the phrase Siri knows (2026-12-06, #691)

**What happened.** My device steps for #691 said "say 'End Ride' to Siri". No App Shortcut phrase is that: each one
carries the app's name ("End my ride in Acme Ride", "End Acme Ride"). Brian couldn't end a ride by voice and couldn't
tell whether the fix or Siri was at fault. The fix was fine; the instruction was wrong.

**Rule.** When a device step goes through Siri, copy the phrase from `CyclometerShortcuts.swift`, with "Acme Ride" in
it, and give the Shortcuts app tile or Spotlight as the fallback that runs the same intent without voice routing.

---

## "Device-verified" covers only the path that ran (2026-12-07, #697)

**What happened.** #692's `SceneDelegate` read the command center with `@AppDependency`, and I recorded that as
device-verified "on a cold launch too". In #697's device check the Start Ride quick action crashed on every cold
launch: AppIntents' getter trapped in `scene(_:willConnectTo:)`. Apple's guidance says `@AppDependency` resolves only
on intents and queries; anywhere else a read works by luck. The warm path had worked, and that is all the earlier
check proved.

**Rule.** Before relying on a framework API outside the types it documents, read Apple's reference for it (the
`app-intents-specialist` skill and its siblings). When writing "verified", name the path that actually ran (warm,
cold, killed mid-ride). A cold launch is a separate device step: kill the app in the switcher first.

---

## A merge resolution can drop main's lines without a conflict marker (2026-12-09, #678)

**What happened.** Merging main (#703) into `678-share-strava-route` hit a conflict in `AppFeature.State`: main had
added the #697 launch members and the #691 tab-presentation members right where the branch added
`isRideOrSummaryUp`. The resolution kept only the branch side. The merge was pushed without building, and CI failed
with "no member `hasUnfinishedTabPresentation`" and a type-check timeout.

**Rule.** After resolving a merge, run `git diff main HEAD -- <file>` on every conflicted file and read every `-`
line: each one must be something the branch removes on purpose. Run `build-for-testing` before pushing a merge commit.

---

## Security findings went into a tracked file in a public repo (2026-12-11, #729)

**What happened.** I appended a Strava security audit to `tasks/todo.md` and pushed it on #729's branch. It described
a weakness Brian had chosen not to fix, and what an attacker would gain from it. `/code-review` caught it before
merge; the text stays visible in the PR's commits.

**Rule.** Unfixed or accepted security findings never go in a tracked file, a commit message, a PR or an issue: both
repos are public. An issue for a fix names the risk in general terms only. Before writing audit output into the
repo, split it: quality and architecture findings may go in, exploitable findings stay out.

---

## A snapshot capture change needs single-test runs, not just full runs (2026-12-11, #666)

**What happened.** For #666 I replaced the dashboard's key-window capture with one that lets the view sit on screen a
second first, re-recorded only the references that failed, and verified with the suite alone plus 3 full runs. All
passed. `/code-review` noticed that the light references now disagreed about identical widgets. Run one test at a time,
Paused and Riding failed on the branch (whole-screen background noise, digit edges) and passed on `main`: the new
capture drew differently depending on what had run earlier in the process. Suite order hid it.

**Rule.** When a change touches how snapshots are captured (not what they show), verify each changed test alone as
well as in suite order, on the test simulator, and compare against `main` the same way. After re-recording, check that
references of identical content agree pixel for pixel; a reference that "didn't need" re-recording may hold the other
rendering.

---

## A "redundant #require" warning can mean the #require checks nothing (2026-12-18, #759)

**What happened.** The compiler said `#require(NavigationRoute(coordinates:maneuvers:))` was redundant because the value
"never equals nil", and I deleted the `#require`. The init is failable. The `#require` was assigned straight to the
optional `activeRoute`, so `T` was inferred as `NavigationRoute?`: it unwrapped nothing, and the warning was right
about that expression, not about the init. Code review caught it.

**Rule.** Before deleting a `#require` the compiler calls redundant, look at the declaration it wraps. If it's failable,
the context is widening `T` to an optional: bind it first (`let route = try #require(…)`), then assign. Don't take a
diagnostic's wording as a fact about the API it names.

---

## An issue's scope can ask for the impossible (2026-12-20, #347)

**What happened.** In my #347 comment I asked for "a 60+ min ride recorded with the SwiftUI template", because the issue's
scope says 60+ minutes. Instruments crashed processing a 30-minute ride, so that recording can't be made.

**Rule.** Before repeating an issue's requirement as the next step, check it can actually be done. For Instruments,
keep captures to 15 minutes or less. Answer "does it grow over a long ride?" with several short captures in the same
ride, not one long trace.
