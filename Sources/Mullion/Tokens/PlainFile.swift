import Foundation

/// Reads a file that is not trusted: a tokens file, a theme file, the settings file.
enum PlainFile {
    enum Refusal: Error {
        /// There is no file of that name.
        case missing(String)
        case unreadable(String)
        /// A pipe, a device or a folder.
        case notPlain
        case tooLarge
    }

    /// The bytes of the file. A file over the limit is refused before it is read whole, and what is no plain
    /// file (a pipe, a device, a folder) is refused before it is read at all: reading one could wait for ever.
    static func bytes(of file: URL, atMost limit: Int) throws(Refusal) -> Data {
        // Opened without waiting: opening a pipe that nobody writes to would wait too.
        let descriptor = open(file.path, O_RDONLY | O_NONBLOCK)
        guard descriptor >= 0 else {
            let code = errno
            let reason = String(cString: strerror(code))
            throw code == ENOENT ? .missing(reason) : .unreadable(reason)
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw .notPlain }
        // Refused by its size, and no byte beyond the limit is read, also of a file that grows meanwhile.
        guard info.st_size <= limit else { throw .tooLarge }
        do {
            return try handle.read(upToCount: limit) ?? Data()
        } catch {
            throw .unreadable(error.localizedDescription)
        }
    }

    /// True for a file that a reader which takes a path, not bytes, may be given: the path leads to a plain
    /// file now. Asked without opening it, so a pipe is not waited on.
    // shortcut: the file could be swapped for a pipe between this and the reader's own open; that takes
    // someone who writes to the user's folders already. Decode from an open descriptor if that ever counts.
    static func isPlain(_ file: URL) -> Bool {
        var info = stat()
        return stat(file.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }
}
