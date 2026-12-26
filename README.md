# Never Press Start

A pomodoro timer for people who keep forgetting to press start.

A macOS menu-bar Pomodoro timer that starts itself. It runs a 20-minute work timer, and when the timer finishes it covers every display with a full-screen "Take a break" overlay, including full-screen apps and every Space. The overlay stays up until you dismiss it.

It needs no Accessibility, Input Monitoring, Screen Recording or notification permissions. Calendar access is the only permission, asked only when you turn on the Calendar extension.

## Build and run

```sh
make          # swift build -c release, assemble and sign build/NeverPressStart.app
make icon     # redraw Support/AppIcon.icns from Support/Icon/make-icon.swift
make run      # build, then launch build/NeverPressStart.app/Contents/MacOS/NeverPressStart
make clean
```

Copy `build/NeverPressStart.app` to /Applications to use it day to day.

For the sandboxed Mac App Store variant, run `make APP=build/AppStore/NeverPressStart.app ENTITLEMENTS=Support/NeverPressStart-AppStore.entitlements`; its settings live in `~/Library/Containers/dev.dulangaj.NeverPressStart`.

## Behavior

- The menu bar shows a timer glyph and the time left as `mm:ss`. A pause glyph means paused, a walking figure means you're away and the timer has stopped, "zzz" with a countdown means a long snooze, and a cup means you're on a break.
- The first launch opens a short welcome window saying the timer has started and where it is. Opening the app again while it runs (Finder, Spotlight) shows it again.
- The menu has Pause/Resume, Take break now, Snooze 1 hour, Focus for (25, 40 or 60 min), Reset timer, Settings… (⌘,) and Quit. If the timer stopped because you were away, the menu says why and has Start timer instead of Pause and Reset timer.
- Focus for starts one work period of that length now. It doesn't change the Work period in Settings, so the next period after the break is back to the usual length.
- The "Current focus" field at the top of the menu shows what you're working on next to the timer, cut to the first N characters (default 10, set by "Characters shown in menu bar" in Settings), for example `12:08 Article`. It updates as you type. Return closes the menu, Esc closes it and discards the edit. It's kept across relaunches.
- The "Remind me at next break" field under it holds a one-off reminder. The next break screen shows it in a yellow card under "Take a break" on every display and plays the Glass sound once; VoiceOver reads it out. Done clears it. Until then it comes back on every break, and it's kept across relaunches. Idle, lock and sleep breaks don't show it. Esc discards edits to both fields.
- Settings sets the work period, break snooze, idle threshold and long snooze (in minutes). Changes apply from the next period. The `FOCUS_*` variables below override them.
- Settings has General and Extensions tabs. Extensions add optional content to the break overlay, below "Take a break".
- The Hourly joke extension (off by default; turn it on in Settings > Extensions) shows a joke from the author's gist, fetched each time the overlay appears. The last joke is cached, so it shows instantly and offline. It's the only network call the app makes.
- The Messages extension (off by default) shows one of your own messages or affirmations on the break screen, picked at random and not repeating the last one when you have more than one. Add, edit and delete them in Settings > Extensions > Messages. They stay on your Mac.
- The Next focus extension (off by default) shows your saved focuses as buttons on the break screen (up to 6). Click one to make it the "Current focus" for the next work period. Add, edit and delete them in Settings > Extensions > Next focus.
- The Drink water extension (off by default) puts a water drop on the break screen. Click it each time you drink a glass of water to count today's glasses against a daily goal (default 8, set in Settings > Extensions). Right-click (or ctrl-click) it to remove a glass or reset today to 0, or press ⌘Z to remove one. The count resets each day.
- The Break chime extension (off by default) plays a soft singing bowl chime once your break has lasted a set time (default 20 seconds, set in Settings > Extensions), so you know it's time to go back. Dismissing the break before then cancels it.
- The Calendar extension (off by default) reads Apple Calendar. Once it's on and has access, the break screen comes up by itself 20 minutes before each event, with `Standup in 20 minutes` at the bottom; events that come up during a break count as having had it, and one right after a break is skipped. While an event runs, the timer snoozes until it ends, so you can join it on your Mac; Resume ends the snooze. The menu bar shows the next event within 20 minutes instead of the timer, for example `Standup in 12m`. All-day, declined, cancelled and free events are skipped. Turn off "Take a break 20 minutes before events" in its Settings page to keep only the menu bar text. Turning it on asks for calendar access; if you deny it, its Settings page links to System Settings > Privacy & Security > Calendars.
- Launch at login is off until you turn it on with the Settings toggle or in System Settings > General > Login Items.
- Snooze 1 hour is for calls and presentations. The timer stops and nothing happens for an hour, then a fresh 20-minute period starts. Resume ends the snooze early. Idle, sleep and unlock don't cut it short.
- On the overlay, "Back to work" (or Return) and Esc start a fresh 20-minute period. "Snooze 5 min" starts a 5-minute one.
- The overlay covers the menu bar on purpose, so the menu isn't reachable while it's up. The only ways out are Back to work, Snooze, Esc or Return, or killing the process (for example `pkill NeverPressStart` over SSH).
- While the overlay is up, it comes back to the front every second, whenever the active Space changes (for example, when you switch into a full-screen app) and whenever displays change.
- If there's no keyboard or mouse input for 5 minutes, that counts as a break. Input from remote control and other software counts too. The timer stops and restarts at 20 minutes when input resumes. Idle time never brings up the overlay. If you were only reading or watching, the menu's "I wasn’t away" item (shown until the timer next changes state) puts the timer back where it would be had the idle time counted as work.
- Waking from sleep, waking the screen, unlocking or switching back to the user session also restarts the timer at 20 minutes. If a sleep is cancelled, the next input after 30 seconds restarts it. Opening the menu also restarts it, even if macOS wrongly reports the screen as locked. A manual pause is kept. During a break, a lock or sleep shorter than the idle time (5 minutes) keeps the overlay up, so locking and unlocking right away doesn't skip the break.

