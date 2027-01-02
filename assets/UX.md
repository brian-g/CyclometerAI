# Cyclometer — UX Specification
**Version:** 0.8.2  
**Date:** 2026-11-23

**Updated:** 2027-01-02 — §W4 (#770): the 2×1 shows the current zone's number left of Avg.  
**Updated:** 2027-01-01 — §S10, §S14 and §S15 (#831): an indoor ride shows an indoor cycling icon instead of a map in the Ride list, and its Ride Summary and Ride Detail have no map, climbing, vehicle passes or route.  
**Updated:** 2026-12-31 — §S23: auto-end closes an idle paywall opened from the dashboard, as it does a tab's.  
**Updated:** 2026-12-30 — §S14 Date Groups (#813): the list is grouped under This Week, Last Week, Earlier This Month and month headers.  
**Updated:** 2026-12-29 — An unlock finishes the tap that opened the paywall (#814): the rule is in §S23, and §S07, §S08, §S10, §S12.1, §S14 and §S15 say what each finishes.  
**Updated:** 2026-12-28 — Radar and weather while Free (#792): §W7 and §W10 show locks, and no radar alert fires. §S05.1 and §S20 show one locked Weather row, §S08 doesn't list Weather, and §S15 keeps recorded weather. The radar's row in §S05.1 and the Sensors sheet is locked. No WeatherKit call is made. On §S11 and §S02, an unlock from Pair now finishes the pairing.  
**Updated:** 2026-12-28 — Dashboard pages while Free (#791): §S05 "Obscured pages" is new; §S07's Add and §S08's Empty page open the paywall.  
**Updated:** 2026-12-27 — Strava disconnected with a ride to send: §S10's Finish Ride queues the ride and an alert says it wasn't sent; §S15's Synced To draws it unsent, with Reconnect.  
**Updated:** 2026-12-26 — Radar while Free (#790): on §S11 and §S02, Pair on a radar opens the paywall, and a paired radar shows a lock and "Unlock to use". §S23 no longer lists "Unlimited sensors".  
**Updated:** 2026-12-26 — Services while Free (#667): §S15's unsent Synced To capsules lock; §S14's Sync swipe and §S12.1's Connect, Reconnect and Retry open the paywall; Strava's routes (§S19, §S05.2) and segments (§S15) hide, as with Strava not connected; a Strava route shared to the app opens the paywall.  
**Updated:** 2026-12-26 — §S10 Sync To's Locked state built (#793). §S12 Accounts (#793): Add N Rides to Apple Health, and the alert that offers the same rides on the unlock.  
**Updated:** 2026-12-25 — §S23 Paywall (#788): new. The unlock prompt every locked feature opens: the trigger's headline, the other features (AR glasses not listed), "Unlock Acme Ride — <App Store price> once", "No subscription. Yours forever." and Restore Purchase. An unlock closes it; a cancel, a pending purchase or a failure leaves it open. No Sketch frame: this section is the record.  
**Updated:** 2026-12-19 — §W4 and §W5 (#766): the watermarks no longer give most of their height to zone 1. Each starts where Z1 is as tall as an average of Z2–Z4, and keeps its top (max HR; 150 rpm). A reading off the scale is drawn at its edge, so coasting still drops to the bottom. The sheets' charts keep their full axes.  
**Updated:** 2026-12-18 — §S12 defaults (#748): Auto-dim and Place Names start off, Resume When Moving starts on. Auto-pause and Show Live Activity stay on. A rider who has already saved settings keeps their own values.  
**Updated:** 2026-12-18 — §S12's Zones rows (#746): each zone's segment is as wide as the zone, not a fifth of the bar. A narrow zone is at least 4 pt; Sprint is as wide as Zone 4; crowded labels move apart.  
**Updated:** 2026-12-17 — §W4 and §W5 (#745): W4's zone-colour border on the left edge is 6 pt wide, doubled from 3 pt so the zone reads at a glance. W5 gains the same border in the current cadence zone's colour. With no reading (or coasting, for W5) neither draws a border.  
**Updated:** 2026-12-18 — §S12's HR Zones and Cadence Zones pages (#753): each zone row starts with a dot in its zone colour, the colour its chart band, donut slice and the sheets' time-in-zone rows use.  
**Updated:** 2026-12-17 — §S14 and §S19 on a wide display (#747): on an open iPhone Duo the list and the picked ride (S15) or route (S20) sit side by side, with "Select a Ride" / "Select a Route" in the detail pane until a row is tapped. Folded, or on any other iPhone, a row pushes the detail as before. Deleting the ride or route the pane shows closes it.  
**Updated:** 2026-12-14 — §S20 Directions to Start (#736): an icon in the toolbar, before Use Route, opens the rider's maps app with directions from where they are to the route's first point, in the maps app's own travel mode. Off until the polyline loads; shown while recording and for a Strava route.  
**Updated:** 2026-12-13 — §S19 and §S20 maps, and §W10's wind map on a route (#715): start and finish flags hide past the direction arrows' cutoff, so a zoomed-out map shows the polylines alone. S19 opens with no flags or route names until the rider zooms in; a route framed whole on S20 that runs past the cutoff shows none.  
**Updated:** 2026-12-13 — §S22 on Apple Watch (#712): the Smart Stack gets the Lock Screen's content in two rows, the status mark and speed, then elapsed time and distance, instead of the island's compact views. CarPlay draws the same layout.  
**Updated:** 2026-12-12 — §S19 import (#721): a file that matches a saved route (same name, point count within 2%) asks "Duplicate Route" / "This route has already been imported." with Overwrite and Cancel. Overwrite replaces the saved route and keeps it linked to its rides; Shortcuts' Import Route asks the same.  
**Updated:** 2026-12-12 — §S12 is shorter (#714): HR Zones and Cadence Zones are one Zones section of two summary rows, each a colour bar of the five zones with their boundaries, pushing a page that holds the old section (Resting and Max HR, the steppers, Reset). Place Names and Show Live Activity say what they do in their subtitles. Auto-dim and its slider move up under Auto-pause.  
**Updated:** 2026-12-11 — §S19 and §S05.2 (#706): the Local list starts with the route whose start is nearest the rider, in a straight line. It's newest first without a location fix. A route imported in the last half hour goes first, with a "New" badge on its thumbnail. The Strava tabs stay newest first.  
**Updated:** 2026-12-10 — §S05.1 (#709): the Bike row isn't shown until Phase 2 builds the bike picker; Design.sketch's frame still draws it.  
**Updated:** 2026-11-30 — §S19 From the share sheet, §S20 and §S12.1 (#678): Acme Ride is a share-sheet destination for a Strava route link. The extension says "Route Ready — Open Acme Ride to see it." (iOS won't let it open the app), and the app opens the route's S20 from the Strava tab when it next becomes active, within ten minutes. Not connected: S12.1 first, with "Connect Strava to open the route you shared." under the button. Any other link: "Can't Open This".  
**Updated:** 2026-11-30 — §S10 can't be swiped away (#670): only Finish Ride sends the ride (and saves the title, notes and Sync To defaults); Delete throws it away. No grabber.  
**Updated:** 2026-11-29 — §S12.1 and §S10 (#669): a Strava sign-in missing a scope says so at once, with Sign In Again; one without “Upload your activities” isn't saved.  
**Updated:** 2026-11-29 — §S05.2 (#636): None is a toolbar button on every tab, replacing the None row; the picker opens on the tab of the route already chosen; Strava rows carry the Local tab's checkmark in place of S19's chevron.  
**Updated:** 2026-11-28 — §S19 Strava tab and §S20 for a Strava route built (#634): rows with gain and a chevron, no swipes or map; the Local tab's distance and gain filter, which reads the whole list while on; footers for a failed read and a missing `read_all`, then Powered by Strava; offline, the routes opened in the last seven days; S20 hides Weather and puts View on Strava under the distance; S20's Strava Segments placeholder removed (dropped from Phase 2, #637); Use Route no longer clipped under a long name; no Wind toggle in a Strava route's map sheet  
**Updated:** 2026-11-28 — §S15 Strava Segments and §S15.1 built (#633): the row heads the Synced To card; S15.1's rows add distance and grade under the name and a KOM/QOM badge (`crown` + rank) beside the PR medal (`medal` + rank, gold/silver/bronze); hidden efforts aren't listed; no best time (one read per segment)  
**Updated:** 2026-11-27 — §S15 Synced To, §S14's Sync swipe and §S12.1's Uploads section built (#632): S15 shows no progress (a ride on its way is drawn sent) and a failure on a line under the capsules, with Retry; a grey capsule sends at once; Apple Health is filled for another source's workout too; a Strava activity deleted on Strava is found when its capsule is tapped and the ride offered again. Progress is on S12.1.  
**Updated:** 2026-11-27 — §S10 Sync To built (#631): capsules between Notes and Summary, as Design.sketch's Sync Options frame draws them; a disconnected service reconnects in place rather than opening S12.1; never chosen, Apple Health starts on and a service off. The Locked state waits for #667.  
**Updated:** 2026-11-25 — §S12 Accounts and §S12.1 built (#629): one row per supported service (Strava), after Cadence Zones; S12.1's Permissions copy.  
**Updated:** 2026-11-25 — Strava screens checked against Design.sketch (#637). §S05.2 and §S19: routes in source tabs, **Local** then one per connected service; a Strava route is a cache, chosen or opened, never imported (PRD §8.12). §S15: the Strava Segments row opens the new §S15.1 sheet of efforts, and Synced To is one capsule per destination, replacing the row-per-destination Sync section. §S20: Strava segments dropped from Phase 2. §S12.1: drawn, and Disconnect also removes Strava routes.
**Updated:** 2026-11-23 — §S10 includes the services to sync section.
**Updated:** 2026-11-22 — §S20 mirrors §S15 (#570): a half-screen map header that fades and stretches with the scroll, the route's name and distance over the fade, the name moving into the toolbar; tapping the map opens a sheet with S15's Map Options (Standard or Satellite, the forecast wind layer, Plain or Grade coloring). Elevation becomes heroes (Ascent, Descent, Steepest; Max Grade leaves the Summary). Weather adds the temperature and humidity ranges and the wind shares for a ride starting now. §W10's wind map keeps 220 pt.  
**Updated:** 2026-11-22 — §S10 is simpler (#645): its Elevation Profile and Heart Rate Zones are gone, and its Ride Stats become §S15's Summary, led by Distance and Time, with Route its own section. S10 now shows the ride's calories there. Its Name row is now **Title**, and a **Notes** field follows it, both laid out as §S15's Edit sheet.  
**Updated:** 2026-11-22 — HKWorkout is no longer automatic: §S10's Sync To writes it when S10 closes, only when the rider leaves Apple Health on, like any service, so a ride also sent to Strava doesn't duplicate in Fitness or on Strava. Crash recovery (#277) follows the remembered choice. §S15's Sync section lists Apple Health.  
**Updated:** 2026-11-21 — Strava (Phase 2, PRD §8.12): §S10's Sync To section, as Design.sketch draws it, chooses the ride's destinations (Strava, Apple Health) and replaces the Sync button and Service Sync sheet. New §S12.1 Strava Account under §S12 Accounts. §S15 gains a Sync section and Strava segment efforts; §S20 shows segments for routes imported from Strava. §S19's import and §S05.2 gain From Strava.  
**Updated:** 2026-11-19 — Orphan workouts (#584): a ride closed out as an orphan at launch that the rider had already ended keeps its real end time and export (#357), so §S10's HKWorkout is now written for it like any other ride. One with no ride-end marker still gets none, since its end time is the relaunch.  
**Updated:** 2026-11-19 — Optional permissions (#596, #597): §S01's Next waits for Location only; Bluetooth and Motion and Fitness are Optional, and each row's Required/Optional label comes from the gate itself. §S11 (and so §S02) replaces "Searching for sensors…" with "Bluetooth Not Allowed" and an Open Settings button when Bluetooth is refused. §S12's Privacy Policy row opens the web policy instead of a bundled copy (#598).  
**Updated:** 2026-11-17 — History unavailable (#206): when a store fails to open at launch, the app runs on a stand-in instead of crashing. S14 and S19 then say history is unavailable and offer Reset; the track store alone failing leads S14 with a notice. §S14 History Unavailable.  
**Updated:** 2026-11-14 — Rain along the route (#152): with a route loaded, the dashboard's top banner says when rain is ahead ("Rain 70% · 18.4 km ahead", or "· here"). It is silent, lasts four seconds and shows on every check (about 10 minutes apart) while rain is ahead. It ranks below source switch and calibration and above off-route. §S05 and §W10.  
**Updated:** 2026-11-13 — Wind map (#561): §W10's sheet opens on a map of the wind (an even field of arrows from W10's reading on a free ride; the forecast along the route ahead while following one), and §S20's map draws the forecast wind along the route. One sample per 10 km, 2 to 8, each the forecast for the hour the rider gets there. §S15's map-sheet wind layer is left for a follow-up.  
**Updated:** 2026-11-13 — §S05.1 Weather follows the route (#559): with a route chosen, the weather is at the route's start, not where the rider is, and needs no location access. Choosing a different route on S05.2 fetches it again; None goes back to the rider's position.  
**Updated:** 2026-11-12 — §S20 Weather built (#204): live conditions at the route's start and the hourly strip for a ride on it, fetched each time S20 appears; Previous Rides rows gain their conditions. The forecast strip's "Now" now labels the hour containing the current time, on S05.1 and W10 too. Offline is named: "Offline: Weather unavailable" on §S20, §S05.1 and W10's sheet, "Weather unavailable" for any other failure. The map's wind overlay moves to #561.  
**Updated:** 2026-11-11 — §S15 Weather built (#151): its own section after Time, with the ride's temperature and humidity ranges and a headwind / crosswind / tailwind bar of moving time. Not in §S10. WeatherKit's attribution footer is now smaller everywhere: the mark `Spacing.weatherMark` (12 pt) high, "Legal" in caption2.  
**Updated:** 2026-11-11 — §W10 Weather built (#150): wind first, with an arrow relative to the direction of travel; 2×1 and 1×1; rain within two hours takes over the card; "Sheet: Weather" added. §S08's Weather section lists it.  
**Updated:** 2026-11-04 — "Sheet: Heart rate" gains Average and Max under Heart Rate and Zone (#531), as §W5's Cadence sheet has.  
**Updated:** 2026-10-23 — Ride metrics pass. New widgets, none built yet: §W19 Distance Remaining and §W20 ETA (#461), §W21 Sunset (#462), §W22 Climb (#463), §W23 Active Calories with its Calories sheet (#465). §S05's Bottom Toolbar gains the Sensors sheet that the Sensor button (#466) and a new quiet Low Battery indicator (#464) both open. §S10 points to that indicator. §S15's Stats gain average and max HR, ascent, descent and calories (#460).  
**Updated:** 2026-11-03 — §S08's categories are now collapsible sections (#517): Ride, Heart, Power, Fitness, Elevation, Weather, Route, with uppercase `brPrimary` headline headings. Each starts expanded and reopens as the rider left it. A section with nothing to list isn't shown, and Cadence is listed only with a cadence sensor paired.  
**Updated:** 2026-11-02 — Widget sheets show their readings as small-hero columns, as "Sheet: Calories" does (#494): "Sheet: Ride metrics", "Sheet: Heart rate", "Sheet: Elevation", §W5's Cadence sheet and §Widget Details' new **Sheet readings**. "No HR Source" moves to the Heart rate sheet's footer.  
**Updated:** 2026-10-29 — §W23 Active Calories and "Sheet: Calories" added and built (#465), 1×1 in §S08's Ride section. §S10's active energy is now shown live, on W23.  
**Updated:** 2026-10-28 — §W22 Climb added and built (#463), 2×1 in §S08's Route section.  
**Updated:** 2026-10-28 — §W21 Sunset added and built (#462), 1×1 in §S08's Ride section.  
**Updated:** 2026-10-28 — §W19 Distance Remaining and §W20 ETA added and built (#461), both 1×1 in §S08's Route section.  
**Updated:** 2026-10-26 — §S10 gains a trash button to delete the ride just finished (#452). Deleting any ride, there or by §S14's swipe, now deletes its Health workout too, the decision #277 left open.  
**Updated:** 2026-10-20 — §W5's zone bands are the rider's five cadence zones, drawn with or without readings, in the HR zone colours. §S12 gains a Cadence Zones section to set them (#79).  
**Updated:** 2026-10-20 — §S12 wheel size is the inline picker as built, not a navigation row (#101 closed not planned, #84).  
**Updated:** 2026-10-13 — §S12 gains Show Live Activity (#313).  
**Updated:** 2026-10-12 — §W1, §W4 and §W5 share one trend ▲/▼ (#402): right of the value, level with the tops of its digits and a quarter of their height. W4's moves off the unit, where Design.sketch drew it, and W5 gains one: cadence against the ride average, by more than 5 rpm.  
**Updated:** 2026-10-10 — Added S21 for the Live Activity.  
**Updated:** 2026-10-10 — §W1's above/below-average indicator moved from AVG to the speed (#81): ▲/▼ as W4's, right of the value and level with its top, at every size.  
**Updated:** 2026-10-04—  Added details for additional widgets.
**Updated:** 2026-10-09 — §W14–§W18 added and built (#387): Ascent, Descent and Grade (1×1), Elevation and Route Elevation (2×1), and the Elevation sheet they share. Altitude now comes from the barometer.  
**Updated:** 2026-10-01 — §S07 edit mode built (#141): Add and Done replace the status bar beside the Dynamic Island, the dashboard can't be minimised until Done, widgets shrink into hairline-bordered cards (glass frames bled into each other, so they were dropped at review), and a rider who removes every widget keeps one blank page. Add stays disabled until §S08 (#142).  
**Updated:** 2026-10-09 — §W4/§W12 built with the Heart rate sheet (#145). W4 is built as W5 Cadence: a last-hour watermark on zone bands, a trend ▲/▼, and Avg/Max at 2×1. W12 follows Design.sketch "W12 - Zones": a donut and the time in each zone. The sheet's chart is the Cadence sheet's, for heart rate. §W4's zone labels now use §S12's names.  
**Updated:** 2026-10-02 — §S08 opens from an empty cell (#368): in edit mode each empty cell shows a dashed slot; tapping it lists only the sizes that fit with that cell as their top-left, and adds there.  
**Updated:** 2026-10-02 — §S08 Add Widget built (#142): Add opens it; a widget goes into the first open spot on the page the rider is on, and an entry that page can't take is dimmed. "Empty page" inserts a blank page after the current one. Tapping an empty cell is not yet built (#368), nor is rearranging by drag (#367).  
**Updated:** 2026-10-02 — §S07 widgets can be moved by drag (#367): onto an empty spot that fits, or swapped with a widget of the same size; any other drop springs back. Nothing reflows yet, so §S05 "Customization" 2's "shift other items around" waits on the open questions in §S07.  
**Updated:** 2026-10-02 — §S07 no longer appends a blank page on entering edit mode (#142): new pages come only from §S08's "Empty page", as §S05 "Customization" 5 says.  
**Updated:** 2026-10-01 — §S07 edit mode built (#141): Add and Done replace the status bar beside the Dynamic Island, the dashboard can't be minimised until Done, widgets shrink into hairline-bordered cards (glass frames bled into each other, so they were dropped at review), and a rider who removes every widget keeps one blank page. Add stays disabled until §S08 (#142).  
**Updated:** 2026-10-01—  Removed the statement about §S5's second page having a full-screen map.
**Updated:** 2026-10-02—  Added interaction for the Add Widget sheet
Updated:** 2026-10-01—  Removed the statement about §S5's second page having a full-screen map.
**Updated:** 2026-09-28 — §S19's list / map toggle leaves the toolbar for a floating glass button at the bottom trailing edge, above the tab bar and a minimised ride (#331).  
**Updated:** 2026-09-26 — No iPhone workout session (#318, PRD §9.4): §W12's time in zone, when built, accumulates locally from the dashboard's HR readings, not from HealthKit's live zone updates.  
**Updated:** 2026-09-26 — HKWorkout retry (#277): §S10's workout is retried until it lands — after the next Finish, and at the next launch unless that launch resumes an unfinished ride — including for a ride closed out at launch after a failed save. Rides that ended before this change are not written retroactively, nor is a ride closed out as an orphan at launch, whose end time is the relaunch rather than the ride's.  
**Updated:** 2026-09-26 — Health's preferred HR zones (#238): §S12's zones, and with them the dashboard, S10 and S15, come from the rider's zones in Apple Health unless overridden in S12. §S10's workout carries the app's zones only when the rider has an S12 override.  
**Updated:** 2026-09-25 — Active energy (#276, supersedes #274): §S10's workout carries an energy estimate from the recorded track and the rider's Health body weight, so it earns Move credit; none without a body weight. §S01's HealthKit list adds the body-weight read and energy write.  
**Updated:** 2026-09-25 — §S10 default ride name gains the start's place name from a reverse geocode (#283), swapped in without waiting and never over a name the rider typed; §S12 gains a Place Names toggle to turn it off.  
**Updated:** 2026-09-23 — S10 built (#249): presented as a sheet when Finish is confirmed, after the ride's save lands; titled and closed by **Finish Ride** as in the Sketch frame; the HR zone pie is derived from the saved track against the rider's current zones; unnamed rides get a default name (route, else time of day + loop / out and back); the frame's Description, Bike and Sync To rows are not built.  
**Updated:** 2026-09-22 — HKWorkout write (#250): §S10 writes it after the ride is saved, not before the summary presents, skips overlapping workouts from other sources, and carries no energy yet, so no Move credit (#274); Apple Health is a future row in the Phase 2 Service Sync sheet. §S01's HealthKit list adds the workout read and distance write.  
**Updated:** 2026-09-17 — M8 spec reconciliation (#202): the "Coming Soon" placeholder sentence in §S04 is gone — the Routes tab is built; S19's purpose no longer reads as though the service imports are MVP sources.  
**Updated:** 2026-09-06 — M8 scope pass: Add Routes View and Route Detail to M8 work.  
**Updated:** 2026-08-14 — M10 scope pass: S11 rewritten as the flat device list the Sketch frame shows; S12 loses Set Do Not Disturb, defers Accounts to Phase 2, and moves wheel size to a detail screen; S01 drops the Files permission and asks for Location When In Use  
**Previously updated:** 2026-05-21 — Dashboard vision rewritten; S05.4 reframed as factory default; S05.5 removed  
**Status:** In Progress  
**Author:** Brian (UX Design)  
**Companion Document:** `PRD.md` — defines *what* each screen must do; this document defines *how* it is structured.

---

## About This Document

This document provides screen-level UX detail for every screen in Cyclometer's screen inventory. Each screen section includes:

- **Purpose** — what the screen accomplishes for the rider
- **Layout** — component hierarchy and spatial organization
- **Components** — individual UI elements with states and annotations
- **Interactions** — gestures, transitions, and edge cases
- **Eyes-Free Considerations** — how the screen behaves when the rider cannot look at it
- **Design Tokens** — which color and typography tokens apply
- **Open UX Questions** — decisions needed before implementation

The screens in this document correspond 1:1 with the Screen Inventory in `PRD.md §7`.

---

## Source Files

All design artifacts are in `assets/design/`. These files are the source of truth for visual design; this document provides annotation and interaction specification to accompany them.

| Asset | Path | Contents |
|---|---|---|
| Primary UI design | `assets/design/Design.sketch` | Screen layouts and component specs for S01–S20 |
| App icon | `assets/design/CyclometerIcon.sketch` | App icon artwork, all iOS size variants |
| Color tokens | `assets/design/colors.md` | 30 semantic tokens, light + dark mode hex values, WCAG AA notes |
| D-DIN fonts | `assets/design/d-din/` | D-DIN family (Regular, Bold, Italic, Condensed, Condensed Bold, Exp, Exp Bold, Exp Italic) — SIL Open Font License. Currently only need the Condensed for this project. |
| Icons | `assets/design/icons` | Set of SVG icons that should be added as SF Symbols extensions. |

> When implementing any screen, open `assets/design/Design.sketch` first. This UX.md provides interaction annotation and open questions that supplement the Sketch layouts — it is not a standalone specification.

---

## Screen Index

| ID | Screen | Phase | Status |
|---|---|---|---|
| [S01](#s01-onboarding--welcome) | Onboarding — Welcome | MVP | Complete |
| [S02](#s02-onboarding--sensor-pairing) | Onboarding — Sensor Pairing | MVP | Complete |
| [S03](#s03-onboarding--profile-setup) | Onboarding — Profile Setup | Cut | Complete |
| [S04](#s04-home) | Home | Deferred | Deferred |
| [S05](#s05-active-ride-dashboard) | Active Ride Dashboard | MVP | **Priority — Detailed UX Needed** |
| [S05.1](#s051-start-sheet) | Start Sheet | MVP | Priority |
| [S05.2](#s052-route-picker) | Route Picker | MVP | Complete |
| [S05.3](#s053-active-ride-accessory) | Active Ride Accessory | MVP | Complete — refer to prototype |
| S05.4 | Widget Layout — Factory Default | MVP | Grid resolved — see S05 |
| [S05.5](#s055) | Widget Layout 2 | Removed | — |
| [S06](#s06-radar-alert) | Radar Alert | MVP | Stub |
| [S07](#s07-dashboard-customization) | Dashboard Customization | Phase 2 | Stub |
| [S08](#s08-add-widget) | Add Widget | Phase 2 | Stub |
| [S09](#s09-ride-paused) | Ride Paused | MVP | Stub |
| [S10](#s10-ride-summary) | Ride Summary | MVP | Complete |
| [S11](#s11-device-management) | Device Management | MVP | Complete |
| [S12](#s12-app-settings) | App Settings | MVP | Stub |
| [S13](#s13-hr-zone-configuration) | HR Zone Configuration | Deprecated | Stub |
| [S14](#s14-ride-history-list) | Ride History List | MVP | Stub |
| [S15](#s15-ride-detail) | Ride Detail | MVP | Complete |
| [S16](#s16-training-zones-graph) | Training Zones Graph | Cut | Stub |
| [S17](#s17-apple-watch) | Apple Watch | Phase 2 | Stub |
| [S18](#s18-ar-hud-configuration) | AR HUD Configuration | Phase 3 | Stub |
| [S19](#s19-route-management) | Route Management | M8 | Stub |
| [S20](#s20-route-detail) | Route Detail | M8 | Stub |
| [S23](#s23-paywall) | Paywall | M12 | Complete |

---

## Global Design Notes

The design should be aligned with Apple HIG and use standard SwiftUI components and layout. All screens have a dark and light mode.

## Alignment

- Numbers arranged vertically and of the same unit must always be aligned to the right
  - Exception: a widget sheet's readings (§Widget Details, **Sheet readings**, #494) are left-aligned columns, each under its label, and stay left-aligned where a row wraps
- Horizontal text should always be baseline aligned unless otherwise noted

### Typography Scale

The type ramp is scalable on the dashboard depending on the device and scale using Apple Dynamic Type. Cyclometer should be able to run on any iPhone that supports iOS 27. Use the standard font style on iOS, SF Pro Rounded.

Units should always be set baseline aligned with their corresponding values.

- [ ] Define heading, subheading, metric (large numeral), label, caption scales
- [ ] Specify font: D-DIN Condensed (see `assets/design/d-din/`) for hero number

### Color Tokens
- All semantic color token names and hex values are defined in `assets/design/colors.md`
- Use `br`-prefixed token names (e.g., `brPrimary`, `brHRZone3`, `brRatingBad`) in all annotations
- Do not specify raw hex values in this document; reference token names only

### Spacing System
- [ ] Define base unit and scale (e.g., 4pt base)
- [ ] Do not override the padding on any page but the Dashboard. The dashboard should use the 4pt padding.

### Opacity Tokens
- Opacity values must be tokenized, not inline literals. Tokens live in `DesignSystem/Opacity.swift`.
- `watermark` (0.2) — background sparkline / watermark behind a dashboard hero number (e.g. W1 speed history).
- `iconTile` (0.14) — tinted square behind a sensor row's SF Symbol (`SensorListRowView`).
- `turnOverlay` (0.9) — the centred turn instruction's card (`TurnInstructionOverlay`, Sketch `Sxx - Route overlay`).
- `unavailable` (0.4) — an §S08 Add Widget entry the current page can't take.
- `liveActivityCard` (0.85) — the §S22 Live Activity's `bgPrimary` card on the Lock Screen. The least that keeps its text at WCAG AA over any wallpaper (`LiveActivityContrastTests`).
- `obscuredPage` (0.6) — the `bgSecondary` wash over an obscured dashboard page's blur (§S05 "Obscured pages", #791).

### Navigation Pattern
The navigation in the app will follow standard iOS application guidelines patterns. In this case, the application to model is the Apple Music app. The bottom TabView should have the following 3 items:

- Rides
- Routes
- Settings

There will be a button in a toolbar at the top-right of the screen to start a ride. The toolbar button should have:

- Accessibility label: Start ride
- Icon: play-fill
- Hidden when a ride is active
- When pressed, will display the Start Ride sheet.

When a ride is active, the Start ride toolbar item will be hidden. All three tabs are functional in MVP; the Routes tab is S19.

### Dashboard

The dashboard is a custom full-screen popover screen. It can use all of the space on the screen including the safe areas. It is composed of widgets in a 2 (wide) x 7 (tall) grid. The widgets are defined below. Each widget conforms to sizes that relate to how much of the grid they take up denoted in grid units, see below. 

The dashboard is composed of multiple pages that can be swiped between during a ride. Each page is composed of widgets. The map widget in the 2x2 configuration will go under the safe areas of the phone when it is the first or the last widget on a page.

The dashboard is sparse, so an empty grid item will not get auto-filled by if one is removed.

#### Customization

1. Entering customization mode is done by a long press on the dashboard. In customization mode, there are 2 additional buttons added that obscure the time to the left of the dynamic island, and to the right of the dynamic island. On the left is a "+" button that will add widgets and pages, On the right is a "check" button that exits customization mode.
2. In customization mode, the widgets will display with a small "-" minus icon to remove a widget. They can be dragged to other locations which will shift other items around. They cannot be resized to other variants of the widget.
3. When a widget is removed from the dashboard page, an empty space will be shown. Tapping that empty space will, or any empty grid space, will open the widget add slider, filtered to only the widgets that will fit in the space. 
4. When the add button is tapped, a sheet of all of the widgets is shown grouped by type. Each widget in the list will show a preview of what it will look like during a ride or with the sensor available. All widgets will show even those that have no associated sensor. The user must choose a variant and that variants size will be used when added. 
5. New pages will not be auto-created like in the iOS springboard. A new page is the first special item to add to the dashboard. It will always add at after the page being shown.
6. If a user removes all of the widgets from a page, the page is removed when the user declares that they are "done".

### Sheet standards

With the exception of the dashboard, all sheets should have a close button in the upper left (or a back button if there is a nested sheet). 

As built (#335): the close is the system `Button(role: .close)` at `.cancellationAction`, so it sits in the sheet's corner and moves with the detent. Every sheet gets it from `.sheetCloseButton()` (`UI/Components/SheetCloseButton/`). S10 is the only other exception: Delete keeps its upper-left slot (#452), and only Finish Ride or Delete closes the sheet. It can't be swiped away (#670).

### Widget Size Convention

Widget sizes are expressed as **WxH** (width × height) in grid units. The dashboard grid is 2 columns × 7 rows. Cell dimensions are approximately 201×96pt on iPhone 17 Pro.

| Size | Grid units | Approximate pt on iPhone 17 Pro |
|---|---|---|
| 1x1 | 1 col × 1 row | 201 × 96 |
| 2x1 | 2 col × 1 row | 402 × 96 |
| 2x2 | 2 col × 2 rows | 402 × 195 |

This convention matches the frame naming in `Design.sketch`.

### Widget Symbol Convention

A 1x1 widget carries an SF Symbol in its lower right (#491): `footnote` (#501: `title2` was too big), `textSecondary`, inset `sm` as the label. It marks the card at a glance, so it is drawn in every state, empty ones included. VoiceOver doesn't read it. A widget that also comes in larger sizes draws it at 1x1 only.

| Widget | Symbol |
|---|---|
| W1 Speed | `gauge.open.with.lines.needle.33percent` |
| W3 Duration | `stopwatch` |
| W4 Heart Rate | `heart.fill` |
| W5 Cadence | `tire` |
| W6 Distance | `ruler` |
| W11 Pace | `hare.fill` |
| W14 Ascent | `arrow.up.forward` |
| W15 Descent | `arrow.down.forward` |
| W16 Grade | `mountain.2` |
| W19 Distance Remaining | `point.bottomleft.forward.to.arrow.triangle.scurvepath` |
| W20 ETA | `alarm` |
| W21 Sunset | `sunset.fill` |
| W23 Active Calories | `bolt.fill` |

W9 Directions has none: its turn arrow already marks it. W2 Average Speed and W12 HR Zones have none yet, until a suitable symbol is found.

### Safe Area Handling
- [x] Dynamic Island behavior on active ride dashboard. If the map is at the top or at the bottom in a 2x2 configuration, the map will bleed into the safe area.
- [x] Home indicator avoidance on metric tiles

---

## S01 — Onboarding — Welcome

**Phase:** MVP  
**Purpose:** Introduce Cyclometer, establish trust, and request system permissions (Bluetooth, Location, Motion and Fitness, HealthKit).

### Layout
> *Refer to `assets/design/Design.sketch` — S01.*

### Permissions Flow
- Bluetooth (optional — BLE sensors; without it speed and distance come from GPS)
- Location **When In Use** (required for GPS track)
- Motion and Fitness (optional — the barometer, for elevation; without it elevation comes from GPS (#387).
  *Where the hardware exists* — see the availability note below)
- HealthKit (read: HR, resting HR, max HR, date of birth, body weight and biological sex — the last
  three for the workout's energy estimate — and workouts — only to avoid saving a ride twice; write: the `HKWorkout` recorded when the rider sends the ride to Apple Health from §S10's Sync To, with its cycling distance and active energy — both are requested together so the rider
  answers one sheet)

> **Revised 2026-08-14 (M10).** Two corrections to the list this screen used to show.
>
> - **Files is not a permission.** The app writes ride GPX into its own `Documents/Rides/`, which needs no
>   authorization — visibility in the Files app comes from the `UIFileSharingEnabled` and
>   `LSSupportsOpeningDocumentsInPlace` Info.plist keys, set at build time. There is no prompt to present, so
>   an oval that can never turn green was removed rather than left showing a permanent question mark.
>   The Files row is still present in `Design.sketch` — S01 and needs deleting there.
> - **Always cannot be asked for here.** iOS grants When In Use first and only allows escalation to Always
>   afterwards, from a running app that is already using location. Onboarding therefore requests When In Use;
>   the escalation prompt is raised at the first ride start, where background recording is the thing the rider
>   is asking for and the reason for the upgrade is legible.

> **Revised 2026-08-16 (M10, #95).** A permission can be *unavailable* as well as granted or denied.
> `CMMotionActivityManager.isActivityAvailable()` is false on the Simulator and on devices without a
> motion coprocessor, and in that state the authorization never leaves `notDetermined` however often it
> is asked. `PermissionsClient` reports this as `.unavailable`, and S01 must treat it as **non-blocking**
> — otherwise Next can never enable and the app cannot be run in the Simulator at all. `.unavailable` is
> not a refusal, so it is drawn neither as a checkmark nor as a red X.
>
> HealthKit is the mirror case: its read authorization is *undeterminable by design*, so `.health` can
> never report `denied`. It shows a checkmark once asked and never a red X, which is why it stays
> optional for Next.

### Interactions
For each permission item, when the user taps it, the system permission prompt will be displayed. When permission has been successfully granted for an item, the circle to the left of the item will become a filled circular checkmark. If they deny a permission, it will be a red X.

Location is the only required permission: if the user blocks it, they cannot proceed, and must go to iOS Settings to re-enable it. There is no skip affordance. Bluetooth, Motion and Fitness, and Health are optional. Without Bluetooth no sensor can be paired, and §S11 says so; without Motion and Fitness elevation comes from GPS; without Health, HR zones use defaults.

The primary button reads **Next** and is enabled once Location is granted. Each row's sub-label reads **Required** or **Optional** from the same list Next checks, so the two cannot disagree.

> **Revised 2026-11-19 (#596, #597).** Bluetooth and Motion and Fitness were required. Bluetooth was labelled
> Optional while Next waited on it, so a rider who refused it could not finish onboarding. Neither is needed to
> record a ride: GPS covers speed and distance, and elevation falls back to GPS altitude when the barometer is
> denied (#387). Location stays required because a ride without a GPS track is not a recording.

### Open UX Questions
- [x] Single permission-per-screen carousel, or batched permission request? Single permission request per item, all shown on the same screen.
- [x] What happens if the user denies Bluetooth? ~~Cannot proceed.~~ Proceeds; Bluetooth is optional, and the sensor list says it isn't allowed (#596).
- [x] Skip / come back later affordance? No.
- [x] Files permission? There isn't one — see the revision note above.
- [x] Location Always or When In Use at onboarding? When In Use; escalate at first ride start.

---

## S02 — Onboarding — Sensor Pairing

**Phase:** MVP  
**Purpose:** Guide the rider through pairing their BLE sensors: Varia radar, HR strap, and speed/cadence sensor. The list of sensors used in this onboarding page should also be reused in Settings.

### Sensors to Pair
1. Garmin Varia RTL515 or RCT715 (radar — optional but promoted)
2. BLE Heart Rate sensor (optional; Apple Watch used as fallback)
3. BLE Speed / Cadence sensor (optional; GPS used as speed fallback)
4. Power meters (future)

### Layout
> *Refer to `assets/design/Design.sketch` — S02.*

Title **Add Sensors**, helper text "Nearby sensors, tap to pair, pull to refresh.", the device list, and a
primary **Next** button. The list is the same component as S11 (§S11) with every row in its unpaired state —
the screen differs only in its title, the **Next** button, and the helper text, which S11 no longer carries
(§S11, revised 2026-08-21). Onboarding keeps it: this is the first sensor list the rider has ever seen.

### Interactions
- BLE scan + discovered device list
- Tap a row to pair; role assignment, the replace-or-cancel prompt and the radar paywall behave exactly as in S11
- Pull to refresh restarts the scan
- "Next" without pairing any sensor is a valid exit path

### Open UX Questions
- [x] How are sensor types visually distinguished in the scan list? Icon. SVG icons are in the repo under `assets/icons/`.
- [x] What if multiple sensors of the same type are discovered? Both shown; user chooses.
- [x] Order of sensor pairing? Any order; see the mockup.

---

## S03 — Onboarding — Profile Setup

**Phase:** Cut  
**Purpose:** Collect or confirm the rider's HR profile data (resting HR, max HR) for Karvonen zone calculation.

### Data Sources (in priority order)
1. Read from Apple Health (`HKQuantityTypeIdentifierRestingHeartRate`, historical max HR)
2. Age-based estimate (220 − age) when HealthKit max HR unavailable
3. Manual entry by rider

### Layout
> *Refer to `assets/design/Design.sketch` — S03.*

### Interactions
- Display pulled-from-Apple-Health values with edit affordance
- Manual entry form when HealthKit unavailable
- Karvonen zone preview (show zone 1–5 BPM ranges in real-time as values change)

### Open UX Questions
- [ ] Should the zone preview be shown inline on this screen, or is it deferred to S13?
- [ ] How to communicate to the rider that Apple Health is the source of truth and will auto-update?

---

## S04 — Home

**Phase:** Deferred  
**Purpose:** Pre-ride hub. Displays last ride summary, active sensor status, and quick-start CTA.

### Layout
> *Refer to `assets/design/Design.sketch` — S04.*

### Key Components
- Sensor status row: radar badge, HR badge, speed/cadence badge (green = connected, amber = not paired, red = paired but not found)
- Last ride summary card: date, distance, duration, avg HR zone
- Start Ride CTA (primary, large, `brPrimary`)
- Navigation to History, Settings

### Open UX Questions
- [ ] Does the home screen show current weather or current time-of-day context?
- [ ] "Recently used routes" card for Phase 1 navigation — or deferred to Phase 2?
- [ ] Sensor status: should tapping a disconnected sensor badge deep-link to S11?

---

## S05.1 — Start Sheet

**Phase:** MVP  
**Purpose:** Allow user to quickly set up a ride and provide sensor status.

### Layout

> *Refer to `assets/design/Design.sketch` — S05.1.*

### Key Components

- Group: Ride Setup
  - Route picker
  - Turn-by-Turn toggle, directly under the route and only while one is chosen (#197 review). Remembered as the next ride's starting point (`AppPreferences.isTurnByTurnEnabled`), on until the rider first turns it off. Off, the route is drawn on the map but not followed: no turn instruction, no off-route banner
  - Bike picker (Phase 2), not shown until bikes exist (#709) — selecting a bike selects its sensors, so the sensor list below follows this control, and the wheel circumference follows from whichever speed sensor that bike carries. See DataModel.md §3.9

- Group: Weather (#149), between Ride Setup and Sensors
  - Where: at the chosen route's start (its first point, as §S20), wherever the rider is now (#559); with no route, at the rider's position. Choosing a different route on S05.2 fetches it again, showing the loading state until it lands; re-choosing the same route keeps what is shown. A route whose start can't be read reads "Weather unavailable", never the rider's weather in its place. The exception is a Strava route (Phase 2): none of its points are sent to WeatherKit (PRD §8.12, OQ-S4), so its weather is at the rider's position, as with no route
  - Current conditions: the sky's symbol and name, the temperature trailing as a small `HeroNumber`, and under them the wind as an arrow pointing downwind, the compass point it blows from, and its speed in the rider's units ("→ W 14 km/h"), or "Calm" with no arrow when the speed rounds to 0
  - Hourly strip: one column per hour (time, or "Now" for the hour under way; sky; whole-degree temperature with no unit; chance of rain, which VoiceOver reads as "… chance of rain"), spread across the row's full width, or scrolling sideways when there are more than fit
  - The strip covers the hours the ride will take. With a route chosen, that is the route's distance at the median speed of the rider's earlier rides of it that covered at least 25% of the route, or failing those, the overall speed of their last 10 rides, read only when needed (`RideDurationEstimate`). With no route, or nothing to estimate from, it covers 3 hours, and never more than 12. Choosing a route on S05.2 re-estimates
  - Temperature is in the locale's weather unit, which follows iOS's Temperature setting, not the S12 metric/imperial choice: the UK reads mph and °C. Wind follows S12
  - Symbols are hierarchical in `cyTextSecondary`. Multicolor draws clouds and moons in fixed white, which vanishes on a light row. Clear and partly cloudy skies use their moon forms after dark
  - Location is read, never requested (S01 owns the prompt), and only for a free ride. With location off the group reads "Turn on Location to see the weather here". When WeatherKit fails with no usable network (airplane mode, no Wi-Fi or cellular) it reads "Offline: Weather unavailable" (#204). With location on but no fix in time, or WeatherKit failing online, it reads "Weather unavailable": turning on location would fix neither. The rest of the sheet works either way
  - Footer, only under WeatherKit data: the Apple Weather mark (`Spacing.weatherMark` high, scaled with Dynamic Type; the service's name until it loads) and a "Legal" link on the mark's baseline (the mark is cropped to its glyphs, which have no descenders, so its bottom edge is the baseline), as WeatherKit's terms require

  - **While Free** (#792): the group is one row, "Unlock to use" in `textSecondary` with a trailing `lock`, and nothing is fetched, the location included. Tapping it opens the paywall (§S23), "Live weather on your ride". An unlock there loads the weather; closing it leaves the row

- Group: Sensors
  - Sensor type (icon)
  - Sensor name — from the `PairedSensor` record, so a sensor that is out of range is still named
  - Status (Connected, Searching)
  - Icon and tint per sensor type, shared with S11 (`SensorRowStyle`)
  - When Connected, the battery level if supported
  - A warning under the row when the sensor's last ride flagged it (#391): "LOW BATTERY ON LAST RIDE", or "UNRELIABLE CONNECTION ON LAST RIDE — CHECK BATTERY OR MOUNT". Shown full width under the row in `cyRatingBad`, whatever the status. It comes from the last ride and not from this sheet, because a sagging cell reads high at rest. The one exception is the radar, whose rechargeable cell doesn't sag: while it is connected and reads above 20%, its low-battery warning is hidden (#707). See BLE.md §14.5
  - **While Free** (#792): the radar's row reads "Unlock to use" with a `lock` in place of its name, status, battery and warning, as on §S11, so the rider doesn't set off thinking it is watching. Display only

**One row per paired role, whatever its connection state.** The list is built from the durable records, not
from live client status: a rider setting up a ride needs to see that the strap they paired is the one about
to be used, and whether it is up. An unpaired role has no row, and with nothing paired the group reads
"No paired sensors".

**A pairing scan is held open for as long as the sheet is up**, one per client, balanced on every path the
sheet can leave by. It is taken by `AppFeature` around the presentation rather than by the sheet itself:
every dismissal path clears the presented state before SwiftUI runs `onDisappear`, so a release sent from
inside the sheet reaches an absent destination and is dropped, leaving the radio on for the rest of the
process. Only the owner of the presentation sees both ends of the lifetime. Without the scan the badge would
report nothing worth reading: `startScanning` belongs to the active
ride and ride finish disconnects, so every row would sit at its last known state until the rider had already
pressed Start. The scan is refcounted and independent of the ride's, the clients connect only what the rider
has paired, and a connection made here survives the scan ending — so the ride begins with its sensors
already up.

That is also what makes the second badge state true. Everything short of connected reads **Searching**,
`.disconnected` included: a paired sensor the client is not talking to is one the sheet is actively looking
for. No row carries a pairing action — pairing is S11's, and this sheet runs no discovery it could offer to
pair *from*.

> **Revised 2026-08-19.** Rows were previously keyed on live client status, which mapped `.disconnected` to
> "Not Paired" and filtered it out — so a paired sensor that was merely out of range vanished from the sheet
> entirely, and one that was reconnecting offered "Tap to Pair" despite already being paired. Both came from
> the same mistake: asking the clients who is paired instead of asking the records.

### Open UX Questions

- [ ] TBD

---

## S05.2 — Route Picker

**Phase:** MVP  
**Purpose:** Allow user to select a route for the ride.

### Layout

> *Refer to `assets/design/Design.sketch` — S05.2.* The artboard draws the frame only — the title "Routes" and a
> back button — so the body uses S19's route rows.

### Key Components

- Pushed from S05.1's Route row, on the Start sheet's own navigation stack
- **None** — a toolbar button at the top right, on every tab (#636), whatever the read did: a ride without a route, and the way to clear a route S20's "Use This Route" chose. Choosing it pops back to S05.1 as choosing a route does
- Saved routes, one row each as on S19 (name, terrain line, distance), in S19's order: routes imported in the last 30 minutes first with S19's New badge, then nearest start first, or newest first without a fix (#706). The list waits up to a second for the rider's location before it shows, and its rows never reorder once they're on screen: one tap here picks the route, so a row moving under the rider's finger would pick the wrong one. A location that comes later is ignored until the picker next opens. The picker doesn't fill in the starts of routes imported before #706 (S19 does), so until the Routes tab has been opened once after the update, those routes are listed last. A checkmark marks the chosen route
- Choosing pops back to S05.1, whose Route row shows the route's name, or "None"
- Empty library: "No Routes", pointing to the Routes tab — the picker does not import files; that is S19's
- **Source tabs** (Phase 2, PRD §8.12), as Design.sketch — S05.2 draws them: a segmented control under the title, **Local** (the saved routes above) and then one tab per connected service (**Strava**; **Ride with GPS** once it ships). With no service connected there are no tabs, only the saved routes
- Opens on the tab of the route already chosen: **Strava** for a Strava route while Strava is connected, otherwise **Local** (#636). While Free there are no tabs, as with Strava not connected (#667)
- **Strava tab:** the rider's Strava ride routes, rows as on S19's Strava tab, with the Local tab's checkmark on the chosen one in place of S19's chevron, and a spinner in its place while a route is fetched. Choosing one pops back to S05.1 and selects it; one not yet cached is fetched first. The picker imports nothing: Strava routes are a cache that follows Strava (PRD §8.12), and a cached one can be chosen offline
- A failed read says so ("Couldn't Load Routes") rather than showing an empty library

### Open UX Questions

- [ ] TBD

---

## S05.3 — Active Ride Accessory

**Phase:** MVP  
**Purpose:** When the Active Ride Dashboard full-screen sheet is swiped down to a minimized state, the ride is represented by the Active Ride Accessory — a compact strip that appears just above the TabBar using `tabViewBottomAccessory`. The pattern is identical to the mini-player in Apple Music.

### Implementation Reference

> The canonical implementation is `ActiveRideAccessoryView` in the prototype at `Test-ToolbarAndAccessoryView/Test-ToolbarAndAccessoryView/ContentView.swift`. For visual layout, see `assets/design/Design.sketch` — S05.3.

The accessory is enabled via:

```swift
.tabViewBottomAccessory(isEnabled: currentRide != nil) {
    if let currentRide {
        ActiveRideAccessoryView(ride: currentRide) {
            dashboardRide = currentRide   // re-presents the full-screen dashboard
        }
        .padding(.horizontal, 4)
    }
}
```

### Layout

The accessory is a full-width horizontal strip. Internal layout (left to right):

- **Leading progress ring** — `OpenRingProgressView`: a donut-style Swift Charts `SectorMark` showing route completion percentage. The visible arc spans 84% of the circle with a gap at the bottom; the completed segment uses `brPrimary` tint, the remaining segment uses `.secondary` at 22% opacity. The percentage integer is displayed in `.caption2.weight(.semibold)` at the center. When no route is being followed, a `figure.outdoor.cycle` SF Symbol in `brPrimary` replaces the ring. Frame: 42×42pt.
- **Live stats** — two `HeroNumber` views at `.small` size (34pt D-DIN Condensed), `.horizontal` layout, showing current distance and current speed with units from `AppPreferences.preferredUnit`. Stats update at 1Hz matching the dashboard.
- **Spacer**

There is no Open button: the whole strip is the tap target, as with Apple Music's mini player. A tap anywhere on it re-presents the full-screen `RideDashboardView`, zooming out of the strip (#333). VoiceOver reads the stats with the hint "Opens the ride dashboard".

### Behavior

- Visible **only when a ride is active** (state = `.active` or `.paused`).
- When the ride is paused, stats display the last recorded values and do not update.
- When the rider taps anywhere on the strip, the full-screen dashboard is re-presented via `fullScreenCover`, zooming out of the strip, on the page it was minimised from (#333).
- The TabBar remains visible and functional beneath the accessory — the rider can navigate to Routes or Settings without losing the active ride.
- The `tabViewBottomAccessory` API requires iOS 26.

### Eyes-Free Considerations

The accessory strip is a passive display. The rider uses it only when they have consciously minimized the dashboard. The primary safety-critical path (alerts, haptics, audio) continues uninterrupted regardless of whether the dashboard is full-screen or minimized.

### Open UX Questions

- [x] Should the accessory show a radar alert indicator (small colored dot) when a threat is active, so the rider can see alert state without reopening the dashboard? No.
- [x] Should the progress ring be replaced with a bicycle SF Symbol icon when no route is loaded, matching the Sketch design? Yes, that is correct.

---

## S05 — Active Ride Dashboard

**Phase:** MVP  
**Priority:** HIGH — this is the most complex and safety-critical screen; detailed UX direction required from Brian before implementation begins.

**Purpose:** The primary screen during a ride. Simultaneously displays speed, HR with zone color, cadence, elapsed time, distance, radar sidebar, and live map. Must be readable in direct sunlight in under one second.

### Dashboard Vision

The Cyclometer dashboard is not a static screen — it is a **rider-configured instrument panel**. The design philosophy is borrowed from professional cycling computers and adapted for the iPhone form factor: the rider decides which data matters to them, at what prominence, on how many pages. The app’s role is to make that configuration effortless and to make every widget instantly readable mid-ride, in sunlight, at a glance.

The `S05 - Active Ride Dashboard (don’t use)` frame in Design.sketch captures this vision in its fullest compositional form: a speed hero number dominating the top with a watermark area chart behind it, secondary metrics occupying the mid-section at equal visual weight, a HR zone donut coexisting with a live BPM readout, and a full-width map anchoring the bottom. A sensor status strip with small-icon indicators for each connected source (radar, HR, GPS, cadence, power, AR glasses) sits between the Dynamic Island and the top grid row. That composition is one valid arrangement of the underlying system — not the system itself. It is marked “don’t use” because it was created directly in Sketch as a composition rather than assembled from the widget grid — it’s a vision artefact, not an implementation target.

The real system is the **widget grid**: a 2-column × 7-row canvas the rider populates, rearranges, and pages through. S05.4 in Design.sketch is the **factory default** — the arrangement a new user sees before any customisation. It is a starting point chosen to serve the broadest range of riders, not a constraint on what the dashboard can become.

**Grid**

The grid always occupies the full screen height between the Dynamic Island and the bottom toolbar. It is never scrollable. Row height is calculated dynamically so that all 7 rows fill the available display height for the current device. Cell dimensions are approximately 201×96pt on iPhone 17 Pro.

**Widget sizing** Dimensions are expressed as *columns × rows* (e.g., `2×2` spans 2 columns and 2 rows). Supported sizes range from `1×1` (single cell) up to `2×2`. A widget may not exceed the grid boundaries (except for the map), and no two widgets may share a cell.

**Adaptive content** Each widget is size-aware. At `1×1` it surfaces the single most critical value — the number readable in under a second. At `2×1` it adds a secondary metric or sparkline. At `2×2` it exposes the full picture: hero number, trend watermark, supporting stats, and contextual detail. The content hierarchy within each widget is defined in the widget specifications below.

**Multiple pages** The dashboard supports multiple swipeable pages, each with its own independent widget layout. Pages are managed through the customisation flow (S07). The paging indicator is always visible, one dot per page, even when only one page is defined.

**Two pages side by side** When the dashboard is wider than tall, as on an open iPhone Duo, each screen shows two pages side by side, each half the width (#747). They pair as 1–2, 3–4 and so on. An odd last page stands alone in the left half, beside empty space. A swipe moves a whole spread, and the paging indicator shows one dot per spread. When the device is partly folded like a book, each page takes its own side of the fold and the fold stays empty, so no widget crosses the hinge. The decision follows the dashboard's shape, never the device model.

**Obscured pages** (assets/Monetization.md §4; Sketch "S05 - Obscured"; built #791). With the trial over and no Lifetime Unlock, page 1 stays live and every page after it is obscured. The factory layout has 5 pages, so a rider who never customized sees pages 2–5 obscured.
- The page is drawn as it is, blurred (14 pt) under a 60% `bgSecondary` wash, so the text reads over any widget, a map included. With Reduce Transparency on it is plain `bgSecondary`
- Centred on it: "More Dashboard Pages" (`largeTitle`), "This page is saved. Unlock Acme Ride to use it again." (`title3`) and **Unlock** (`glassProminent`, `primary`, large), which opens the paywall (§S23). No price: the paywall has it. This copy replaces Sketch's "Free Trial Expired", which a refunded rider would also see (Brian, #791)
- Its widgets take no taps or long press, and VoiceOver reads only the offer. A swipe still pages, and a drag down still minimizes the ride
- Only the page is covered: the radar lane, turn instructions, banners, page dots and ride controls stay as they are. Side by side, page 1 is live beside an obscured page 2
- The layout isn't changed. An unlock brings the pages back at once, mid-ride too; a trial that ends mid-ride waits for the next ride
- A rider who empties page 1 loses it on Done, as always, and page 2 moves up and is live: one page either way (Brian, #791)

**Side safe areas** The grid bleeds into the top and bottom safe areas only, never the sides. On iPhone Duo the status bar and Dynamic Island sit in a column on the trailing edge, so the grid ends where that column begins, and the bottom toolbar's buttons stack in the space beneath them (#797, see Bottom Toolbar). The paging indicator sits in the bottom toolbar's row, centred on the screen, its bottom flush with the buttons' bottom edge (#447). The factory default shows two paging dots, signalling that multi-page use is a first-class pattern, not an edge case. The widgets for the second page are TBD for this document. 

**Customisation** The rider configures the dashboard by choosing which widgets to display, their sizes, and their positions. The layout must satisfy:
- All widgets fit within the 2-column × 7-row boundary
- No two widgets overlap
- The grid remains full-height and non-scrollable on all supported devices

**Map widget — safe area bleed** When the map is placed in row 1-2 (top) or rows 6–7 (bottom) of the grid, its rendering extends past the standard content area and bleeds into the iOS safe zones — beneath the Dynamic Island at the top, or beneath the home indicator at the bottom. All interactive controls and data labels within the map widget must remain inside safe area bounds.

**Empty cells** Any unoccupied cells render as empty space with no content and no interactive behaviour, outside S07 edit mode. In edit mode each shows a dashed slot that opens S08 aimed at it (#368).

**Grabber** A minimal grabber-style strip sits between the Dynamic Island and the top grid row. This allows the user to minimize the ride and look at other aspects of the app while riding (typically while stopped). The capsule is only a visual cue. The dashboard is a system zoom presentation, as in Apple Music: a tap on the ride accessory expands it out of the capsule, and a drag down anywhere on the dashboard collapses it back in, following the finger, with display-matched corners (#333). VoiceOver gets a "Minimize Ride" button on the capsule. The full-screen map sheet reserves a 52 pt band along its top edge, so pulling it down never pans the map (#330).

**Auto-dim** After 30 s without a touch, the actively recording dashboard dims to the rider's S12 Dimmed Brightness (#110, #471). The countdown pauses while any finger is on the screen, a drag included, and restarts when the last one lifts, so the dashboard never dims under a drag or a collapse. While dimmed, the whole app window, including any sheet opened from the dashboard, takes no input: a tap only wakes the screen and reaches nothing beneath it, and a swipe, a drag or a long-press does nothing at all (#333).

**Turn instructions** When turn-by-turn is on and a turn comes within the lead distance, the dashboard shows the instruction centred over everything else, per `Sxx - Route overlay` in Design.sketch (#197 review). It is a card, 136 pt square at its smallest, with a 16 pt continuous corner radius, filled `borderSubtle` with a 1 pt `borderStrong` border, and the whole card at `turnOverlay` opacity. Inside, the turn's arrow sits in `primaryDark` at 64 pt (SF Pro Rounded Semibold), with the instruction under it in `textPrimary` at 34 pt (SF Pro Regular). The instruction is the cue's own words when the route file gave some, and the direction otherwise. The card is solid rather than glass, so the dashboard stays readable through it. It stays up until the rider is within 10 ft of the turn — a flat four seconds took it away with 90 m still to ride at a 100 m lead — and never takes a touch. Transient notices (source switch, calibration, rain ahead) and off-route keep the top banner slot.

### Factory Default — S05.4

> `S05.4 - Widget Layout` in Design.sketch is the factory default grid, verified by reading layer names directly via the Sketch MCP API. Widget visual design is defined per widget below and in the standalone widget frames (`W1 – Speed (2x2)`, `W1 – Speed (2x1)`, `W1 – Speed (1x1)`, `W2 – Avg Speed (1x1)`, etc.).

This is the arrangement every new user sees. It demonstrates the full range of widget sizes available and is immediately useful without any configuration.

| Row(s) | Left column | Right column | Widget |
|---|---|---|---|
| 1–2 | Speed | Speed (continued) | W1 — 2×2 |
| 3 | HR | HR Zones | W4, W12 — 1×1 |
| 4 | Radar | Pace | W7, W11 — 1×1 |
| 5 | Cadence | Directions | W5, W9 — 1×1 (was W10 Weather; #200 review) |
| 6–7 | Map | Map (continued) | W8 — 2×2 |

**Rationale for factory choices:**
- W1 Speed 2×2 leads — the metric every rider checks most. The 2×2 size surfaces the hero number plus distance, duration, max, and average speed without a glance away.
- W4 HR and W12 HR Zones share row 3 — physiology together, neither dominant.
- W7 Radar at row 4 left — in the thumb zone; adjacent to HR so safety and effort are perceived together peripherally.
- W8 Map 2×2 at the bottom bleeds into the home indicator safe area, maximising map real estate.

### Layout

**Structural Zones:**

- Widgets (full screen, no intrinsic padding — widgets extend to screen edges)
- Bottom Toolbar, with the dashboard paging indicator in its row, centred on the screen

**Widget Grid**

The dashboard divides the phone screen into 7 rows × 2 columns. Widget sizes follow the WxH convention (see Global Design Notes). Each widget scales horizontally and vertically to fill its allocated cells. Empty cells are left blank — no placeholder or background.

**Dashboard Paging**

Multiple dashboard pages are supported. Pages are added automatically (SpringBoard model). The paging indicator is always visible. It sits in the bottom toolbar's row, centred on the screen, its bottom flush with the buttons' bottom edge. It draws beneath the buttons, so it never takes a button's touch (#447). See S07 for editing behavior.

**Bottom Toolbar**

Toolbar buttons shown based on ride state:

| Button | Shown when |
|---|---|
| Pause | Ride is active |
| Sensors | A paired sensor isn't connected, or a connected one's battery has read at or below 20% this ride |
| Resume | Ride is paused |
| Finish | Ride is paused |
| Bell | Always |

All toolbar buttons use `.buttonStyle(.glass)` (iOS 26), `.labelStyle(.iconOnly)`, and a 52×52pt frame. The toolbar uses `.sharedBackgroundVisibility(.hidden)`.

**Side column** (#797): where the status bar and Dynamic Island sit in a column down one side, as on iPhone Duo folded or open, the buttons leave the bottom row and stack in that column, rising from its bottom edge. From the top: Finish, Resume or Pause, a gap, Sensors, Bell. Finish goes above so that Resume takes Pause's place. Sensors' place stays empty while it's hidden, so a sensor dropping or reconnecting never moves the buttons above it. The gaps tighten when the stack would otherwise reach the status icons, which another app's Live Activity pushes down the column. The paging indicator stays at the bottom, centred on the pages. The placement follows the side safe area, never the device model: with none, as on the inner display turned to portrait, the row is used. Edit mode (S07) keeps the status bar showing there, so the grid never widens into the column, and stacks Add and Done there, above the buttons, instead of beside the island.

**Sensors** (#464, #466; Sketch "Sxx - Route overlay", group "sensor button") sits beside Bell, leading it. Its glyph is `antenna.radiowaves.left.and.right`, with a `brRatingBad` badge counting the devices that need attention: each paired device that isn't connected (never found this ride, or dropped), and each connected one whose battery has read at or below 20% this ride, the level `SensorBatteryLabel` turns red at. Low latches for the ride: a sagging cell reads high again between transmissions (BLE.md §14.5), and a live level would flick the button on and off as it rebounds. A combo CSC sensor is one device and counts once, and is connected only when both its roles are. With nothing paired, or every device connected and never at or below 20% this ride, the button is hidden. It appears and leaves with the other controls' transition, or a fade under Reduce Motion. It is quiet: no sound, haptic or banner, because nothing mid-ride competes with radar alerts (§S10). VoiceOver reads "Sensors, 1 not found", "Sensors, low battery: Radar, 18 percent", or both joined, with the hint "Opens sensor status".

**Bell** rings a rotary bicycle bell, brrring-brrring (#492; `Audio.md` §Bell). It is for the people ahead, so it rings even with the phone on silent.

The row fits its widest case, paused with Sensors showing (Resume, Finish · Sensors, Bell), with room between for about 13 page dots on a 402 pt screen. There is no overflow or priority order (#464, #466): a future toolbar button has to revisit that.

**Sheet: Sensors** (#466). The Sensors button opens it, at the medium detent and expandable to large. One row per paired device, drawn as §S11's device rows are (a combo lists both its roles, "Speed & Cadence"), with its status, Connected or Searching, and while connected its lowest battery level this ride as `SensorBatteryLabel`, so a low one shows in red at the level that tripped the button. It has no pairing or forgetting actions; those stay on §S11. While Free (#792) the radar's row reads "Unlock to use" with a `lock`, and the radar doesn't count toward the Sensors button.

**Key Layout Decisions:**
- [x] S05.4 factory default layout resolved — see table above; rider-customisable after first launch
- [x] S05.5 removed — pages beyond page 1 are rider-defined, not factory-specified
- [x] Landscape locked to portrait ✅
- [x] Sensor source badges: none ✅
- [x] Map widget: full-screen sheet on tap; no auto-expand ✅
- [x] Night mode: follow system ✅

### Widget Details

The basic building block of all widgets is the **hero number**. Defined as Sketch symbols: `large-hero`, `medium-hero`, `small-hero`. The SwiftUI implementation is the `HeroNumber` view in the prototype.

**Hero number sizes (D-DIN Condensed):**

Due to differences in phone sizes, some of the numbers will increase or decrease to fit. These sizes should be considered proportional to the widget size based on the cap-height of the character. For example, the cap-height for a 68pt medium-hero is 48pt. This leaves 24pt above and below the number or a scale of .5x for the font size of medium. GeometryReader() will need to be used to correctly scale. This is probably going to need some experimentation to understand if a linear scale would be used between the type cap-height to the size of widget.

| Symbol | Value pt | Unit pt | Notes |
|---|---|---|---|
| `large-hero` | 136 | 20 | Used as the primary value in 2x2 widgets |
| `medium-hero` | 68 | 20 | Secondary values |
| `small-hero` | 34 | 20 | Compact values; label shown below, right-aligned |

- Units are baseline-aligned with their value
- Optional label: `.caption`, uppercased, 16pt
- Each widget exposes a label modifier; the label is hidden on 2x2 widgets
- Tapping any widget opens a detail sheet for that metric category
- VoiceOver reads each tappable widget as one button: its title, then what the card shows in words ("Cadence, 92 rpm, average 88, maximum 110"); units and time are spelled out ("36.0 kilometers per hour", "1 hour, 2 minutes"), and "—" is read as "No reading". A double-tap opens the same sheet (#361). In S07 edit mode the card's own element, with its Move actions, replaces it (#367)
- **Sheet readings** (#494): a detail sheet shows each reading as a `small-hero` over its label, in columns that share the row's width equally, as the dashboard shows numbers. A row too narrow for its readings at their natural width wraps onto a second line, keeping the same columns, rather than wrapping a label. Two readings of one kind can share a column, each with its unit and a small "/" between them (Grade's Steepest, "+9 % / -8 %"), reading "—" once when neither has a value. A marker before a reading (the Heart rate sheet's zone dot) is centred on its digits. A missing reading reads "—" with no unit, and any reason for it goes in the section's footer. VoiceOver reads each column as one element, its label then the reading in words. The per-zone lists, donuts and charts stay as they are. Built as `ReadingColumn` / `ReadingColumns`, which every widget sheet uses

---

#### W1 — Speed

**Sizes:** 2x2, 2x1, 1x1

- Primary value: `large-hero`; unit: km/h or mph (`AppPreferences.preferredUnit`)
- Trend, at every size (#81): the shared trend indicator (#402), a ▲ (`brRatingGood`) or ▼ (`brRatingBad`) right of the primary value, level with the tops of its digits and a quarter of their height. It shows when current speed is above or below the ride average by more than 0.5 km/h. Hidden when even or with no reading. VoiceOver reads it as "above average" or "below average" after the speed (#401). The unit doesn't move
- Watermark speed history graph (area line behind the numbers)
- 2x1, 2x2: Max speed for ride (`small-hero`, labeled "MAX")
- 2x1, 2x2: Current average speed (`small-hero`, labeled "AVG")
- 2x2 only: Ride duration (`medium-hero`)
- 2x2 only: Ride distance (`medium-hero`)
- Sheet: Ride metrics. As built (#144), W1, W2, W3, W6 and W11 open the one sheet, at the medium detent and expandable to large. **Distance** comes first, a column on its own. **Speed:** a chart of the last hour's speed over a faint elevation area (the Cadence sheet's treatment), then Current, Average and Max as columns. **Pace:** a chart of the same hour, faster plotted higher, with a gap wherever the rider stopped, then Current and Average as columns. **Time:** a moving vs stopped donut, then Moving Time (W3's) and Ride Time (W1's Time) as columns. A value with no source reads "—", including pace, where W11's own card shows "--:--". W5 is tagged the same but keeps its own Cadence sheet (#147), whose content is cadence-specific



W1 — Speed option a

Sizes: 2x2

This version of the speed widget uses a speedometer like dial to visualize the current speed. It has max, average and miles, but does not have duration.

![image-20260927182805675](/Users/brian/Library/Application Support/typora-user-images/image-20260927182805675.png)

---

W1 — Speed option B

Sizes: 2x2

Similar to option A of the speed widget uses a speedometer like dial to visualize the current speed. The avg/max/distance/duration are in the quadrants around the gauge.

As built (#534): **Speed Gauge** in S08's Ride section, after Speed; W1 itself is unchanged. The arc is 270°, open at the bottom. The scale is 0–60 km/h or 0–40 mph, with a tick every 5 between the ends; once the ride's max (to one decimal, as shown) passes the top, the scale grows to the next 10 and stays there for the ride. The fill (`brPrimary`, on a `brBgTertiary` track) runs to the current speed. A dark tick (`brTextPrimary`) marks the ride average and an amber tick (`brRatingOkay`) the max. In the centre: the speed (`large-hero`) with its unit and §W1's trend ▲/▼, scaled down to fit inside the arc. Corners: `13.9 avg` top left, `13.9 max` top right, distance bottom left, time bottom right (`small-hero`, "avg"/"max" as units, as drawn). Behind it, W2's chart (speed area and rising/falling average) fills the lower 55% of the cell. Opens the Ride metrics sheet; VoiceOver reads it as W1's 2×2. The thin horizontal rule across the mock's chart isn't drawn. Placed at the bottom of a page, the ride controls cover the distance and time corners.

![image-20261004152326754](/Users/brian/Library/Application Support/typora-user-images/image-20261004152326754.png)

---

#### W2 — Average Speed

**Sizes:** 1x1

- Primary value: the ride's average speed, excluding stopped time: distance over moving time, the same number as W1's AVG. "—" until the first moving second (#140)
- Unit: km/h or mph
- Watermark of recent speed, with the average's own history drawn over it: `ratingGood` while it climbs, `ratingOkay` while it falls. It turns only after moving one step of the number (0.1 km/h) back from its peak or trough (#140)
- Sheet: Ride metrics

---

#### W3 — Duration

**Sizes:** 1x1

- Primary value: moving time, which leaves out stopped and paused time, so W6 = W2 × W3. W1's Time also counts stopped seconds that haven't reached auto-pause. Format MM:SS, then H:MM:SS from an hour, as W1's Time (#140)
- No unit
- Sheet: Ride metrics

---

#### W4 — Heart Rate

**Sizes:** 2x1, 1x1

- Value: current BPM
- A watermark graph of the historical HR for the ride. The horizontal bands in the chart should show the zones (`brHRZone1`–`brHRZone5`)
- As built (#145), W4 matches W5 Cadence. Behind the number, the last hour of heart rate is a faint line on the rider's zone bands. The y-axis is fixed by the rider's zones, so the bands don't move: it runs up to max HR from where Z1 is as tall as an average of Z2–Z4, so the zones a rider rides in get the height (#766). A reading off the scale is drawn at its edge. The trend is the shared trend indicator (#402), as §W1's: a ▲ (`brRatingGood`) or ▼ (`brRatingBad`) right of the value, level with the tops of its digits and a quarter of their height, not over the unit as Design.sketch "W4 - Heart Rate" draws it. It compares the last 10 s of readings against the 20 s before, by 3 bpm or more. Hidden when steady or with no reading. The unit doesn't move. At 2×1 the hero has Zone, Avg and Max beside it, as small heroes: the current zone's number with its zone-colour dot before it, as in the sheet (#770), or "—" and no dot with no reading, then Avg and Max as W5 has. Zone is left out at text sizes too large to fit all four numbers; the border still shows it. The left border shows the current zone's colour, 6 pt wide (3 pt was too thin to read at a glance, #745). With no reading or no HR source there is no zone, and no border.
- Zone label: "Z1 Recovery/Light", "Z2 Endurance", "Z3 Aerobic", "Z4 Threshold", "Z5 Anaerobic" — §S12's names, so the dashboard and Settings use the same words (#145)
- Sheet: Heart rate. As built (#145), W4 and W12 open the one sheet, at the medium detent and expandable to large. The first section is the Cadence sheet's chart for heart rate (the last hour on zone bands over a faint elevation area, its y-axis fixed from resting to max), on the Ride Metrics charts' time axis; then Heart Rate and Zone as columns, the zone as its number with its zone-colour dot before it, centred on the digit (its name is read by VoiceOver), and under them Average and Max, the ride's figures W4 shows at 2×1 (#531), "—" before the first reading and kept when the source drops. Both read "—" with no reading; with nothing connected the section's footer says "No HR Source", the cards' empty state, and VoiceOver reads it there once, Heart Rate reading "No reading". Then **Time in Zones**: a donut in the zone colours, and one row per zone: a dot in its colour, keying it to the chart's band and the donut's slice; its name over its bpm range as §S12 resolves it; and the ride's time in it. Time in zone counts the seconds the ride records, by the rule §S10 uses on the saved track, so the sheet reads the same at finish. It restarts from zero when a crashed ride resumes

---

#### W5 — Cadence

**Sizes:** 2x1, 1x1

- Value: current RPM
- Empty state: "--" 
- Trend, at both sizes (#402): the shared trend indicator, as §W1's: a ▲ (`brRatingGood`) or ▼ (`brRatingBad`) right of the value, level with the tops of its digits and a quarter of their height. It shows when current cadence is above or below the ride average by more than 5 rpm. Hidden when even, while coasting (0 rpm), with no reading, or before any pedalling is recorded. VoiceOver reads it as "above average" or "below average" after the cadence (#401). The unit doesn't move
- 2x1 displays the average and max
- Zone border (#745): the current cadence zone's colour as a 6 pt bar down the left edge, as §W4's heart-rate zone border. While coasting (0 rpm) or with no reading there is no zone, and no bar, as §W4's. VoiceOver reads the zone after the rpm ("92 rpm, zone 3").
- A watermark graph of the historical Cadence for the ride. The horizontal bands in the chart show the cadence zones.
- As built (#79), the bands are always drawn, even before any reading arrives: they show the rider's zones, not ride data. There are five zones, set in §S12's Cadence Zones section: Z1 Recovery, Z2 Endurance, Z3 Steady State, Z4 Race Pace and Z5 Sprint, coloured `brHRZone1`–`brHRZone5`. They default to 60–69, 70–84, 85–94, 95–109 and 110+ rpm. A pedalling reading below Z1's 60 rpm still counts as Z1, as a heart rate below resting counts as HR zone 1. The y-axis is fixed by the rider's zones: it runs up to 150 rpm from where Z1 is as tall as an average of Z2–Z4 (about 57 rpm at the defaults), and the Z1 band starts at its bottom, so the chart has no unshaded strip (#766). A reading off the scale is drawn at its edge, so coasting drops to the bottom. Time is kept per whole rpm and sorted into zones when shown, as HR's time in zone is, so a zone change re-sorts the whole ride's time, including time recorded before it. These five zones replace #38's four efficiency bands (grinding <70, optimal 85–100, over-spinning >100)
- Sheet: Cadence. W5 opens its own sheet (#147), at the medium detent and expandable to large: one section holding a chart of cadence on the zone bands over a faint elevation area, then Avg Cadence and Max Cadence as columns ("—" before any pedalling), then Pedaling vs Coasting, with a small donut; and **Time in Cadence Zones**: a donut in the zone colours and one row per zone laid out as the Heart rate sheet's (#494): its colour dot, its name over its rpm range ("60–69 rpm"), and the ride's time in it

---

#### W6 — Distance

**Sizes:** 1x1

- Value with unit (km or mi); from active speed source (BLE wheel or GPS)
- If on a route, show the distance remaining in smaller text under the value. 
- Sheet: Ride metrics

---

#### W7 — Radar

**Sizes:** 2x2, 2x1, 1x1

- 24pt-wide vertical strip on the right edge representing the road behind the rider. Technically not a widget.
- Fixed beside the pages, not part of them: it stays put while the pages swipe, and two-up there is one strip, not one per page (#747). Where the trailing edge has a side safe area (iPhone Duo's status column), the strip's background extends into it to the screen edge, its vehicles staying in the 24 pt beside the grid.
- Vehicles as car icons; vertical position = relative distance (closer = lower); icon color = closing speed severity
- Background: `brRatingOkayBg` / `brRatingBadBg` by alert level; neutral/transparent at L0
- Layer naming in Design.sketch: background (strip bg), `critical` (L3 vehicle icon), `warning` (L2 vehicle icon), `car` (L1/neutral vehicle icon)
- Empty state (radar paired, no vehicles): strip present, no icons, `brRatingGood` neutral
- Disconnected state (was paired, lost signal): strip grayed, "Radar offline" label
- Hidden entirely when no radar device is paired
- **While Free** (#792): a neutral strip with a centred `lock` in `textSecondary`, connected or not, and no vehicles. It appears as the live strip does, once the radar has connected this ride. Tapping anywhere on it opens the paywall (§S23), "Radar alerts on your dashboard"; the long press still enters edit mode, where a tap does nothing. VoiceOver: "Radar, Unlock to use", a button. A trial that ends mid-ride changes nothing until the next ride; an unlock mid-ride brings the vehicles and alerts at once
- Sheet: Radar detail

---

#### W8 — Map

**Sizes:** 2x2, 2x1, 1x1

- MapKit view embedded in the widget
- Current position dot in `brPrimary`; heading indicator
- Route polyline in `brMapRoute` when a route is loaded, drawn beneath the travelled track in `brMapTravelPath` (#199)
- Direction arrows on the route, beneath the position dot, by S20's rules (#341)
- Always heading-up and following the rider (#199). The widget takes no gestures and shows no map controls, so nothing
  on it can take the map out of follow (#62). A tap opens the sheet
- While a route is loaded, the map tilts into a 3D navigation view. MapKit limits the tilt to what its follow distance
  allows, about 35°
- When positioned in the first or last row of the grid, the map extends into the safe area
- Sheet: Full-screen map. It takes pinch-zoom, pan, rotate and tilt, and has re-centre, 2D/3D, compass and scale
  controls, plus two of its own (#199). Its close sits upper-left in a bar with no background, and the controls sit
  below that bar (#335):
  - **Orientation:** heading-up or north-up. The sheet opens in the rider's last choice, remembered across rides and
    relaunches (`AppPreferences.mapOrientation`). While the map is following, a tap switches orientation. After the
    rider has panned away, a tap returns to following in the saved orientation
  - **Route overview**, shown while a route is loaded: frames the whole route, flat. The map stops following until the
    orientation button brings it back
  - The same route polyline and 3D tilt as the widget, in either orientation

---

#### W9 — Directions

**Sizes:** 2x1, 1x1 (no 2x2 — #200 review)

- Displays next turn maneuver icon and distance to turn; 2x1 adds the turn's instruction text
- Always on the dashboard (#200). Empty state when no route is loaded: "No Route"
- Sheet: Map

---

#### W10 — Weather

**Sizes:** 2x1, 1x1 (#150; no 2x2 yet)

- Labelled "Weather". The wind comes first (#150): its speed in the S12 units as the hero, with an arrow before the digits
- The arrow is relative to the rider's direction of travel, not to north: up is a tailwind, down a headwind, right a wind crossing from the left. Heading south into a northerly it points up
  - The direction of travel is the last GPS course taken above 2 m/s, held through a stop so the arrow doesn't swing at a light. Before the first one this ride there is no arrow, only the speed. Still air (rounds to 0) has no arrow either
- 2x1 adds the temperature on the right, in the locale's weather unit (as S05.1), on the wind's baseline
- **Rain.** When the hour under way, or one starting within two hours, has a 50% or higher chance of precipitation, the hero becomes that chance with the hour's symbol (rain, snow, thunderstorm) and when it starts: "Now", or the hour ("3 PM" on a 12-hour clock, "15:00" on a 24-hour one). The first such hour is shown, not the wettest. Both are measured from the clock, not from when the forecast was fetched, so "from 15:00" turns to "Now" at 15:00 even while refreshes fail
  - 1x1: the rain alone, its start in the lower-right corner in place of the wind symbol
  - 2x1: the rain on the left with its start after it; the wind, smaller, with its arrow, sits left of the temperature on the right
- Fetched from WeatherKit at the rider's position when a location fix arrives and the forecast is 10 minutes old. A failed request is retried after a minute, and a request with no answer after 10 minutes is replaced. The last forecast is kept until it is an hour old, checked against the clock each minute, so it goes even when no fix arrives (tunnel, GPS lost)
- Empty state "—": no location, WeatherKit unreachable, or a forecast over an hour old. Always on the dashboard
- **While Free** (#792): the title, a `lock` and "Unlock to use", at both sizes. Tapping it opens the paywall (§S23), "Live weather on your ride", in place of the sheet. No forecast is fetched, so there is no rain banner and no wind map. VoiceOver: "Weather, Unlock to use". A trial that ends mid-ride changes nothing until the next ride; after an unlock mid-ride the next location fix fetches
- VoiceOver: "Weather, 14 kilometers per hour, headwind, 18 degrees Celsius"; in rain, "Rain, 70% chance, from 3 PM", and on the 2x1 the wind and temperature after it
- Sheet: Weather — the sky, then Wind (with the same arrow), From (compass point), Temperature and Humidity as sheet readings; the next three hours as S05.1's hourly strip; WeatherKit's attribution in the footer. With nothing to show, the footer reads "Offline: Weather unavailable" when the last request failed with no usable network (#204), otherwise "Weather unavailable". The card keeps its "—"
- **Wind map (#561):** the sheet's first section, a map 220 pt high (S20's map's height when #561 built it; S20's is a half-screen header since #570), only when there is weather and a fix to centre on. Arrows point the way the wind blows, longer for a stronger wind (16 to 34 pt, full length from about 43 km/h), in `textPrimary` edged in `bgPrimary`; none in a calm (under 0.5 m/s). They are sized in screen points and lie on the map plane, beneath the rider's dot. Static: animation is a later issue
  - **Free ride:** W10's own reading, drawn as an even field (four columns, rows to the map's shape) over whatever the map shows, about 5 km across at first. No extra WeatherKit requests: its wind barely changes across a few kilometres
  - **Following a route:** the route, framed whole with the rider on it, and the forecast wind along it from the rider to the finish, one sample per 10 km of what is left, 2 to 8 of them. Each is the forecast for the hour the rider is expected there: the rest of the route at this ride's average moving speed once it has gone 5 km, and before that in S05.1's estimate for the route. W10's reading is the sample where the rider is, so a route costs one request fewer than it has samples. Sampled when the sheet opens, and not again within 10 minutes; a failed point is left out
  - Rendered in the shared `WindLayer`, which §S20 draws too
  - **On a Strava route** (Phase 2): drawn as on a free ride, since none of its points are sent to WeatherKit (PRD §8.12, OQ-S4)
- **Rain along the route (#152):** with a route loaded, each forecast W10 fetches also checks the route ahead. The points are sampled as the wind map samples them (one per 10 km, 2 to 8), but only over the stretch the rider reaches within two hours, timed the same way. A point counts as wet when the hour the rider gets there has a 50% or higher chance of precipitation, read from the hourly forecast. The rider's own position counts, for the hour under way. The first wet place shows in the dashboard's top banner, not on the card: "Rain 70% · 18.4 km ahead", or "Rain 70% · here", named and drawn as the rain state above (Snow, Thunderstorms). The distance reads as W9's does
  - Silent: no tone or haptic, and nothing in the radar alert path (#135). It shows dimmed and never wakes the screen. It lasts four seconds, the same as the other transient banners. It ranks below a speed-source switch and a calibration and above off-route
  - It shows again on every check while rain is still ahead, about every 10 minutes. A free ride has no checks. A failed point is left out; with every point failing, only the rider's own position is checked
  - No checks while no one can see the dashboard (paused, locked, minimised to the pill, or in the background), and none while off route: distances along a route the rider has left would mislead, and "Off route" matters more then
  - Points less than 1 km ahead count as the rider's own position and aren't asked about, so the banner reads "here" or at least "1.0 km ahead"
  - No checks on a Strava route (Phase 2): none of its points are sent to WeatherKit (PRD §8.12, OQ-S4)

---

#### W11 — Pace

**Sizes:** 2x2, 2x1, 1x1

- Current pace in min/mi or min/km (`AppPreferences.preferredUnit`)
- Pace should be shown as an average for the last 30s rather than a live pace. Updating it every second is  noisy.
- Sheet: Ride metrics

---

#### W12 — Zones

**Sizes:** 2x2, 2x1, 1x1

- HR zone distribution donut chart: time spent in each zone for the current ride. 
- Time in zone accumulates locally from the HR readings the dashboard already classifies, not from HealthKit's `HKLiveWorkoutZoneUpdate`, since the app runs no iPhone workout session (PRD §9.4, #318)
- Zone colors: `brHRZone1`–`brHRZone5`
- Empty state when no HR source active: "--"
- As built (#145), 1×1 follows Design.sketch "W12 - Zones". Under a "Heart Rate Zones" label, a donut in the zone colours sits beside one row per zone: a colour square and "Z1: 05:12" (MM:SS, then H:MM:SS, as W3). The current zone's row is bold, and its name ("Z3") sits in the donut's hole, empty with no reading (#772). The 2×1, which has no Sketch frame, adds each zone's §S12 name and right-aligns the times. Before any time, the donut is a neutral ring. "No HR Source" shows only with no source and no time, since time recorded before a dropout stays true. 2×2 is not built
- Sheet: Heart rate — see §W4

---

#### W13 — Wind

**Sizes:** 1x1

- Shows only one thing, the wind speed, and direction oriented on the direction that the rider is riding in. That is to say if the wind is from the north and the rider is going east, the arrow should be pointing from the left. 

---

#### W14 — Ascent

**Sizes:** 1x1

- Value: the ride's total climb, in m or ft (#387). Medium hero with its unit, as W6. Real at zero, as distance is
- Altitude comes from the barometer (`CMAltimeter`), with GPS altitude only where there is none. Core Motion's absolute altitude takes over only once it reports 10 m accuracy or better; GPS stands in until then. After that, where its change between two readings and the barometer's own change disagree by more than 30 m, Core Motion has re-anchored rather than the rider climbing; the disagreement is taken back out so the altitude carries on without a step (#433). Climb is banked with hysteresis, the rule S20 uses for a route's gain: past 1 m from the last banked height on the barometer, 3 m on GPS
- Only ridden climb counts. Whatever the altitude does while stopped, across a pause, or at a switch between GPS and the barometer is not banked
- A crashed ride that resumes picks up its climb from the saved track, since the `Ride` row stores none (#284). The track is recounted by the same rule, on the barometer's floor when the phone has one, so the totals don't drop across the resume
- Sheet: Elevation

---

#### W15 — Descent

**Sizes:** 1x1

- Value: the ride's total descent, as W14 (#387)
- Sheet: Elevation

---

#### W16 — Grade

**Sizes:** 1x1

- Value: the road's slope over the last 100 m ridden (S20's grade window), signed whole percent: "+4 %" climbing, "-3 %" descending (#387). "—" until the ride has covered 100 m with an altitude
- Holds while stopped, and after a pause until a fresh 100 m is ridden. A grade steeper than 25% (`RideEnergy.maxPlausibleGrade`) is altitude noise, not road, and is dropped for the last believable one
- Sheet: Elevation

---

#### W17 — Elevation

**Sizes:** 2x1

- Medium hero: current elevation, m or ft. On the right, a small hero: grade as W16 — the W5 2×1 arrangement (#387)
- Watermark: the ride's elevation on W1's x-axis — the ride so far, up to the last hour, averaged into 60 points. A level ride is drawn flat rather than stretched: the y-axis never spans less than 3 m
- Empty state: "—" for each value with no reading
- Sheet: Elevation

---

#### W18 — Route Elevation

**Sizes:** 2x1

- Watermark: the whole route's elevation profile by distance, the part ridden darker than the part ahead (#387). With turn-by-turn off the route isn't matched, so nothing is marked ridden
- The same heroes as W17
- With no route, or a route whose file has no `<ele>`, it is W17
- Sheet: Elevation. As built (#387), W14–W18 open the one sheet, at the medium detent and expandable to large: the last hour's elevation on the Ride Metrics time axis, then Current, Highest and Lowest as columns; **Climbing**: Ascent and Descent; **Grade**: Current, and Steepest as the climb and descent together ("+9 % / -8 %"); and **Route**, with a route that has elevation: W18's profile

---

#### W19 — Distance Remaining

**Sizes:** 1x1

- Value: the route's length less how far along it the rider is, in km or mi, to one decimal as W6 (#461). Medium hero with its unit
- There is a value only while a route is being followed, as W18's ridden part: with no route, or turn-by-turn off, it reads "—" and stays placed. It reads 0 once the route is complete
- Off route it holds at the last place the rider matched the route. On a loop joined near its end, coming round the start begins the lap again, so it counts down to that lap's finish
- VoiceOver says why a "—" is empty: "No route", "Turn-by-turn off" for a route drawn on the map but not followed, or "No reading"
- Sheet: Map, as W9

---

#### W20 — ETA

**Sizes:** 1x1

- Value: the clock time the rider will finish the route: now, plus W19's distance at the ride's moving average (W2's) (#461). A stop moves it later on its own, since now keeps advancing while the distance and average hold
- In the device's 12- or 24-hour format. On a 12-hour clock the day period is the unit, lowercase as every unit: "3:42 pm". On a 24-hour clock there is no unit: "15:42"
- "—" with no route, turn-by-turn off, or the route complete — there is nothing left to arrive at. Also "—" until the ride has a minute of moving time: the first seconds' average is barely above walking pace, and gives an arrival hours out
- The digits are the locale's own short time with the day period taken out, so each clock keeps its own hour digits and separator: "9:05" (US), "09:05" (UK), "9.05" (Finland)
- VoiceOver reads it as "Arrival, 3:42 PM", and a "—" as W19's
- Not terrain-aware (#270, Phase 3)
- Sheet: Map, as W9

---

#### W21 — Sunset

**Sizes:** 1x1

- Label "TO SUNSET". Value: hours and minutes until today's sunset where the rider is, as h:mm: "1:12", and "0:08" under an hour (#462). Medium hero, no unit
- The SF Symbol `sunset.fill` in the lower right (Widget Symbol Convention)
- Worked out on the device from the latest fix and the date by NOAA's solar-position algorithm (zenith 90.833°, no elevation), to the minute as NOAA publishes it — no network, no WeatherKit. The fix is retaken at most once a minute
- The countdown turns over on the clock's minute and never reads 0:00: it reads 0:01 in the minute before sunset, and "—" from sunset's minute. "Today" is the device's calendar day, so midnight starts the next day's countdown, and a time-zone change moves it. A sunset after midnight (Reykjavik's, near midsummer) still counts as the day before's while it is ahead
- "—" with no fix yet, after sunset, and with no sunset that day (polar day or night)
- VoiceOver reads it as "Sunset, in 1 hour, 12 minutes", and a "—" as "No location", "After sunset" or "No sunset today"
- Not included: sunrise, civil twilight, a low-light alert
- Sheet: Map, as W9

---

#### W22 — Climb

**Sizes:** 2x1

- The route's categorized climbs (#463), as S20 lists them from the import's analysis (PRD §8.6, #252) — or, for a route imported before #252 and not yet backfilled, analysed when the ride loads it — placed by how far along the route the rider is: W19's progress, so it holds off route and starts over on a loop's next lap. W5's 2×1 arrangement, over the climb's profile drawn as W18's
- **On a climb** (from its start to its top, inclusive): label "CLIMB · CAT 3"; medium hero, the distance to the top as W9 shows a distance (m or ft close in, so it reads 0 m at the top); on the right, small heroes "TO CLIMB" (the climb's top less the route's smoothed elevation where the rider is, whole m or ft) and "AVG" (its average grade, unsigned). The profile's ridden part is darker
- **Between climbs:** label "NEXT CLIMB · CAT 3"; medium hero, the distance to its start; on the right, "LENGTH" and "GAIN". Its profile, nothing ridden
- "—" with no route, turn-by-turn off, a route without elevation, no climb ahead, or the route complete
- VoiceOver: "Climb, category 3, 1.2 kilometers to the top, 84 meters to climb, average 7 percent"; between climbs "next climb category 3 in 3.4 kilometers, 2.1 kilometers long, 140 meters of climbing". HC is "hors catégorie". A "—" says why: W19's reasons, "No elevation" or "No climbs ahead"
- Not included: climbs on a free ride, per-100 m grade colouring, a 1×1, an alert at a climb's start
- Sheet: Elevation, as W14–W18

---

#### W23 — Active Calories

**Sizes:** 1x1

- Label "ACTIVE CALORIES". Value: the ride's active energy so far, in whole kcal (#465). Medium hero, unit "kcal"
- The SF Symbol `figure` in the lower right (Widget Symbol Convention)
- The estimate is §S10's active energy (#276): `RideEnergy.activeKilocalories` over the track recorded so far, with the rider's body mass, date of birth and sex read from Health once at the start. Recomputed once a minute of recording time, so the ride's last value is the one written to its Health workout, and there is no second calorie model
- The model moves from physics to heart rate once a strap's readings cover half the moving time, so the series can step there. Earlier minutes keep the value they were computed with
- A pause holds the value; it goes on after the resume. A ride resumed after a kill rebuilds its earlier minutes from its saved track; if that track is empty or can't be read, the series starts at the resume
- "—" with no body mass in Health (a guessed weight is never shown as measured), and before the first minute's estimate
- VoiceOver reads it as "Active calories, 412 kilocalories", and a "—" as "No weight in Health" or "No estimate yet"
- Not included: total (active plus resting) calories; kilojoules of work, which needs a power meter (Phase 3);
- Sheet: Calories. W23 opens it, at the medium detent and expandable to large: a chart of calories accumulating over ride time, from 0:00 to now with a pause taking no room, then **Total** and **Average** (kcal per hour of W3's Moving Time) as columns, the layout every widget sheet's readings now share (§Widget Details, #494). The section's footer names the model, "Model: Heart rate" (or Physics, or MET). With no estimate both read "—" and the footer says why instead: "Add your weight in the Health app to estimate active calories." or "The first estimate comes after a minute of riding."

---

#### W19 — Distance Remaining

**Sizes:** 1x1 · **Category:** Route

- Value: the route's length less the rider's progress along it, in km or mi to one decimal, as W6 (#461)
- A value only while a route is being followed, as W18's ridden part: with turn-by-turn off the route isn't matched. Off route it holds the last matched progress. Once the route is complete it reads 0. On a loop's second lap it counts down to that lap's finish
- Empty state: "--" with no route, or with turn-by-turn off
- Sheet: Map, as W9

---

#### W20 — ETA

**Sizes:** 1x1 · **Category:** Route

- Value: the clock time the rider will arrive: now, plus W19's distance divided by W2's moving average speed, in the device's 12- or 24-hour format (#461). A stop pushes it later on its own, because "now" keeps advancing
- Empty state: "--" when W19 has no value, or before the first moving second
- Not terrain-aware. A projection from the route's climbs needs power and the rider model (#270, Phase 3)
- Sheet: Map, as W9

---

#### W21 — Sunset

**Sizes:** 1x1 · **Category:** Ride

- Value: hours and minutes until today's sunset at the rider's location, labelled "TO SUNSET" (#462)
- Computed on the phone from the latest fix and the date (NOAA solar position). No network and no WeatherKit, so it works offline. Recomputed at most once a minute
- Empty state: "--" before a fix, after sunset, and on a day with no sunset (polar day or night)
- Sheet: Map, as W9

---

#### W22 — Climb

**Sizes:** 2x1 · **Category:** Route

- Reads the route's climbs, which import already finds and categorises (§S20, `RouteTerrain`). Nothing is detected live (#463)
- **On a climb:** distance to the top, climbing left (the climb's top less the route's elevation where the rider is), its category and average grade, and the climb's profile with the rider's place on it
- **Between climbs:** the next climb's category, the distance to its start, and its length and gain
- Off route it holds the last matched progress, as W19 does
- Empty state: "--" with no route, turn-by-turn off, a route without elevation, or no climbs ahead
- Sheet: Elevation

---

#### W23 — Active Calories

**Sizes:** 1x1 · **Category:** Ride

- Value: the ride's active energy so far in kcal, labelled "ACTIVE CALORIES" (#465)
- The same estimate §S10's Health workout carries (#276), recomputed once a minute over the track recorded so far, so the ride's last value is the one written to Health. It uses heart rate when HR covers half the moving time and the rider's age and sex are known; otherwise physics along the track, or MET without a usable track
- Empty state: "--" with no body weight in Health (a guessed weight is never shown as measured), and before the first estimate
- Holds while paused. A ride resumed after a kill rebuilds its calories from the saved track
- **Sheet: Calories.** A chart of calories accumulating over ride time, a point a minute. Under it: the total, which model produced it (heart rate, physics or MET), and the average rate in kcal per hour of moving time. When the estimate switches from physics to heart rate, the line can step; earlier points stay as they were computed. With no body weight the sheet says Health has none

---

### Open UX Questions
- [x] S05.4 factory default layout resolved — see table above.
- [x] S05.5 removed — pages beyond page 1 are rider-defined, not factory-specified.
- [x] Should the Sensor toolbar button use a specific SF Symbol to indicate which sensor is missing? Yes, it should just use `antenna.radiowaves.left.and.right` with a badge. One button covers missing sensors and low batteries (#464, #466).

---

## S06 — Radar Alert

**Phase:** MVP  
**Purpose:** Communicate the presence and severity of approaching vehicles via the radar sidebar visualization and escalating haptic/audio alerts.

> See `assets/design/Design.sketch` — S06 for the visual design. The sidebar is implemented as W7 within the dashboard widget grid.

### Visual Treatment

- A 24pt-wide strip on the right edge of the dashboard, present only when a radar device is paired
- Car icons represent vehicles; vertical position encodes relative distance (top = near, bottom = far)
- Background layer named `background` in Sketch; tinted `brRatingOkayBg` / `brRatingBadBg` by alert level; neutral at L0
- Vehicle icons named `car` (neutral/L1), `warning` (L2), `critical` (L3) in Sketch; colored `brRatingOkay` / `brRatingBad` accordingly

- **While Free** (#792): the radar stays paired and connected, but the strip shows a lock (§W7), no haptic or tone plays, losing the link included, and no passes are counted: the ride is saved as one with no radar

### Haptic

- Minimum 3 seconds before re-trigger at same level

- **L1 — Advisory:** Single `UIImpactFeedbackGenerator` `.light` tap

- **L2 — Warning:** Double `UIImpactFeedbackGenerator` `.medium` tap, 0.3s between taps

- **L3 — Danger:** Core Haptics pattern — three 0.14s `HapticContinuous` bursts at full intensity and sharpness:

  ```json
  {
      "Version": 1.0,
      "Pattern": [
          { "Event": { "Time": 0.0,  "Duration": 0.14, "EventType": "HapticContinuous", "EventParameters": [{ "ParameterID": "HapticIntensity", "Value": 1.0 }, { "ParameterID": "HapticSharpness", "Value": 0.9 }] } },
          { "Event": { "Time": 0.22, "Duration": 0.14, "EventType": "HapticContinuous", "EventParameters": [{ "ParameterID": "HapticIntensity", "Value": 1.0 }, { "ParameterID": "HapticSharpness", "Value": 0.9 }] } },
          { "Event": { "Time": 0.44, "Duration": 0.14, "EventType": "HapticContinuous", "EventParameters": [{ "ParameterID": "HapticIntensity", "Value": 1.0 }, { "ParameterID": "HapticSharpness", "Value": 0.9 }] } }
      ]
  }
  ```

### Audio

See `Audio.md` for the canonical specification of all three tones (All Clear, Warning, Danger). The sox generation commands, frequencies, waveforms, and jersey-pocket audibility test requirements are defined there and are the source of truth.

### Open UX Questions
- [ ] At what specific closure rates (km/h delta) should L1, L2, and L3 thresholds be set?
- [ ] Should there be a subtle pulse animation on the peripheral screen tint, or is static opacity sufficient? Static

---

## S07 — Dashboard Customization

**Phase:** Phase 2  
**Purpose:** Allow the rider to customize dashboard widget placement and add additional dashboard pages.

### Interaction

Modeled on SpringBoard widget editing:

1. Long press on the dashboard enters customization mode
2. Existing widgets wiggle and display a "minus" remove button at the upper-left corner
3. The navigation area shows an "Add" button (upper left) and "Done" (upper right)
4. ~~A blank page is automatically appended~~ — removed (#142): new pages come only from S08's "Empty page" (§S05 "Customization" 5). Empty pages are removed on exit.
5. "Add" opens the Add Widget sheet (S08)

As built (#141): Add (`plus`) and Done (`checkmark`) are glass capsules the Dynamic Island's height (37 pt) and the golden ratio as wide, flanking the island where the status bar would be; the status bar is hidden while editing, and Done is tinted `primary`. In iPhone Duo's side column they stack above the ride buttons and the status bar stays (#797, §S05 Side column). Each widget shrinks into a rounded card (90% for one column, 95% for two, so every card insets its sides equally) with a hairline `borderStrong` border, and wiggles unless Reduce Motion is on, its corners swinging the same 1.5 pt whatever its size. A red `destructive` remove button sits centred on each card's top-left corner and holds still while the card wiggles. A widget's tap does nothing while editing. A long press anywhere on the page, radar lane included, enters edit mode, and VoiceOver offers an "Edit Dashboard" action on the page indicator. The dashboard can't be minimised by a drag until Done. Removals save at once. If every widget is removed, Done leaves one blank page.

As built (#367): a press held a quarter of a second on a widget lifts it — it stops wiggling, grows 5% and draws above the rest — and a drag carries it, remove button and all. A swipe that moves before the hold ends still pages. On release the widget's top-left goes to the nearest cell: it moves there if the spot is empty once it has left it, or swaps with a widget of the same size whose top-left is there. Any other drop — onto a different-size widget, half onto a same-size one, off the grid — springs back. The widget keeps its size, it can't be dragged to another page, and nothing shifts to make room. Moves save at once. In edit mode VoiceOver reads each widget as one element, "Speed, row 1, full width", with Move Up, Down, Left and Right actions; each goes to the nearest spot that way a drag could drop it, jumping a widget in the way, and is offered only when there is one.

While Free (#791, §S05 "Obscured pages"): an obscured page stays obscured in edit mode, with no wiggle, remove buttons or slots. Add on one opens the paywall (§S23), "Build more dashboard pages", instead of S08; an unlock there opens S08 for that page, now live (#814). Side by side, Add is for page 1, the live one, even when the rider was on page 2 before unfolding.

### Open UX Questions

- [ ] Reflow (#367): when a 2×2 is dropped onto a row holding two 1×1s, do the 1×1s move down, swap, or is the drop refused? (Refused today.)
- [ ] Overflow: if shifting pushes widgets past row 7, do they spill onto the next page, or is the drop refused?
- [ ] Gaps: do widgets close up into empty cells? §S05 "an empty grid item will not get auto-filled" points to no.
- [ ] Between pages: can a widget be dragged to another page by holding it at the screen edge, as on SpringBoard?

---

## S08 — Add Widget

**Phase:** Phase 2  
**Purpose:** Display all available widgets and allow the rider to add one to the dashboard. Widgets shown with size previews.

### Interaction

The display of widgets is organized by category. It is filtered by size if the user tapped on a 1x1 space, then displaying only 1x1 widgets. The categories are: Ride, Heart, Power (future), Fitness, Elevation, Weather (future), and Route. The list of widgets will be shown with preview data. They could be screenshots, but that becomes a maintenance problem unless the collection of the screenshots is automated. When the user taps on a widget in the catalog, the sheet is closed and the widget is added to the dashboard, either at the cell being tapped, or in the first available space.

As built (#142): edit mode's Add opens the sheet. A "Page" section comes first, holding **Empty page**, which inserts a blank page right after the current one and takes the rider to it (Done prunes it if left empty; disabled when the rider is already on a blank page). Then one section per category that has widgets — Ride (Speed, Cadence, Pace, since #462 Sunset, and since #465 Active Calories), Heart Rate (Heart Rate, HR Zones), Route (Map, Directions, and since #461 Distance Remaining and ETA, and since #463 Climb). #517 replaced these categories; see "As built (#517)" below for the current ones. Each section lists every widget at every size it supports: all 2×2s, then 2×1s, then 1×1s two to a row. Every entry's left and right edges align, with `md` between rows and between paired 1×1s. Each entry is the real widget drawn at its dashboard size and scaled down — so it keeps the dashboard's proportions — showing a fixed sample ride in the rider's units, in a hairline-bordered card like S07's. Tapping an entry places that widget in the first open spot, in reading order, on the page the rider is on, and closes the sheet. An entry the page can't take — the widget is already on it, or no gap fits that size — is dimmed (`Opacity.unavailable`) and disabled.

As built (#368): in edit mode each empty cell shows a slot: a dashed hairline `borderStrong` outline, the size and inset of a 1×1 card, with no glyph and no wiggle. Tapping it opens the sheet aimed at that cell. The tapped cell is the widget's top-left and nothing shifts to fit, so the sheet lists only the sizes that fit from there: a 1×1 always; a 2×1 from the left column with its neighbour free; a 2×2 from the left column, above the last row, with its block free. A right-hand cell therefore shows only 1×1s. The Page section is hidden. A widget already on the page is still dimmed. Picking an entry puts its top-left at the tapped cell. VoiceOver reads a slot as "Empty, row 3, left", hint "Add widget here".

As built (#517): every heading — Page and each category — is `.headline`, uppercase, in `brPrimary`. Each category is a disclosure group with the system chevron. All start expanded. What the rider collapses is saved in `AppPreferences.collapsedWidgetCategories`, so the sheet reopens as they left it: after closing it, on the next ride, and after a relaunch. Opening it from an empty cell uses the same saved state. The categories, in order:
- **Ride:** Speed, Avg Speed, Duration, Distance, Cadence, Pace, Sunset
- **Heart:** Heart Rate, HR Zones
- **Power:** no widgets yet
- **Fitness:** Active Calories
- **Elevation:** Elevation, Ascent, Descent, Grade
- **Weather:** Weather (#150)
- **Route:** Map, Directions, Route Elevation, Climb, Distance Remaining, ETA

A category with nothing to list isn't drawn, so Power is hidden for now. A widget that needs a sensor is listed only while one is paired for that role. Today that is Cadence, which needs a cadence sensor, and Power's widgets will be gated on a power meter in the same way. Heart always shows, because Watch heart rate arrives through HealthKit and has no pairing record. A widget already on a page stays there if its sensor is unpaired.

While Free (#791): **Empty page** opens the paywall (§S23) over the sheet, which stays open. An unlock there adds the page and closes S08, as the tap would have (#814).

While Free (#792): the **Weather** category isn't listed (Brian). A Weather widget already on a page stays there, locked (§W10).

### Open UX Questions

- [x] Does the picker exclude widgets already placed on the current page, or allow duplicates? Neither: they are shown dimmed. A widget appears at most once per page, and may appear on other pages (§S05 "Customisation").

---

## S09 — Ride Paused

**Phase:** MVP  
**Purpose:** Clearly indicate the ride is paused; provide Resume and Finish options.

### Interaction

When a ride is paused, elapsed time stops incrementing. All sensors continue recording (GPS, BLE radar, HR, cadence). The dashboard bottom toolbar replaces the Pause button with Resume and Finish buttons. The Bell button is always shown. Finish requires confirmation before ending the ride.

The visual dashboard is otherwise unchanged — all metric widgets continue displaying the last recorded values.

> Implementation reference: `RideDashboardView` in the prototype manages this state via `@State private var isPaused`. The toolbar uses `if isPaused { Resume + Finish } else { Pause }`. The Finish confirmation uses `.alert("Finish Ride", ...)`.

### Open UX Questions
- [x] Does BLE radar alerting continue during pause? Yes — all sensors continue.
- [x] Minimum pause duration before Finish appears? No — Finish is always shown when paused; confirmation dialog prevents accidental termination.

---

## S10 — Ride Summary

**Phase:** MVP  
**Purpose:** Post-ride overview sheet of completed ride with key metrics. Triggered from the Finish button. This will mark a ride as finished, show it in the list, and initiate the sync to linked services.

### Layout
> *Refer to `assets/design/Design.sketch` — S10.*

A full-height sheet titled **Finish Ride**, presented when the rider confirms Finish (#249). The ride is already saved by then; the sheet waits for that save to land before showing numbers, and shows a progress row until it does. The frame's Description row is the **Notes** field (#645). Its Bike row is not built — there is no bike model. Sync To is (#631). The sheet can't be swiped away and has no grabber (#670): a gesture neither sends the ride anywhere nor throws it away without a prompt, so the rider chooses Finish Ride or Delete.

### Key Components
- Map (full route trace in `brPrimary`; placeholder in Design.sketch). A live map, not S14's cached image (#177). An indoor ride (§S14's rule) has no map row: the title field comes first (#831). Nor does it show Ascent, Descent, Vehicle Passes or Route
- **Title** and **Notes** (#645), each labelled above its field as in §S15's Edit sheet. Notes is a multi-line field, four lines tall and growing; it shows any notes the ride already has, is trimmed as Edit trims it, and is saved by Finish Ride, before the title. Title (formerly the Name row): tapping it focuses the field and opens the keyboard. An unnamed ride's default is its route's name; otherwise the time of day and the ride's shape — "Morning Loop", "Evening Out and Back", "Afternoon Ride" (one way) — led by the town the ride started in once a reverse geocode of the start answers: "Fargo Morning Loop" (#283). The sheet never waits on that lookup: the offline name shows first and is replaced only if the rider hasn't edited the field; a failed or offline lookup keeps it silently. The S12 **Place Names** toggle turns the lookup off. The name is saved by Finish Ride; a field cleared to nothing saves the default
- **Sync To** (Phase 2, PRD §8.12) — a section, as Design.sketch — S10 - Ride Summary Sync Options draws it; it replaces the Sync button and Service Sync sheet (see below)
- **Summary** (#645): §S15's Summary section, the same hero numbers each left out when the ride recorded nothing for it, led by **Distance** and **Time** (moving time, as S15's title block and Avg Speed use it; the ride's time with pauses left out if the stats didn't load), which S15 shows in its title block instead. Then Vehicle Passes, only with radar paired, as a plain row: S10 has no passes sheet. A progress row until the stats load; "This ride's stats couldn't be loaded" if the finalize never lands; and if the finalize landed but the stats read failed, Distance and Time with "The rest of this ride's stats couldn't be loaded" under them. A ride whose live state didn't cover all of it (a resume whose saved track came back late or not at all, or Health's rider read still out or failed) gets Ascent, Descent and Calories from the saved track moments after the finalize: the Summary shows without them and adds them once stored, for up to 30 s, and a backfill that fails leaves them out (#650)
- **Route**, its own section as on §S15, only for a ride on a route. No link: S10 isn't on the Rides stack. This will be removed.
- *Removed (#645):* the elevation profile and the HR zone pie. §S15 has both
- **Sensors** (#391), only when the ride flagged one. Each flagged device appears once (a combo CSC sensor lists both its roles), with "LOW BATTERY" or "UNRELIABLE CONNECTION — CHECK BATTERY OR MOUNT" under it. There is no mid-ride alert, because it would compete with radar alerts; mid-ride, only §S05's quiet Sensors button shows a missing sensor or a low battery. See BLE.md §14.5
- **Finish Ride** — a floating button that closes the sheet to the tabs, where the ride is in S14
- **Delete** (#452) — a trash button at the leading end of the nav bar, not in the Design.sketch frame. By now the ride is saved, so this is how a rider throws it away. Nothing has gone to Apple Health or any service yet: that happens on Finish Ride. An alert confirms first: "Delete This Ride?", "It will be removed from Cyclometer. This can't be undone." Delete closes the sheet without saving the name or the notes, and deletes the ride as §S14's swipe does. Disabled until the stats have loaded: before then the ride's save hasn't landed

> **Note:** The GPX file is written automatically at ride end and is available via the iOS Files app in the app's `Documents/Rides/` directory. No explicit export action is shown on this screen.

### Sync To (Phase 2)

> **Revised 2026-11-23.** Design.sketch — S10 - Ride Summary Sync Options draws Sync To as a section of the summary, not a sheet behind a Sync button, and the Sketch frame wins. The rider picks the ride's destinations there, and nothing waits on a Sync tap.

- One toggle capsule for **Apple Health**, first, then one per service with an account: the destination's mark, and its name. With no service connected the section is Apple Health alone. On the page, not in a card, between Notes and Summary; one row, or one capsule per line when they don't fit
- A service whose account is disconnected shows a "􁅥" (`point.3.filled.connected.trianglepath.dotted`) in place of its mark, drawn unselected. Tapping it reconnects in place, the same sign-in as S12.1's Reconnect, and selects it for this ride (#631). Its remembered choice is kept. When that choice is to send, Finish Ride queues the ride to go once Strava is reconnected, and the alert below says so (it was skipped without a word before). A sign-in missing a scope raises S12.1's permissions alert (#669); one without “Upload your activities” isn't saved, so a disconnected capsule still offers Reconnect, and a live account, reached from the alert's Sign In Again, still uploads
- Each toggle defaults to the rider's last choice for that destination, remembered in AppPreferences on Finish Ride, even for a ride sent nowhere (#670). Never chosen, Apple Health is on and a service is off: nothing uploads without the rider's choice (PRD §8.12)
- A selected capsule is `primaryDark` for every destination, with `textOnPrimary` for its symbol and name (Brian, #637). Not each service's brand color: Strava's brand guidelines keep Strava orange to Strava's own marks (PRD §8.12)
- Each capsule should use a symbol before the name of the service. Apple Health: figure.run, Strava: cyclometer.brands.strava-icon, Ride with GPS: cyclometer.brands.ride-with-gps-icon, Trailforks: tbd, Tribos studio: tbd. Built (#631): Strava uses the `stravaMark` template asset until `cyclometer.brands.strava-icon` exists
- **Ride Not Sent to Strava** — an alert, on whatever screen the rider is by then, when a ride they sent finds Strava disconnected, whether that was known at Finish Ride or Strava refused the upload after it: "Strava is no longer connected. Reconnect, and your ride will upload. Don't Send also turns Strava off for your next rides." **Reconnect** opens §S12.1, whose connect sends the waiting ride; **Don't Send**, for a rider who removed the app on Strava on purpose, turns the Strava choice off and drops the rides still waiting, except one Strava may already have; **Not Now** leaves them waiting. It waits for S10, a ride or a sheet to close, or for the next launch if the app was closed before the rider answered it, and shows once however many rides were refused. Offline and other passing failures don't raise it: they retry by themselves
- **Strava** uploads on Finish Ride, so the name and description edited above go with it. The upload runs in the app, not the sheet: closing S10 never cancels it
- **Apple Health** is written on Finish Ride, with the services, and only when its row is on (below). Not automatic: once a ride can also go to Strava, an automatic Health write duplicates it — Strava's app imports Health workouts, so the ride could land on Strava twice, and Strava's own workout could come back into Fitness beside this one. Health is a destination the rider picks, like any service
- Progress and failures are on the ride's S15 Synced To row and S14's Sync swipe, not here: S10 is gone by the time an upload finishes
- **Locked** (assets/Monetization.md §4, §5; built #793): with the trial over and no Lifetime Unlock, Apple Health and every service capsule show a `lock` in place of the mark, on a clear capsule with a border, and nothing is written, uploaded or queued. A ride begun in the trial finishes unlocked. An unlock while S10 is up turns the capsules back into toggles. Tapping a locked capsule opens the paywall (§S23) with that row's headline ("Save rides to Apple Health", "Send rides to Strava and more"). An unlock there turns that destination on for this ride, even if it was last left off, or opens Strava's sign-in if Strava needs reconnecting (#814). The rows read `EntitlementsClient`, never dates or StoreKit

The sheet specified before this revision, kept for its row details:

- Each service row shows: service icon, service name, account display name (e.g. "brian@strava.com"), toggle
- All connected services default to selected
- After tapping Sync, each row shows an in-progress indicator, then a checkmark (success) or warning icon (failure)
- Failed syncs show an error message and a "Retry" affordance per service
- Tapping Done dismisses the sheet regardless of sync status; incomplete syncs can be retried from Ride History (S14) via the Sync swipe action
- Apple Health joins this list as a row of its own (no account), its selection remembered as a per-destination default rather than asked fresh each ride. Superseded by Sync To above, where Health is a row like the services

### HKWorkout (chosen in Sync To)

> **Revised 2026-11-22.** Not automatic: once a ride can also go to Strava, an automatic Health write duplicates it — Strava's app imports Health workouts, so the ride could land on Strava twice, and Strava's own workout could come back into Fitness beside this one. Health is a destination the rider picks, like any service.

An outdoor cycling `HKWorkout` is written to Apple Health on S10's Finish Ride with its Apple Health row on. The summary never waits on it — a failed write never costs the ride or the summary. The ride then appears in the iOS Fitness app.

- **The choice survives a kill.** `finalizeRide` marks the ride owed a workout (`isHealthWorkoutOwed`) when the rider's remembered Apple Health choice is on (while Free, deferred until the unlock: #793), so a ride whose app is killed before Finish Ride follows that choice. Finish Ride sets or clears it from the row as left
- **Retried until it lands** (#277): a write the rider chose that fails, or never ran because the app was killed or the ride was closed out at the next launch, is retried on the next S10's Finish Ride, and at the next launch unless that launch resumes an unfinished ride. A skipped duplicate counts as done. Without Workouts share access, nothing is attempted: rides wait and are written once it is allowed. A ride closed out as an orphan (a new ride was started before the unfinished one was found) that the rider never ended gets no workout, since its end time is the relaunch. An orphan the rider had already ended keeps its real end time and export, so it gets its workout like any other ride (#584)

- **Deleted with the ride** (#452), from S10 or §S14: the workout and the distance, energy and route samples written with it. It waits for any write of the same workout still in flight, and goes before the ride does, so a Health delete that fails leaves the ride in the list to delete again. Each type is deleted only where the app still has share access: without it nothing of that type was written, or the app can no longer remove it

- **Consent** is the HealthKit share permission from S01, which the rider can revoke in iOS Settings → Health
- **Duplicates:** if another source (e.g. an Apple Watch Outdoor Cycle) already recorded a cycling workout overlapping the ride, the write is skipped. A later rewrite of the same ride replaces its workout rather than adding one
- **Carries** start, end, distance, route, estimated active energy and, when the rider has overridden Health in S12, the app's HR zones (#238). Otherwise the workout keeps Health's preferred zones Pause intervals are not marked, so Fitness shows elapsed time
- **Active energy** (#276) comes from heart rate when a strap recorded at least half the ride and Health has the rider's weight, date of birth and sex (Male or Female): the Keytel (2005) equation at the ride's mean heart rate, less resting metabolism. Otherwise it is estimated from the recorded track: pedal power from air, rolling and gravity resistance (bike 10 kg, rider's weight from Health), treating a dropout or an implausible grade as flat and a second with no speed as stationary. Only a ride with no usable track falls back to Compendium MET values by speed. It earns Move credit. With no body weight in Health, the workout carries no energy and counts toward Exercise but not Move. W23 shows the same estimate live (#465), and §S15 and §S10's Summary show the one stored on the `Ride` at the finish (#460, #645)

### Open UX Questions
- [x] Zone breakdown chart type? Pie chart. Superseded: S10 no longer shows zones (#645)
- [x] Ride summary highlights? Enhanced after user feedback
- [x] Rider can rename ride from this screen? Yes — tapping the title field opens the keyboard
- [x] Should the sync sheet show estimated upload size or time? No
- [x] If HKWorkout write fails (HealthKit permission revoked), should the rider be notified? Yes, and options to try again should be presented

---

## S11 — Device Management

**Phase:** MVP  
**Purpose:** View and manage all paired BLE sensors; pair new sensors.

### Layout
> *Refer to `assets/design/Design.sketch` — S11.*

Title **Manage Sensors**, then a **single grouped list of devices** — not one section per role. Each row
carries a sensor-type icon, the device name, and a trailing text button reading **Pair** or **Unpair**.

> **Revised 2026-08-21.** The helper text "Tap to pair, pull to refresh." is removed. The Sketch frame still
> shows it below the title and needs deleting there — a deliberate departure from the frame, not drift. The
> row's own Pair button says what a tap does, and pull-to-refresh is a system gesture the list already
> advertises by behaving like every other iOS list; a line of instructions above four self-describing rows
> earns less than the vertical space it costs. §S02 keeps its own helper text: an onboarding screen is
> talking to a rider who has not seen this list before.

The icon and its tint are shared with the Start sheet (§S05.1) so a sensor type keeps its colour wherever
the rider meets it — radar purple `dot.radiowaves.forward`, heart rate red `heart.fill`, speed blue
`speedometer`, cadence green `dial.medium.fill`. One table, `SensorRowStyle`.

A row is drawn by the role the rider **assigned** it, falling back to what the peripheral **advertises**
while it is merely discovered, both resolved in `allCases` order. So a CSC sensor paired as Cadence shows
the green dial on both screens rather than a blue speedometer on one; an unpaired CSC sensor reads as speed,
which is the most a single advertised service can say.

> The tints are raw SwiftUI colours, not `cy` tokens — `assets/design/colors.md` has no sensor-type palette.
> Tokenising them needs a light and dark hex per sensor added there first.

### Scanning and Empty State
The scan runs for as long as the screen is open, so there is no state in which it has finished. A row at the
foot of the list always shows a small progress indicator beside **"Searching for sensors…"**. With nothing
discovered and nothing paired, that row is the entire list, and the section footer adds **"Make sure your
sensors are awake and within range."** — the footer appears only in that case.

With Bluetooth refused (denied or restricted), the scan can find nothing, so that row instead reads
**"Bluetooth Not Allowed"** over "Allow Bluetooth for Acme Ride in Settings to find and connect your sensors."
and an **Open Settings** button, and the footer is dropped (#596). Paired sensors still list above it, so they
can be unpaired. It follows the permission live: allowing Bluetooth in Settings brings the searching row back.
A rider who hasn't been asked yet sees the system prompt when the scan starts.

> **Revised 2026-08-14 (M10).** This section previously specified five sections keyed by role (Radar, HR,
> Speed, Cadence, Power). The Sketch frame shows one flat list mixing device types, and the Sketch frame is
> authoritative. A role-sectioned list would also have had to invent an answer for where an unpaired device
> of unknown capability sits before its 0x2A5C read returns — the flat list has no such problem.

Role is therefore not a section header. It is established at pairing time (BLE.md §5.0) and surfaced in the
row subtitle, not by position.

### Per-Sensor Row
- Sensor name and model (from BLE advertisement if identifiable)
- Connection status
- Battery level where the device exposes `0x180F` (BLE.md §14)
- Pair / Unpair action
- Paired sensors sorted to the top, then discovered-but-unpaired devices
- When pairing a sensor with multiple profiles (e.g., combined speed+cadence), the rider is prompted to choose which type it represents. Implemented (#67) as a confirmation dialog — "What should this sensor do?" with Speed / Cadence / Both — raised only when the sensor's 0x2A5C capabilities say it can do both. A single-capability sensor is assigned silently. Tapping an already-paired combo sensor re-opens the same prompt, which is how a role is reassigned without re-pairing (BLE.md §5.0)
- A paired sensor that is out of range stays in the list, showing Disconnected, so it can still be unpaired
- **One pairing at a time.** A Pair tap while another sensor is being interrogated is refused, the same rule
  a reassignment tap follows. Exactly one peripheral is "in flight", and the cancel path reads that to decide
  what to release — a second tap would either strand the first sensor connected holding no roles, or release
  the wrong one
- **Pair claims everything the peripheral advertises, in one write.** A radar or a heart rate strap has no
  ambiguity to resolve — the service it advertises is the role it fills — so its Pair goes straight to the
  collision check. A device serving CSC as well is interrogated for 0x2A5C and the role prompt above covers
  only the speed/cadence half; the unambiguous roles ride along on the same write **only where they are
  free**. Answering "what should this sensor do?" is a decision about wheel and crank data, not consent to
  displace the rider's radar or strap, so an occupied role is left alone rather than raising a
  replace-or-cancel prompt about something they were never asked about. Moving an occupied role onto a combo
  stays a deliberate Pair tap on that row once the incumbent is gone
- **Unpair releases every role that peripheral holds**, on every client. One row, one button: a device paired
  for both radar and speed is released from both, and claiming one profile of an already-paired device is
  unpair-then-pair

### Radar While Free

Radar comes with the Lifetime Unlock (assets/Monetization.md §4, §5; built #790). With the trial over:

- **Pair on a radar** opens the paywall (§S23), "Radar alerts on your dashboard", ahead of any
  replace-or-cancel prompt. An unlock there finishes the pairing once the paywall has closed, prompts
  included (Brian, #792). Closed without unlocking, nothing is paired
- **A radar paired during the trial stays paired.** Its subtitle reads "Unlock to use", and a `lock` in
  `textSecondary` takes the battery level's place. Tapping the row opens the same paywall; Unpair still works
- **Unlocking** clears the lock at once, with no re-pairing
- Heart rate, speed and cadence sensors are unaffected. The 3-sensor limit can't be reached with one sensor
  per role, so it has no UI yet

### One Sensor Per Role — Replace or Cancel

Exactly one sensor is paired per role, app-wide in MVP and per-bike in Phase 2 (DataModel.md §3.9); heart
rate is rider-scoped and stays app-wide in both. Pairing a sensor into a role that is already occupied raises
a confirmation:

> **Speed is already assigned to Wahoo SPEED.**  
> [Replace] [Cancel]

- **Order of prompts.** Role selection runs first, so the app knows which roles are actually being claimed
  before asking what to displace. A single-capability sensor skips straight to the collision check
- **One prompt, not two.** A combo sensor claiming Both against two occupied roles raises one confirmation
  naming both incumbents
- **Partial collision replaces only the colliding role.** An incumbent combo holding Speed and Cadence that
  is displaced on Speed keeps Cadence. A peripheral left holding no roles at all is unpaired outright
- **Cancel releases the interrogated peripheral** — it does not stay connected holding an empty role set
- MVP copy names the role, not the bike. Phase 2 adds the bike

### Open UX Questions
- [x] Multiple sensors of the same type paired at once? No — one per role, with the replace-or-cancel prompt
  above. (This supersedes the earlier "active source by connection order — first wins" note, which described
  arbitration between several paired sensors of one type. With one record per role there is nothing to
  arbitrate.)
- [x] RSSI display: none.
- [x] The Sketch frame lists a power meter and ENGO 3 glasses, both Phase 3 hardware. Does MVP filter the
  scan to radar / HR / CSC, or list every discovered device and refuse to pair the unsupported ones?
  **Filter.** `BLECentral` already scans by service UUID over `ServiceUUIDs.allMVP` (BLE.md §8), so listing
  everything would mean a second, unfiltered scan path, a discovery source with no owning client, and a list
  of phones, watches and beacons the rider cannot act on. The two Phase 3 rows in the frame illustrate the
  layout, not a requirement; they return when the hardware does.

---

## S12 — App Settings

**Phase:** MVP  
**Purpose:** Configure units, wheel size, ride behavior, HR and cadence zones, and the entry point to device management.

### Layout
> *Refer to `assets/design/Design.sketch` — S12.*

### Settings Sections

**Unlock Acme Ride** (#789, assets/Monetization.md §3)
- The first section, a button of its own: "Unlock Acme Ride", with "28 days left in trial" ("1 day left in trial") under it, `subheadline`, `textSecondary`. It opens the paywall (§S23)
- Shown from a fresh install, before any ride. While Free it stays, without the days. Gone once unlocked. No Sketch frame: this section is the record

**General** (no section header)
- Units: Metric (km) | Imperial (miles) [Defaults from iOS]
- Wheel size — an **inline picker** of the presets plus Custom; Custom adds a manual-entry row in millimetres,
  committed when the field loses focus, with the valid range shown under it only while the entry is out of
  range (#69, #424). Not a navigation row: the `700x28` row in Design.sketch — S12 is a drawing error (#101,
  closed not planned). One app-wide value in MVP. Phase 2 moves this row off Settings entirely: circumference
  belongs to the speed sensor, and sensors belong to a bike (DataModel.md §3.9), so expect it to become a
  "Bikes" navigation link — or to move into the per-sensor detail under Sensors (S11) — rather than gaining
  more controls in place
- Auto-pause (toggle, on)
- Auto-dim (toggle, off)
- Dimmed Brightness (slider, only while Auto-dim is on) — the backlight level the dim drops to, 0–50%, default 10%,
  with `sun.min` / `sun.max` at its ends (#471). A rider already darker than it isn't brightened. Dragging previews
  the dim on the real backlight and letting go restores the rider's brightness, as does leaving Settings or the app
- Resume When Moving (toggle, on) — motion also resumes a ride the rider paused themselves, once the ride has
  read as stopped since the pause or 15 s have passed, so a Pause tapped while coasting holds while the bike rolls
  to a stop (#267, #504). Independent of Auto-pause. The
  toggle's label carries, as a subtitle VoiceOver reads with it, "Also resumes a ride you paused yourself. Walking the bike counts as moving."
- Place Names (toggle, off) — whether S10 reverse-geocodes a free ride's start for its default name (#283, §S10). Off, nothing is sent and the name is the offline one. Subtitle (#714): "Starts a new ride's name with the town it began in, like “Fargo Morning Loop”. Finding the town sends the ride's start location to Apple."
- Show Live Activity (toggle, on) — whether a ride shows its §S22 Live Activity (#313, PRD §8.10). Subtitle (#714): "Shows the ride's time, distance and speed on the Lock Screen and in the Dynamic Island." Takes effect mid-ride: off ends the activity, on starts one. When iOS has Live Activities off for the app, the toggle is disabled, keeping its value, and the subtitle gains a line, "Live Activities are turned off for Acme Ride in iOS Settings.", with an Open Settings link under it (#313 review: in the row, not the section footer; a subtitle since #267, so VoiceOver reads it with the toggle)
- Sensors — navigates to S11, with the count of paired sensors as the trailing value

**Zones** (#714)
- Two rows, HR Zones and Cadence Zones, each pushing its page below. A row is its title with the unit (bpm, rpm)
  trailing, over a bar of five segments in the HR zone colours, and each zone's start under the join where it
  begins: the first under the bar's start, Anaerobic's top under its end, and Sprint's start as "110+", having no
  top. Each segment is as wide as its zone's count of whole bpm or rpm (#746), at least 4 pt so a narrow zone still
  shows its colour; Sprint, having no top, is as wide as Zone 4. Labels too close to fit move apart as a group,
  as near their joins as they fit, inside the bar. VoiceOver reads each zone's name and range
- No Resting HR, Max HR or Reset on S12: they are on the pages

**HR Zones** (page, #714)
- Resting HR and Max HR fields, then five rows: Recovery/Light, Endurance, Aerobic, Threshold, Anaerobic
- Each zone row starts with a dot in its zone colour (`brHRZone1`–`brHRZone5`), the dot the Heart rate sheet's Time in Zones rows use (#753)
- Each shows its bpm range and carries a Stepper for adjustment
- Footer: "HR Zone data is derived from data collected by Apple Health."
- **Since #238 the zones are Apple Health's** (iOS 27's preferred zone configuration: set by the rider in Health, or
  Apple's own). Each boundary resolves `stepper override ?? Health ?? Karvonen`, and a Resting or Max HR override
  switches the table back to Karvonen from the rider's values. The footer is accurate as written.
- Reset HR Zones to Defaults clears the Resting HR and Max HR overrides as well as every stepper (#767), so the
  table goes back to Health's zones, the ones the Apple Watch uses. Keeping either override would have left it on
  Karvonen
- MVP derives the zones from `RiderProfile` (DataModel.md §3.5) using Karvonen. **Since #96 that type
  holds only overrides**, resolving `override ?? healthKit ?? default` at read time — so M5 does not
  replace the entry, it supplies the middle term, and manual entry stays as the fallback when Health
  is denied or empty. Max HR is the field riders will actually set: HealthKit has no max-HR type, so
  there is nothing for it to defer to until M5 can offer 220 − age. The footer copy is therefore
  accurate only from M5 onward

**Cadence Zones** (page, #79, #714)
- Five rows: Recovery, Endurance, Steady State, Race Pace, Sprint. Each shows its rpm range ("60–69 rpm", and "110+ rpm" for Sprint)
- Each row starts with a dot in its zone colour, as the HR Zones rows do (#753)
- Rows 1–4 carry a Stepper on that zone's upper boundary, 1 rpm per step, as the HR Zones rows do. Sprint is display-only
- A step that would empty a zone, take Recovery's upper boundary below 60, or take Sprint's lower boundary up to 150 (the §W5 chart's ceiling) does nothing
- Reset Cadence Zones to Defaults restores 60–69 / 70–84 / 85–94 / 95–109 / 110+
- No footer. Nothing outside the app owns cadence zones, so the boundaries are stored as set (`AppPreferences.cadenceZones`), not as overrides

**Accounts** — Add N Rides to Apple Health (#793, assets/Monetization.md §4.1)
- The last row of Accounts, a button: "Add 3 Rides to Apple Health", "Add 1 Ride to Apple Health". Shown while rides finished on the Free tier wait to be added, and only with full access. It adds them at once and goes away. No Sketch frame: this section is the record
- On the unlock the app asks once, in an alert: "Add 3 rides to Apple Health?" / "You finished them before you unlocked Acme Ride. You can also add them later in Settings.", with **Add Rides** and **Not Now** of equal weight. It never covers the paywall, a ride or S10: it waits for them to close

**About**
- Version (read from bundle, shown as `CFBundleShortVersionString (CFBundleVersion)`)
- Privacy Policy — a link that opens the published policy, https://acmeapps.xyz/ride/privacy/, in Safari (#598). No policy text is bundled: the copy drifted from both the app and the site

### Deferred to Phase 2

Deferred out of MVP with the rest of service sync: `ConnectedService` had no consumer until S10's Sync To
section (DataModel.md §3.8). Specified for Phase 2 here:

**Accounts** (Phase 2, PRD §8.12) — in Design.sketch — S12 between HR Zones and About: one row per connected
service (its mark, its name, chevron) navigating to its account detail, then **Add account**, which lists the services
not yet connected. Strava is the first; Ride with GPS and the others follow. A disconnected account (access revoked on
the service's side) stays listed, its row reading "Reconnect".

As built (#629): one row per *supported* service, connected or not, so there is no Add account yet: just Strava,
its mark in the label colour, its name, and a chevron to S12.1, which shows Connect or the account. The section sits
after the zones (Zones since #714), which Design.sketch predates, and before About.

### S12.1 — Strava Account

**Phase:** Phase 2 · **Sketch:** 12.1 - Strava: not connected, 12.1 - Strava: connected

- Not connected: Strava's "Connect with Strava" button (Strava's own asset, unaltered), alone. No explanation and no
  footer: the button already says what it is and whose it is
- Disconnected by Strava (access revoked on strava.com): the same as Not connected
- Opened for a route shared from Strava (#678, §S19 From the share sheet): the same, with "Connect Strava to open the route you shared." under the button (footnote, `textSecondary`, centred)
- Connected: the athlete's name and profile photo (a circle for every athlete; Strava's subscriber shield isn't copied), fetched from Strava each time S12.1 appears and never stored (PRD
  §8.12). Until they arrive, or offline, the card shows the photo's placeholder and "Strava". Then the
  "Connected since" date (kept when Reconnect re-grants a scope on the same live account; a new athlete, or an account
  Strava revoked, starts again), and a **Permissions** section
  naming anything the rider unticked on Strava's consent screen with what it turns off ("Uploads need Upload
  activities"), with Reconnect to grant it
- **Disconnect** (destructive), confirmed by an alert: "Disconnect Strava?", "Rides already uploaded stay on Strava.
  Segments and Strava routes shown in Acme Ride are removed." Disconnect revokes access and pops to S12
- **While Free** (#667): Connect, Reconnect, Sign In Again and an upload's Retry open the paywall ("Send rides to Strava and more"). An unlock there goes on to Strava's sign-in, or sends the upload again (#814). A connected account stays connected, and Disconnect still works
- Connected footer: "Powered by Strava" mark (Strava's orange version in light mode, its white version in dark)
- **Uploads** (#632): while connected and something is on its way to Strava or failed, a section under the athlete card, one row per ride: its name, then "Uploading…", "Processing on Strava" (with a spinner), the queue's reason while it waits ("Offline"), or Strava's reason when it failed, with **Retry**. A ride drops out once it is on Strava. The only place an upload's progress shows (Brian)
- As built (#629): the Permissions lines name Strava's consent-screen labels: "Uploads need “Upload your activities”.",
  "Segments on private rides need “View data about your private activities”." and "Private routes and segments need
  “View data about your private routes, segments, and events”." `read` can't be unticked, and `profile:read_all`
  serves only gear (Multi-bike), so neither is listed. A failed connect (not a cancel) shows "Couldn't Connect to
  Strava"
- **Permissions at sign-in** (#669): a Connect or Reconnect that comes back without a scope says so at once, in an
  alert naming each with the Permissions copy above, one per line, and **Sign In Again**. Without “Upload your
  activities” nothing is saved, with Cancel: "Strava Isn't Connected" when no account remains, and "Strava Wasn't
  Updated", "Your account is still connected as before." above the list, when a Reconnect leaves a live account as it
  was. Without only an optional scope the account is connected: "Some Strava Permissions Are Off", with Not Now, and
  the Permissions section keeps naming them

### Open UX Questions
- [x] Silent Mode override toggle: not a setting at this time.
- [x] Danger threshold: not a setting at this time.
- [x] Set Do Not Disturb: removed 2026-08-14. iOS exposes no public API for an app to enable a Focus, so the
  toggle could not have done what it said. Deleted from `SettingsFeature` and `SettingsView` at #94
  (2026-08-16); it never reached `AppPreferences`, so there was nothing to migrate. The row is still
  present in `Design.sketch` — S12 and needs deleting there.
- [x] Accounts in MVP? No — Phase 2, see above.

---

## S13 — HR Zone Configuration

**Phase:** Deprecated — functionality moved to S12 App Settings (HR Zones section)

### Layout
> *Refer to `assets/design/Design.sketch` — S13 (deprecated).*

---

## S14 — Ride History List

**Phase:** MVP  
**Purpose:** Browsable list of all recorded rides.

### Layout
> *Refer to `assets/design/Design.sketch` — S14.*

**Wide display (#747):** where there's room for two columns — the inner display of an open iPhone Duo — S14 is the leading column and the ride a row picks (S15) fills the trailing one, the row highlighted. Until a row is tapped the trailing column shows `ContentUnavailableView` "Select a Ride" (`figure.outdoor.cycle`). Links from that S15 (its Route row's S20, and on) push within the trailing column. Picking another row replaces what it shows. Folded, or on any other iPhone, the two collapse to one stack and a row pushes S15 as before. Deleting the ride the trailing column shows closes it.

### Trial Banner (#789)
- Days 19–28 of the trial, pinned under the title, over the empty state too: "Trial ends in 10 days — Unlock for $9.99", the App Store's price. Until it loads, or offline, "… — Unlock Acme Ride". `subheadline` semibold in `textPrimary` (brand green is under AA at this size) on `bgSecondary`
- A tap opens the paywall (§S23). The × puts it away for good. Gone once unlocked. No Sketch frame: this section is the record

### Date Groups (#813)
No Sketch frame: this section is the record.

- Each ride is under the first header that matches when it started:
  1. **This Week**: the current calendar week
  2. **Last Week**: the previous calendar week, even where it falls in the previous month
  3. **Earlier This Month**: the rest of the current month
  4. **The month's name**: "November" in the current year, "December 2025" for a prior one
- Groups, and the rides in them, are newest first. A group with no rides has no header
- Weeks start on the day the rider's region sets, and are the weeks Siri's ride totals count (`RidePeriod`)
- Headers use the system's plain-list style and stick to the top while their rides scroll. VoiceOver reads them as headings
- Lines divide the rides within a group. There is none under a group's last ride
- The groups are worked out again each time the list loads, when the app returns to the foreground, and at midnight while the list is open
- The "Ride Tracks Unavailable" notice stays above the first header

### Per-Row Content
- Map thumbnail (56×56pt, rounded corners). A static image captured once after the ride ends, or at the next launch if that capture failed (#177), never a live map per row, which would be a performance issue: the recorded track in `brMapTravelPath` over a muted map with points of interest hidden, stored on the ride in light and dark. It is framed so the track fills the square, with its stroke 3pt from the edge on the longer axis (#280). A ride that barely moved is shown at least 200 m across. Place and road names can't be switched off in MapKit's standard style, so a few may show. A ride recorded before #177, or with no GPS track, shows a placeholder.
- An indoor ride (#831) shows the SF Symbol `figure.indoor.cycle` instead of the map thumbnail, centred in the same 56×56pt space on the placeholder's background. Indoor means what it does for Strava's trainer flag: the wheel sensor covered 500 m or more while GPS stayed within 75 m. Without a wheel sensor a ride is never indoor, and keeps its map
- Ride name and date/time, relative within the previous week ("Today at 3:45 PM", "Yesterday at 2:05 PM" in the locale's own pattern; "Tuesday 9:10 AM"), absolute beyond it; the year shows only when it isn't the current one
- Elapsed time and distance side by side on the trailing edge, each a small `HeroNumber` in the vertical layout with its label beneath (`time`, then the S12 distance unit), as Design.sketch draws them (#248). Time is hours and minutes without seconds ("0:45", "1:18"), truncated rather than rounded. The list is plain (edge to edge), as drawn, and so is S19's
- Swipe actions: trailing — Delete (`brDestructive`), which deletes the ride's Health workout too (§S10, #452). Leading — Sync (`info`, #632): for a ride whose Strava upload failed, or one never sent while Strava is connected, as §S15's Synced To offers it. It sends the ride at once; not offered for a ride on its way or on Strava, since a second upload would be a second activity. While Free it opens the paywall ("Send rides to Strava and more") instead (#667), and an unlock there sends the ride (#814). Make Route (green) is deferred: making a route from a ride has no issue yet (#248)

### Empty State

When the ride list is empty, use `ContentUnavailableView`:

```swift
ContentUnavailableView {
    Label("No Rides Yet", systemImage: "figure.outdoor.cycle")
} description: {
    Text("Start a ride to see it appear here.")
} actions: {
    Button("Start New Ride") {
        isPresentingNewRide = true
    }
}
.frame(maxWidth: .infinity, minHeight: 220)
.listRowBackground(Color.clear)
```

### History Unavailable (#206)

A store that fails to open at launch (a migration it refuses, a corrupt file, a full disk) no longer crashes the app. It runs on an in-memory stand-in, so a ride still records, and the failed file stays where it is, so a later launch may open it again.

- **History store failed** (rides and routes): S14 and S19 show a `ContentUnavailableView` in place of the list, "History Unavailable", which says history is still on the iPhone, GPX files in Files are safe, and rides still record. Its action is **Reset Ride History…** (`brDestructive`, bordered). S19 hides its Show on Map and Import buttons while this shows. A `.gpx` opened from Files is refused with an alert ("Can't Import Right Now"), since an imported route would be gone at the next quit.
- **Track store only failed**: S14's list as normal, led by a notice row, "Ride Tracks Unavailable" (glyph in `brRatingOkay`): past rides show no map or charts, and the rides and GPX files are safe. Its action is **Reset Ride Tracks…**.
- **Reset** asks first with an alert. It then moves the failed store aside (in the app's *Preserved Stores* folder, under a timestamped name), opens a fresh one without a relaunch, and says what the old one was kept as. It resets only the store that failed. It is disabled during a ride ("Finish your ride to reset.").
- **GPX files are never deleted by any of this.** The launch sweep (#346) is skipped while history is unavailable, and every export present at a reset, or written while history was unavailable, is kept.

---

## S15 — Ride Detail

**Phase:** MVP  
**Purpose:** Deep view of a completed ride — map, HR over time, cadence, elevation, Strava segments. Lots of the same information as the S10 - Ride Summary.

2026-11-4: These changes supercede the current implementation.

### Layout
> *Custom detail view*

### Key Components
Sections appear on screen in the order listed below.

- Toolbar: The toolbar has a back button on the leading, the ride name in the title area when scrolled, the .trailing should have a share button (export to GPX) using the standard share sheet, a button to make the ride a route, and an edit button (change title, notes in a sheet). The details of these are TBD. 
- Full-width MapKit view that goes under the safe area on top. The map covers to 50% of the screen, but starts to fade to transparent at 80pt from the bottom of the map. The map does not allow panning or zooming. It should only show the route. Tap to open full screen map as a sheet with full map controls. At the start of the transparency area, the title of the ride is shown in .title1 font, wraps, and overlays the map when it is starting to fade in a linear fashion with the scroll and stretches when the rider pulls down past the top. The date (start date) and time range of the ride is below it in .headline. Following that in small hero numbers are the total distance, and the moving time. On scroll, the map fades away, and the ride title is added to the toolbar as the text scrolls under. See Apple Fitness workout details for the model). The route has to fit between the safe area on top and the start of the title area.  
  - Map Details (sheet not navigation): These are all abilities in the sheet. Ability to switch to different basemaps, ability to show different events: vehicle passes, show wind direction and speed on route, stops (manual and auto pauses). Also the route coloring should have different options to color: speed, grade, cadence (hidden without the data), heart rate (hidden without the data). 
    - **As built (#537):**
      - **Controls:** one "Map Options" menu at the sheet's top right, as Maps keeps its own; Design.sketch has no map-sheet artboard. It holds:
        - **Map:** Standard or Satellite. Satellite is MapKit's hybrid style, imagery with road and place labels; plain imagery isn't offered. Both have realistic elevation.
        - **Show:** Vehicle Passes, only with a radar paired, and Stops, only when the ride has any.
        - **Color Route By:** Plain, Speed, Grade, Cadence and Heart Rate. Each metric is offered only when the ride recorded it. Grade needs altitude.
        - **What's remembered:** the basemap is kept across rides and relaunches (`AppPreferences.rideMapBasemap`). The layers, which start on, and the coloring, which starts Plain, reset each time the sheet opens.
      - **Stops:** recorded from each pause, manual or auto, not inferred from the track.
        - Each is marked at the last point before it began, with the pause icon (manual) or the circled pause icon (auto-pause), titled "Pause · 3 min" or "Auto-pause · 45 sec". MapKit markers take no accessibility modifiers, so the title is what VoiceOver reads.
        - Not stops: the pause a ride ends in (every finish comes from a pause), a GPS gap, and the gap while the app was killed.
        - Rides recorded before #537 have no pauses saved, so no Stops layer.
      - **Coloring:** five bands each, and grey for no reading.
        - **Speed:** five equal bands between the ride's own 5th and 95th percentile moving speeds, on the map grade ramp. A ride at one speed is all the middle band.
        - **Grade:** the map's grade bands (under 3%, 3–6, 6–9, 9–12, 12% and over), on S20's 100 m centred window. It is worked out within each stretch of riding, so it never spans a pause. Descents are colored flat. A grade steeper than road (over 25%) is treated as no reading.
        - **Heart rate and cadence:** the rider's zones, in the zone colors. A cadence of 0 rpm is no reading.
        - **Short stretches:** a stretch under 50 m takes the band of the stretch before it, so a reading flickering at a band edge doesn't break the line into slivers. Short stretches in a row that together pass 50 m draw as one, in the band they covered most of, so a long stretch ridden at a band edge keeps its own color.
      - **Legend:** a glass card at the bottom of the map: the coloring's name and unit, then five swatches with their ranges. VoiceOver reads it as one element, low to high.
      - **Late loads:** passes, stops and Health's heart rate zones that land after the sheet opened reach it.
      - **Not built:** the wind layer. #561 built the live one for W10 and §S20; a ride's own recorded weather is a different source, left for a follow-up.
- Weather summary (not implemented until M10.6): The weather summary should list the temperature range of the ride, the humidity range, and the wind over the route ridden. It might be appropriate to summarize the weather with iOS foundation models. The weather should be captured at intervals during the ride. A capture that fails, such as with no data connection, is skipped silently: the ride never waits on it and the rider is never told.
  - **As built (#151):**
    - **Capture:** the current conditions of every forecast W10 already fetches during the ride (about every 10 minutes, whether or not W10 is on a page), so no extra WeatherKit requests. A refetch that returns the same observation adds nothing. Saved at every checkpoint and at the finish, and kept through a kill.
    - **Place:** its own Weather section, after Time (Brian moved it there from Sketch's title-block placeholder). Shown even when the Speed, Pace and Time sections aren't. Absent for a ride with no weather: one from before #151, or one where every fetch failed.
    - **Temperature and Humidity:** the lowest to the highest reading, "57–63 °F" and "58–70 %"; one value when the range rounds flat. Temperature in the locale's weather unit, as §S05.1.
    - **Wind:** a bar of the ride's moving time spent in headwind, crosswind and tailwind (`cyRatingBad`, `cyRatingOkay`, `cyRatingGood`), then each share as a whole percent, the three adding to 100. Each moving second's direction of travel comes from the track, from the point at least 20 m back in the same stretch of riding, and is set against the latest sample at or before it. Headwind, crosswind and tailwind each cover 45° either side of dead ahead, abeam and astern, W10's quarters (`RelativeWind`). Seconds under a wind below 0.5 m/s don't count; if every sample was that light the row is a single Wind reading, "Calm". With no track, there's no wind row.
    - **Footer:** WeatherKit's mark and Legal link once the attribution loads. Offline, "Apple Weather" stands in for the mark, with the Legal link to WeatherKit's fixed legal page, so stored weather is never shown uncredited. While Free (#792) the footer is the offline one: the ride's recorded weather stays, and WeatherKit isn't asked for the mark. A ride recorded while Free has no weather, so no section.
    - **Paragraph (#651):** where Apple Intelligence is available, the section's last row is a paragraph from the on-device model, in `textSecondary`, one sentence each for the sky, the air and the wind. The app puts each into words first, and the model only narrates them; the text has no figures or units, checked before it's stored, as S20's route narrative (#203). Written the first time S15 shows the ride, once its track is read, and stored with it, so rides from before #651 get one too. Last, so the rows above don't move when it lands. Absent without Apple Intelligence, and the section is otherwise unchanged.
      - **Sky:** the conditions in time order, each change placed early on, midway or late on; more than three changes read as changeable.
      - **Air:** cold under 5 °C, cool under 12, mild under 20, warm under 27, hot above; a trend when the first and last readings are 3 °C apart and the low and high fall in their bands ("cool, turning mild"; "cold, getting warmer" when the band stays the same), otherwise the spread ("between cool and warm"); dry under 35 % mean humidity, humid from 70 %.
      - **Wind:** calm under 0.5 m/s mean, light under 3.4, moderate under 8, strong above; mostly a headwind, crosswind or tailwind when that share alone is half or more, else a mix of the shares of 15 % or more. With no wind split (no moving track), the strength alone.
    - **Not built:** the wind layer on the map sheet (a follow-up to #561, which built the live layer).
- Summary: This shows some at a glance metrics in hero numbers. Ascent, Descent, Average Speed, Average Heart Rate, Average Cadence, Average Power (hidden until Phase 3), Calories. §S10 shows the same section, led by Distance and Time (#645, `RideSummarySection`).
  - Each value is hidden when the ride recorded no data for it (no "—").
  - Ascent and Descent are stored on the `Ride` at the finish, not recounted from the track on open (#460).
  - Calories are the active energy stored on the `Ride` at the finish (§S10's estimate), not recomputed on open, so a later change of Health body weight doesn't move an old ride's number.
- The next sections are detailed metrics that are the same as the dashboard metric sheets but show the entire ride and not just the last hour. Items are hidden when there is no sensor or data recorded for an item. They should be displayed in this order: 
  - Speed
  - Pace
  - Time
  - Active Calories (Total / Average)
  - Cadence
  - Cadence Zones
  - Heart Rate
  - Heart Rate Zones
  - Elevation, with the Elevation sheet's Climbing and Grade in it (#548)
  - **As built (#547):** the Pace section ends in splits, one row per mile (km in metric): the split and its pace. Splits are on moving time, as the Average pace is, so stops short of auto-pause don't slow a mile, and they average out to the Average. They're replayed from the track as the odometer counted it, so they add up to the ride's distance and Moving Time. The last, partial split is labelled with its distance ("0.4") and its pace is scaled to a whole unit. A leftover that would read "0.0" isn't a split, and a ride under one unit has none. Five rows show, and "More" discloses the rest. The splits follow a change of units. The live Ride metrics sheet has none.
  - **As built (#548):** one Elevation section: the chart, then Highest and Lowest, Ascent and Descent, and Steepest, in a grid two columns wide that drops to one when the readings don't fit side by side. The Elevation sheet keeps its three sections.
  - **As built (#536):** each section is its dashboard sheet's own (W1/W3/W11 Ride metrics, W23 Calories, W5 Cadence, W4/W12 Heart Rate, W14–W18 Elevation), built from the saved ride: the track for the charts, the `Ride` row for everything the dashboard stored at the finish. Charts cover the whole ride. The current readings are left out (Speed, Pace, Heart Rate and Zone, Elevation, Grade), and so are the Elevation sheet's Route part and the Ride metrics sheet's Distance row. Average, Max, Highest, Lowest and Steepest stay. The sheets' untitled first sections take the section's name, and their zone sections are titled Cadence Zones and Heart Rate Zones. Hidden: Speed and Pace with no moving second, Active Calories with no stored series, Cadence with no cadence sensor, Heart Rate with no heart rate, and Elevation with no altitude. HR and cadence zone time is sorted against the rider's zones as they are now (S12 and Health), as the sheets sort it, so a later zone change re-sorts an old ride. Active Calories draws the series stored at the finish, ending on the Summary's total, so a later change of Health body weight moves neither. A ride finished before #536 but after #460 has no series, so it has no Active Calories section.
- Route section: the route the ride followed, a link to its S20. A route deleted since shows its name with no link; a free ride has no section (#426)
- **Vehicle pass summary:** Show count of vehicle passes, with the ability to navigate to show the details of each pass. The time of the pass, the speed of the vehicle at time of pass. Shown as a sheet. No tap on a pass. This section is hidden with no radar. 
- **Strava Segments** (Phase 2, PRD §8.12), for a ride synced to Strava: the first row of the card that ends with Synced To, as Design.sketch — S15 - Ride Detail (Alternative) draws it. "Strava Segments", with the ride's awards under it: one SF Symbol `medal` per effort with a PR medal (Strava's 1st–3rd best), up to 5, then "…". The number of segments and a chevron trail. Opens S15.1. While Strava hasn't processed the ride, "Segments appear once Strava has processed the ride" replaces the count; the row is hidden when the activity has no segments. No "Powered by Strava" mark on the row (Brian, #637): S15.1 carries it, and Strava's app review (#288) decides whether the row needs one too
  - **As built (#633):**
    - **Place:** in the Summary card, after Vehicle Passes, with Synced To under it (Brian, #633), rather than a card of their own as Sketch draws them. The card shows for these rows alone when there are no hero numbers.
    - **Shown:** for a ride synced to Strava (a record with an activity id) while Strava is connected, once its efforts have been read: hidden while the first fetch is in flight, when the activity has none, and when every effort is hidden. Follows the live record, so an upload that finishes while S15 is open brings the row.
    - **Hidden efforts:** efforts Strava marks hidden aren't counted, medalled or listed, as Strava's activity page leaves them out (Brian, #633). The cache keeps them.
    - **Medals:** `medal.fill`, tinted `medalGold`, `medalSilver` or `medalBronze` by PR rank (colors.md), in ride order. Solid rather than Sketch's outline, so the colour reads (Brian, #633).
    - **Processing:** "Segments appear once Strava has processed the ride" goes under the title, where the medals would be, with no count or chevron, and the row is disabled (greyed, as a disabled Vehicle Passes row). Shown when the efforts read empty from a fetch within ten minutes of the upload.
    - **Fetching:** each time S15 appears with an activity, and on each return to the app, the cache is read, and fetched again when missing, fetched before the upload (an earlier activity's, after a deletion on Strava and a re-upload), more than a day old, or empty inside the processing window. A failed fetch (offline, 429, a server error) keeps the cache and shows nothing new, except that an earlier activity's cache, or an empty one read after the processing window, isn't shown.
    - **A 404 clears the segments** (Brian, #633): the activity was deleted on Strava, or is private without `activity:read_all`, so nothing of it may be shown. The row goes, an open S15.1 closes, and an empty answer is saved so S15 doesn't ask again for a day. This keeps a deletion on Strava inside PRD §8.12's 48 hours.
    - **Processing clears on screen** (Brian, #633): while the answer is empty inside the window, S15 fetches again after 15, 30 and 60 s, then every 2 min, so the efforts appear without leaving the screen. The last wait ends just past the window, and that fetch clears the line for an activity with no segments.
- **Synced To** (Phase 2, PRD §8.12), for a ride with any sync record or Health workout, and for a ride never sent anywhere while Strava is connected (every capsule grey): the last row of the Strava Segments card, one capsule per destination (Apple Health, Strava, Ride with GPS once it ships), styled as S10's Sync To capsules. A sent ride's capsule is `primaryDark`, as a selected one on S10, and tapping it opens the Apple Health Fitness record, or the ride on Strava (the Strava app first, else the web). A destination the ride wasn't sent to is grey, and tapping it asks whether to send it (**Add to Apple Health**, **Upload to Strava** when Strava is connected). An upload in progress reads "Uploading…" or "Processing on Strava", and a failed one shows the failure and offers **Retry**
  - **As built (#632):**
    - **Place:** the last row of the Summary card, under Strava Segments when that row shows (#633). "Synced To" with the capsules beside it, or under it when they don't fit. S10's capsule (`SyncToCapsule`), a size smaller. The label and the capsules are centred on each other, not baseline-aligned: an exception to the baseline rule (Brian, #632).
    - **Shown:** for a ride with a Strava record or in Health, or one never sent while Strava is connected (with no Strava capsule when Strava isn't connected and the ride has no record).
    - **No progress on S15** (Brian): a ride pending, uploading or processing is drawn sent. Progress is on §S12.1's Uploads section.
    - **Waiting on a reconnect:** a ride queued while Strava isn't connected is drawn unsent, with "Strava isn't connected" and **Reconnect** on the line under the capsules. Reconnect, or the capsule, opens §S12.1. While Free both open the paywall.
    - **A grey capsule sends at once**, with no confirmation (Brian): Strava is queued, and Apple Health is marked owed and written, as S10's close writes it.
    - **While Free** (#667): a capsule the ride wasn't sent to is locked, as on S10, and opens the paywall with that destination's headline; so does **Retry**. An unlock there sends the ride where the tap was sending it, or opens §S12.1 if Strava needs reconnecting (#814). A sent one still opens Health or Strava. An upload queued before the trial ended finishes sending (Brian). The Strava Segments row hides, and a ride's Strava route keeps its name in the Route row without a link, as after a disconnect.
    - **A failed upload:** the Strava capsule is grey, and a line under the capsules gives Strava's reason with **Retry**. No dialog.
    - **Apple Health** is filled for the app's workout (found by its sync identifier), for another source's cycling workout over the ride (an Apple Watch Outdoor Cycle, which the write skipped as a duplicate), and while the workout is owed. Tapping a filled one opens Health: iOS has no public link to one workout.
    - **Strava, filled:** opens the activity in the Strava app, else the web. With `activity:read_all` granted, the activity is checked first (`GET /activities/:id`). A 404 means it was deleted on Strava, so the record is removed, the line reads "Deleted on Strava. Tap Strava to upload it again.", and the capsule is grey. Without that scope a private activity also answers 404, so it isn't checked. Offline, it just opens. Not handled: after the rider connects a different Strava athlete, the old athlete's activities answer 404 too, so they'd read as deleted (Brian, #632: not fixed).
- **As built (#538):**
  - **Page:** the inset-grouped list stays, rather than Sketch's plain page, so the #536 sections keep their cards. The map draws behind the list, under the top safe area.
  - **Map header:** half the screen's height. Its bottom 80 pt (`Spacing.mapHeaderFade`) fades to the page, and the title block starts where the fade does.
    - **Framing:** the route is framed tight, each side floored at 200 m (the S14 thumbnail's floor), with point margins at the sides and top and bottom. It fits between the toolbar and the fade.
    - **Why not the other maps' framing:** their padded region has a 1.7 km floor, which zoomed far out on a loop under a mile.
    - **Scroll:** the map fades linearly until the title reaches the top, and grows from its top edge when pulled down.
    - **Tap:** opens the map sheet. The sheet pans and zooms and shows the passes, including passes that finish loading while it's open. Its controls are #537.
    - **While the track loads:** a ride that covered ground keeps the header's room, so the title block doesn't drop half a screen. The map fades in when the track lands. A ride with distance but no GPS track gives the room back once its track has loaded.
    - **Indoor ride (#831):** no map and no room for one: the page starts under the toolbar. Ascent, Descent, Vehicle Passes, the Route section, the Elevation section and the elevation shading behind the charts are hidden too. Indoor is §S14's rule
  - **Title block:** the title wraps. Below it:
    - the start date and the time range (the start alone when no end was stored)
    - the notes, when there are any
    - distance and moving time as small hero numbers, unlabelled, as in Sketch
    - **Toolbar title:** once the block's bottom passes under the toolbar, the ride name fades in and rises into the bar, as S14's inline title does.
  - **Toolbar:**
    - **Share and Edit:** two buttons, rather than Sketch's "…" menu.
    - **Share:** absent when the GPX file isn't there, for example after a failed export or a delete from Files. The file is found by name in `Documents/Rides/`, so a move of the app's container doesn't hide it (#546).
    - **Edit:** a pencil (SF Symbol `pencil`), with "Edit" as its VoiceOver label. Opens a sheet with Title and Notes. Off until the stats load, so the sheet never opens without the stored notes. Save is off for a blank title, and while neither field has changed. With changes, the close asks "Discard Changes?" (Discard Changes / Keep Editing), and the sheet can't be swiped away.
    - **Saving an edit:** the change shows at once, and S14 reloads. Every S15 reads the stored title with its stats each time it appears, and S20 rereads its Previous Rides. So other copies of the ride, further up the stack or on the other tab, show the new title when they come back. The GPX is rewritten only when the title changed (#286). If a write fails, the screen reads the stored values back.
    - **Make Route:** not built, as its behaviour is still TBD.
  - **Summary:** hero numbers in a card. Each is absent with no data, and Average Speed is absent with no moving second.
  - **Vehicle Passes:** the last row of the Summary card, under the hero numbers (#549). Absent with no radar paired; the card shows for the count alone when there are no hero numbers. The count row has a trailing disclosure chevron, as it opens the passes sheet (#660), and is disabled while the passes are still loading or none were stored.

---

## S15.1 — Strava Segments

**Phase:** Phase 2 · **Sketch:** S15.1 - Strava Segment Sheet  
**Purpose:** The ride's Strava segment efforts, opened from S15's Strava Segments row (PRD §8.12).

### Key Components

- A sheet, closed with the standard close button (§Sheet standards)
- One row per segment effort, in ride order: the segment's name; trailing, a medal for a PR medal (gold, silver or bronze for Strava's 1st–3rd best), then the effort's elapsed time and a chevron. A row opens the segment on Strava (the Strava app first, else the web)
- **As built (#633):**
  - Under the name, the segment's distance and average grade ("1.3 mi · 6.8%"), footnote, `textSecondary`.
  - Trailing, before the time: the PR medal, `medal.fill` tinted by rank, and its rank as a capsule badge filled with the same colour, the number in `medalOn`; under it, on its own line, a KOM/QOM rank in Strava's top 10, `crown.fill` and a badge in `textSecondary`, the number in `textInverted` (Brian, #633: solid symbols, the rank a badge in the award's colour, KOM on its own line; the crown is Claude's choice). Each badge sits 2 pt from its symbol (`Spacing.rankBadgeGap`), raised so its bottom edge is on the symbol's baseline: an exception to the baseline rule (Brian, #633).
  - The time as a small `HeroNumber` (Brian, #633), in Strava's form, minutes unpadded ("2:35", "1:02:05"), as the frame draws it.
  - Hidden efforts aren't listed (§S15). "Powered by Strava" is S12.1's mark (`PoweredByStravaFooter`), under the list. Medium and large detents, as the passes sheet.
- Pull to refresh fetches the efforts again
  - **As built (#633):** once: the spinner ends with Strava's answer. Polling while Strava processes is S15's own, when it appears (§S15).
- Footer: Strava's "Powered by Strava" mark

### Open UX Questions

- [x] Strava also gives each effort's distance, average grade and KOM/QOM rank (top 10). The frame's rows don't show them: should they? Yes (Brian, #633): distance and grade under the name, the KOM/QOM rank as its own badge
- [x] Best time and its date aren't in Strava's activity answer (#627). `GET /segments/:id` carries them, at one read per segment: not shown (Brian, #633)

---

## S16 — Training Zones Graph

**Phase:** Cut  
**Purpose:** Time-in-zone breakdown across recent rides. Cut — does not align with the app's goals.

---

## S17 — Apple Watch

**Phase:** Phase 2  
**Purpose:** Standalone ride dashboard on Apple Watch (not a complication-only target).

### Open UX Questions
- [x] Which complication family sizes? This is a full watch dashboard, not a complication.
- [x] Functions independently without iPhone? No.

---

## S18 — AR HUD Configuration

**Phase:** Phase 3  
**Purpose:** Configure the HUD layout for ENGO 2 / ActiveLook AR glasses.

### Constraints
- Monochrome display (~300×256px)
- 1Hz update rate
- Icon-based alert encoding (no color dependency)

---

## S19 — Route Management

**Phase:** MVP  
**Purpose:** Browsable list of saved routes with list and map views. In MVP the one import source is the Files app (iCloud Drive or on-device), reading `.gpx` — routes are planned externally, in Ride with GPS, Strava, tribos.studio, Komoot or similar, and exported. Importing *directly* from those services needs the Settings → Accounts section that authenticates them, so both are Phase 2 (PRD §8.6).

### Layout
> *Refer to `RoutesView` as prototyped in the source..*

### Key Components
- List / map toggle (`list.bullet` / `map` SF Symbol): a glass circle floating on the trailing edge at the bottom of the screen, just above the tab bar and clear of a minimised ride's accessory, styled like the map sheet's buttons — not in the toolbar (#331). The toolbar keeps Import, Filter and Start Ride
- List view: route rows map thumbnail, name, distance, and the route's summary line without its distance (#252) — gain, the hardest climbs, max grade, character and surface, two lines at most. A route with neither elevation nor a surface falls back to the file's own `<desc>`
- Order (#706): the route whose start is nearest the rider comes first, in a straight line from the rider's location. Without a fix (location denied, or not in yet) it's newest first, and the list reorders once if the fix arrives after the routes do. A route imported in the last 30 minutes goes first instead, newest first, with a **New** badge on its thumbnail's top-right corner: a `brPrimary` capsule with "New" in `textOnPrimary`, caption 2 semibold. That way an import for a trip far away can't land out of sight below the fold. On the first read after the 30 minutes (the next visit to the tab), it takes its place by distance and the badge goes. A filtered list keeps the order. The location is read, never asked for: S01 asks
- Map view: all routes as polylines on a `Map` view; user location centered; `MapUserLocationButton`, `MapCompass`, `MapScaleView` controls. The map can act as a filter. When switching back to the list will show only those routes displayed on the map. Map will initially zoom to a 50 mile radius around the user's current location. Direction arrows follow S20's rules, so the 50-mile opening view shows none until the rider zooms in (#341). Start flags, which carry the route names, and finish flags hide past the same cutoff (#715)
- Tap a route → navigates to S20. **Wide display (#747):** as §S14 — S19 leads, the picked route's S20 fills the trailing column, "Select a Route" (the Routes tab's symbol) until one is tapped. A Strava row opens there too. Folded, or on any other iPhone, a row pushes S20 as before. The map view shows in the leading column
- Swipe a route row left to right → "Use Route" (`play.fill`, a full swipe allowed): opens the Start Sheet with that route in S05.1's Route row, as S20's toolbar button does. Absent while a ride is recording.
- Empty state: `ContentUnavailableView` with "No Routes" label and import action
- Route import action — Opens the Files browser sheet that browses the File system of the iPhone and iCloud.
- **Duplicates (#721):** a file whose name matches a saved route's (ignoring case and surrounding spaces) and whose point count is equal or within 2% of it is a duplicate. Before anything is saved, an alert: **Duplicate Route** / "This route has already been imported.", with **Overwrite** (destructive) and **Cancel**. Overwrite replaces the saved route with the file under the same identity, so its rides stay in S20's Previous Rides; it goes first with the New badge, and its surface, summary paragraph and thumbnail are worked out again. Cancel saves nothing. The same applies to a `.gpx` opened from Files and to Shortcuts' Import Route, which asks with the same choice. Strava routes are never compared
- **Source tabs** (Phase 2, PRD §8.12), as Design.sketch — S19 draws them: a segmented control under the title, **Local** (the saved routes, everything above) and then one tab per connected service (**Strava**). With no service connected there are no tabs
- **Strava tab** (Phase 2): the rider's Strava ride routes, newest first, 30 at a time — name, distance, elevation gain, a map thumbnail from Strava's summary polyline. Tapping one pushes its S20, fetching it first when it isn't cached. Nothing is imported: Strava routes are a cache that follows Strava (PRD §8.12), so one deleted on Strava disappears here. To keep one, the rider exports its GPX from Strava and imports the file. Private routes need the `read_all` scope; without it, a footer says so. "No Routes on Strava" when empty
  - **As built (#634):** rows as on the Local tab, with the gain ("2,664 ft gain") as the subtitle and a chevron; a spinner replaces the chevron while the route is fetched. No swipes, map or Import on this tab: nothing here is the rider's to delete or ride without opening it.
  - **Filter:** the Local tab's button, sheet and chips (distance range, gain maximum; no map area), on the tab's own filter: each tab's ranges come from its own routes. The ranges come from the routes read so far; a thumb left at an end of its range stays at the end as later pages widen it, as one on the Local tab does when an import or a delete moves that tab's range. Strava can't filter its list, so while a filter is on the tab reads on to the last page, a spinner under the last match; a failed read stops there, and the footer's Try Again goes on. "N of M" counts the routes read. Filtered to nothing with the list read: "No Matching Routes" / "No Strava route matches the current filters." with Clear Filters. Pull to refresh reads the list again; otherwise it's read when the tab is shown more than a day after its last read. A spinner while the first page loads, and under the last row while the next does
  - **Footers**, under the list: "Couldn't reach Strava." with Try Again when a read fails (offline, rate limit, server error); "Private routes need permission to view them. Reconnect Strava in Settings to allow it." without `read_all`; then Powered by Strava (`PoweredByStravaFooter`), always
  - **Strava unreachable**, with nothing read this session: the routes opened in the last seven days, which open offline, over "Couldn't reach Strava. Showing routes opened in the last seven days."
  - **Opening:** a route Strava answers 404 for (deleted there, or private without `read_all`) is removed, with the alert "Route Not on Strava" — "This route was deleted on Strava, or is private."; offline with no cached copy, "Couldn't Reach Strava" — "Check your connection and try again." The empty state reads "Routes you make on Strava appear here.", or the `read_all` line when that scope is missing
  - Disconnecting, or Strava refusing a refresh, removes the tabs, and S19 shows Local. So does the end of the trial (#667, Brian): Strava's routes are part of the unlock, which brings the tabs back without reconnecting
- **From the share sheet** (Phase 2, #678): Acme Ride appears in the share sheet for a web link or text, so a route shared from the Strava app (Share → More), which sends the route's `strava.com/routes/<id>` URL, opens here. Nothing is imported (PRD §8.12)
  - The share extension's sheet, with the standard close (§Sheet standards): a Strava route reads "Route Ready" — "Open Acme Ride to see it." iOS gives a share extension no supported way to open its app, so the rider opens it; anything else (an activity, a segment, another site, a `strava.app.link` short link) reads "Can't Open This" — "Acme Ride opens routes shared from Strava."
  - When the app next becomes active, within ten minutes of the share, it shows the Routes tab on the **Strava** tab, pops to the list, and opens the route as a row tap does, so Back lands on the Strava list. Its 404 alert, offline fallback and "Couldn't Reach Strava" apply; without `read_all`, a shared route's 404 reads "Can't Open Route" with the footer's `read_all` line (a row's still reads "Route Not on Strava": without `read_all` the list holds public routes only). Later than ten minutes, or over onboarding, the share is dropped and the app opens where the rider left it
  - During a ride, or while its S10 is waiting or up, the tab doesn't change under the dashboard: the route waits, however long the ride, and opens once S10 closes (Finish Ride or Delete). A later share replaces it
  - Strava not connected: §S12.1 opens on the Settings tab with "Connect Strava to open the route you shared." under the button; connecting opens the route. A connect missing a permission raises §S12.1's permissions alert first, and the route opens when the alert closes. Leaving S12.1 or changing tab first drops it, and S12.1 stops giving the reason
  - While Free (#667): the paywall opens on the Routes tab ("Send rides to Strava and more"). Unlocking there opens the route, or S12.1 first as above; closing it drops the route. A Strava route's S20 left open as the trial ends closes. The shared route is also dropped under the Start Sheet, the store reset's alert or a sheet holding unsaved edits, which the paywall doesn't close. With "Ride Not Sent to Strava" up, the route waits for the answer, then the paywall opens; Reconnect opens S12.1 instead, whose connect opens the route
- Route filter action — Opens a sheet that contains basic filter options: distance slider (min, max), elevation gain slider (max). 

### Open UX Questions
- [x] How does the user import a route here (vs. at ride start)? There will be a route import action. In MVP it opens the Files browser. In Phase 2, Strava routes are browsed in their own tab, not imported (PRD §8.12).
- [x] Should routes from tribos.studio be shown in a separate section or merged with local routes? Merged — decided ahead of the work. Superseded 2026-11-25 (#637): each connected service gets its own source tab, as Strava does
- [ ] In the future, Phase 4, there will be a route suggestion tool.

---

## S20 — Route Detail

**Phase:** MVP  
**Purpose:** Full detail view of a route with map, elevation, weather, and previous rides.

### Layout
> *Refer to RouteDetailView` — Protyped In source code.*

### Key Components
- Opened from a row on S19 (either tab), or for a Strava route shared to Acme Ride from another app (§S19 From the share sheet, #678), which opens as the Strava tab's rows do
- `Map` with route polyline (green, 5pt stroke); start marker (green flag) and finish marker (blue checkered flag), shown only when zoomed in as far as the direction arrows' cutoff, as the arrows are (#715). Route should show the direction of travel. Forecast wind direction and vectors over the route (#561, moved there from #204): W10's wind map arrows, along the route for a ride starting now. One sample per 10 km, 2 to 8 (a loop's finish is its start, so two on a loop are the start and halfway), each the forecast for the hour a rider would reach it in the route's estimate (the Weather section's, 3 h with none). The Weather section's forecast at the start is the first sample, so it costs no request. Sampled each time S20 appears, once its forecast and its rides have loaded; with no forecast at the start, no arrows
- Direction-of-travel arrows (#341), the same on S19, S20 and W8 and its sheet: filled triangles in the line's own colour, lying flat on the map and drawn beneath the rider's location dot. They are sized in screen points, not on the ground, so a pinch never grows them: about 16 pt at street level, stepping up a point at a time to about 22 pt as the view widens. They are spaced so about a dozen are in view
  - Zoomed out past 50 m per point (about 20 km across a phone-width map), no arrows draw. The cutoff is one map scale for every route on screen, so routes side by side show or hide their arrows together, never route by route
  - **Accepted gap (#341):** a large route is framed past the cutoff, so it shows no arrows in S20's header, and opens in S20's map sheet with none until the rider zooms in. The live sheet's route overview does the same for a large route
- Distance in the title block, as a small hero; elevation gain and loss in the Elevation section (#570)
- Summary section (#252), after the map: the route's summary line of at most 80 characters, then Character, Max Grade, Hardest Climb (FIETS), one row per categorized climb (category, length, average grade) and a Surface row with its shares, captioned "Surface data © OpenStreetMap contributors". Hidden for a route with neither elevation nor a surface. Values use tabular digits. Under the summary line, where Apple Intelligence is available, the on-device route narrative (#203): one sentence per section of the route (one to five), in `textSecondary`, describing the ride's shape in riding order, with no figures. Absent without it, and the section is otherwise unchanged
- Elevation profile: Swift Charts `AreaMark` + `LineMark` in `brPrimary`, catmullRom interpolation. Ascent, Descent and Steepest under it as heroes (#570)
- Weather section (#204), at the route's start, as S05.1's Weather group draws it: the sky and its name, the wind under it (an arrow the way it blows, the compass point it comes from, its speed in the S12 units, or "Calm"), and the temperature trailing in the locale's weather unit; then the hourly strip for as long as a ride on the route is estimated to take, from its own previous rides (S05.1's estimate; 3 h when it has none, never more than 12 h). WeatherKit's attribution in the footer
  - Fetched live each time S20 appears, never cached from import: it is a planning screen. One WeatherKit request per appearance
  - The strip reads against the clock, once a minute: "Now" labels the column whose hour contains the current time, and past hours drop off while S20 stays up. The current conditions are not refetched until S20 appears again
  - The route's start is a fixed coordinate, so location permission plays no part. Centred, in `textSecondary`: "Offline: Weather unavailable" when WeatherKit fails with no usable network (airplane mode, no Wi-Fi or cellular); "Weather unavailable" for any other failure, or a route with no geometry. A spinner while it loads
  - Replaces the prototype's `WindDirectionView`; the compass label carries no degrees, as on S05.1 and W10
  - A Strava route (Phase 2) shows no weather and no forecast wind: none of its points are sent to WeatherKit (PRD §8.12, OQ-S4). The section is hidden, and the map sheet's Map Options has no Wind toggle (#634)
  - **While Free** (#792): one locked row, as §S05.1's Weather group, and nothing is fetched. No forecast wind either, so none on the map sheet. A Strava route still has no section
- **Previous rides**: date, elapsed time, conditions. Each row opens that ride's S15 (#426)
  - Conditions (#204) are the date's second line in `textSecondary`: the sky recorded most often during the ride (the earliest on a tie) and its temperature range, "Partly Cloudy · 14–18 °C", as S15 quotes it. Words rather than a symbol, since the recorded conditions don't say whether the sun was up. A ride with none recorded (before #151, or every request failed) shows the date alone
- "Use Route" in the toolbar — sets active route in Start Sheet and navigates to S05.1. Absent while a ride is recording, as on S19. Never shortened: under a long name the hidden toolbar title truncates instead (#634)
- **Directions to Start (#736)** in the toolbar, before Use Route: an icon only (`arrow.triangle.turn.up.right.diamond`), read as "Directions to Start". Opens the rider's maps app (Apple Maps, or a default navigation app chosen in the EU or Japan) with directions from where they are to the route's first point, with no travel mode, so the maps app uses its own. Acme Ride has no car routing (PRD OQ12), and the usual need is driving to the start. Disabled until the polyline loads, so a route with no geometry, or an expired Strava copy waiting on its refetch, has it off. Shown while recording, unlike Use Route, and for a Strava route (PRD §8.12)
- **A Strava route (#634):** "View on Strava" (`cyPrimary`, subheadline semibold) under the distance in the title block, which opens the route in the Strava app or, without it, on strava.com; Powered by Strava after Previous Rides. Shown more than a day after its fetch, the route is fetched again and replaced in place; when Strava answers 404 it's removed, and the alert "Route Not on Strava" closes S20. A copy more than seven days old (reached from S15 before the sweep has run) is never drawn: S20 shows no map or elevation and disables Use Route until the fetch lands, and if it fails the alert "Couldn't Reach Strava" / "This copy of the route is more than seven days old. Open it again when you're online." closes S20
- **As built (#570):** laid out as §S15 (#538), after Apple Fitness's workout detail. The map, the Summary, Weather and Previous Rides above are unchanged except as listed here.
  - **Page:** the inset-grouped list, drawn over the map, which runs under the top safe area. Sections in this order: Summary, Elevation, Weather, Previous Rides. Strava segments on S20 were dropped from Phase 2 (#637), and the "Coming Soon" placeholder section is gone (#634).
  - **Map header:** S15's, shared (`MapHeaderChrome`): half the screen's height, its bottom 80 pt (`Spacing.mapHeaderFade`) fading to the page. It fades linearly as the list scrolls, until the title reaches the top, and grows from its top edge when pulled down.
    - **Content:** the route, its start and finish flags and its direction-of-travel arrows (#341). A route too big for the header to frame inside the arrows' cutoff shows neither flags nor arrows (#715). No wind: that is the sheet's layer. No panning or zooming.
    - **Framing:** tight on the route, as S15's header frames a ride (each side floored at 200 m, margins in points), between the toolbar and the fade.
    - **While loading:** the room is kept from the first frame, and the map fades in when the polyline lands.
    - **Accepted gap (#570, Brian):** a route whose read fails, or whose saved polyline can't be decoded, keeps the room empty for good: a blank half-screen above the title, with nothing to tap. Unlike S15, which gives the room back when its track read fails. Both causes are rare (a SwiftData error, a corrupt saved route).
  - **Title block:** the route's name in `.title`, wrapping, then its distance as a small hero, unlabelled. Once the block passes under the toolbar the name fades in and rises into the bar, as on S15.
  - **Map sheet:** tapping the header opens the route full screen. It pans and zooms, with compass and scale. It has no pitch toggle, unlike S15's: a pitched camera would space the arrows for the wrong view. One "Map Options" menu, as on S15 (#537):
    - **Map:** Standard or Satellite, remembered and shared with S15's sheet (`AppPreferences.rideMapBasemap`).
    - **Show:** Wind, the forecast wind along the route (#561). On each time the sheet opens. Wind that lands while it's open appears.
    - **Color Route By:** Plain, or Grade for a route with elevation. Grade uses S15's bands (under 3%, 3–6, 6–9, 9–12, 12% and over; descents flat) on the route's own grade profile, the one behind the climbs (100 m window, creek dips filled, #533), so the colors match the numbers. Starts Plain each time. A legend at the bottom for Grade.
  - **Elevation:** "Elevation", as on S15 (#548): the profile, then Ascent, Descent and Steepest in a grid two columns wide. Steepest is the route's steepest climbing grade, "+9 %"; the analysis keeps no steepest descent. Max Grade leaves the Summary. Hidden, as before, for a route with no elevation.
  - **Weather:** under the hourly strip, S15's rows for a ride starting now. **Temperature** and **Humidity** are the lowest to the highest over the strip's hours. The **wind** bar gives the shares of the route's distance into, across and with the forecast wind, in S15's colors. Each stretch takes the wind sample at or before it along the route, so an out-and-back's way home gets the later hours' wind. The bar appears once the wind lands, and "Calm" when every sample is under 0.5 m/s. S15's paragraph (#651) as the last row, about the ride to come: written each time the wind lands, from the strip's hours and the wind shares, and not stored. A failed forecast takes it away with the rows.

### Open UX Questions
- [x] Should weather be fetched live or cached at route-save time? The weather should be fetched live since the user is trying to plan a route.
- [x] If the route has never been ridden, should Previous Rides be hidden or show an empty state? Hidden.

------

## S22 — Live Activity

**Phase:** MVP  
**Purpose:** Display of the active ride when the phone is locked.

### Layout

> *Refer to S22 - Live Activity in Sketch*

### Key Components

- Status: Displays one of the following depending on state: ride progress when route is loaded, the app icon otherwise. When paused, displays the pause icon. 
- Ride duration
- Current mileage
- Current speed

As built (#309): one row on a `bgPrimary` card at `liveActivityCard` opacity. The status mark, then elapsed time and distance (unit under it) at small hero size, then speed at medium, right-aligned. With no route the status mark is the ~~bicycle glyph, as S05.3 shows it, not the app icon~~ app's rider glyph since #310 (below). Stale: values dim to `textSecondary` with "Reconnecting…" under the row. Always-On: the dark card in either appearance, white text. The elapsed time takes an h:mm:ss slot, so distance doesn't move as it grows.

Dynamic Island, as built (#310, Sketch "S22 - Dynamic Island" and "S22 - Expanded Dynamic Island"):

- **Compact:** the status mark, 26 pt, leading; the speed alone (no unit), white `.body` medium (Sketch: SF Pro Medium 18), trailing. No elapsed time; the frames overrule the issue here.
- **Minimal:** the status mark. In compact and minimal the route ring drops its percentage.
- **Expanded:** the Lock Screen's row on the island's black, with distance's unit beside it. When a metric or long ride makes that row wider than the island, the unit drops under distance instead of cutting speed. On rides past 9 h, or a 393 pt phone, the last resort is speed without its decimal ("45 km/h"), on the Lock Screen as well.
- **Status mark:** with no route it is now the app's rider glyph (`cyclometer.rider`) on the Lock Screen too, as the S22 frames draw it, instead of S05.3's bicycle.
- **Stale:** values dim to `textSecondary`; the compact island has no room for "Reconnecting…".
- **Pause icon:** fills the mark (40 pt on the Lock Screen, 26 pt in the island), as Sketch's status circle does, instead of a text style that grows with Dynamic Type.

Apple Watch and CarPlay, as built (#712, the `.small` family; no Sketch frame):

- **Top row:** the status mark, 26 pt with no percentage, as in the island; speed on the right at small hero size with its unit beside it. Speed drops its decimal rather than being cut.
- **Bottom row:** elapsed time on the left, distance on the right, in `.body` medium with monospaced digits, stepping down to `.subheadline` then `.footnote` when a long metric ride or a larger text size doesn't fit, rather than cutting either value. Text size stops growing at XXX Large (`cyCaptionMax`), digits included, since the tile can't grow (#712 review). There, a 9 h+ metric ride is wider than any text style allows, so the footnote step may shrink to 70% rather than cut; distance's unit is footnote `textSecondary`, matching speed's. D-DIN's smallest hero is too tall for a second row in the tile.
- **Stale:** values dim to `textSecondary`, with no room for "Reconnecting…" (VoiceOver says it). A Watch out of the phone's range, which gets no updates, dims the same way.
- **CarPlay:** draws the same `.small` view; a view can't tell it from the Watch. The Mac menu bar keeps the island's views.

---

## S23 — Paywall

**Phase:** M12  
**Purpose:** The one unlock prompt. It opens only when the rider reaches for a locked feature or for the unlock itself (#789), never at launch (assets/Monetization.md §5).  

No Sketch frame: this section is the record (Brian, #788). As built: `Features/Paywall/` (`PaywallFeature`, `PaywallView`, `GatedFeature+Paywall`).

### Layout

A sheet at the large detent, closed with the standard close button (§Sheet standards).

- **Hero:** the trigger's SF Symbol, `largeTitle` at large scale, `cyPrimary`; under it the headline, `title` bold, centred.
- **ALSO INCLUDED:** `subheadline` semibold, all caps, `textSecondary`. Then one row for each other feature, AR glasses and extra sensors excepted (below): symbol (`cyPrimary`, in one column) and title (`body`). It scrolls at large text sizes.
- **Pinned at the bottom**, so it stays in reach at any text size:
  - **"Unlock Acme Ride — $9.99 once"**: full width, `glassProminent`, `cyPrimary`, large. The price is the App Store's `displayPrice` for the rider's storefront, never a written-in one. Until it loads the button reads "Unlock Acme Ride" with a spinner and is disabled.
  - "No subscription. Yours forever.", `footnote`, `textSecondary`.
  - When the price can't load (offline, or the product isn't live): "Can't reach the App Store." and a **Try Again** link. The button stays disabled.
  - **Restore Purchase**: a plain link, `subheadline` (Apple requires it for a non-consumable).

The product name is "Acme Ride", what riders see everywhere else, not §5's "Cyclometer" (Brian, #788).

### Headlines and rows

| Trigger (`GatedFeature`) | Headline | Its row elsewhere | Symbol |
|---|---|---|---|
| none (#789): Settings' row, S14's banner, §S24 | Get everything in Acme Ride | — | `lock.open.fill` |
| `extraSensors` | Use more than 3 sensors | — (not listed) | `sensor.tag.radiowaves.forward` |
| `extraDashboardPages` | Build more dashboard pages | More dashboard pages | `rectangle.stack` |
| `radar` | Radar alerts on your dashboard | Radar alerts | `dot.radiowaves.forward` |
| `arGlasses` | Ride data in your glasses | — (not listed) | `eyeglasses` |
| `weather` | Live weather on your ride | Live weather | `cloud.sun.fill` |
| `appleHealth` | Save rides to Apple Health | Apple Health workouts | `heart.fill` |
| `services` | Send rides to Strava and more | Strava and more | `arrow.up.forward.app` |

The rows keep this order, without the trigger's. With no trigger all five show, under **INCLUDED** rather than ALSO INCLUDED. AR glasses have no row: the app doesn't drive any yet (§S18, Phase 3), so the paywall doesn't sell them (Brian, #788). Nor do extra sensors, until a rider can pair a 4th (Brian, #790). Both headlines stay for the gates' own triggers. Radar's copy stays factual, with no safety fear.

### Outcomes

While a purchase or restore is in flight, both buttons are disabled and the active one shows a spinner.

- **Purchase unlocks:** the sheet closes.
- **Cancelled:** the sheet stays open, and nothing is said.
- **Pending** (Ask to Buy, Strong Customer Authentication): stays open, with "Waiting for approval. Acme Ride unlocks when it's approved." under the tagline.
- **Failed:** alert "Purchase Didn't Go Through" / "You haven't been charged. Try again in a moment."
- **Completed, but not verified** by StoreKit: nothing unlocks. Alert "Couldn't Verify Purchase" / "The App Store completed your purchase, but this iPhone couldn't verify it. Tap Restore Purchase to try again. You won't be charged twice."
- **Restore finds the unlock:** the sheet closes.
- **Restore finds nothing:** alert "No Purchase Found" / "This Apple Account hasn't unlocked Acme Ride."
- **Restore cancelled at sign-in:** nothing is said.
- **Restore failed:** alert "Couldn't Restore" / "Can't reach the App Store. Try again in a moment."
- **Unlocked from elsewhere while open** (an Ask to Buy approval, Family Sharing, another device): the sheet closes.

**An unlock finishes the tap that opened the sheet** (Brian, #814): once the sheet has closed, whatever the rider tapped happens, with no second tap. A restore, or an unlock from elsewhere, counts too. Closing without unlocking does nothing, and a later unlock doesn't bring the tap back.

Each gate opens the sheet from its own trigger (#790–#793, #667); radar's are Pair (§S11) and the W7 lock, weather's the locks on W10, §S05.1 and §S20. Auto-end closes one opened from the dashboard or, with the ride minimized, from a tab, unless a purchase or restore is running or its alert is still up: then it waits for the rider to tap OK. It also waits for the tap an unlock is finishing, Strava's sign-in included (#814). Debug builds can open it from Settings → Debug → Show Paywall, for any trigger.

---

## S24 — Trial Ended

**Phase:** M12 (#789)  
**Purpose:** Tell the rider, once, that the trial is over: what's locked and what stays free (assets/Monetization.md §3).  

No Sketch frame: this section is the record. As built: `Features/TrialEnded/`.

- A sheet at the large detent: "Your Trial Has Ended", `title` bold, centred. **NOW LOCKED** lists what the paywall sells (§S23). **STILL FREE** lists recording rides with your sensors, one dashboard page, ride history, routes and GPX export. Then "Nothing you set up was deleted. It all comes back when you unlock."
- Pinned at the bottom: **Unlock** and **Continue with Free**, drawn alike, so neither carries more weight. Unlock opens the paywall over the sheet; closing that returns to it, and an unlock closes both. The close button and a swipe are Continue with Free
- **When:** the first time the app is Free with nothing else on screen. It waits for a ride, minimized or not, its S10, the Start Sheet, onboarding, a route file still importing, and any tab's sheet
- **Once:** never again after the rider closes it. Killing the app with it up isn't closing it, nor is an alert in a tab taking its place, such as Duplicate Route's: it comes back after
- Start Ride from Siri, a control or the Home Screen closes it for the Start Sheet, and it comes back after that ride. A route shared from Strava waits for the rider to close it

---

*Cyclometer UX Specification v0.8.1 · 2026-03-31 · Updated 2026-09-17*
