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
- Shows the photos you took at the spot on the run where you took them
- Makes a picture of your day to share
- Shows friends on the map, without the server knowing who or where they are
- Exports a day as GPX

## Installing it

The app isn't in the App Store. With a Mac and a free Apple ID you can put it on your own iPhone and Watch: [here is how](install/README.md). Apple lets it run for 7 days at a time, and the Mac renews it by itself.

## Privacy

There is no account and no tracking. Your days are files on your own device, and the watch also saves a workout to Apple Health. Photos are only read, never copied.

The app makes two kinds of network requests itself. For the piste map, it asks a public Overpass server ([overpass-api.de](https://overpass-api.de), or [overpass.private.coffee](https://overpass.private.coffee) when that one is full) for pistes in a rounded area of roughly 10 to 15 km around you. Map backgrounds come from Apple Maps.

The other kind only happens if you join a group of friends. While you record, your name, position and current piste or lift go to that group's server about twice a minute. Your iPhone encrypts them with a key that is only in the invite link, after the `#`, which browsers don't send. The server sees random ids, sizes, times and IP addresses, keeps only the newest position in memory, and forgets it when you stop recording or after two hours. Anyone who has the invite link can see the group, so treat it like a key.

## Friends server

Finding friends needs a small server that the person starting the group runs. It has no database, no dependencies and nothing to configure:

```sh
docker build -t ski-friends server
docker run -d --read-only -p 8080:8080 ski-friends
```

Put it behind HTTPS, because the app refuses anything else. Then open Friends on the map, type the address once, and invite the others. They don't need to type anything.

## Building it

You need a Mac with Xcode. The script downloads [XcodeGen](https://github.com/yonaskolb/XcodeGen) and uses it to create the project.

```sh
./scripts/generate.sh
open SkiTracker.xcodeproj
```

To see it with a simulated day, add the launch arguments `-demo run`. The other screens are `today`, `lift`, `day`, `track`, `map`, `season`, `share`, `photos`, `photocard` and `viewer`. `friends` and `group` need the friends server running on port 8787: `PORT=8787 node server/server.js`.

The tracking logic is a separate package without any Apple frameworks, so its tests also run on Linux:

```sh
swift test --package-path Packages/SkiCore
(cd server && node --test)
```

| Folder | Contents |
|---|---|
| `Packages/SkiCore` | Run detection, statistics, piste data, photo spots, invites, GPX and the tests |
| `App` | iPhone app |
| `Watch` | Apple Watch app |
| `Widgets` | Lock Screen and Dynamic Island |
| `Shared` | Sensors, storage, design and the phone and watch connection |
| `server` | Friends server |
| `install` | How to install the app on your own devices |

## License

[MIT](LICENSE). Piste data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), available under the ODbL.
