import XCTest
import Foundation
import CryptoKit
@testable import Runner

/// Runs the real repository on an Apple simulator/device when Xcode is
/// available. All fixtures are synthetic, contained in one temporary root.
final class CampusStorageBridgeTests: XCTestCase {
    private let fm = FileManager.default
    private var scratch: URL!
    private var root: URL!
    private var repository: CampusStorageRepository!

    override func setUpWithError() throws {
        try super.setUpWithError()
        scratch = fm.temporaryDirectory.appendingPathComponent("campus-storage-tests-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        root = container(UUID()).appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("ForumLocal", isDirectory: true)
        repository = CampusStorageRepository(root: root)
        // Real initialization must create secure storage, not a fake mock.
        XCTAssertEqual(try repository.readForum(), "{}")
    }

    override func tearDownWithError() throws {
        if let scratch = scratch { try fm.removeItem(at: scratch) }
        try super.tearDownWithError()
    }

    private func container(_ id: UUID) -> URL {
        scratch.appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent("Application", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func json(_ value: [String: Any]) throws -> String {
        let bytes = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        return try XCTUnwrap(String(data: bytes, encoding: .utf8))
    }

    private func object(_ raw: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
    }

    private func media(_ folder: String, _ name: String, at base: URL? = nil,
                       exists: Bool = true) throws -> URL {
        let dir = (base ?? root!).appendingPathComponent(folder, isDirectory: true)
        if exists { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        let file = dir.appendingPathComponent(name)
        if exists { try Data([1, 2, 3, 4]).write(to: file) }
        return file
    }

    private func privateFile(_ account: String) -> URL {
        let hex = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent("direct_messages_v1").appendingPathComponent(hex + ".json")
    }

    func testMissingRecordsAndIndependentDomains() throws {
        XCTAssertNil(try repository.readPrivate(account: "student-a"))
        XCTAssertNil(try repository.readUsage())
        let prefs = try repository.readAppearance()
        XCTAssertEqual(prefs["dark"] as? Bool, true)
        XCTAssertEqual(prefs["welcomeDone"] as? Bool, false)
        let privateRaw = try json(["schema": 1, "account": "student-a", "threads": [["peerId": "student-b", "draft": "中文🌿"]]])
        try repository.writePrivate(account: "student-a", raw: privateRaw)
        XCTAssertEqual(try repository.readPrivate(account: "student-a"), privateRaw)
        XCTAssertNil(try repository.readPrivate(account: "student-b"))
        XCTAssertEqual(try repository.readForum(), "{}")
        XCTAssertNil(try repository.readUsage())
        XCTAssertTrue(fm.fileExists(atPath: privateFile("student-a").path))
        XCTAssertTrue(try privateFile("student-a").resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    func testPrivateInvalidAccountSchemaAndOversizeDoNotOverwrite() throws {
        let good = try json(["schema": 1, "account": "student-a", "threads": []])
        try repository.writePrivate(account: "student-a", raw: good)
        for account in ["", "123456", "../student-a", "a/b", "student-a\n"] {
            XCTAssertThrowsError(try repository.readPrivate(account: account))
            XCTAssertThrowsError(try repository.writePrivate(account: account, raw: good))
        }
        let wrong = try json(["schema": 1, "account": "student-b", "threads": []])
        XCTAssertThrowsError(try repository.writePrivate(account: "student-a", raw: wrong))
        let boolSchema = try json(["schema": true, "account": "student-a", "threads": []])
        XCTAssertThrowsError(try repository.writePrivate(account: "student-a", raw: boolSchema))
        let large = try json(["schema": 1, "account": "student-a", "threads": [["draft": String(repeating: "汉", count: 100000)]]])
        XCTAssertGreaterThan(large.utf8.count, CampusStorageRepository.privateMaxBytes)
        XCTAssertThrowsError(try repository.writePrivate(account: "student-a", raw: large))
        XCTAssertEqual(try repository.readPrivate(account: "student-a"), good)
    }

    func testPrivateCorruptionAndSymlinkAreNeverEmptyInbox() throws {
        let good = try json(["schema": 1, "account": "student-a", "threads": []])
        try repository.writePrivate(account: "student-a", raw: good)
        let owned = privateFile("student-a")
        try Data([0xff, 0xfe, 0xff]).write(to: owned)
        XCTAssertThrowsError(try repository.readPrivate(account: "student-a"))
        try fm.removeItem(at: owned)
        let outside = scratch.appendingPathComponent("outside.json")
        try Data(good.utf8).write(to: outside)
        try fm.createSymbolicLink(at: owned, withDestinationURL: outside)
        let before = try Data(contentsOf: outside)
        XCTAssertThrowsError(try repository.readPrivate(account: "student-a"))
        XCTAssertThrowsError(try repository.writePrivate(account: "student-a", raw: good))
        XCTAssertEqual(try Data(contentsOf: outside), before)
    }

    func testForumMigrationIsOnlyOnOwnedTypedFieldsAndReadDoesNotOverwrite() throws {
        let oldRoot = container(UUID()).appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("ForumLocal", isDirectory: true)
        let currentAvatar = try media("forum_media", "photo-100.jpg")
        let currentPhoto = try media("forum_media", "photo-200.gif")
        let currentVideo = try media("forum_media", "video-300--640-480.mp4")
        let currentFile = try media("forum_media", "file-400.bin")
        let oldAvatar = try media("forum_media", currentAvatar.lastPathComponent, at: oldRoot, exists: false).path
        let oldPhoto = try media("forum_media", currentPhoto.lastPathComponent, at: oldRoot, exists: false).path
        let oldVideo = try media("forum_media", currentVideo.lastPathComponent, at: oldRoot, exists: false).path
        let oldFile = try media("forum_media", currentFile.lastPathComponent, at: oldRoot, exists: false).path
        let source: [String: Any] = [
            "schema": 1,
            "profile": ["name":"demo","bio":"contains " + oldAvatar,"avatar":oldAvatar],
            "mine": [
                ["id":"post1","author":"rdfzer","body":oldPhoto,"image":oldPhoto,"images":[oldPhoto]],
                ["id":"post2","author":"rdfzer","video":oldVideo,"files":[["path":oldFile,"name":"file"]]],
                ["id":"legacy-reply","parent":"post1","body":oldPhoto]
            ],
            "unrelated": ["path":oldFile]
        ]
        let raw = try json(source)
        let file = root.appendingPathComponent("feed.json")
        // Deliberately seed prior persisted bytes; a new write with the old
        // UUID must not be allowed to bypass current ownership checks.
        XCTAssertThrowsError(try repository.writeForum(raw))
        try Data(raw.utf8).write(to: file)
        let before = try Data(contentsOf: file)
        let relocatedRaw = try repository.readForum()
        XCTAssertEqual(try Data(contentsOf: file), before)
        let relocated = try object(relocatedRaw)
        let profile = try XCTUnwrap(relocated["profile"] as? [String: Any])
        XCTAssertEqual(profile["avatar"] as? String, currentAvatar.resolvingSymlinksInPath().path)
        XCTAssertEqual(profile["bio"] as? String, "contains " + oldAvatar)
        let rows = try XCTUnwrap(relocated["mine"] as? [[String: Any]])
        XCTAssertEqual(rows[0]["body"] as? String, oldPhoto)
        XCTAssertEqual(rows[0]["image"] as? String, currentPhoto.resolvingSymlinksInPath().path)
        XCTAssertEqual(rows[0]["images"] as? [String], [currentPhoto.resolvingSymlinksInPath().path])
        XCTAssertEqual(rows[1]["video"] as? String, currentVideo.resolvingSymlinksInPath().path)
        XCTAssertEqual((rows[1]["files"] as? [[String: Any]])?.first?["path"] as? String, currentFile.resolvingSymlinksInPath().path)
        XCTAssertEqual(rows[2]["body"] as? String, oldPhoto)
        XCTAssertEqual((relocated["unrelated"] as? [String: Any])?["path"] as? String, oldFile)
        try repository.writeForum(relocatedRaw)
        XCTAssertEqual(try repository.readForum(), relocatedRaw)
    }

    func testMissingCurrentAndOldOwnedMediaPreserveMetadataAndNeverBindLaterNames() throws {
        let currentMissing = try media("forum_media", "photo-999.jpg", exists: false).path
        let current = try json(["schema":1,"mine":[["id":"post","image":currentMissing,"body":"retained"]]])
        try repository.writeForum(current)
        let loaded = try object(repository.readForum())
        XCTAssertEqual((loaded["mine"] as? [[String: Any]])?.first?["body"] as? String, "retained")
        let owned = try media("forum_media","photo-7.jpg")
        let foreign = scratch.appendingPathComponent("elsewhere/forum_media/" + owned.lastPathComponent).path
        let foreignRaw = try json(["schema":1,"mine":[["id":"post","image":foreign]]])
        XCTAssertThrowsError(try repository.writeForum(foreignRaw))
        let oldRoot = container(UUID()).appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("ForumLocal", isDirectory: true)
        let oldMissing = try media("forum_media", "photo-999.jpg", at: oldRoot, exists: false).path
        let oldVideo = try media("forum_media", "video-100--640-480.mp4", at: oldRoot, exists: false).path
        let oldDocument = try media("forum_media", "file-200.bin", at: oldRoot, exists: false).path
        let old = try json(["schema":1,"profile":["avatar":oldMissing],
                            "mine":[["id":"post","author":"rdfzer","body":"retained",
                                     "images":[oldMissing],"video":oldVideo,
                                     "files":[["name":"document.pdf","path":oldDocument]]]]])
        let file = root.appendingPathComponent("feed.json")
        try Data(old.utf8).write(to: file)
        let normalized = try repository.readForum()
        XCTAssertEqual(try Data(contentsOf: file), Data(old.utf8))
        let record = try object(normalized)
        let profile = try XCTUnwrap(record["profile"] as? [String: Any])
        let rows = try XCTUnwrap(record["mine"] as? [[String: Any]])
        XCTAssertEqual(rows[0]["body"] as? String, "retained")
        let avatar = try XCTUnwrap(profile["avatar"] as? String)
        let photo = try XCTUnwrap((rows[0]["images"] as? [String])?.first)
        let video = try XCTUnwrap(rows[0]["video"] as? String)
        let document = try XCTUnwrap((rows[0]["files"] as? [[String: Any]])?.first?["path"] as? String)
        XCTAssertEqual(avatar, photo)
        let missingRoot = root.resolvingSymlinksInPath().appendingPathComponent("forum_missing")
        for (path, name) in [(photo,"photo-999.jpg"),(video,"video-100--640-480.mp4"),(document,"file-200.bin")] {
            XCTAssertTrue(path.hasPrefix(missingRoot.path + "/"))
            XCTAssertTrue(path.hasSuffix("/forum_media/" + name))
            XCTAssertFalse(fm.fileExists(atPath:path))
        }
        XCTAssertFalse(fm.fileExists(atPath:missingRoot.path))
        try repository.writeForum(normalized)
        XCTAssertEqual(try repository.readForum(), normalized)
        // A newly created file with the same basename is unrelated to the
        // unavailable reference. Its existence must not restore the old post.
        _ = try media("forum_media", "photo-999.jpg")
        _ = try media("forum_media", "video-100--640-480.mp4")
        _ = try media("forum_media", "file-200.bin")
        XCTAssertEqual(try repository.readForum(), normalized)
        // Even a syntactically well-formed unavailable reference is not
        // accepted when the reserved nonexistent namespace has been created.
        try fm.createDirectory(at: missingRoot, withIntermediateDirectories: false)
        XCTAssertThrowsError(try repository.readForum())
        try fm.removeItem(at: missingRoot)
        // Foreign persisted paths must still fail closed, not become media.
        try Data(foreignRaw.utf8).write(to: file)
        XCTAssertThrowsError(try repository.readForum())
        XCTAssertEqual(try Data(contentsOf:file), Data(foreignRaw.utf8))
    }

    func testCommitVerificationFaultRestoresExactOldBytesOrTrueAbsence() throws {
        let old = try json(["schema":1,"account":"student-a","threads":[["draft":"旧稿"]]])
        let next = try json(["schema":1,"account":"student-a","threads":[["draft":"新稿"]]])
        try repository.writePrivate(account:"student-a", raw:old)
        var injected = 0
        let failing = CampusStorageRepository(root:root, postRenameFault:{
            injected += 1
            throw CampusStorageRepository.StorageFailure.verification
        })
        XCTAssertThrowsError(try failing.writePrivate(account:"student-a", raw:next)) { error in
            guard let failure = error as? CampusStorageRepository.StorageFailure,
                  case .verification = failure else {
                XCTFail("original verification failure expected after proven rollback"); return
            }
        }
        XCTAssertEqual(injected, 1)
        XCTAssertEqual(try Data(contentsOf:privateFile("student-a")), Data(old.utf8))
        XCTAssertEqual(try repository.readPrivate(account:"student-a"), old)
        XCTAssertTrue(try privateFile("student-a").resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let fresh = try json(["schema":1,"account":"student-b","threads":[["draft":"no previous record"]]])
        XCTAssertThrowsError(try failing.writePrivate(account:"student-b", raw:fresh))
        XCTAssertFalse(fm.fileExists(atPath:privateFile("student-b").path))
        let contents = try fm.contentsOfDirectory(atPath:privateFile("student-a").deletingLastPathComponent().path)
        XCTAssertFalse(contents.contains { $0.hasPrefix(".write-") })
        // Appearance cleanup must not run on a failed transaction.
        let avatar = try media("forum_backdrops","photo-509.jpg")
        try repository.writeAppearance(["dark":true,"welcomeDone":false,"backdrop":"photo","backdropPath":avatar.path])
        XCTAssertThrowsError(try failing.writeAppearance(["dark":false,"welcomeDone":true]))
        XCTAssertTrue(fm.fileExists(atPath:avatar.path))
        XCTAssertEqual(try repository.readAppearance()["backdropPath"] as? String, avatar.resolvingSymlinksInPath().path)
        // A genuine subsequent successful write is allowed.
        try repository.writePrivate(account:"student-a", raw:next)
        XCTAssertEqual(try repository.readPrivate(account:"student-a"),next)
    }

    func testUnknownCommitReportsUncertainWithoutReplacingUnrecognizedInode() throws {
        let good = try json(["schema":1,"account":"student-a","threads":[]])
        try repository.writePrivate(account:"student-a", raw:good)
        let file = privateFile("student-a")
        let unexpected = Data("unexpected replacement".utf8)
        let failing = CampusStorageRepository(root:root, postRenameFault:{
            // Deliberately simulate a lost/replaced destination before ACK.
            try self.fm.removeItem(at:file)
            try unexpected.write(to:file)
            throw CampusStorageRepository.StorageFailure.verification
        })
        XCTAssertThrowsError(try failing.writePrivate(account:"student-a", raw:good)) { error in
            guard let failure = error as? CampusStorageRepository.StorageFailure,
                  case .commitUncertain = failure else {
                XCTFail("uncertain native outcome is required"); return
            }
        }
        XCTAssertEqual(try Data(contentsOf:file),unexpected)
        XCTAssertThrowsError(try repository.readPrivate(account:"student-a"))
    }

    func testForumManagedMediaSymlinkAndHardLinkAreDenied() throws {
        let out = scratch.appendingPathComponent("outside")
        try Data([8,7,6]).write(to: out)
        let symlink = try media("forum_media", "photo-801.jpg", exists: true)
        try fm.removeItem(at: symlink)
        try fm.createSymbolicLink(at: symlink, withDestinationURL: out)
        let rawSym = try json(["schema":1,"mine":[["id":"post","image":symlink.path]]])
        XCTAssertThrowsError(try repository.writeForum(rawSym))
        let hard = try media("forum_media", "photo-802.jpg", exists: false)
        try fm.linkItem(at: out, to: hard)
        let rawHard = try json(["schema":1,"mine":[["id":"post","image":hard.path]]])
        XCTAssertThrowsError(try repository.writeForum(rawHard))
        XCTAssertEqual(try repository.readForum(), "{}")
        XCTAssertEqual(try Data(contentsOf: out), Data([8,7,6]))
    }

    func testAppearanceOnlyDeletesOwnedOldBackdropAfterConfirmedWrite() throws {
        let old = try media("forum_backdrops", "photo-10.jpg")
        let next = try media("forum_backdrops", "photo-11.jpg")
        let first: [String: Any] = ["dark":true,"welcomeDone":false,"backdrop":"photo","backdropPath":old.path,
                                     "customAccent":Int(0xFFAD6543),"localExperienceActive":false]
        try repository.writeAppearance(first)
        XCTAssertEqual(try repository.readAppearance()["customAccent"] as? Int, Int(0xFFAD6543))
        XCTAssertEqual(try repository.readAppearance()["localExperienceActive"] as? Bool, false)
        XCTAssertTrue(fm.fileExists(atPath: old.path))
        var bad = first; bad["backdropPath"] = scratch.appendingPathComponent("photo-10.jpg").path
        XCTAssertThrowsError(try repository.writeAppearance(bad))
        var badColor = first; badColor["customAccent"] = true
        XCTAssertThrowsError(try repository.writeAppearance(badColor))
        XCTAssertTrue(fm.fileExists(atPath: old.path))
        var second = first; second["backdropPath"] = next.path
        try repository.writeAppearance(second)
        XCTAssertFalse(fm.fileExists(atPath: old.path))
        XCTAssertTrue(fm.fileExists(atPath: next.path))
        XCTAssertEqual(try repository.readAppearance()["backdropPath"] as? String, next.resolvingSymlinksInPath().path)
        try repository.writeAppearance(["dark":false,"welcomeDone":true])
        XCTAssertFalse(fm.fileExists(atPath: next.path))
        XCTAssertNil(try repository.readAppearance()["backdropPath"])
        XCTAssertEqual(try repository.readForum(), "{}")
    }

    func testUsageExactRecordDisableEraseAndIsolation() throws {
        let raw = try json(["schema":1,"day":"2026-12-28","foregroundMs":123456,
                            "budgetMinutes":30,"notified":false])
        try repository.writeUsage(raw)
        XCTAssertEqual(try repository.readUsage(), raw)
        let invalids: [[String: Any]] = [
            ["schema":1,"day":"2026-12-28","foregroundMs":123,"budgetMinutes":15,"notified":false],
            ["schema":true,"day":"2026-12-28","foregroundMs":123,"budgetMinutes":30,"notified":false],
            ["schema":1,"day":"","foregroundMs":1,"budgetMinutes":0,"notified":false],
            ["schema":1,"day":"bad","foregroundMs":123,"budgetMinutes":30,"notified":false]
        ]
        for invalid in invalids {
            XCTAssertThrowsError(try repository.writeUsage(json(invalid)))
            XCTAssertEqual(try repository.readUsage(), raw)
        }
        let off = try json(["schema":1,"day":"","foregroundMs":0,"budgetMinutes":0,"notified":false])
        try repository.writeUsage(off)
        XCTAssertNil(try repository.readUsage())
        XCTAssertEqual(try repository.readForum(), "{}")
        XCTAssertNil(try repository.readPrivate(account: "student-a"))
    }
}
