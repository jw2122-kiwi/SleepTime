# Sleep Time

A scheduled wind-down plugin for **DankMaterialShell (DMS)**: during your sleep
window a fullscreen overlay covers every screen with a random sleep icon, a
sleep quote and the session's end time — no countdown, no distractions.

Extending your awake time is deliberately high-friction.

![Fullscreen sleep overlay](screenshots/overlay.png)

![Extend awake time picker with hold-to-confirm](screenshots/extend-picker.png)

## Extending awake time

- The overlay's **Extend awake time** button opens a duration picker with
  **5 / 10 / 15 / 30 / 60 minutes**.
- The selection is only submitted when you **hold the Return key or the chosen
  button for one full minute** without releasing. A progress bar and a second
  counter show the remaining hold time — releasing or leaving too early cancels
  the confirmation.
- Awake time can be extended **once per calendar day and once per sleep
  session**. The marker is persisted in the plugin state file, so **restarting
  the shell or rebooting the device does not reset it**.
- Once used, the overlay shows a dimmed "Awake time already extended today"
  notice instead of the button.
- There is no frictionless path: Esc just closes the picker, and the widget
  popout only offers "Return now" (bring the overlay back early) and
  "End session".

## Features

- Sleep window with overnight support (default 21:00 → 07:00)
- Fullscreen overlay on every screen: random sleep icon, sleep quote, end time
- Extend awake time: 5–60 min picker with 60-second hold-to-confirm, once per day
- Per-day schedule (Mon–Sun chips) and a pre-bed reminder (default 15 min before)
- Optional Do-Not-Disturb during the session, media pause whenever the
  overlay appears, start/end sounds and notifications
- Statistics: nights that ran to their scheduled end (today / last 7 days /
  last 400 days) plus a per-day chart; early ends do not count
- Quotes and UI translated into the 22 DMS languages (ar, bg, de, eo, es, fa, fr, he, hu, it, ja, ko, nl, pl, pt, ru, sv, tr, uk, vi, zh_CN, zh_TW); English fallback
- IPC interface for scripting

## Installation

```sh
git clone https://github.com/jw2122-kiwi/SleepTime ~/.config/dms/plugins/SleepTime
```

Then enable **Sleep Time** in the DMS plugin settings and (optionally) place
its pill in a bar.

## IPC

```sh
dms ipc call sleepTime status   # idle/active/snoozed + whether today's extension is used
dms ipc call sleepTime start    # manual session until the next end time
dms ipc call sleepTime snooze   # extends by the snooze-minutes setting; same once-per-day limit
dms ipc call sleepTime stop     # end the session early (not counted as a night; the auto-start stays off until the next window)
dms ipc call sleepTime toggle   # start/stop
```

## License

MIT
