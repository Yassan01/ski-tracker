# Ski Tracker

An open source ski app for iPhone and Apple Watch. Tap Start once in the morning, and it works out your runs and lifts by itself.

> **Early version.** It builds and runs in the simulator with a simulated ski day. It has not been tested on a real mountain yet.

## What it does

- Tells runs from lifts automatically, using GPS and the barometer
- Shows speed, drop, distance and slope, with the screen in the color of the piste you're on
- Finds piste names, numbers and lifts from OpenStreetMap, and keeps them on the device for when there is no signal
- Compares runs on the same piste
- Records on the watch alone, with heart rate, and hands the day to the phone afterwards
- Shows your current run on the Lock Screen
- Warns you before the last lift goes up
- Keeps season totals, and counts ski days since you last waxed or sharpened your skis
- Exports a day as GPX

## Privacy

There is no account, no server and no tracking. Your days are files on your own device, and the watch also saves a workout to Apple Health.

The app makes one kind of network request itself: it asks a public Overpass server ([overpass-api.de](https://overpass-api.de), or [overpass.private.coffee](https://overpass.private.coffee) when that one is full) for pistes in a rounded area of roughly 10 to 15 km around you. Map backgrounds come from Apple Maps.

## Building it

You need a Mac with Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen
open SkiTracker.xcodeproj
```

To see it with a simulated day, add the launch arguments `-demo run`. The other screens are `today`, `lift`, `day`, `track`, `map` and `season`.

The tracking logic is a separate package without any Apple frameworks, so its tests also run on Linux:

```sh
swift test --package-path Packages/SkiCore
```

| Folder | Contents |
|---|---|
| `Packages/SkiCore` | Run detection, statistics, piste data, GPX and the tests |
| `App` | iPhone app |
| `Watch` | Apple Watch app |
| `Widgets` | Lock Screen and Dynamic Island |
| `Shared` | Sensors, storage, design and the phone and watch connection |

## Planned

- Photos on the map, at the spot where you took them
- A picture of your day to share
- Finding friends on the mountain

## License

[MIT](LICENSE). Piste data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), available under the ODbL.
