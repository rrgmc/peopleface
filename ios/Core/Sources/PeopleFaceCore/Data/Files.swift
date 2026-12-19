import Foundation

/// Opens a file from outside the app for `read`, and closes it afterwards. Such a file may need the permission
/// that came with its URL, and may have to be downloaded first from a cloud drive.
/// Throws `notAFile` for anything else, such as a folder: opening a pipe could wait forever.
func readOutsideFile(_ source: URL, notAFile: any Error, _ read: (FileHandle) throws -> Void) throws {
    let isScoped = source.startAccessingSecurityScopedResource()
    defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
    var coordinationError: NSError?
    var result = Result<Void, any Error>.success(())
    NSFileCoordinator().coordinate(readingItemAt: source, error: &coordinationError) { url in
        result = Result {
            let values = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { throw notAFile }
            let input = try FileHandle(forReadingFrom: url)
            defer { try? input.close() }
            try read(input)
        }
    }
    if let coordinationError { throw coordinationError }
    try result.get()
}

/// Writes a file with `write`, and only then puts it at `target`, replacing a file that is there. After an error, what
/// was at `target` is still there as it was, and nothing else is left behind.
func writeCompleteFile(at target: URL, _ write: (URL) throws -> Void) throws {
    let files = FileManager.default
    // A folder on the same disk as the target, so the finished file only has to be moved there.
    let folder = try files.url(
        for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
    defer { try? files.removeItem(at: folder) }
    let copy = folder.appending(path: "new")
    try write(copy)
    if files.fileExists(atPath: target.path(percentEncoded: false)) {
        _ = try files.replaceItemAt(target, withItemAt: copy)
    } else {
        try files.moveItem(at: copy, to: target)
    }
}

extension FileHandle {
    /// Calls `body` with the rest of the file, in pieces that fit in memory.
    func forEachChunk(_ body: (Data) throws -> Void) throws {
        while try autoreleasepool(invoking: {
            guard let chunk = try read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
            try body(chunk)
            return true
        }) {}
    }
}
