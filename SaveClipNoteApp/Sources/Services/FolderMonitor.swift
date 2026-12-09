import Foundation
import OSLog

/// Watches one folder's immediate children. RTFD packages count as a single file.
final class FolderMonitor {
    private let queue = DispatchQueue(label: "com.metatheory.SaveClipNote.folder")
    private let url: URL
    private let source: DispatchSourceFileSystemObject
    private let added: ([URL]) -> Void
    private let logger = Logger(subsystem: "com.metatheory.SaveClipNote", category: "Watch")
    private var known: Set<URL>
    private var scheduledScan: DispatchWorkItem?

    init(url: URL, added: @escaping ([URL]) -> Void) throws {
        self.url = url
        self.added = added
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        do {
            known = try Self.files(in: url)
        } catch {
            close(fd)
            throw error
        }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: queue
        )
        source.setCancelHandler {
            close(fd)
            url.stopAccessingSecurityScopedResource()
        }
        source.setEventHandler { [weak self] in self?.scheduleScan() }
        source.resume()
        queue.async { [weak self] in self?.scan() }
    }

    deinit {
        source.cancel()
    }

    private func scheduleScan() {
        scheduledScan?.cancel()
        let scan = DispatchWorkItem { [weak self] in self?.scan() }
        scheduledScan = scan
        queue.asyncAfter(deadline: .now() + .milliseconds(350), execute: scan)
    }

    private func scan() {
        do {
            let current = try Self.files(in: url)
            let newFiles = current.subtracting(known)
            known = current
            if !newFiles.isEmpty {
                logger.info("Detected \(newFiles.count) new file(s)")
                added(newFiles.sorted { $0.lastPathComponent < $1.lastPathComponent })
            }
        } catch {
            logger.error("Could not read watched folder: \(error.localizedDescription, privacy: .private)")
        }
    }

    private static func files(in directory: URL) throws -> Set<URL> {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isPackageKey, .isSymbolicLinkKey]
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )
        let temporaryExtensions: Set = ["crdownload", "download", "part", "tmp"]
        return Set(entries.filter { url in
            guard !temporaryExtensions.contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: keys)
            else { return false }
            return values.isRegularFile == true || values.isPackage == true || values.isSymbolicLink == true
                || url.pathExtension.lowercased() == "rtfd"
        })
    }
}
