# Alt Tab for Mac

Alt Tab for Mac is a native macOS menu bar utility for switching between open windows and, optionally, browser tabs. It runs by the clock and has no Dock icon.

## Install from source

The minimum supported version is macOS 12 Monterey, the last macOS major version compatible with the 2015 MacBook Air. The app targets Intel and Apple silicon, and the packaging script builds for the architecture of the local Swift toolchain. [Apple’s MacBook Air compatibility list](https://support.apple.com/en-us/102869)

1. Install Xcode or the Xcode Command Line Tools with Swift 5.5 or newer.
2. From the repository root, run `bash scripts/package-app.sh`.
3. Move `dist/Alt Tab for Mac.app` to **Applications** and open it.

The packaging script signs both app bundles ad hoc for local use by default. Set `CODE_SIGN_IDENTITY` to use an installed signing identity. A local build is intended for the Mac where it was built.

## Grant access

Open the menu bar icon and choose **Allow Accessibility Access…**. On Monterey, open **System Preferences → Security & Privacy → Privacy → Accessibility**, unlock the panel, and enable **Alt Tab for Mac**. On newer versions, use **System Settings → Privacy & Security → Accessibility**. Add the installed app with the plus button if it is missing, and quit and reopen the app if macOS asks.

Accessibility grants the app permission to intercept the configured global shortcut, read open window titles, and raise the selected window. If the menu still shows **Keyboard Access Help…**, check **Input Monitoring** in the same Privacy settings if macOS requests it, then reopen the app. Replacing an ad-hoc signed build can require granting permission again.

For thumbnails, choose **Enable Window Previews…** from the menu bar and allow Alt Tab for Mac under **Screen Recording** in System Preferences on Monterey, or **Screen Recording** / **Screen & System Audio Recording** under **Privacy & Security** in System Settings on newer versions. Quit and reopen the app if macOS asks. Window switching works with titles and app icons while permission is disabled. The app captures still images of individual windows. Window card previews last until the switcher closes, and Chrome tab previews are cached in memory across openings.

## Switch windows

Hold **Option** and tap **Tab**. Keep holding **Option** and tap **Tab** again to cycle. Add **Shift** to cycle backward, release **Option** to activate the selection, or press **Esc** to cancel. The overlay opens on the display under the pointer.

Each eligible window gets its own card with an app icon, title, and content thumbnail when available. A bright outline marks the selected card. If there are more cards than fit, cycling advances to the next page. Minimized, hidden, protected, or otherwise uncapturable windows use an app-icon placeholder. Selecting a minimized window attempts to restore it.

In **Preferences… → Switcher items**, choose **Windows only** (the default), **Windows plus tabs from Google Chrome**, or **Windows plus tabs from all supported browsers**. The last option looks for tabs in Google Chrome, Safari, Microsoft Edge, Brave, and Firefox. Tabs appear after windows as the switcher discovers them, with the tab title and browser name. Selecting a tab raises its browser window and selects that tab.

Chrome tab cards reuse their last thumbnail in memory. Alt Tab captures the selected Chrome tab through macOS window capture. Background tab cards use a cached thumbnail or the Chrome icon while no image is available. Preview capture never selects a tab or raises Chrome. Selecting a card still opens its tab.

### Optional Chrome background previews

The companion extension asks Chrome to take a still screenshot of a matching tab via the [Chrome DevTools Protocol](https://chromedevtools.github.io/devtools-protocol/tot/Page/#method-captureScreenshot). It can refresh tabs on the current switcher page while another app stays in front. macOS window capture sees Chrome’s window and can only show the tab already selected in that window.

1. Package the app with `bash scripts/package-app.sh` and place the resulting app bundle at a stable path.
2. In Google Chrome 120 or later, open `chrome://extensions`, enable **Developer mode**, choose **Load unpacked**, and select the repository’s `chrome-companion` directory. Load it in one regular Chrome profile.
3. Copy the extension ID shown by Chrome. From the repository, run `bash scripts/register-chrome-preview-host.sh "/absolute/path/Alt Tab for Mac.app" <extension-id>` using that ID and the absolute path to the packaged app. Reload the extension using its reload button.
4. In Alt Tab for Mac, enable window previews with macOS Screen Recording permission and choose a **Switcher items** mode that includes Chrome. Browse to the Chrome cards in the switcher.

Chrome warns that the extension can read tab metadata and use the debugger. Chrome may show a debugging banner during capture, and an existing debugger attachment can prevent capture. The extension requests only still screenshots, from matching regular HTTP(S) tabs. The native messaging host sends them through a local socket in your user-private temporary directory. Thumbnails stay in memory and the companion sends no data to an external service.

Chrome may skip restricted, discarded, slow, or otherwise unavailable tabs. Hidden and minimized Chrome windows, mismatched tab lists or window bounds, and ambiguous tab titles can also prevent a match. Those cards show the last available image or the Chrome icon. The switcher never cycles through tabs as a fallback.

To remove the integration, remove the extension in Chrome and delete `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.alt_tab_for_mac.chrome_previews.json`. If you move the packaged app, rerun the registration command with the new path.

### Browser tab switching

For other supported browsers, the selected tab shares its window's thumbnail when Accessibility identifies it and window capture is available. Their background tab cards show the tab title and browser icon.

Tab switching uses the same Accessibility permission as window switching. It requires no Automation prompt, extension, or Screen Recording access. The switcher lists tabs that the supported browser exposes as selectable controls in its native Accessibility tab strip. Browser versions or layouts that hide the tab strip or omit tab controls may expose fewer tabs. Other browsers, including Arc and Opera, currently appear as windows only because this app has no verified tab integration for them.

Use **Preferences…** in the menu bar to choose a modifier combination and key or enable **Launch at login**. For combinations with multiple modifiers, releasing any required modifier confirms the selection. macOS and other utilities may reserve some combinations. On macOS 13 or later, approve the login item in System Settings if prompted. Disable **Launch at login** before removing the app.

The switcher uses AppKit, a Core Graphics session event tap, and the macOS Accessibility API. It lists windows reported by regular apps, groups them by app, and orders apps by recent activation while it is running. Windows that apps omit from Accessibility cannot be selected. Thumbnail capture uses ScreenCaptureKit on macOS 14 and later when built with Xcode 15 or later, and Core Graphics on Monterey and Ventura. Accessibility and the capture API can report different window titles. A unique match by process and frame can still produce a thumbnail, and ambiguous matches use the icon placeholder. Window visibility and focus across Spaces, full-screen apps, and apps with custom Accessibility behavior depend on macOS and the target app. Secure input can temporarily prevent the shortcut from reaching the app.

The bundled login helper opens the main app once at sign-in. It is managed through Service Management, with the legacy login-item API on Monterey and `SMAppService` on newer macOS releases. [Apple’s Service Management documentation](https://developer.apple.com/documentation/servicemanagement/)
