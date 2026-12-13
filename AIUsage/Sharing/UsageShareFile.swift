import Foundation

/// Where the shared reading lives. Its folder holds nothing else, so other
/// apps can watch the folder without hearing about AI Usage's own files.
protocol UsageShareFileStoring: Sendable {
    var url: URL { get }
    func write(_ text: String) throws
    func remove() throws
}

struct UsageShareFile: UsageShareFileStoring {
    /// `~/Library/Application Support/AI Usage/Shared/usage.json`
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent("AI Usage", isDirectory: true)
            .appendingPathComponent("Shared", isDirectory: true)
            .appendingPathComponent("usage.json", isDirectory: false)
    }

    let url: URL

    init(url: URL = Self.defaultURL) {
        self.url = url
    }

    /// Replaces the file in one step, readable only by this user. This is the
    /// only file AI Usage writes; the files other tools own are only read.
    func write(_ text: String) throws {
        try Self.replace(url, with: text)
    }

    private static let privateFileMode = mode_t(S_IRUSR | S_IWUSR)

    private static func replace(_ destination: URL, with text: String) throws {
        let expanded = destination.path
        let parent = URL(fileURLWithPath: expanded).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        let temporary = parent.appendingPathComponent(
            ".\(destination.lastPathComponent).\(UUID().uuidString).tmp"
        )
        let descriptor = temporary.path.withCString {
            Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, privateFileMode)
        }
        guard descriptor >= 0 else { throw Self.currentPOSIXError() }

        var descriptorIsOpen = true
        var temporaryExists = true
        defer {
            if descriptorIsOpen { _ = Darwin.close(descriptor) }
            if temporaryExists {
                temporary.path.withCString { _ = Darwin.unlink($0) }
            }
        }

        guard Darwin.fchmod(descriptor, privateFileMode) == 0 else {
            throw Self.currentPOSIXError()
        }
        try Self.writeAll(Data(text.utf8), to: descriptor)
        guard Darwin.fsync(descriptor) == 0 else { throw Self.currentPOSIXError() }
        let closeResult = Darwin.close(descriptor)
        descriptorIsOpen = false
        guard closeResult == 0 else { throw Self.currentPOSIXError() }

        let renameResult = temporary.path.withCString { source in
            expanded.withCString { target in
                Darwin.rename(source, target)
            }
        }
        guard renameResult == 0 else { throw Self.currentPOSIXError() }
        temporaryExists = false
    }

    private static func writeAll(_ data: Data, to descriptor: Int32) throws {
        try data.withUnsafeBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let result = Darwin.write(
                    descriptor,
                    baseAddress.advanced(by: offset),
                    buffer.count - offset
                )
                if result < 0 {
                    if errno == EINTR { continue }
                    throw currentPOSIXError()
                }
                guard result > 0 else { throw POSIXError(.EIO) }
                offset += result
            }
        }
    }

    private static func currentPOSIXError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    func remove() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
