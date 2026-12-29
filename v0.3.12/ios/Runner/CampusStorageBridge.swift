import Foundation
import CoreFoundation
import CryptoKit
import Darwin
import Flutter

/// Existing offline-storage channels on Apple's native runner. The local
/// router is owned by AppDelegate; this bridge alone owns the private-message
/// and optional device-usage channels. Never represent these as server data.
final class CampusStorageBridge {
    private static let io = DispatchQueue(label: "campus.local.storage", qos: .utility)
    private let repository: CampusStorageRepository
    private let directChannel: FlutterMethodChannel
    private let usageChannel: FlutterMethodChannel

    init(messenger: FlutterBinaryMessenger, root: URL) {
        repository = CampusStorageRepository(root: root)
        directChannel = FlutterMethodChannel(name: "campus.direct_messages", binaryMessenger: messenger)
        usageChannel = FlutterMethodChannel(name: "campus.usage.health", binaryMessenger: messenger)
        directChannel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(FlutterError(code: "private-storage", message: "本机私聊记录服务不可用", details: nil))
                return
            }
            self.handleDirect(call, result: result)
        }
        usageChannel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(FlutterError(code: "usage_read_failed", message: "本机使用记录服务不可用", details: nil))
                return
            }
            self.handleUsage(call, result: result)
        }
    }

    /// Returns false only for methods belonging to the other native bridges.
    @discardableResult
    func handleLocal(_ call: FlutterMethodCall, result: @escaping FlutterResult) -> Bool {
        switch call.method {
        case "packageName":
            if let id = Bundle.main.bundleIdentifier, !id.isEmpty { result(id) }
            else { result(FlutterError(code: "package", message: "应用标识不可用", details: nil)) }
        case "read":
            perform(result, code: "read", failure: "本机数据读取失败") { [repository] in
                try repository.readForum()
            }
        case "save":
            guard let raw = call.arguments as? String else {
                result(FlutterError(code: "save", message: "本机数据格式错误", details: nil))
                return true
            }
            perform(result, code: "save", failure: "本机数据保存失败") { [repository] in
                try repository.writeForum(raw)
                return nil
            }
        case "readAppearance":
            perform(result, code: "appearance", failure: "外观设置读取失败") { [repository] in
                try repository.readAppearance()
            }
        case "writeAppearance":
            guard let raw = call.arguments as? [String: Any] else {
                result(FlutterError(code: "appearance", message: "外观设置格式错误", details: nil))
                return true
            }
            perform(result, code: "appearance", failure: "外观设置保存失败") { [repository] in
                try repository.writeAppearance(raw)
                return nil
            }
        default:
            return false
        }
        return true
    }

    private func handleDirect(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "read" || call.method == "write" else {
            result(FlutterMethodNotImplemented)
            return
        }
        guard let args = call.arguments as? [String: Any] else {
            result(FlutterError(code: "private-storage", message: "本机私聊记录格式错误", details: nil))
            return
        }
        let writing = call.method == "write"
        guard let account = args["account"] as? String,
              CampusStorageRepository.isOpaqueAccount(account),
              !writing || args["json"] is String else {
            result(FlutterError(code: "private-storage", message: "本机私聊账户或记录无效", details: nil))
            return
        }
        if writing, let raw = args["json"] as? String {
            perform(result, code: "private-storage", failure: "本机私聊记录保存失败") { [repository] in
                try repository.writePrivate(account: account, raw: raw)
                return nil
            }
        } else {
            perform(result, code: "private-storage", failure: "本机私聊记录读取失败") { [repository] in
                try repository.readPrivate(account: account)
            }
        }
    }

    private func handleUsage(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "read":
            perform(result, code: "usage_read_failed", failure: "本机使用记录读取失败") { [repository] in
                try repository.readUsage()
            }
        case "write":
            guard let raw = call.arguments as? String,
                  (try? CampusStorageRepository.usageErase(raw)) != nil else {
                result(FlutterError(code: "usage_bad_record", message: "本机使用记录格式错误", details: nil))
                return
            }
            perform(result, code: "usage_save_failed", failure: "本机使用记录保存失败") { [repository] in
                try repository.writeUsage(raw)
                return nil
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func perform(_ result: @escaping FlutterResult, code: String, failure: String,
                         work: @escaping () throws -> Any?) {
        Self.io.async {
            do {
                let value = try work()
                DispatchQueue.main.async { result(value) }
            } catch CampusStorageRepository.StorageFailure.commitUncertain {
                // A rollback could not be verified. Do not imply that the
                // old bytes are definitely still on disk or that retry is safe.
                DispatchQueue.main.async {
                    result(FlutterError(code: code + "-uncertain",
                                        message: "本机保存结果无法确认，请重新读取", details: nil))
                }
            } catch {
                // Deliberately omit content, account identifiers, and file paths.
                DispatchQueue.main.async { result(FlutterError(code: code, message: failure, details: nil)) }
            }
        }
    }
}

/// File and record rules independent of Flutter handlers; called on one
/// serial native storage queue (like the Android runner). No external backup,
/// log, synchronisation, keychain identity, or network transport.
final class CampusStorageRepository {
    enum StorageFailure: Error { case malformed, unavailable, verification, commitUncertain }
    private enum Node { case missing, directory, regular(Int64), unsafe }
    private enum MediaKind: Equatable {
        case photo, video, document, backdrop
        var folder: String {
            switch self { case .backdrop: return "forum_backdrops"; default: return "forum_media" }
        }
        var namePattern: String {
            switch self {
            case .photo: return #"photo[-0-9]+\.(img|jpg|jpeg|png|gif|webp)"#
            case .video: return #"video[-0-9]+\.(mp4|mov|webm|3gp|mkv)"#
            case .document: return #"file[-0-9]+\.bin"#
            case .backdrop: return #"photo[-0-9]+\.jpg"#
            }
        }
    }
    static let privateMaxBytes = 256 * 1024
    private static let usageMaxBytes = 2048
    private let fm: FileManager
    private let root: URL
    private var securedDirectories = Set<String>()
    // Optional fault injector used by RunnerTests only. The real bridge
    // never supplies it; production commits use the same verification path.
    private let postRenameFault: (() throws -> Void)?

    init(root: URL, fileManager: FileManager = .default,
         postRenameFault: (() throws -> Void)? = nil) {
        self.root = root.standardizedFileURL
        self.fm = fileManager
        self.postRenameFault = postRenameFault
    }

    // MARK: File IO
    // lstat distinguishes true absence from denied/corrupt/symlinked data.
    // fileExists(atPath:) alone can turn a permissions error into false.
    private func inspect(_ url: URL) throws -> Node {
        var info = stat()
        let rc = url.path.withCString { Darwin.lstat($0, &info) }
        if rc != 0 {
            if errno == ENOENT { return .missing }
            throw StorageFailure.unavailable
        }
        let mode = info.st_mode & mode_t(S_IFMT)
        if mode == mode_t(S_IFDIR) { return .directory }
        if mode == mode_t(S_IFREG) && info.st_nlink == 1 { return .regular(Int64(info.st_size)) }
        return .unsafe
    }

    private func excludeFromBackup(_ url: URL) throws {
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try mutable.setResourceValues(values)
        guard try mutable.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
            throw StorageFailure.verification
        }
    }

    private func secureDirectory(_ url: URL, parent: URL? = nil) throws -> URL {
        let existed: Bool
        switch try inspect(url) {
        case .missing:
            existed = false
            try fm.createDirectory(at: url, withIntermediateDirectories: parent == nil,
                                   attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        case .directory: existed = true
        default: throw StorageFailure.unavailable
        }
        guard case .directory = try inspect(url) else { throw StorageFailure.unavailable }
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL
        if let parent = parent,
           canonical.deletingLastPathComponent().path != parent.path {
            throw StorageFailure.unavailable
        }
        if !existed || !securedDirectories.contains(canonical.path) {
            try fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                 ofItemAtPath: canonical.path)
            try excludeFromBackup(canonical)
            securedDirectories.insert(canonical.path)
        }
        return canonical
    }

    private func baseDirectory() throws -> URL { try secureDirectory(root) }

    private func childDirectory(_ name: String) throws -> URL {
        let base = try baseDirectory()
        return try secureDirectory(base.appendingPathComponent(name, isDirectory: true), parent: base)
    }

    private func readBytes(_ file: URL, maxBytes: Int? = nil) throws -> Data? {
        switch try inspect(file) {
        case .missing: return nil
        case .regular(let size):
            guard size >= 0 else { throw StorageFailure.unavailable }
            if let limit = maxBytes, size > Int64(limit) { throw StorageFailure.malformed }
        default: throw StorageFailure.unavailable
        }
        guard file.resolvingSymlinksInPath().standardizedFileURL.path == file.path else {
            throw StorageFailure.unavailable
        }
        // Open without following a last-component symlink; verify the
        // descriptor itself, not just the earlier pathname check.
        let fd = file.path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC) }
        guard fd >= 0 else { throw StorageFailure.unavailable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var opened = stat()
        guard Darwin.fstat(fd, &opened) == 0,
              (opened.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              opened.st_nlink == 1, opened.st_size >= 0 else { throw StorageFailure.unavailable }
        if let limit = maxBytes {
            guard Int64(opened.st_size) <= Int64(limit) else { throw StorageFailure.malformed }
            var bytes = Data()
            while true {
                let room = min(8192, limit + 1 - bytes.count)
                guard room > 0 else { throw StorageFailure.malformed }
                guard let chunk = try handle.read(upToCount: room), !chunk.isEmpty else { break }
                bytes.append(chunk)
                guard bytes.count <= limit else { throw StorageFailure.malformed }
            }
            return bytes
        }
        return try handle.readToEnd() ?? Data()
    }

    private func readString(_ file: URL, maxBytes: Int? = nil) throws -> String? {
        guard let bytes = try readBytes(file, maxBytes: maxBytes) else { return nil }
        guard let raw = String(data: bytes, encoding: .utf8) else { throw StorageFailure.malformed }
        return raw
    }

    private func isRecord(_ file: URL, identity: stat) -> Bool {
        var current = stat()
        return file.path.withCString { Darwin.lstat($0, &current) } == 0 &&
            (current.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) &&
            current.st_nlink == 1 && current.st_dev == identity.st_dev &&
            current.st_ino == identity.st_ino
    }

    /// A prepared record still has its unique pathname and fully confirmed
    /// bytes. Protect/exclude before writing any private data. On failure only
    /// remove the exact inode created by this transaction.
    private func prepareRecord(_ bytes: Data, directory: URL) throws -> (URL, stat, FileHandle) {
        let temporary = directory.appendingPathComponent(".write-" + UUID().uuidString)
        let fd = temporary.path.withCString {
            Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
                        mode_t(S_IRUSR | S_IWUSR))
        }
        guard fd >= 0 else { throw StorageFailure.unavailable }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var opened = stat()
        guard Darwin.fstat(fd, &opened) == 0,
              (opened.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              opened.st_nlink == 1 else {
            try? handle.close()
            throw StorageFailure.unavailable
        }
        do {
            try fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                 ofItemAtPath: temporary.path)
            try excludeFromBackup(temporary)
            try handle.write(contentsOf: bytes)
            try handle.synchronize()
            guard isRecord(temporary, identity: opened),
                  try readBytes(temporary) == bytes else { throw StorageFailure.verification }
            // Keep the descriptor alive through the commit and potential
            // rollback: the staged inode cannot be reused at the target.
            return (temporary, opened, handle)
        } catch {
            try? handle.close()
            if isRecord(temporary, identity: opened) { try? fm.removeItem(at: temporary) }
            throw error
        }
    }

    private func replace(_ prepared: (URL, stat, FileHandle), to file: URL) throws {
        guard isRecord(prepared.0, identity: prepared.1) else { throw StorageFailure.unavailable }
        let status = prepared.0.path.withCString { source in
            file.path.withCString { destination in Darwin.rename(source, destination) }
        }
        guard status == 0 else { throw StorageFailure.unavailable }
    }

    private func verifyReplacement(_ prepared: (URL, stat, FileHandle), at file: URL,
                                   bytes: Data) throws {
        guard isRecord(file, identity: prepared.1) else { throw StorageFailure.verification }
        // Apple file operations may affect backup exclusion at the name.
        // This confirmation is part of the transaction, not delayed cleanup.
        try excludeFromBackup(file)
        guard try readBytes(file) == bytes else { throw StorageFailure.verification }
    }

    private func atomicWrite(_ bytes: Data, to file: URL) throws {
        let directory = file.deletingLastPathComponent()
        guard directory.resolvingSymlinksInPath().standardizedFileURL.path == directory.path else {
            throw StorageFailure.unavailable
        }
        // Retain the previous regular inode, not a second full in-memory
        // snapshot. The old descriptor survives atomic rename on Darwin. Its
        // content is read only if post-rename verification actually fails.
        var previous: (FileHandle, stat)?
        switch try inspect(file) {
        case .missing: break
        case .regular:
            guard file.resolvingSymlinksInPath().standardizedFileURL.path == file.path else {
                throw StorageFailure.unavailable
            }
            let fd = file.path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC) }
            guard fd >= 0 else { throw StorageFailure.unavailable }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var opened = stat()
            guard Darwin.fstat(fd, &opened) == 0, isRecord(file, identity: opened) else {
                try? handle.close()
                throw StorageFailure.unavailable
            }
            previous = (handle, opened)
        default: throw StorageFailure.unavailable
        }
        defer { try? previous?.0.close() }
        let prepared = try prepareRecord(bytes, directory: directory)
        defer {
            try? prepared.2.close()
            if isRecord(prepared.0, identity: prepared.1) { try? fm.removeItem(at: prepared.0) }
        }
        if let old = previous {
            guard isRecord(file, identity: old.1) else { throw StorageFailure.unavailable }
        } else {
            guard case .missing = try inspect(file) else { throw StorageFailure.unavailable }
        }
        // Atomic filesystem commit: before rename, old or absent remains.
        // An abrupt process death after rename can expose the new complete
        // bytes (even before Flutter learns of success); never partial bytes.
        try replace(prepared, to: file)
        do {
            try postRenameFault?()
            try verifyReplacement(prepared, at: file, bytes: bytes)
        } catch {
            let failure = error
            // A native verification failure must not casually tell Flutter
            // "failed" while new bytes remain. Restore the old exact contents
            // (including corrupt legacy contents), or previous absence.
            do {
                guard isRecord(file, identity: prepared.1) else { throw StorageFailure.verification }
                if let old = previous {
                    let oldBytes = try old.0.readToEnd() ?? Data()
                    guard Int64(oldBytes.count) == Int64(old.1.st_size) else { throw StorageFailure.verification }
                    let rollback = try prepareRecord(oldBytes, directory: directory)
                    defer {
                        try? rollback.2.close()
                        if isRecord(rollback.0, identity: rollback.1) { try? fm.removeItem(at: rollback.0) }
                    }
                    guard isRecord(file, identity: prepared.1) else { throw StorageFailure.verification }
                    try replace(rollback, to: file)
                    try verifyReplacement(rollback, at: file, bytes: oldBytes)
                } else {
                    try fm.removeItem(at: file)
                    guard case .missing = try inspect(file) else { throw StorageFailure.verification }
                }
            } catch {
                // Could not prove rollback. Callers must not retry over an
                // unknown native commit without re-reading.
                throw StorageFailure.commitUncertain
            }
            throw failure
        }
    }

    // MARK: Strict primitive validation
    private static func matches(_ pattern: String, _ raw: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return false }
        let all = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        return re.firstMatch(in: raw, options: [], range: all)?.range == all
    }
    private static func integer(_ raw: Any?) -> Int? {
        guard let n = raw as? NSNumber,
              CFGetTypeID(n) != CFBooleanGetTypeID(),
              ["c","s","i","l","q","C","S","I","L","Q"].contains(String(cString: n.objCType)) else { return nil }
        return Int(exactly: n.int64Value)
    }
    private static func boolean(_ raw: Any?) -> Bool? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }
    private static func object(_ data: Data) throws -> [String: Any] {
        guard let record = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StorageFailure.malformed
        }
        return record
    }
    private static func optional(_ map: [String: Any], _ key: String) -> Any? {
        guard let value = map[key], !(value is NSNull) else { return nil }
        return value
    }
    static func isOpaqueAccount(_ value: String) -> Bool {
        matches("[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,79}", value) && !matches("[0-9]+", value)
    }

    // MARK: Managed media references, not arbitrary paths
    private static func components(_ path: String) throws -> [String] {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw StorageFailure.malformed }
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.first == "" else { throw StorageFailure.malformed }
        parts.removeFirst()
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw StorageFailure.malformed
        }
        // /var is the platform's alias for /private/var, not a second root.
        if parts.count >= 2 && parts[0] == "private" && parts[1] == "var" { parts.removeFirst() }
        return parts
    }

    /// An iOS container can have a fresh UUID after an upgrade. Never accept
    /// an arbitrary suffix match: all parent components must equal the current
    /// native root except the one genuine Application container UUID.
    private static func sameContainerAfterUUIDChange(_ old: [String], _ current: [String]) -> Bool {
        guard old.count == current.count else { return false }
        let different = current.indices.filter { old[$0] != current[$0] }
        guard different.count == 1 else { return false }
        let i = different[0]
        guard i >= 3, i + 3 == current.count - 1,
              Array(current[(i-3)..<i]) == ["Containers", "Data", "Application"],
              current[i+1] == "Library", current[i+2] == "Application Support",
              current[i+3] == "ForumLocal",
              UUID(uuidString: current[i]) != nil, UUID(uuidString: old[i]) != nil else { return false }
        return true
    }

    /// Keep an already identified missing old-container reference readable as
    /// metadata, without rebinding it to a future, unrelated file of the same
    /// name. No media API owns this directory and this code never creates it.
    /// The digest names a missing reference, not a credential or account.
    private func unavailableMedia(_ rawParts: [String], base: URL, name: String,
                                  kind: MediaKind, allowRelocation: Bool) throws -> String? {
        let parts = try Self.components(base.path)
        let reserved = base.appendingPathComponent("forum_missing", isDirectory: true)
        let oldPrefix = Array(rawParts.dropLast(4))
        let suffix = Array(rawParts.suffix(4))
        guard kind != .backdrop, suffix.count == 4, suffix[0] == "forum_missing",
              Self.matches("[0-9a-f]{64}", suffix[1]), suffix[2] == kind.folder,
              suffix[3] == name else { return nil }
        guard oldPrefix == parts ||
              (allowRelocation && Self.sameContainerAfterUUIDChange(oldPrefix, parts)),
              case .missing = try inspect(reserved) else { throw StorageFailure.malformed }
        return reserved.appendingPathComponent(suffix[1], isDirectory: true)
            .appendingPathComponent(kind.folder, isDirectory: true).appendingPathComponent(name).path
    }

    private func managedPath(_ raw: String, kind: MediaKind, allowRelocation: Bool,
                             allowAsset: Bool = false, requireRegular: Bool = false) throws -> String {
        if allowAsset && Self.matches(#"(asset:)?assets/[a-zA-Z0-9_-]+\.(jpg|jpeg|png|gif|webp)"#, raw) {
            return raw
        }
        let rawParts = try Self.components(raw)
        guard let name = rawParts.last, Self.matches(kind.namePattern, name) else {
            throw StorageFailure.malformed
        }
        let base = try baseDirectory()
        if !requireRegular, let unavailable = try unavailableMedia(
            rawParts, base: base, name: name, kind: kind, allowRelocation: allowRelocation
        ) { return unavailable }
        guard rawParts.dropLast().last == kind.folder else { throw StorageFailure.malformed }
        let oldBase = Array(rawParts.dropLast(2))
        let currentBase = try Self.components(base.path)
        let same = oldBase == currentBase
        guard same || (allowRelocation && Self.sameContainerAfterUUIDChange(oldBase, currentBase)) else {
            throw StorageFailure.malformed
        }
        let dir = try childDirectory(kind.folder)
        let destination = dir.appendingPathComponent(name, isDirectory: false)
        switch try inspect(destination) {
        case .regular:
            guard destination.resolvingSymlinksInPath().standardizedFileURL.path == destination.path else {
                throw StorageFailure.unavailable
            }
        case .missing where same && !requireRegular:
            // Preserve an existing current-container missing reference; UI
            // already displays fallback for an absent file.
            break
        case .missing where !same && !requireRegular:
            let unavailable = base.appendingPathComponent("forum_missing", isDirectory: true)
            guard case .missing = try inspect(unavailable), kind != .backdrop else {
                throw StorageFailure.unavailable
            }
            let digest = SHA256.hash(data: Data(rawParts.joined(separator: "/").utf8))
                .map { String(format: "%02x", $0) }.joined()
            return unavailable.appendingPathComponent(digest, isDirectory: true)
                .appendingPathComponent(kind.folder, isDirectory: true).appendingPathComponent(name).path
        default:
            throw StorageFailure.unavailable
        }
        return destination.path
    }

    // MARK: Forum record
    /// Only the documented local profile and owned-post media fields can be
    /// relocated. Text, links, replies, arbitrary nested maps, and private
    /// attachment IDs are deliberately not traversed or rewritten.
    private func checkedForum(_ raw: String, allowRelocation: Bool) throws -> String {
        var document = try Self.object(Data(raw.utf8))
        if let schema = Self.optional(document, "schema"), Self.integer(schema) != 1 { throw StorageFailure.malformed }
        var changed = false
        func media(_ record: inout [String: Any], key: String, kind: MediaKind,
                   move: Bool, assets: Bool = false) throws {
            guard let value = Self.optional(record, key) else { return }
            guard let path = value as? String else { throw StorageFailure.malformed }
            let next = try managedPath(path, kind: kind, allowRelocation: move, allowAsset: assets)
            if next != path { record[key] = next; changed = true }
        }

        if let node = Self.optional(document, "profile") {
            guard var profile = node as? [String: Any] else { throw StorageFailure.malformed }
            try media(&profile, key: "avatar", kind: .photo, move: allowRelocation)
            try media(&profile, key: "banner", kind: .photo, move: allowRelocation)
            document["profile"] = profile
        }
        if let node = Self.optional(document, "mine") {
            guard var records = node as? [[String: Any]] else { throw StorageFailure.malformed }
            for i in records.indices {
                var row = records[i]
                // Historical 0.2 records with a parent are replies, not posts.
                if Self.optional(row, "parent") != nil { continue }
                let author = Self.optional(row, "author")
                let own = author == nil || (author as? String) == "rdfzer"
                let move = allowRelocation && own
                try media(&row, key: "image", kind: .photo, move: move, assets: true)
                try media(&row, key: "video", kind: .video, move: move)
                if let images = Self.optional(row, "images") {
                    guard let paths = images as? [String] else { throw StorageFailure.malformed }
                    let next = try paths.map { try managedPath($0, kind: .photo, allowRelocation: move, allowAsset: true) }
                    if next != paths { row["images"] = next; changed = true }
                }
                if let files = Self.optional(row, "files") {
                    guard var items = files as? [[String: Any]] else { throw StorageFailure.malformed }
                    for j in items.indices {
                        guard Self.optional(items[j], "path") != nil else { throw StorageFailure.malformed }
                        try media(&items[j], key: "path", kind: .document, move: move)
                    }
                    row["files"] = items
                }
                records[i] = row
            }
            document["mine"] = records
        }
        if !changed { return raw }
        // Only normalize a successful read. Never overwrite a stored record
        // during loading; an ordinary later save persists the normalized data.
        let data = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys])
        guard let next = String(data: data, encoding: .utf8) else { throw StorageFailure.malformed }
        return next
    }

    func readForum() throws -> String {
        let file = try baseDirectory().appendingPathComponent("feed.json")
        guard let raw = try readString(file) else { return "{}" }
        return try checkedForum(raw, allowRelocation: true)
    }

    func writeForum(_ raw: String) throws {
        // Reset writes '{}' and legacy snapshots remain valid. No arbitrary
        // main-record size limit or new per-account server schema is imposed.
        _ = try checkedForum(raw, allowRelocation: false)
        let file = try baseDirectory().appendingPathComponent("feed.json")
        try atomicWrite(Data(raw.utf8), to: file)
    }

    // MARK: Appearance
    private func appearanceFile() throws -> URL { try baseDirectory().appendingPathComponent("appearance.json") }

    private func savedAppearance() throws -> [String: Any]? {
        guard let data = try readBytes(appearanceFile()) else { return nil }
        return try Self.object(data)
    }

    private func storedBackdrop(_ record: [String: Any]?) -> String? {
        guard let raw = record?["backdropPath"] as? String else { return nil }
        // The legacy appearance UI can fall back to paper if its file is
        // absent. Never expose an arbitrary outside path to Flutter.
        return try? managedPath(raw, kind: .backdrop, allowRelocation: true, requireRegular: true)
    }

    func readAppearance() throws -> [String: Any] {
        let record = try savedAppearance() ?? [:]
        var out: [String: Any] = [
            "dark": Self.boolean(record["dark"]) ?? true,
            "welcomeDone": Self.boolean(record["welcomeDone"]) ?? false
        ]
        for key in ["mode", "accent", "readingSize", "dock", "motion", "backdrop"] {
            if let value = record[key] as? String { out[key] = value }
        }
        if let strength = Self.integer(record["backdropStrength"]), (0...100).contains(strength) {
            out["backdropStrength"] = strength
        }
        if let color = Self.integer(record["customAccent"]), (0xFF000000...0xFFFFFFFF).contains(color) {
            out["customAccent"] = color
        }
        if let active = Self.boolean(record["localExperienceActive"]) { out["localExperienceActive"] = active }
        if let photo = storedBackdrop(record) { out["backdropPath"] = photo }
        return out
    }

    func writeAppearance(_ input: [String: Any]) throws {
        guard let dark = Self.boolean(input["dark"]), let done = Self.boolean(input["welcomeDone"]) else {
            throw StorageFailure.malformed
        }
        func choice(_ key: String, _ values: [String], fallback: String? = nil) throws -> String? {
            guard let raw = Self.optional(input, key) else { return fallback }
            guard let value = raw as? String, values.contains(value) else { throw StorageFailure.malformed }
            return value
        }
        // Android distinguishes absent defaulted fields from an explicit
        // invalid null value. Optional non-defaulted fields may be absent.
        for key in ["mode", "accent", "readingSize"] {
            if input[key] is NSNull { throw StorageFailure.malformed }
        }
        guard let mode = try choice("mode", ["system","light","dark"], fallback: dark ? "dark" : "light"),
              let accent = try choice("accent", ["blue","teal","indigo","slate"], fallback: "blue"),
              let reading = try choice("readingSize", ["standard","large","extraLarge"], fallback: "standard")
        else { throw StorageFailure.malformed }
        var record: [String: Any] = ["dark": dark, "welcomeDone": done, "mode": mode,
                                      "accent": accent, "readingSize": reading]
        if let dock = try choice("dock", ["halo","line","capsule"]) { record["dock"] = dock }
        if let motion = try choice("motion", ["vivid","quick","off"]) { record["motion"] = motion }
        let backdrop = try choice("backdrop", ["plain","campus","photo","mist"])
        if let backdrop = backdrop { record["backdrop"] = backdrop }
        var nextPhoto: String?
        if let raw = Self.optional(input, "backdropPath") {
            guard let path = raw as? String else { throw StorageFailure.malformed }
            let owned = try managedPath(path, kind: .backdrop, allowRelocation: false, requireRegular: true)
            nextPhoto = owned
            record["backdropPath"] = owned
        }
        if backdrop == "photo" && nextPhoto == nil { throw StorageFailure.malformed }
        if let raw = Self.optional(input, "backdropStrength") {
            guard let value = Self.integer(raw), (0...100).contains(value) else { throw StorageFailure.malformed }
            record["backdropStrength"] = value
        }
        if let raw = Self.optional(input, "customAccent") {
            guard let color = Self.integer(raw), (0xFF000000...0xFFFFFFFF).contains(color) else {
                throw StorageFailure.malformed
            }
            record["customAccent"] = color
        }
        if let raw = Self.optional(input, "localExperienceActive") {
            guard let active = Self.boolean(raw) else { throw StorageFailure.malformed }
            if !active { record["localExperienceActive"] = false }
        }
        let previous = try savedAppearance()
        let oldPhoto = storedBackdrop(previous)
        try atomicWrite(JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
                        to: appearanceFile())
        // The old backdrop is eligible for cleanup only AFTER durable commit,
        // only under the shared legal backdrop directory, never a draft or
        // arbitrary path. Ownership was checked before file deletion.
        if let old = oldPhoto, old != nextPhoto {
            if let safe = try? managedPath(old, kind: .backdrop, allowRelocation: false, requireRegular: true) {
                try? fm.removeItem(at: URL(fileURLWithPath: safe))
            }
        }
    }

    // MARK: Direct local records
    private func privateFile(_ account: String) throws -> URL {
        guard Self.isOpaqueAccount(account) else { throw StorageFailure.malformed }
        let hash = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        return try childDirectory("direct_messages_v1").appendingPathComponent(hash + ".json")
    }

    private static func verifyPrivate(_ raw: String, account: String) throws {
        guard raw.utf8.count <= privateMaxBytes else { throw StorageFailure.malformed }
        let record = try object(Data(raw.utf8))
        guard integer(record["schema"]) == 1, (record["account"] as? String) == account,
              record["threads"] is [Any] else { throw StorageFailure.malformed }
    }

    func readPrivate(account: String) throws -> String? {
        guard let raw = try readString(privateFile(account), maxBytes: Self.privateMaxBytes) else { return nil }
        try Self.verifyPrivate(raw, account: account)
        return raw
    }

    func writePrivate(account: String, raw: String) throws {
        guard Self.isOpaqueAccount(account) else { throw StorageFailure.malformed }
        try Self.verifyPrivate(raw, account: account)
        // Validation above and the atomic writer's exact byte read-back
        // already prove this record. No second fallible post-commit read.
        try atomicWrite(Data(raw.utf8), to: privateFile(account))
    }

    // MARK: Optional local usage reminder record. Elapsed foreground timing
    // remains the existing Dart controller; native code does not double count.
    static func usageErase(_ raw: String) throws -> Bool {
        guard raw.utf16.count <= 512 else { throw StorageFailure.malformed }
        let record = try object(Data(raw.utf8))
        guard record.count == 5, integer(record["schema"]) == 1,
              let day = record["day"] as? String,
              let ms = integer(record["foregroundMs"]), (0...172800000).contains(ms),
              let budget = integer(record["budgetMinutes"]), [0,30,60,90,120].contains(budget),
              let notified = boolean(record["notified"]) else { throw StorageFailure.malformed }
        if budget == 0 {
            guard day.isEmpty && ms == 0 && !notified else { throw StorageFailure.malformed }
            return true
        }
        guard matches("[0-9]{4}-[0-9]{2}-[0-9]{2}", day) else { throw StorageFailure.malformed }
        return false
    }

    private func usageFile() throws -> URL { try baseDirectory().appendingPathComponent("usage-health.json") }

    func readUsage() throws -> String? {
        guard let raw = try readString(usageFile(), maxBytes: Self.usageMaxBytes) else { return nil }
        _ = try Self.usageErase(raw)
        return raw
    }

    func writeUsage(_ raw: String) throws {
        let erase = try Self.usageErase(raw), file = try usageFile()
        if erase {
            switch try inspect(file) {
            case .missing: break
            case .regular: try fm.removeItem(at: file)
            default: throw StorageFailure.unavailable
            }
            guard case .missing = try inspect(file) else { throw StorageFailure.verification }
        } else {
            try atomicWrite(Data(raw.utf8), to: file)
        }
    }
}
