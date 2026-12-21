# DudeMaxxing

A personal iPhone app that opens straight into a fullscreen, vertical video feed with sound, played from a video folder in iCloud Drive.

Not for distribution.

## What it does

- Plays every video in one iCloud Drive folder, picked once in the app.
- Endless, reshuffled feed that favors new and least-seen clips. After 12 or more hours away, the feed starts fresh.
- Clips loop. Swipe up or down to move between them.
- Tap to pause. The pause screen shows mute and settings.
- Hold the left or right side of the screen to play at 2x.
- Scrubbing never pauses playback. Pinch to zoom, which springs back on release.
- Keeps the previous, current and next three clips ready for instant playback.
- Selectable app icon.

## Requirements

- Xcode with the iOS 18 SDK or later
- An iPhone on iOS 18 or later

## Build and run

1. Open `MotivationStation.xcodeproj` in Xcode.
2. Pick the `MotivationStation` scheme and your iPhone.
3. Set your own team under Signing & Capabilities, then run.

Builds signed with a free Apple account expire after 7 days. Run again from Xcode to renew.

## Tests

```bash
xcodebuild test -project MotivationStation.xcodeproj -scheme MotivationStation \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

## Adding clips

Put video files in the chosen iCloud Drive folder. They sync to the phone and show up in the feed. See [DOWNLOADING.md](DOWNLOADING.md) for how clips are downloaded.

## Project layout

| Path | Contents |
| --- | --- |
| `MotivationStation/` | App source (SwiftUI) |
| `MotivationStationTests/` | Unit tests |
| `DOWNLOADING.md` | Notes on fetching new clips |
