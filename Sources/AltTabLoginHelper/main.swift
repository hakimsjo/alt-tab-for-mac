import AppKit

// The helper lives at Main.app/Contents/Library/LoginItems/Helper.app.
var appURL = Bundle.main.bundleURL
for _ in 0..<3 {
    appURL.deleteLastPathComponent()
}

if let identifier = Bundle(url: appURL)?.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty {
    NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
        if let error = error { NSLog("Alt Tab login launch failed: %@", error.localizedDescription) }
        exit(error == nil ? EXIT_SUCCESS : EXIT_FAILURE)
    }
    dispatchMain()
}
