// Existing RDFZ offline attachment contract; no network or arbitrary path reader.
import AVFoundation
import CryptoKit
import CoreGraphics
import Darwin
import Foundation

enum CampusMediaFailure: Error {
    case cancelled
    case invalid(String)
    case io
    case tooLarge
}

final class CampusMediaPaths {
    static let photoLimit: Int64 = 40 * 1024 * 1024
    static let fileLimit: Int64 = 128 * 1024 * 1024
    static let privatePattern = #"^[a-f0-9]{32}\.(img|jpg|jpeg|png|gif|webp|bin|mp4|mov|webm|3gp|mkv)$"#
    static let photoPattern = #"^photo[-0-9]+\.(img|jpg|jpeg|png|gif|webp)$"#
    static let videoPattern = #"^video[-0-9]+\.(mp4|mov|webm|3gp|mkv)$"#
    static let filePattern = #"^file[-0-9]+\.bin$"#
    let root: URL
    private let fm = FileManager.default

    init(root: URL) {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
    }

    static func matches(_ value: String, _ pattern: String) -> Bool {
        guard let range = value.range(of: pattern, options: .regularExpression) else { return false }
        return range.lowerBound == value.startIndex && range.upperBound == value.endIndex
    }

    static func validAccount(_ value: String?) -> Bool {
        guard let value = value else { return false }
        return matches(value, #"^[A-Za-z0-9][A-Za-z0-9_.:-]{0,79}$"#)
            && !matches(value, #"^[0-9]+$"#)
    }

    static func validRequest(_ value: String) -> Bool {
        matches(value, #"^[A-Za-z0-9_-]{1,80}$"#)
    }

    static func accountHash(_ account: String) -> String {
        SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func safeName(_ value: String?) -> String {
        let original = value ?? "附件"
        var sanitized = ""
        for scalar in original.unicodeScalars.prefix(100) {
            let n = scalar.value
            if n < 32 || (n >= 127 && n <= 159) || scalar == "/" || scalar == "\\" ||
                (n >= 0x202a && n <= 0x202e) || (n >= 0x2066 && n <= 0x2069) {
                sanitized.unicodeScalars.append("_")
            } else {
                sanitized.unicodeScalars.append(scalar)
            }
        }
        let name = sanitized.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name == "." || name == ".." ? "附件" : name
    }

    static func safeMime(_ value: String?) -> String {
        let mime = (value ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return mime.count <= 100 && matches(mime, #"^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$"#)
            ? mime : "application/octet-stream"
    }

    private func directory(_ name: String, under parent: URL, create: Bool) throws -> URL {
        let dir = parent.appendingPathComponent(name, isDirectory: true).standardizedFileURL
        guard dir.path == dir.resolvingSymlinksInPath().path else { throw CampusMediaFailure.io }
        if create && !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
            ])
        }
        let values = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true,
              dir.path == dir.resolvingSymlinksInPath().path else { throw CampusMediaFailure.io }
        // Apply protection to an existing upgrade directory before using it
        // for a new copy. Read-only playback/path lookups do not write attrs.
        if create { try protect(dir) }
        return dir
    }

    func publicDirectory(create: Bool = true) throws -> URL {
        try directory("forum_media", under: root, create: create)
    }
    func backdropDirectory(create: Bool = true) throws -> URL {
        try directory("forum_backdrops", under: root, create: create)
    }
    func privateDirectory(_ account: String, create: Bool = true) throws -> URL {
        guard Self.validAccount(account) else { throw CampusMediaFailure.io }
        let parent = try directory("direct_attachments", under: root, create: create)
        return try directory(Self.accountHash(account), under: parent, create: create)
    }

    func regular(_ url: URL, required: Bool = true) -> Bool {
        // URL equality ignores some path spellings; compare current canonical
        // operating-system paths instead, and never accept symlinks.
        guard url.isFileURL, url.path == url.resolvingSymlinksInPath().path else { return false }
        var info = stat()
        let read = url.path.withCString { Darwin.lstat($0, &info) }
        if read != 0 { return !required && errno == ENOENT }
        // Reject a hardlink to another account/source as well as symlinks.
        // Only app-created single-link regular files are accepted.
        return (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) && info.st_nlink == 1
    }

    private func owned(_ path: String, directory: URL, pattern: String, required: Bool) -> URL? {
        guard path.hasPrefix("/"), !path.contains("\0"),
              !path.split(separator: "/", omittingEmptySubsequences: false).contains("..") else { return nil }
        let url = URL(fileURLWithPath: path)
        guard Self.matches(url.lastPathComponent, pattern) else { return nil }
        let expected = directory.appendingPathComponent(url.lastPathComponent)
        // No remapping arbitrary or previous sandbox paths on a picker/player
        // call. A separate trusted persistence migration handles old records.
        guard url.standardizedFileURL.path == expected.path,
              regular(expected, required: required) else { return nil }
        return expected
    }

    func publicMedia(_ path: String, required: Bool = true) -> URL? {
        guard let directory = try? publicDirectory(create: false) else { return nil }
        return owned(path, directory: directory,
                     pattern: #"^(photo[-0-9]+\.(img|jpg|jpeg|png|gif|webp)|video[-0-9]+\.(mp4|mov|webm|3gp|mkv)|file[-0-9]+\.bin)$"#,
                     required: required)
    }

    func backdrop(_ path: String) -> URL? {
        guard let directory = try? backdropDirectory(create: false) else { return nil }
        return owned(path, directory: directory, pattern: #"^photo[-0-9]+\.jpg$"#, required: true)
    }

    func privateFile(account: String, id: String, required: Bool = true) -> URL? {
        guard Self.matches(id, Self.privatePattern),
              let directory = try? privateDirectory(account, create: false) else { return nil }
        let url = directory.appendingPathComponent(id)
        return regular(url, required: required) ? url : nil
    }

    func video(_ path: String, account: String?) -> URL? {
        if let account = account {
            guard let directory = try? privateDirectory(account, create: false) else { return nil }
            return owned(path, directory: directory,
                         pattern: #"^[a-f0-9]{32}\.(mp4|mov|webm|3gp|mkv)$"#, required: true)
        }
        guard let directory = try? publicDirectory(create: false) else { return nil }
        return owned(path, directory: directory, pattern: Self.videoPattern, required: true)
    }

    // Called only for app-owned creation paths, never the user's external
    // export destination or source. Protect before writing any private data.
    func protect(_ url: URL) throws {
        try fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                             ofItemAtPath: url.path)
        var owned = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try owned.setResourceValues(values)
    }

    func size(_ url: URL) throws -> Int64 {
        guard let n = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, n >= 0 else {
            throw CampusMediaFailure.io
        }
        return Int64(n)
    }

    // File URLs may contain indirect QuickTime media references. The player
    // and validation both forbid references outside the selected container:
    // never follow another file, URL, alias or remote playlist.
    static func localAsset(_ url: URL) -> AVURLAsset {
        AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue),
            AVURLAssetAllowsCellularAccessKey: false
        ])
    }

    static func displaySize(_ track: AVAssetTrack) throws -> CGSize {
        let natural = track.naturalSize
        let display = CGRect(origin: .zero, size: natural).applying(track.preferredTransform).standardized.size
        guard natural.width.isFinite, natural.height.isFinite, natural.width > 0, natural.height > 0,
              natural.width <= 4096, natural.height <= 4096,
              natural.width * natural.height <= 8_294_400,
              display.width.isFinite, display.height.isFinite,
              display.width > 0, display.height > 0,
              display.width <= 4096, display.height <= 4096,
              display.width * display.height <= 8_294_400 else {
            throw CampusMediaFailure.invalid("视频画面超出预览规格（最长4096、约830万像素），可作为文件保存原件")
        }
        return display
    }
}
