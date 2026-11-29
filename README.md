# Alt Tab for Mac

Alt Tab for Mac is a native macOS menu bar utility for switching between open windows. It runs by the clock and has no Dock icon.

## Install from source

The minimum supported version is macOS 12 Monterey, the last macOS major version compatible with the 2015 MacBook Air. The app targets Intel and Apple silicon, and the packaging script builds for the architecture of the local Swift toolchain. [Apple’s MacBook Air compatibility list](https://support.apple.com/en-us/102869)

1. Install Xcode or the Xcode Command Line Tools with Swift 5.5 or newer.
2. From the repository root, run `bash scripts/package-app.sh`.
3. Move `dist/Alt Tab for Mac.app` to **Applications** and open it.

The packaging script signs both app bundles ad hoc for local use by default. Set `CODE_SIGN_IDENTITY` to use an installed signing identity. A local build is intended for the Mac where it was built.

## Grant access

Open the menu bar icon and choose **Allow Accessibility Access…**. On Monterey, open **System Preferences → Security & Privacy → Privacy → Accessibility**, unlock the panel, and enable **Alt Tab for Mac**. On newer versions, use **System Settings → Privacy & Security → Accessibility**. Add the installed app with the plus button if it is missing, and quit and reopen the app if macOS asks.

Accessibility grants the app permission to intercept the configured global shortcut, read open window titles, and raise the selected window. If the menu still shows **Keyboard Access Help…**, check **Input Monitoring** in the same Privacy settings if macOS requests it, then reopen the app. Replacing an ad-hoc signed build can require granting permission again. The overlay uses app icons and window titles and requires no Screen Recording permission.

## Switch windows

Hold **Option** and tap **Tab**. Keep holding **Option** and tap **Tab** again to cycle. Add **Shift** to cycle backward, release **Option** to activate the selection, or press **Esc** to cancel. The overlay opens on the display under the pointer.

Use **Preferences…** in the menu bar to choose a modifier combination and key or enable **Launch at login**. For combinations with multiple modifiers, releasing any required modifier confirms the selection. macOS and other utilities may reserve some combinations. On macOS 13 or later, approve the login item in System Settings if prompted. Disable **Launch at login** before removing the app.

The switcher uses AppKit, a Core Graphics session event tap, and the macOS Accessibility API. It lists windows reported by regular apps, groups them by app, and orders apps by recent activation while it is running. It attempts to restore minimized windows and unhide apps when selected. Window visibility and focus across Spaces, full-screen apps, and apps with custom Accessibility behavior depend on macOS and the target app. Secure input can temporarily prevent the shortcut from reaching the app.

The bundled login helper opens the main app once at sign-in. It is managed through Service Management, with the legacy login-item API on Monterey and `SMAppService` on newer macOS releases. [Apple’s Service Management documentation](https://developer.apple.com/documentation/servicemanagement/)
