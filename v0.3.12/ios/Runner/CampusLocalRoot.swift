import Foundation

/// The application—not a widget, plugin instance or picker—owns this root.
/// Keep its name stable across launches and exclude this offline experience's
/// private data from device/cloud backups. Reject a pre-existing symlink.
enum CampusLocalRoot {
  static func prepare(in applicationSupport: URL, fileManager: FileManager = .default) throws -> URL {
    let parent = applicationSupport.standardizedFileURL.resolvingSymlinksInPath()
    var root = parent.appendingPathComponent("ForumLocal", isDirectory: true)
    // Resolve before creating or changing metadata, not afterward: an
    // unexpected symlink must never modify its destination.
    guard root.resolvingSymlinksInPath().path == root.standardizedFileURL.path else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    if let attributes = try? fileManager.attributesOfItem(atPath: root.path),
       attributes[.type] as? FileAttributeType != .typeDirectory {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try fileManager.createDirectory(at: root, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    let attributes = try fileManager.attributesOfItem(atPath: root.path)
    guard attributes[.type] as? FileAttributeType == .typeDirectory,
          root.resolvingSymlinksInPath().path == root.standardizedFileURL.path else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try fileManager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
      ofItemAtPath: root.path)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try root.setResourceValues(values)
    guard try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
      throw CocoaError(.fileWriteUnknown)
    }
    return root
  }
}
