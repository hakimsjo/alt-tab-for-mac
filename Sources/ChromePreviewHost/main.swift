import ChromePreviewTransport
import Darwin
import Foundation

private func relay() {
    typealias Transport = ChromePreviewTransport
    guard var address = Transport.address else { return }
    let directory = Transport.directory.path
    guard mkdir(directory, 0o700) == 0 || errno == EEXIST else { return }
    var info = stat()
    guard lstat(directory, &info) == 0, info.st_uid == getuid(),
          info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0 else { return }
    let lock = open(directory + "/lock", O_CREAT | O_NOFOLLOW | O_RDWR, 0o600)
    guard lock >= 0 else { return }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { return }
    let path = directory + "/host.sock"
    unlink(path)
    let server = socket(AF_UNIX, SOCK_STREAM, 0)
    guard server >= 0 else { return }
    defer { close(server) }
    guard Transport.withAddress(&address, { bind(server, $0, $1) }) == 0 else { return }
    defer { unlink(path) }
    guard listen(server, 4) == 0 else { return }

    var watched = [pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0),
                   pollfd(fd: server, events: Int16(POLLIN), revents: 0)]
    while poll(&watched, 2, -1) > 0 {
        // Chrome only sends replies, so any input while idle ends this connection.
        if watched[0].revents != 0 { return }
        guard watched[1].revents == Int16(POLLIN) else { return }
        let client = accept(server, nil, nil)
        guard client >= 0 else { return }
        let keepRunning = forward(client)
        close(client)
        if !keepRunning { return }
    }
}

private func forward(_ client: Int32) -> Bool {
    typealias Transport = ChromePreviewTransport
    Transport.configure(client)
    guard let request = Transport.readFrame(from: client) else { return true }
    guard Transport.writeFrame(request, to: STDOUT_FILENO) else { return false }
    var reply = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    guard poll(&reply, 1, 2500) > 0, let response = Transport.readFrame(from: STDIN_FILENO) else { return false }
    _ = Transport.writeFrame(response, to: client)
    return true
}

signal(SIGPIPE, SIG_IGN)
relay()
