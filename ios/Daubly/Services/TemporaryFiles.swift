import Foundation

/// Films and PDFs wait in the temporary folder until they have been shared. iOS empties it only now and then.
enum TemporaryFiles {
    static let prefix = "Daubly "

    /// Call at launch only, when no share sheet can still be using a file.
    static func removeOld() {
        let folder: URL = FileManager.default.temporaryDirectory
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(prefix) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
    }
}
