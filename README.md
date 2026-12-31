# StudioPair

<p align="center"><img src="docs/demo.webp" alt="StudioPair demo" width="720"></p>

<p align="center"><a href="docs/studiopair-teaser.mp4">Watch the full demo (with sound)</a></p>

**StudioPair is a macOS menu bar app that turns two Apple Studio Displays into one stereo output and keeps their brightness and microphone settings in sync.**

Each Studio Display normally appears to macOS as a separate speaker, and macOS treats each display's brightness and microphone separately. StudioPair combines the two displays into a single output and puts audio, brightness, and microphone controls in one dark menu bar panel.

## System requirements

- A Mac with Apple silicon
- macOS 15 Sequoia or later
- Two Apple Studio Displays for all features. You can also pair two other audio outputs manually without the driver.
- To build: Xcode with Swift 6 and the macOS 15 or later SDK

## Install

There are no prebuilt GitHub releases yet. Build the app from source on your Mac:

```bash
git clone https://github.com/zhhngln/StudioPair.git
cd StudioPair
./Scripts/build-app.sh release
ditto dist/StudioPair.app /Applications/StudioPair.app
open /Applications/StudioPair.app
```

1. Connect both Studio Displays.
2. Click StudioPair's overlapping-screens icon in the menu bar. StudioPair doesn't show a Dock icon.
3. Choose **Stereo**, or **Mirror** to send the same sound to both displays.
4. Use **Test left** and **Test right** to check which display plays each channel. Press **⌘2** to swap the channels if they're reversed.
5. Optional: choose **Install** in the panel or Settings to install the StudioPair audio driver. Approve the macOS administrator prompt. Audio stops briefly while Core Audio restarts.

The build is signed ad hoc and is not notarized. Apps you build yourself normally open without a Gatekeeper warning. If you copy a downloaded build and macOS blocks it, go to **System Settings → Privacy & Security** and choose **Open Anyway**, but only if you trust where the app came from.

### Permissions

| Permission | When it's needed |
| --- | --- |
| Administrator approval | Only to install, update, or uninstall the optional audio driver |
| **Input Monitoring** | Optional. Lets the keyboard's brightness keys control both displays, and the volume keys control driverless audio. Open **System Settings → Privacy & Security → Input Monitoring**. |
| **Accessibility** | Only if the keyboard controls still don't work after enabling Input Monitoring |
| **Screen Recording** | Only for **Follow Window** app routing. StudioPair reads window positions to decide where sound should go; it doesn't capture screen images. Reopen the app if macOS asks. |
| Login Items | Approve StudioPair in **System Settings → General → Login Items** if macOS asks when you enable **Launch at Login** |

StudioPair doesn't record microphone audio or need microphone access to pin an input. The volume and brightness sliders work without Input Monitoring.

## Features

### Stereo and mirror audio

**Stereo** sends the left channel to one display and the right channel to the other. **Mirror** sends the same mono mix to both. Use **Swap** to exchange left and right.

If StudioPair doesn't detect your displays, open Settings and enable **Choose speakers manually**. With no matching speakers, the demo mode plays test tones through your current output.

### Two audio engines

- **Automatic** uses the StudioPair Core Audio driver when it's installed and two Studio Displays are connected. The paired output appears as **StudioPair**, with native system volume and mute. If the driver is missing or unavailable, StudioPair falls back to a macOS aggregate device.
- **Driverless**, under **Settings → Audio engine**, always uses the aggregate device, named **StudioPair Speakers**. It controls the left and right speakers together without installing a driver.

### L/R balance trim

If one display sounds louder, adjust **L/R Balance Trim** in Settings. Each step is 1% and lowers the opposite channel. **Center** restores equal levels.

### Character (driver only)

Studio Displays add bass at lower volumes. **Character** controls how much of that boost remains: **Studio Display** keeps the original tuning, **Warm** removes one third, **Balanced** removes two thirds, and **Neutral** removes all of it.

### Per-app audio routing (driver only)

Under **App routing**, send each app to **Left**, **Right**, **Both**, or **Mute**. **Follow Window** sends the sound to whichever display the app's window is on. Without Screen Recording permission or a matching window, that app plays through both displays. Individual app routes take precedence over Stereo and Mirror.

### Brightness sync

Turn on **Brightness sync** to adjust both displays together. The second display follows changes from the StudioPair slider, Control Center, and ambient-light adjustments. Brightness control uses Apple's private DisplayServices framework, loaded at runtime. If a future macOS version removes it, StudioPair disables the brightness controls.

### Microphone lock

