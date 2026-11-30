import Darwin
import Foundation

public enum ChromePreviewTransport {
    public static let limit = 1024 * 1024
    public static let directory: URL = {
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        var path = [CChar](repeating: 0, count: max(count, 1))
        confstr(_CS_DARWIN_USER_TEMP_DIR, &path, path.count)
        let temporary = count > 0 ? URL(fileURLWithPath: String(cString: path), isDirectory: true)
            : FileManager.default.temporaryDirectory
        return temporary.appendingPathComponent("alt-tab-chrome-preview", isDirectory: true)
    }()

    public static var address: sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(directory.appendingPathComponent("host.sock").path.utf8) + [0]
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    public static func withAddress<T>(_ address: inout sockaddr_un, _ operation: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                operation($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    public static func configure(_ fd: Int32) {
        var enabled: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled)))
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        let size = socklen_t(MemoryLayout.size(ofValue: timeout))
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, size)
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, size)
    }

    public static func readFrame(from fd: Int32) -> Data? {
        guard let header = readBytes(4, from: fd) else { return nil }
        let count = header.withUnsafeBytes { bytes in
            var length: UInt32 = 0
            withUnsafeMutableBytes(of: &length) { $0.copyBytes(from: bytes) }
            return Int(UInt32(littleEndian: length))
        }
        guard count > 0, count <= limit else { return nil }
        return readBytes(count, from: fd)
    }

    public static func writeFrame(_ data: Data, to fd: Int32) -> Bool {
        guard !data.isEmpty, data.count <= limit else { return false }
        var length = UInt32(data.count).littleEndian
        return withUnsafeBytes(of: &length) { writeBytes($0, to: fd) }
            && data.withUnsafeBytes { writeBytes($0, to: fd) }
    }

    private static func readBytes(_ count: Int, from fd: Int32) -> Data? {
        var data = Data(count: count)
        let complete = data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            var offset = 0
            while offset < count {
                let received = Darwin.read(fd, bytes.baseAddress! + offset, count - offset)
                if received == -1, errno == EINTR { continue }
                guard received > 0 else { return false }
                offset += received
            }
            return true
        }
        return complete ? data : nil
    }

    private static func writeBytes(_ bytes: UnsafeRawBufferPointer, to fd: Int32) -> Bool {
        var offset = 0
        while offset < bytes.count {
            let sent = Darwin.write(fd, bytes.baseAddress! + offset, bytes.count - offset)
            if sent == -1, errno == EINTR { continue }
            guard sent > 0 else { return false }
            offset += sent
        }
        return true
    }
}