### Why no other permissions are needed

Only the Calendar extension asks for a permission (full calendar access, via EventKit), and only when you turn it on.

| Need | API | Permission |
| --- | --- | --- |
| Overlay above everything | non-activating `NSPanel` at `.screenSaver` level with `.canJoinAllSpaces`, `.fullScreenAuxiliary` and `.canJoinAllApplications`. It is brought to the front every second and when the Space or frontmost app changes. It never activates the app or uses native full screen. | none |
| Esc to dismiss, ⌘Z to undo | Carbon `RegisterEventHotKey`, registered only while the overlay is up. Esc is released while a context menu is open so it closes the menu instead. | none |
| Idle detection | `CGEventSource.secondsSinceLastEventType(...)`, hardware and session input | none |
| Sleep/lock detection | `NSWorkspace` and `DistributedNotificationCenter` notifications | none |

## Testing overrides

Environment variables, in seconds:

```sh
FOCUS_WORK_SECONDS=5 FOCUS_SNOOZE_SECONDS=10 FOCUS_IDLE_SECONDS=30 FOCUS_LONG_SNOOZE_SECONDS=20 FOCUS_BREAK_CHIME_SECONDS=5 \
  FOCUS_CALENDAR_LEAD_SECONDS=120 \
  build/NeverPressStart.app/Contents/MacOS/NeverPressStart
```

State transitions are logged to stderr with timestamps.

## Launch at login

`SMAppService.mainApp.register()` adds the app itself as a login item, no helper or LaunchAgent. The Settings toggle shows `SMAppService.mainApp.status`, so it always matches System Settings.

## Credits

The break chime is the first 3 seconds of [Tibetan Bowl Struck #3](https://bigsoundbank.com/tibetan-bowl-struck-3-s2554.html) by Joseph Sardin, BigSoundBank, CC0.
