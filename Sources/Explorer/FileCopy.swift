import AppKit

enum FileCopy {
    typealias Failure = (url: URL, error: Error)

    /// File clipboard shared with Finder and other apps.
    static func write(_ urls: [URL], to board: NSPasteboard = .general) {
        board.clearContents()
        board.writeObjects(urls.map { $0 as NSURL })
    }

    static func read(from board: NSPasteboard = .general) -> [URL] {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// Copies into `folder` without overwriting. A taken name becomes "name copy", "name copy 2" and so on.
    /// Continues past failures and returns them, so one unreadable file doesn't block the rest.
    static func copy(_ urls: [URL], into folder: URL) -> (copied: [URL], failures: [Failure]) {
        var copied: [URL] = []
        var failures: [Failure] = []
        for url in urls {
            do {
                // Copying a folder into itself would recurse until the disk fills.
                if contains(url, folder) {
                    throw CocoaError(.fileWriteInvalidFileName, userInfo: [
                        NSLocalizedDescriptionKey: "A folder can’t be copied into itself."])
                }
                let target = destination(for: url, in: folder)
                try FileManager.default.copyItem(at: url, to: target)
                copied.append(target)
            } catch { failures.append((url, error)) }
        }
        return (copied, failures)
    }

    static func destination(for source: URL, in folder: URL) -> URL {
        let name = source.lastPathComponent
        var target = folder.appendingPathComponent(name)
        guard exists(target) else { return target }
        // A dot in a plain folder's name doesn't start an extension.
        let values = try? source.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        let plainFolder = values?.isDirectory == true && values?.isPackage != true
        let suffix = plainFolder ? "" : source.pathExtension
        let stem = suffix.isEmpty ? name : (name as NSString).deletingPathExtension
        var number = 1
        repeat {
            let next = stem + (number == 1 ? " copy" : " copy \(number)")
            target = folder.appendingPathComponent(suffix.isEmpty ? next : "\(next).\(suffix)")
            number += 1
        } while exists(target)
        return target
    }

    /// Unlike `fileExists`, this also sees a broken symbolic link.
    private static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Whether `folder` is `source` or lies inside it. Compares file identities, not spellings,
    /// so letter case and symbolic links can't hide a match. A link as the source copies as a link.
    private static func contains(_ source: URL, _ folder: URL) -> Bool {
        func identity(_ path: String) -> [Int]? {
            guard let info = try? FileManager.default.attributesOfItem(atPath: path),
                  let device = info[.systemNumber] as? Int, let file = info[.systemFileNumber] as? Int else { return nil }
            return [device, file]
        }
        guard let target = identity(source.path) else { return false }
        var path = folder.resolvingSymlinksInPath().path
        while true {
            if identity(path) == target { return true }
            let parent = (path as NSString).deletingLastPathComponent
            if parent == path || parent.isEmpty { return false }
            path = parent
        }
    }
}
