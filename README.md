# DudeMaxxing

An iPhone app that opens straight into a fullscreen, vertical video feed with sound, played from your own folder of videos (for example in iCloud Drive). Fill the folder with clips that motivate you and scroll them instead of social media.

## What it does

- Plays every video in one folder, picked once in the app.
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

1. Copy `Local.xcconfig.example` to `Local.xcconfig` and set `DEVELOPMENT_TEAM` to your Apple team ID (Xcode > Settings > Accounts). If the bundle ID is taken, set `APP_BUNDLE_ID` there too. `Local.xcconfig` is gitignored.
2. Open `MotivationStation.xcodeproj` in Xcode.
3. Pick the `MotivationStation` scheme and your iPhone, then run.
4. On first launch, open settings and pick the folder with your videos.

Builds signed with a free Apple account expire after 7 days. Run again from Xcode to renew.

## Tests

```bash
xcodebuild test -project MotivationStation.xcodeproj -scheme MotivationStation \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

## Adding clips

Put video files in the chosen folder. With an iCloud Drive folder, files added from a Mac sync to the phone and show up in the feed. See [DOWNLOADING.md](DOWNLOADING.md) for downloading clips with yt-dlp.

## Project layout

| Path | Contents |
| --- | --- |
| `MotivationStation/` | App source (SwiftUI) |
| `MotivationStationTests/` | Unit tests |
| `DOWNLOADING.md` | How to download clips |
| `Local.xcconfig.example` | Template for your signing settings |
