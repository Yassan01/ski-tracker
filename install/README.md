# Installing Ski Tracker with a Mac

You need a Mac with **macOS 26.6 or newer**, a USB cable and an Apple ID. It's free. Everything is done by Apple's own Xcode and a script that you can read: [Install.command](../Install.command).

Apple lets an app that was installed this way run for 7 days. The Mac therefore renews it by itself, as long as it's switched on and the iPhone and Watch are on the same Wi-Fi every few days.

## The first time

1. Install [Xcode](https://apps.apple.com/app/xcode/id497799835) from the App Store. It's a large download. Open it once and choose **iOS** and **watchOS** when it asks.
2. In Xcode's settings, open **Accounts** and sign in with an Apple ID. Any Apple ID works, it doesn't have to be the one on the iPhone. Always use the same one.
3. Open Terminal, paste this line and press Return:

   ```sh
   cd ~ && git clone https://github.com/Yassan01/ski-tracker.git && ./ski-tracker/Install.command
   ```

4. Follow what it says. It helps you connect the iPhone and Watch, turn on Developer Mode, install both apps and turn on the renewal.
5. On the iPhone, open Settings → General → VPN & Device Management, tap the Apple ID and trust it. Open the app on both devices, and allow location, and Health on the Watch.

## After that

The Mac checks once an hour, and renews an app when fewer than 5 days are left. Now and then it needs the iPhone or Watch to be unlocked, so it simply tries again an hour later.

- **See how long it works:** the start screen on the iPhone shows it. The Watch only shows it in the last 2 days.
- **Before a ski trip:** double-click `Install.command` in the `ski-tracker` folder. That gives you the full 7 days and the newest version. Then open both apps once while you have internet.
- **If it ran out:** the app doesn't open, but your days are still there. Double-click `Install.command` to renew it. Don't delete the app, because that deletes your days.
- **If the renewal fails:** the Mac shows a message when fewer than 2 days are left. Double-click `Install.command` to see what's wrong.
- **To turn it off, or for a new iPhone:** run `./ski-tracker/Install.command --off` in Terminal.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| The Watch is never found, or stays on "preparing" | Unlock the Watch and the iPhone, put the Mac and both devices on the same Wi-Fi, and wait a few minutes. Restarting both often helps. |
| Xcode says it doesn't support the iPhone's iOS version | A beta iOS can be newer than Xcode. Get the matching beta from [Apple's downloads](https://developer.apple.com/download/applications/) and put it in the Applications folder. The script uses the newest Xcode it finds there. |
| "The app's name is already taken by another Apple ID" | Use the Apple ID that installed the app first. |
| "Your heart rate isn't being recorded" on the Watch | Open the Health app on the iPhone, tap your picture, then Apps, and allow Ski Tracker. |
| "This Mac can't see the iPhone over Wi-Fi" | Guest networks often block this. Use the normal Wi-Fi, or connect the cable every few days. |
