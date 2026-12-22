# Installing Ski Tracker with a Mac

You need a Mac, a USB cable and your normal Apple ID. It's free, and the only programs involved are Apple's Xcode and a small tool that creates the project file.

Apple lets an app installed this way run for **7 days**, so you renew it once a week. With a paid Apple developer account ($99 a year) it lasts a year.

## What the Mac needs

- **macOS 26.6 or newer** for the current Xcode. Older versions of Xcode run on older Macs, see [Apple's list](https://developer.apple.com/xcode/system-requirements). An iPhone on the newest iOS usually needs the newest Xcode.
- [Xcode](https://apps.apple.com/app/xcode/id497799835) from the App Store. It's a large download. Open it once and let it install the parts for **iOS** and **watchOS**.

## The first time

1. Open Terminal on the Mac and enter these lines one by one:

   ```sh
   git clone https://github.com/Yassan01/ski-tracker.git
   cd ski-tracker
   ./scripts/generate.sh
   open SkiTracker.xcodeproj
   ```

2. In Xcode's settings, open **Accounts** and sign in with your Apple ID.
3. Click the blue **SkiTracker** at the top of the left column, then **Signing & Capabilities**. Choose your name with "(Personal Team)" as the **Team** for all three targets: SkiTracker, SkiTrackerWidgets and SkiTrackerWatch.
4. Connect the iPhone by USB, unlock it and tap **Trust**. Keep the Watch on your wrist, unlocked and close by.
5. Turn on Developer Mode on both, under Settings → Privacy & Security → Developer Mode. They restart and ask once more. If the Watch doesn't show the switch yet, wait until it appears in Xcode's device list.
6. At the top of Xcode, choose **SkiTracker** and your iPhone, then press ▶.
7. If the iPhone says the developer isn't trusted, open Settings → General → VPN & Device Management, tap your Apple ID and trust it. Press ▶ again.
8. Choose **SkiTrackerWatch** and your Watch, then press ▶. The first time can take a while.
9. Press Start on the Watch and allow location and Health.

After that you can unplug the cable. The apps run without the Mac.

## Every week

Connect the iPhone, open the project and press ▶ twice: once for SkiTracker on the iPhone, once for SkiTrackerWatch on the Watch.

Do it the evening before a ski trip, so that you have the full 7 days. If you're too late, the app doesn't open until you renew it, but your days are still there. Don't delete the app, because that deletes them, and always use the same Apple ID.

To get a newer version, enter `git pull` and `./scripts/generate.sh` in the `ski-tracker` folder first.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| The Watch is missing in Xcode, or stays on "preparing" | Unlock the Watch and the iPhone, put the Mac and both devices on the same Wi-Fi, and wait a few minutes. Restarting the Watch often helps. |
| "Failed to register bundle identifier" | Someone else already uses this name with their Apple ID. Replace `io.github.yassan01` in `project.yml` with something of your own and run `./scripts/generate.sh` again. |
| "Your heart rate isn't being recorded" on the Watch | Open the Health app on the iPhone, tap your picture, then Apps, and allow Ski Tracker. |
| "Maximum number of apps" | A free Apple ID allows 3 such apps on an iPhone. Delete one of the others. |
