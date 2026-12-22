# FM26 on iPad

Play the full Mac edition of Football Manager 26 locally on iPad. You’ll need a Mac for setup and signing renewals.

## Install with Touchline (recommended)

**[Download Touchline for Mac](https://github.com/graemerycyk/touchline/releases/latest/download/Touchline.zip)** · [Setup guide](https://github.com/graemerycyk/touchline#first-install) · [Licence](https://github.com/graemerycyk/touchline/blob/main/LICENSE)

**Touchline is the preferred way to install FM26 on your iPad.** It builds and installs your Steam copy without Terminal or an Xcode project. You’ll need an Apple silicon Mac running macOS 14 or later and full Xcode. Pair over USB, trust the Mac and enable Developer Mode. You can then use the same Wi-Fi network. USB is faster and more reliable for checking free space.

On a fresh install, review your FM24 and FM26 saves under **Choose**. Touchline finds local Mac files, cached Steam Cloud copies and saves from completed Touchline backups. If a save is missing, use **Save Game As** on the Mac to create a local copy. There’s no live Steam Cloud sync.

Already installed? Close FM26 and use **Saves → Copy saves to iPad…**. Updates back up iPad saves to your Mac. Choose an iCloud Drive folder in **Setup** for an extra copy. To convert a career, choose **Load Game → FM24** on iPad and keep your original.

For a manual install, follow steps 1–4 below.

## Requirements

- Use the unmodified **Steam Mac version 26.3.2.2329565**. Install it, open it once and quit.
- Use an Apple silicon Mac with full Xcode, the iOS SDK, an Apple Account and a USB data cable. Windows and Linux are unsupported.
- Use an iPad running iPadOS 17 or later. Allow **8.8 GB free on the iPad** plus space for saves. For the manual build, allow 12 GB free on the Mac in addition to the game. iPhone is unsupported.

Check signing before travelling. Apple’s [free Personal Team profiles](https://developer.apple.com/help/account/basics/about-your-developer-account/) expire after **seven days**. This signing option is untested.

## Testing and match settings

FM26 launched and converted an FM24 career on an **11-inch iPad Pro (2nd generation, A12Z)**. Scrolling and typing can be unreliable. Full matches, audio, offline restarts, long sessions and other iPads remain unverified. The manual scripts passed tests with synthetic files. This source release still needs an end-to-end iPad test.

**Back up your career and test with a copy.** For older iPads, try Very Low graphics and 2D match view. Save before and after matches. If memory runs low, iPadOS may close the game.

## 1. Set up signing for a manual install

1. Open Xcode, install iOS support and sign in under **Xcode → Settings → Apple Accounts**. In **Locations**, set Command Line Tools to the full Xcode installation.
2. Connect one unlocked iPad by USB, trust the Mac and pair it in Xcode. Turn on [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) under **Settings → Privacy & Security** on iPad. Restart and confirm.
3. In Xcode, choose **File → New → Project → iOS → App**. Use `fm26dev` as the name and a unique bundle identifier ending in `.fm26dev`. Select your team and automatic signing.
4. Select your physical iPad and choose **Product → Build**. In Products, reveal `fm26dev.app` in Finder. Use the **Debug-iphoneos** build. Avoid **Run** because the empty signing app could replace an existing game.

Keep the Xcode project for renewal.

## 2. Build FM26

Clone this repo or extract the source ZIP. Open Terminal in the folder containing `build.sh`. Replace the example paths and stop if a command fails. For a custom Steam library, set `FM26_HOME` to the folder containing `fm.app`.

```sh
bash test.sh --metal
FM26_SPLIT_ASSETS=1 bash build.sh "/path/to/Debug-iphoneos/fm26dev.app"
```

Find the output path after **Verified private device build at**. Move the whole output folder to private storage outside the repo. Keep `FM26.app`, `FM26Assets` and `asset-sizes.json` together.

## 3. Install over USB

Keep FM26 closed on the iPad. If it’s already installed, [back up your saves](#back-up-and-renew) first. Set `APP` below to the full path of your new build. Run both commands in the same Terminal session.

```sh
APP="/path/to/FM26.app"
/usr/bin/python3 -I -B device.py "$APP" --install
/usr/bin/python3 -I -B transfer.py "$APP" --assets
```

Keep the iPad unlocked. **Wait for asset verification before opening FM26.** Running the last command again checks file names, sizes and the asset version. It won’t overwrite existing files or resume an incomplete copy.

## 4. Play and import a career

Open FM26 from the iPad Home Screen in landscape. Tap to click, scroll with two fingers and use the keyboard button for text entry. Before travelling, check signing, then test opening, saving and reloading in Airplane Mode. Steam Cloud sync is unsupported.

For a Steam Cloud career, first use **Save Game As** on your Mac to create a local `.fm` file. Reach the main menu on iPad once, then close FM26 in the app switcher. Set `APP` again if you opened a new Terminal. Choose one command for the original save format.

```sh
# FM24 career
/usr/bin/python3 -I -B transfer.py "$APP" --fm24 "/path/to/old-career.fm"

# FM26 career
/usr/bin/python3 -I -B transfer.py "$APP" --fm26 "/path/to/current-career.fm"
```

Each import creates a new copy and reads it back for verification. In **Load Game**, open the matching FM24 or FM26 list and select the imported copy. For FM24, follow the conversion prompts, save under a new name and check it reloads from the FM26 list.

## Back up and renew

Save and close the game. Connect your iPad and use the signed build path from step 3.

```sh
/usr/bin/python3 -I -B transfer.py "$APP" --backup
```

Check the dated `FM26-backup-…` folder in Documents. If it contains `INCOMPLETE`, keep the iPad originals and retry. Restore individual files using the import commands above.

**Deleting the app can erase local saves.** Back up before renewal. Rebuild with the same Xcode project, team and bundle identifier, then repeat the install and verification steps. If signing has expired, create a newly signed build first and point `APP` at it for the backup.

## Licence and credits

Free for [non-commercial use](LICENSE). Commercial use of covered contributions requires a written licence from [@graemerycyk](https://github.com/graemerycyk) and agreed credit.

Based on [Ross Fisher’s macos-on-ios-public](https://github.com/zorrobyte/macos-on-ios-public/tree/c2562a333d4de4c08da4ceb4a4f1485bddb84e04) under the [MIT licence](LICENSES/MIT.txt). Earlier grants remain in effect.

Independent project, unaffiliated with Sports Interactive, SEGA, Apple or Valve. Keep game files, signed apps, profiles, saves, device identifiers and logs private.
