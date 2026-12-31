# GymLog

A native iPhone and Apple Watch workout tracker I built in my spare time to replace a paid app I was subscribed to. I use it every day at the gym.

<p>
  <img src="docs/reference/shots/sweep1fix-C-after-pro-resting-1.png" width="200" alt="Workout in progress: one set ticked green, rest timer counting down">
  <img src="docs/reference/shots/sweep1fix-A-after-lock-resting.png" width="200" alt="Lock screen Live Activity with the rest countdown and the next set">
  <img src="docs/reference/shots/sweep2fix-D2-after-history.png" width="200" alt="History list with a muscle diagram for each day and workout cards">
  <img src="docs/reference/shots/refine2-C-after-exercise-about.png" width="200" alt="Exercise page with a drawing of the movement and how-to steps">
  <img src="docs/reference/shots/recap1-year-1.png" width="200" alt="Year recap showing 113 gym days and a dot for every day of the year">
  <img src="docs/reference/shots/sweep1fix-B-after-set-46.png" width="200" alt="Apple Watch app showing the current set, weight, reps and heart rate">
</p>

## What it does

- Log workouts from templates, with a rest timer that shows on the lock screen and Dynamic Island.
- Apple Watch app for logging sets and resting, which also saves the workout to Apple Health.
- Home and lock screen widgets.
- History, charts, personal records, and weekly, monthly and yearly recaps.
- An exercise library with drawings and how-to steps.
- Imports my full workout history from my old app's CSV export.

It's a personal app, not on the App Store. I install it on my own phone through TestFlight.

## Tech stack

Swift, SwiftUI, SwiftData, Swift Charts, WidgetKit, ActivityKit (Live Activities), WatchConnectivity, HealthKit and App Intents, on iOS 26 and watchOS 26. Tested with Swift Testing and XCTest.

## How I built it

I built GymLog with Claude Code as my coding agent. I wrote the spec, made the product and design calls, and reviewed every change. The agent wrote most of the code. Each change had to pass tests and get checked in the simulator before it shipped to my phone.
