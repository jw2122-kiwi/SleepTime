# Sleep Time — Specifications

Sleep Time is a scheduled wind-down mode plugin for DankMaterialShell.

- Plugin id: `sleepTime` (author: johannes, version 1.5.0, MIT)
- Surfaces: `daemon` **and** `widget`, both backed by `SleepTimeWidget.qml`
  (same dual-surface pattern as `takeABreak`)
- Design and coding follow the DMS Ketchup (kp) plugin; the time picker adapts the DankTimeInput dial

## Concept

Between start time (default 21:00) and end time (default 07:00) a fullscreen
overlay covers every screen — blocking distractions with a random sleep icon,
a random sleep quote, and the **end time** (no countdown). Extending awake
time hides the overlay for the chosen minutes; it returns automatically as
long as the window is still running. Extending is deliberately high-friction:
the bottom **Extend awake time** button opens a duration picker (5 / 10 / 15 /
30 / 60 min), and the selection is only submitted after **holding the Return
key or the chosen button for one full minute** without releasing — releasing
early cancels the confirmation. Awake time can be extended **once per day**,
and the limit is persisted in the plugin state file, so restarting DMS or
rebooting the device does not reset it. At the end time the session ends by
itself. There is deliberately no other way to extend awake time from the
overlay — the session still ends at the end time, via the widget popout, or
via IPC.

## Files

| File | Role |
| --- | --- |
| `SleepTimeWidget.qml` | Daemon + widget: schedule engine, IPC, bar pill (H/V), popout |
| `SleepTimeSettings.qml` | Settings page (cards) + statistics |
| `SleepTimeOverlay.qml` | Fullscreen overlay — one `PanelWindow` per screen (`Repeater { model: Quickshell.screens }`), extend picker with hold-to-confirm |
| `TimePickerDial.qml` | Material-You-3 dial picker (from DankTimeInput) as a modal `Popup` for start/end time |
| `translations/` | `{ "tips": { "<english>": "<translation>" } }` for every UI string and the 12 quotes; 22 languages (the DMS POEditor set: ar, bg, de, eo, es, fa, fr, he, hu, it, ja, ko, nl, pl, pt, ru, sv, tr, uk, vi, zh_CN, zh_TW) |
| `dms-common/` | Design-system components copied from dmsKetchup |

## Plugin surfaces

The manifest declares two surfaces so the engine runs whether or not the pill
is in the bar:

```json
"type": "composite",
"components": { "daemon": "./SleepTimeWidget.qml", "widget": "./SleepTimeWidget.qml" }
```

DMS instantiates the **daemon** surface as soon as the plugin is enabled, and a
separate **widget** instance whenever the pill is placed in the bar. Both run
the same QML root, so all state is shared through `PluginGlobalVar`s and the
ownership election prevents a double engine tick. This is required because a
`widget`-only plugin gets no instance at all while it is absent from
`barConfigs` — the schedule then never fires.

## Component lifecycle

- `Component.onCompleted` and `onPluginServiceChanged` are also implemented by
  `PluginComponent`, and QML runs both handlers — the base already calls
  `loadPluginData()`, so the plugin's handlers only add their own setup
  (boot suppression, timer re-arm, phrase loading, ownership claim)
- `uiTickCounter` is incremented by **every** instance on each clock tick (not
  only the owner), because the pill, snooze countdown and progress bar use it
  as a change signal; owner-only increments left them frozen.
- `Component.onDestruction` releases `ownerId` when the destroyed instance owns
  it, so a remaining instance (daemon or widget) takes over on the next tick.

## Schedule model

- Times are `HH:MM` strings (24 h) in plugin settings; parsed to minutes-of-day
- Overnight windows (end <= start, e.g. 21:00 → 07:00) are supported
- A window belongs to the **day it starts**; the active-days setting gates the
  session start only — a running session always runs to its end time
- Ending a session early **inside** the window writes a
  `dismissed-<windowStartDay>` marker to the plugin state; the tick skips the
  auto-start while it is set, so the overlay does not come back a minute
  later. Manual starts are never blocked — only the scheduled one
- start == end disables the window (settings show a warning)
- Manual start (popout/IPC) runs "now → next end time" regardless of window

## State model

Cross-instance state lives in `PluginGlobalVar`s (in-memory, reactive):

- `sessionActive`, `sessionStartAtMs`, `sessionEndAtMs` (epoch ms — robust
  across suspend), `snoozeUntilMs`, `overlayVisible`, `isManual`
- `ownerId` — only the owner instance runs the engine tick; ownership is
  claimed on creation (daemon first, then a bar widget if present) and released
  on destruction so a surviving instance takes over
- Manual start does **not** claim ownership; it only sets a fallback owner if
  none exists, so starting from a non-owner widget cannot steal the tick
- Sessions do not survive a shell restart; the tick re-derives scheduled
  sessions from the window

State-file keys (`PluginService` state, not `pluginData`): `nights-<date>`
night counters, `reminder-<date>-<minuteOfDay>`, `dismissed-<windowDay>`,
`extended-day-<date>` and `extended-session-<date>`. Markers are only read
during their own window/day, so on load the plugin reads its own state file
once and removes markers older than 7 days and night counters older than 400
days (the stats horizon) — the file cannot grow forever.

