# Alt Tab for Mac

Alt Tab for Mac is a native macOS menu bar utility for switching between open windows and, optionally, browser tabs. It runs by the clock and has no Dock icon.

![Alt Tab for Mac switcher with three demo windows and the calendar selected](docs/switcher-demo.png)

*App-rendered demo using synthetic window titles and thumbnails.*

## Download and install

The universal build supports Intel and Apple silicon Macs running macOS 12 Monterey or later.

1. Download the `Alt-Tab-for-Mac-…-universal.zip` asset from [GitHub Releases](https://github.com/hakimsjo/alt-tab-for-mac/releases). To check the download, save the matching `.sha256` file next to the ZIP and run `shasum -a 256 -c Alt-Tab-for-Mac-*-universal.zip.sha256` from that folder.
2. Double-click the ZIP in Finder, drag **Alt Tab for Mac.app** into **Applications**, and open it there.
3. Use the menu bar icon to [grant Accessibility access and optionally enable window previews](#grant-access).

Version 0.1.0 is ad hoc signed and has no Apple notarization. If macOS blocks the first launch because it cannot verify the developer, confirm that you trust the download and that its checksum matches. Then go to **System Settings → Privacy & Security** (on Monterey, **System Preferences → Security & Privacy → General**), click **Open Anyway**, and confirm. Managed Macs may disable this exception. [Apple’s Gatekeeper instructions](https://support.apple.com/en-us/102445)

## Build from source

1. Install Xcode or the Xcode Command Line Tools with Swift 5.5 or newer.
2. From the repository root, run `bash scripts/package-app.sh`.
3. Move `dist/Alt Tab for Mac.app` to **Applications** and open it.

The default build targets the local Swift toolchain’s architecture. Run `bash scripts/package-app.sh --universal-zip` with an Xcode toolchain that targets both architectures to create a universal ZIP and SHA-256 file in `dist/`. The script signs both app bundles ad hoc by default. Set `CODE_SIGN_IDENTITY` to use an installed signing identity.

The [app icon source](scripts/generate-app-icon.swift) draws the overlapping windows from the menu bar symbol. Run `swift scripts/generate-app-icon.swift` to regenerate the bundled icon and its [PNG preview](packaging/AppIcon-preview.png).

## Grant access

Open the menu bar icon and choose **Allow Accessibility Access…**. On Monterey, open **System Preferences → Security & Privacy → Privacy → Accessibility**, unlock the panel, and enable **Alt Tab for Mac**. On newer versions, use **System Settings → Privacy & Security → Accessibility**. Add the installed app with the plus button if it is missing, and quit and reopen the app if macOS asks.

Accessibility grants the app permission to intercept the configured global shortcut, read open window titles, and raise the selected window. If the menu still shows **Keyboard Access Help…**, check **Input Monitoring** in the same Privacy settings if macOS requests it, then reopen the app. Replacing an ad-hoc signed build can require granting permission again.

For thumbnails, choose **Enable Window Previews…** from the menu bar and allow Alt Tab for Mac under **Screen Recording** in System Preferences on Monterey, or **Screen Recording** / **Screen & System Audio Recording** under **Privacy & Security** in System Settings on newer versions. Quit and reopen the app if macOS asks. Window switching works with titles and app icons while permission is disabled. The app captures still images of individual windows. Window card previews last until the switcher closes, and Chrome tab previews are cached in memory across openings.

## Switch windows

Hold **Option** and tap **Tab**. Keep holding **Option** and tap **Tab** again to cycle. Add **Shift** to cycle backward, release **Option** to activate the selection, or press **Esc** to cancel. The overlay opens on the display under the pointer.

Each eligible window gets its own card with an app icon, title, and content thumbnail when available. A bright outline marks the selected card. If there are more cards than fit, cycling advances to the next page. Minimized, hidden, protected, or otherwise uncapturable windows use an app-icon placeholder. Selecting a minimized window attempts to restore it.

In **Preferences… → Switcher items**, choose **Windows only** (the default), **Windows plus tabs from Google Chrome**, or **Windows plus tabs from all supported browsers**. The last option looks for tabs in Google Chrome, Safari, Microsoft Edge, Brave, and Firefox. Tabs appear after windows as the switcher discovers them, with the tab title and browser name. Selecting a tab raises its browser window and selects that tab.

Chrome tab cards reuse thumbnails across switcher openings. When a visible card has no cached image, Alt Tab uses Accessibility to briefly select that tab if needed, captures its browser window through macOS Screen Recording, and restores the previous Chrome tab and frontmost app and window. You may see the tab change during the first capture. Chrome previews require only macOS Accessibility and Screen Recording permissions. An uncapturable tab shows the Chrome icon and can be retried on a later opening.

Thumbnails stay in memory until Alt Tab quits. The cache matches the Chrome process, Accessibility window and tab identities, and tab title. The switcher removes entries when it discovers closed tabs or windows. A title change, a new Accessibility identity, or an app restart can cause another capture.

### Browser tab switching

For other supported browsers, the selected tab shares its window's thumbnail when Accessibility identifies it and window capture is available. Their background tab cards show the tab title and browser icon.

Tab switching uses the same Accessibility permission as window switching. It requires no Automation prompt, extension, or Screen Recording access. The switcher lists tabs that the supported browser exposes as selectable controls in its native Accessibility tab strip. Browser versions or layouts that hide the tab strip or omit tab controls may expose fewer tabs. Other browsers, including Arc and Opera, currently appear as windows only because this app has no verified tab integration for them.

Use **Preferences…** in the menu bar to choose a modifier combination and key or enable **Launch at login**. For combinations with multiple modifiers, releasing any required modifier confirms the selection. macOS and other utilities may reserve some combinations. On macOS 13 or later, approve the login item in System Settings if prompted. Disable **Launch at login** before removing the app.

The switcher uses AppKit, a Core Graphics session event tap, and the macOS Accessibility API. It lists windows reported by regular apps, groups them by app, and orders apps by recent activation while it is running. Windows that apps omit from Accessibility cannot be selected. Thumbnail capture uses ScreenCaptureKit on macOS 14 and later when built with Xcode 15 or later, and Core Graphics on Monterey and Ventura. Accessibility and the capture API can report different window titles. A unique match by process and frame can still produce a thumbnail, and ambiguous matches use the icon placeholder. Window visibility and focus across Spaces, full-screen apps, and apps with custom Accessibility behavior depend on macOS and the target app. Secure input can temporarily prevent the shortcut from reaching the app.

The bundled login helper opens the main app once at sign-in. It is managed through Service Management, with the legacy login-item API on Monterey and `SMAppService` on newer macOS releases. [Apple’s Service Management documentation](https://developer.apple.com/documentation/servicemanagement/)
