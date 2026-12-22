# Installing Ski Tracker for free

You can put the app on your own iPhone and Apple Watch from a Windows PC, with a free Apple ID. Apple lets such an app run for **7 days**, so you install it again once a week. That takes a few minutes and keeps your ski days.

With a paid Apple developer account ($99 a year) you don't need any of this.

## Before you start

- **Use a separate Apple ID.** In 2026 Apple has stopped some free Apple IDs from signing apps, without explaining why. A second Apple ID, made only for this, keeps your main one out of it. Your iPhone stays signed in to your normal one.
- **Keep using the same Apple ID.** Installed with another one, the app counts as a different app and starts empty.
- You need a USB cable, an iPhone that is paired with exactly one Watch, and the [Apple Devices app](https://apps.microsoft.com/detail/9np83lwlpz9k) or iTunes on the PC.
- A free Apple ID allows 3 such apps on an iPhone.

## The two files

Run **Install files** under [Actions](../../../actions/workflows/install.yml), or open its latest run, and download both artifacts at the bottom of the page:

| File | What it is |
| --- | --- |
| `SkiTracker` | The app for iPhone and Watch, not signed by anyone yet |
| `WatchBridge` | The Windows program that signs and installs it |

[WatchBridge](https://github.com/AdminZachary/WatchBridge) is an independent open source program. The official download installs Ski Tracker too, but doesn't turn on Apple Health, so the watch would record without your heart rate. This build is version 0.1.9 with [one small change](watchbridge-health.patch) that fixes that. It isn't signed, so Windows warns you the first time.

You type your Apple ID and password into WatchBridge. It sends them to Apple and can keep them in Windows' own credential store. It also contacts an *anisette server*, which makes the PC look like a Mac to Apple. That server doesn't get your password.

## The first time

1. Sign in once at [developer.apple.com](https://developer.apple.com/account) with the separate Apple ID and accept the agreement.
2. Connect the iPhone by USB, unlock it and tap **Trust**. Keep the Watch on your wrist, unlocked and close by.
3. Open WatchBridge and select the iPhone.
4. Under **Prepare developer mode**, click **Pair Watch** and confirm on the Watch. Click **Show developer mode switch**, then turn it on in the Watch under Settings → Privacy & Security → Developer Mode. The Watch restarts and asks once more.
5. Sign in with the separate Apple ID on the left.
6. Under **Install the Watch app**, click **Choose IPA**, pick `SkiTracker.ipa` and click **Sign and install**.
7. On the iPhone, open Settings → General → VPN & Device Management, tap the Apple ID and trust it. Then turn on Settings → Privacy & Security → Developer Mode.
8. Open the app on both. Press Start on the Watch and allow location and Health.

## Every week

Connect the iPhone, open WatchBridge, choose the same `SkiTracker.ipa` and click **Sign and install**. WatchBridge can't do this by itself for apps that have a Watch part.

Do it the evening before a ski trip, so that you have the full 7 days. If you're too late, the app doesn't open until you install it again, but your days are still there. Don't delete it, because that deletes them.

## If something goes wrong

| What you see | What to do |
| --- | --- |
| Signing in fails | In Settings, choose **SideStore (.io)** as the anisette server, click **Reset Anisette State** and try again. Wait between attempts, because Apple locks an account after too many. |
| The Watch can't be reached | Unlock both, keep the Watch screen on, and try again. Turn on Wi-Fi on the iPhone. |
| "Your heart rate isn't being recorded" on the Watch | Open the Health app on the iPhone, tap your picture, then Apps, and allow Ski Tracker. If it isn't listed, the app was installed without the change above. |
| "The provisioning profile is banned" | Apple has stopped this Apple ID from signing apps. Nobody else can undo that. |
