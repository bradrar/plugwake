<p align="center"><img src="docs/icon.png" width="128" alt="Plugwake icon"></p>

<h1 align="center">Plugwake</h1>

**Keep your MacBook awake with the lid closed, but only while it's charging.**

Plugwake is a tiny, free menu bar app for macOS. Plug in the charger and your Mac stays awake with the lid shut, ready for remote access with apps like Parsec. Unplug it and your Mac goes to sleep, even if the lid is already closed.

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Apple Silicon and Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-green)
![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)

---

## Why this exists

macOS puts a MacBook to sleep when you close the lid unless an external display is connected. Keep-awake apps can stop that, but in testing they didn't follow the charger reliably:

- Sessions started by hand keep running after you unplug, so the Mac stays awake in your bag.
- Unplugging with the lid **already closed** leaves the Mac awake. macOS only decides to sleep at the moment the lid closes.
- Plugging back in while the Mac is asleep only half-wakes it, so remote access apps like Parsec can't connect.

Plugwake handles all three.

## Features

- **Charger in:** the Mac stays awake with the lid closed.
- **Lid closed, screen black:** the built-in screen's light switches off when the lid closes and returns to your brightness when it opens. Remote access keeps working.
- **Charger out:** normal sleep comes back, and if the lid is already closed, the Mac sleeps right away.
- **Plug in while asleep:** the Mac wakes fully, so Parsec and other remote access apps can connect without opening the lid.
- Reacts the moment the power source changes, and re-checks every 5 seconds in case another app changes the setting.
- Menu bar icon shows the current state at a glance.
- Opens at login. One switch to turn it off.
- No network access, no analytics, no settings to tune.

## Requirements

- A MacBook (Apple Silicon or Intel)
- macOS 13 Ventura or later
- An administrator account for the one-time permission setup

## Install