## Engine clock and tick (owner only)

The engine runs on a Quickshell `SystemClock`: **minute** precision except
while an extension is running (the only visible m:ss countdown). A permanent
1 s tick would re-evaluate bindings on every fullscreen overlay all night.
Session end and snooze expiry are driven by **one-shot timers** rearmed from
wall clock on every state change and on resume (QML timers do not advance
across suspend); the minute tick re-checks both as a safety net. A one-shot
timer 21 s after load ends the boot suppression without waiting for the next
minute boundary.

1. Scheduled start: `inWindow(now) && dayEnabled && minutesUntilEnd >= 2`
2. Natural end: `nowMs >= sessionEndAtMs` → log night, sound, notification
3. Snooze expiry: `nowMs >= snoozeUntilMs` → overlay returns (icon + quote re-picked)
4. Pre-bed reminder: fires when `minutesUntilStart == leadTime`; dedup key
   `reminder-<startDate>-<startMinute>` in plugin state
5. `overlayVisible` recomputed: overlay on ∧ session active ∧ not snoozed ∧
   boot suppression (20 s) over ∧ screen not locked
6. Extension limit: `extended-day-<today>` and `extended-session-<session
   start day>` state keys; a second extension is blocked while either exists

## Behavior details

- **Boot inside the window**: session starts immediately (pill correct) but
  sound/notification are suppressed and the overlay waits out the 20 s
  suppression (kp pattern)
- **Screen locked** (SessionService signals): overlay deferred; opens on unlock
- **DND** (`autoSetDND`): enabled at session start, restored at end; the
  end-notification is sent after DND is cleared, like kp
- **Media pause** (`pauseMedia`, default on): pauses all MPRIS players
  whenever the overlay becomes visible — at session start (immediately,
  even during boot suppression) and when it returns after an extension
  expires; no resume (kp behavior)
- **Notifications** respect DND at send time; reminder and start/end can be
  toggled separately (`notifyOnStartEnd`). Notifications go through the DMS
  built-in `dms notify`, sounds through `AudioService` — no external
  dependencies
- **Awake-time extension** (`extendSession`): sets `snoozeUntilMs`, allowed
  at most once per calendar day and once per session (see Extension limit
  above). The overlay picker (5/10/15/30/60 min) requires a 60 s hold of the
  Return key or the chosen duration button to submit; releasing early
  (pointer leaves the button, key/button released) resets the progress.
  Escape only closes the picker — Escape/Return no longer extend awake time
  on their own. The popout keeps only "Return now" (un-snooze), and IPC
  `snooze` uses the `snoozeMinutes` setting but the same once-per-day limit
- **Statistics**: `nights-YYYY-MM-DD` state keys, counted on the **end** day,
  only for natural ends (manual stops don't count)

## Display

- Hour format setting `system/12/24`; the system probe tests whether the
  locale's short time format *ends with* AM/PM (a bare "AP" probe
  mis-detects 24 h locales)
- Pill: active → bedtime icon + end time · snoozed → snooze icon + `m:ss`
  until return · idle → bedtime icon + "21:00 – 07:00"
- Overlay: random icon from bedtime/nightlight/hotel/dark_mode/
  self_improvement/king_bed, title, end time (theme-scaled monospace), progress
  bar of the remaining window, subtitle "Winding down until 07:00", random
  quote; bottom **Extend awake time** button in kp's skip-action style
  (dimmed "Awake time already extended today" once the day's extension is
  used); the picker replaces the centered content, fills the held button as
  hold progress and counts the remaining seconds down from 60

## Settings

- Sleep window: start/end time rows → M3 dial popup (Save/Cancel)
- Behavior: fullscreen overlay, allow extending (gates the overlay's Extend
  button), snooze duration (1–15 min, IPC fallback only — the overlay picker
  always offers 5–60 min), notifications, DND during sleep, pause media,
  sounds, hour format
- Schedule: active days (Mon–Sun chips, all on by default), pre-bed reminder
  toggle + lead time (5–60 min, default 15)
- Phrases: quote language (System + the 22 shipped languages). `system` resolves via DMS's
  built-in plugin-translation loading (`I18n.trFor`); an explicit language
  loads `translations/<lang>.json` through `Quickshell.Io.FileView` so the
  quote language can differ from the system language
- Statistics: tiles for nights ended today / in the last 7 days / in the last
  400 days plus a per-day chart of the last 7 days. A night is booked only when
  a session reaches its scheduled end (`endSession(true)`); early ends are not
  counted, and an overnight window is booked on the morning it ends
- Times persist in `plugin_settings.json` (pluginData); nights/reminders and
  the once-per-day extension markers in
  `~/.local/state/DankMaterialShell/plugins/sleepTime_state.json`

## IPC

Target `sleepTime`: `status`, `start` (manual session until end time),
`stop`, `snooze`, `toggle`. `status` appends "; awake time already extended
today" once the day's extension is used.

```sh
dms ipc call sleepTime status
dms ipc call sleepTime start     # overlay appears
dms ipc call sleepTime snooze    # hides overlay snoozeMinutes min; once per day, like the picker
dms ipc call sleepTime stop     # end early; also suppresses the auto-start until the next window
```
