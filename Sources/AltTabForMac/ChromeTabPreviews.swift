import ChromePreviewTransport
import CoreGraphics
import Foundation
import ImageIO

struct ChromePreviewRequest: Encodable {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
    let titles: [String]
    let selected: Int
    let target: Int

    private struct Reply: Decodable {
        let jpeg: Data?
    }

    func capture() -> CGImage? {
        typealias Transport = ChromePreviewTransport
        var info = stat()
        guard lstat(Transport.directory.path, &info) == 0,
              info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFDIR,
              info.st_mode & 0o077 == 0, var address = Transport.address,
              !Task.isCancelled,
              let request = try? JSONEncoder().encode(self) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        Transport.configure(fd)
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
              Transport.withAddress(&address, { connect(fd, $0, $1) }) == 0,
              fcntl(fd, F_SETFL, 0) == 0,
              Transport.writeFrame(request, to: fd),
              let data = Transport.readFrame(from: fd),
              let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let jpeg = reply.jpeg,
              let source = CGImageSourceCreateWithData(jpeg as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 560
        ] as CFDictionary)
    }
}