Under **Mic lock**, choose **Left** or **Right** to keep that display's microphone as the default input. StudioPair restores it if macOS switches to another input. Choose **Off** to stop locking the input.

### Disconnects and startup

When displays disconnect, reconnect, or wake, StudioPair retries detection automatically. If one display is disconnected, the remaining speaker can take over. Selecting a different output in macOS pauses pairing; choose **Use pair** to resume. Turning audio off or quitting releases the pair and restores the previous output if StudioPair still controls it.

Enable **Launch at Login** to start StudioPair with your Mac. **Copy Diagnostic Summary** copies an anonymized report for bug reports, without app names, device IDs, serial numbers, or personal paths.

## Keyboard controls

These shortcuts work while the StudioPair menu bar panel is open.

| Shortcut | Action |
| --- | --- |
| **⌘1** | Toggle between Stereo and Mirror |
| **⌘2** | Swap left and right channels |
| **⌘3** | Play a test tone on the left |
| **⌘4** | Play a test tone on the right |
| **⌘,** | Open Settings |
| **Esc** | Leave Settings |
| **Arrow keys** | Adjust the focused slider |
| **⌘Q** | Quit StudioPair |
| Volume, mute, and brightness keys | Control both displays; see [Permissions](#permissions) |

## Build from source

```bash
swift build -c release
swift test -Xswiftc -warnings-as-errors
./Scripts/test-router-driver.sh
./Scripts/build-app.sh release
open dist/StudioPair.app
```

Use `./Scripts/build-app.sh debug` for a debug build. The build script creates an Apple silicon app, generates its icon, and embeds the audio driver. By default it signs both ad hoc. The driver tests don't install the driver or change your audio settings.

You can manage the driver separately from the command line:

```bash
./Scripts/build-router-driver.sh          # build only
./Scripts/install-router-driver.sh install
./Scripts/install-router-driver.sh update
./Scripts/install-router-driver.sh uninstall
```

Core logic is in `Sources/StudioPairCore`, the SwiftUI app is in `Sources/StudioPair`, and the Core Audio driver is in `Vendor/app-router-audio-device`.

## FAQ

**Do I have to install the audio driver?**  
No. The default Automatic mode uses a driverless connection when the driver isn't installed. Brightness sync, microphone lock, balance trim, swapping, and test tones work in either mode. The driver adds native volume and mute, Character, and per-app routing.

**Why does an app still play through only one display?**  
Check that app's audio settings and select the system default output. Also check **App routing** if you use the driver.

**Why don't the brightness or volume keys work?**  
Enable Input Monitoring for StudioPair, and Accessibility if needed. After rebuilding an ad hoc-signed app, macOS may require you to remove and re-add the app in these privacy settings.

**Can I use Nearfield at the same time?**  
StudioPair installs its driver under its own name and doesn't replace Nearfield's. Avoid running both apps together, because both may try to change the default audio output.

**How do I uninstall StudioPair?**  
Open Settings, choose **Uninstall** to remove the audio driver, quit StudioPair, and move the app to the Trash. Turning off audio or quitting doesn't uninstall the driver.

## Based on Nearfield

StudioPair is based in part on [Nearfield](https://github.com/kemuri/nearfield) by Kemuri. It adapted Nearfield's audio driver, driver management, volume handling, Character, and app routing. The underlying HAL driver comes from the public-domain [proxy-audio-device](https://github.com/briankendall/proxy-audio-device) by Brian Kendall.

StudioPair adds:

- A driverless aggregate-device mode, with automatic fallback when the driver isn't available
- Manual pairing of other audio outputs and a demo mode
- Dual-display brightness sync
- Microphone lock
- L/R balance trim in 1% steps that only reduces the louder channel
- Automatic retry when displays are disconnected or reconnected
- A dark SwiftUI menu bar interface and local keyboard shortcuts for switching modes, swapping channels, and playing test tones
- A copyable, anonymized diagnostic summary

Like Nearfield, StudioPair can launch at login. StudioPair is an independent project and isn't affiliated with Nearfield or Apple.

## 繁體中文

StudioPair 適用於 Apple silicon、macOS 15 以上版本，可把兩台 Apple Studio Display 合成一組立體聲，並同步亮度、固定慣用的麥克風。不安裝音訊驅動也能使用；安裝選用驅動後，可調整 Character 並分別設定各 App 的聲音輸出。本專案部分功能基於 [Nearfield](https://github.com/kemuri/nearfield)。目前需依上方步驟自行建置。

## License

StudioPair is available under the [MIT License](LICENSE). Third-party code retains its original licenses and copyright notices; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