1. Download **`Plugwake-vX.Y.Z.dmg`** from the [latest release](https://github.com/bradrar/plugwake/releases/latest).
2. Open the DMG and drag **Plugwake** onto **Applications**.

   ![Installer window: drag Plugwake to Applications](docs/installer.png)

3. Open **Plugwake** from your Applications folder.

### "Plugwake" Not Opened

The first time you open it, macOS shows **"Apple could not verify 'Plugwake' is free of malware"**. This is expected. Apple shows it for any app that isn't notarized through Apple's paid developer program. It doesn't mean anything was found in the app.

To open it:

1. Click **Done** (not Move to Trash).
2. Open **System Settings > Privacy & Security**.
3. Scroll down to **Security**. Next to "Plugwake was blocked to protect your Mac", click **Open Anyway**.
4. Enter your password or use Touch ID, then click **Open Anyway** again.

You only need to do this once. The app's full source is in this repo if you'd like to check it first.

> **Prefer Terminal?** After moving the app to Applications, run
> `xattr -dr com.apple.quarantine "/Applications/Plugwake.app"`
> and then open it normally.

### Upgrading from "Lid on Charger"

Plugwake used to be called Lid on Charger. If you have it installed, quit it from its menu bar icon and drag **Lid on Charger** from Applications to the Trash before installing Plugwake. Your one-time permission carries over.

## First-time setup

On first launch, Plugwake asks for a **one-time permission**:

> **One-time setup**
> To keep your Mac awake with the lid closed, Plugwake needs permission to switch macOS's closed-lid sleep on and off.

Click **Set Up Permission** and enter your password. That's it.

What this does: it adds one rule file, `/etc/sudoers.d/plugwake`, that lets your account run exactly two commands without a password:

```
/usr/bin/pmset disablesleep 1
/usr/bin/pmset disablesleep 0
```

Nothing else is allowed. The rule is checked with `visudo` before it's installed. If you click **Later**, you can run the setup any time from the menu bar icon.

## Using it

Click the plug icon in the menu bar.

| Icon | Status | What it means |
|---|---|---|
| Filled plug | **On: charger connected** | Closing the lid keeps the Mac awake |
| Outline plug | **Waiting: on battery** | Closing the lid puts the Mac to sleep |
| Crossed-out laptop | **Off** | The app is switched off, normal sleep |
| Warning triangle | **Needs permission** | Run **Set Up Permission…** from the menu |

Menu items:

- **Enabled** turns the app on or off. Off means normal macOS sleep.
- **Open at Login** starts the app when you log in. This is on by default.
- **Set Up Permission…** appears only when the permission is missing.
- **Uninstall Plugwake…** removes the app and everything it added. See [Uninstall](#uninstall).
- **Quit Plugwake** quits the app and returns your Mac to normal sleep.

### Using it with Parsec (or other remote access)

1. Plug in the charger and close the lid.
2. Connect from your other device as usual.

If the Mac was asleep, plugging in the charger wakes it. Give it about 15 seconds before you connect.

Tested with Parsec. Other remote access apps (Chrome Remote Desktop, Screen Sharing) should work the same way, but they haven't been tested yet. Reports are welcome in [Issues](https://github.com/bradrar/plugwake/issues).

## How it works

Plugwake uses only what's built into macOS. Screen brightness goes through DisplayServices, a private Apple framework, because macOS has no public call for it:

| When | What the app does |
|---|---|
| Charger connected | Runs `pmset disablesleep 1` so closing the lid doesn't sleep the Mac. Holds "prevent idle sleep" and "keep display on" power assertions. Declares user activity so a sleeping Mac wakes fully. |
| Lid closed on the charger | Saves the built-in screen's brightness and sets it to 0, which turns its backlight off. The display itself stays active so remote access apps still have a picture. Opening the lid restores the brightness. |
| Charger disconnected | Runs `pmset disablesleep 0` and releases the assertions. If the lid is closed, runs `pmset sleepnow`. |
| App switched off or quit | Runs `pmset disablesleep 0` and releases everything, so your Mac goes back to normal sleep. |

It listens for power source and lid changes through IOKit, so it reacts instantly. The app is two Swift files: [`main.swift`](main.swift) and [`BuiltInScreen.swift`](BuiltInScreen.swift).

## Troubleshooting

**The screen stays black after I open the lid.**
Press the brightness up key. This can only happen if Plugwake was force-quit while the lid was closed. Opening Plugwake again also restores it.

**The Mac sleeps when I close the lid on the charger.**
Open the menu. If it says **Needs permission**, run **Set Up Permission…**. If it says **Off**, tick **Enabled**.

**The Mac stays awake after I unplug.**
Another keep-awake app may be holding it awake. Turn off any charger or power triggers in apps such as Amphetamine or Vorssaint, and stop any sessions you started by hand. Only one app should manage closed-lid sleep.

**Parsec can't connect after I plug in with the lid closed.**
Wait about 15 seconds after plugging in. Check that Parsec's host is set to start at login.

**macOS says "Apple could not verify Plugwake is free of malware".**
See ["Plugwake" Not Opened](#plugwake-not-opened).

**My Mac gets warm with the lid closed.**
That's normal for a closed MacBook under load. Keep it on a hard surface with some airflow.

## Uninstall

**Easiest:** click the menu bar icon and choose **Uninstall Plugwake…**. Your Mac goes back to normal sleep, and Plugwake removes its login item, its settings and its permission rule (you'll be asked for your password once), then moves itself to the Trash.

**Or just drag Plugwake to the Trash.** Within a few seconds the running app notices, puts your Mac back to normal sleep, removes its login item and settings, and quits. Only the small permission rule stays behind. It lets your account switch closed-lid sleep on and off and nothing else. To remove it too, run this in Terminal:

```bash
sudo rm -f /etc/sudoers.d/plugwake /etc/sudoers.d/lid-on-charger
```

Closed-lid mode is never saved across a restart, so a restart always brings back normal sleep, even if the app was removed in some other way.

**Manual cleanup** (only needed for versions before 2.1.0):

```bash
sudo rm -f /etc/sudoers.d/plugwake /etc/sudoers.d/lid-on-charger
defaults delete com.bradrar.Plugwake
```

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/bradrar/plugwake.git
cd plugwake
./build.sh
```

`./build.sh` builds a universal app (Apple Silicon and Intel) and installs it to `/Applications`. `./build.sh --release` builds the installer DMG into `dist/` instead (it installs [dmgbuild](https://github.com/dmgbuild/dmgbuild) into a local `.venv` the first time).

## Privacy and security

- No network access, analytics or tracking.
- The only elevated permission is the two-command rule described in [First-time setup](#first-time-setup).
- The source is short and readable. Please review it before installing.

## Contributing

Bug reports and pull requests are welcome. Please open an [issue](https://github.com/bradrar/plugwake/issues) first for anything larger than a small fix.

## License

[MIT](LICENSE) © 2026 Brad Baguyo
