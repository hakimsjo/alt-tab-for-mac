import AppKit
import CoreGraphics
#if compiler(>=5.9)
import ScreenCaptureKit
#endif

struct PreviewTarget {
    let pid: pid_t
    let title: String?
    let frame: CGRect
}

private struct CaptureWindow {
    let id: CGWindowID
    let target: PreviewTarget
}

enum WindowPreviews {
    static func load(
        targets: [Int: PreviewTarget], indices: [Int], receive: @MainActor (Int, CGImage) -> Void
    ) async {
        guard !targets.isEmpty, CGPreflightScreenCaptureAccess() else { return }
        #if compiler(>=5.9)
        if #available(macOS 14.0, *) {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: false
            ) else { return }
            let windows = content.windows.filter { $0.windowLayer == 0 }
            let candidates = windows.compactMap { window -> CaptureWindow? in
                guard let app = window.owningApplication else { return nil }
                return CaptureWindow(id: window.windowID, target: PreviewTarget(
                    pid: app.processID, title: window.title, frame: window.frame
                ))
            }
            let matches = match(targets, candidates)
            let byID = Dictionary(uniqueKeysWithValues: windows.map { ($0.windowID, $0) })
            for index in indices {
                guard !Task.isCancelled else { return }
                guard let id = matches[index], let window = byID[id] else { continue }
                let configuration = SCStreamConfiguration()
                let scale = min(560 / window.frame.width, 360 / window.frame.height, 1)
                configuration.width = max(1, Int(window.frame.width * scale))
                configuration.height = max(1, Int(window.frame.height * scale))
                configuration.ignoreShadowsSingleWindow = true
                configuration.showsCursor = false
                let filter = SCContentFilter(desktopIndependentWindow: window)
                if let image = try? await SCScreenshotManager.captureImage(
                    contentFilter: filter, configuration: configuration
                ) {
                    guard !Task.isCancelled else { return }
                    await receive(index, image)
                }
            }
            return
        }
        #endif
        await loadLegacy(targets: targets, indices: indices, receive: receive)
    }

    private static func match(_ targets: [Int: PreviewTarget], _ windows: [CaptureWindow]) -> [Int: CGWindowID] {
        let byPID = Dictionary(grouping: windows, by: { $0.target.pid })
        var proposals: [Int: CGWindowID] = [:]
        for (index, target) in targets {
            let candidates = (byPID[target.pid] ?? []).filter { window in
                let frame = window.target.frame
                return abs(frame.minX - target.frame.minX) <= 2 &&
                    abs(frame.minY - target.frame.minY) <= 2 &&
                    abs(frame.width - target.frame.width) <= 2 &&
                    abs(frame.height - target.frame.height) <= 2
            }
            let titled = candidates.filter { target.title != nil && $0.target.title == target.title }
            if titled.count == 1 {
                proposals[index] = titled[0].id
            } else if candidates.count == 1 {
                // A browser can report different titles to Accessibility and the capture API.
                proposals[index] = candidates[0].id
            }
        }
        let claims = Dictionary(grouping: proposals.values, by: { $0 })
        return proposals.filter { claims[$0.value]?.count == 1 }
    }

    private static func loadLegacy(
        targets: [Int: PreviewTarget], indices: [Int], receive: @MainActor (Int, CGImage) -> Void
    ) async {
        if #available(macOS 15.0, *) { return }
        let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let candidates = info.compactMap { entry -> CaptureWindow? in
            guard entry[kCGWindowLayer as String] as? Int == 0,
                  let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return CaptureWindow(id: id, target: PreviewTarget(
                pid: pid, title: entry[kCGWindowName as String] as? String, frame: frame
            ))
        }
        let matches = match(targets, candidates)
        for index in indices {
            guard !Task.isCancelled else { return }
            guard let id = matches[index], let image = CGWindowListCreateImage(
                .null, .optionIncludingWindow, id, [.boundsIgnoreFraming, .nominalResolution]
            ) else { continue }
            let scale = min(560 / CGFloat(image.width), 360 / CGFloat(image.height), 1)
            let width = max(1, Int(CGFloat(image.width) * scale))
            let height = max(1, Int(CGFloat(image.height) * scale))
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            if let thumbnail = context.makeImage() { await receive(index, thumbnail) }
        }
    }
}
