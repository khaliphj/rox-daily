# Rox Daily

A personal iPhone app for hybrid training: one session a day, a lift or a run, with or without a race.

## Install on your iPhone

Needs a Mac with Xcode 16 or newer and an iPhone on iOS 17 or newer.

### Easiest: double-click

1. Plug your iPhone into the Mac with a cable, unlock it, and tap **Trust**.
2. Double-click **Install on iPhone.command** in this folder.

It finds your iPhone and Apple ID team, builds the app, installs it and opens it. If anything is missing it opens Xcode and tells you what to do. The first time, macOS may ask you to confirm opening the file (right-click it and choose **Open**), and the phone may ask you to trust your developer certificate under **Settings > General > VPN & Device Management**.

### Or in Xcode

1. Double-click `RoxDaily.xcodeproj`.
2. Click the blue **RoxDaily** project icon, then the **RoxDaily** target, then **Signing & Capabilities**, and pick your Apple ID under **Team**.
3. Choose your iPhone in the device menu at the top and press **Run**.

With a free Apple ID the app must be re-installed every 7 days. A paid developer account extends that to a year.

## What it does

- **Today**: the day's session with warm-up, main set and cool-down, tick-off steps, a stopwatch, and a log for effort and notes.
- **Plan**: lift days and run days in four-week blocks with a lighter fourth week. Open-ended by default; pick a 10K, half or full marathon and it counts back from race day (Base, Build, Peak, Taper, Race Week). An **Extras** tab holds stand-alone sessions for days away from the plan.
- **Timer**: interval timer with a ringside bell on every split.
- **Goal**: run paces, race predictions, this week's bar weights, and the rules the plan follows.
- **Progress**: sessions completed, streak, hours trained, current maxes and benchmark results.
- **News** (from the Today header): running, strength and hybrid-training headlines, plus races and gyms near you.

Paces come from your 5K time and bar weights from your estimated one-rep maxes. Logging a 5K or a heavy set in Progress updates them, and an Easy / Right / Hard rating after each lift session moves the next week's load.

## Layout

- `RoxDaily/Core`: models, plan generator, race data, news feed reader. No UI code.
- `RoxDaily/Views`: SwiftUI screens.
- `RoxDaily/Store.swift`: saved profile, logs and reminders.
