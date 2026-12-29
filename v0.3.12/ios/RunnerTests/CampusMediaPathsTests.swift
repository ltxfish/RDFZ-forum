// Runs on an Apple XCTest target. Linux grammar parsing cannot substitute
// for this runtime ownership validation.
import Foundation
import XCTest
@testable import Runner

final class CampusMediaPathsTests: XCTestCase {
    private var base: URL!
    private var paths: CampusMediaPaths!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        base = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("campus-test-" + UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        let root = base.appendingPathComponent("ForumLocal")
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        paths = CampusMediaPaths(root: root)
    }

    override func tearDownWithError() throws {
        if let base = base { try fm.removeItem(at: base) }
        paths = nil
        base = nil
    }

    func testOnlyOwnedPublicPathsAndVideoKinds() throws {
        let owned = try paths.publicDirectory()
        let photo = owned.appendingPathComponent("photo123.gif")
        let movie = owned.appendingPathComponent("video456--1080-1920.mov")
        let wrong = base.appendingPathComponent("video456--1080-1920.mov")
        for url in [photo, movie, wrong] { try Data([1, 2, 3]).write(to: url) }
        XCTAssertEqual(paths.publicMedia(photo.path), photo)
        XCTAssertEqual(paths.video(movie.path, account: nil), movie)
        XCTAssertNil(paths.video(photo.path, account: nil))
        XCTAssertNil(paths.publicMedia(wrong.path))
        XCTAssertNil(paths.video(wrong.path, account: nil))
        XCTAssertNil(paths.publicMedia(owned.path + "/../forum_media/photo123.gif"))
        let alias = owned.appendingPathComponent("photo999.gif")
        try fm.createSymbolicLink(at: alias, withDestinationURL: wrong)
        XCTAssertNil(paths.publicMedia(alias.path))
        let dangling = owned.appendingPathComponent("photo777.gif")
        try fm.createSymbolicLink(at: dangling, withDestinationURL: base.appendingPathComponent("not-created"))
        XCTAssertNil(paths.publicMedia(dangling.path, required: false))
        let hardlink = owned.appendingPathComponent("photo888.gif")
        try fm.linkItem(at: photo, to: hardlink)
        XCTAssertNil(paths.publicMedia(photo.path))
        XCTAssertNil(paths.publicMedia(hardlink.path))
        try fm.removeItem(at: hardlink)
        XCTAssertEqual(paths.publicMedia(photo.path), photo)
        let validMissing = owned.appendingPathComponent("photo111.png")
        XCTAssertNil(paths.publicMedia(validMissing.path))
    }

    func testPrivateIDsNeverCrossAccountsOrPublicRoot() throws {
        let accountA = "student.fixture:a"
        let accountB = "student.fixture:b"
        let a = try paths.privateDirectory(accountA)
        let b = try paths.privateDirectory(accountB)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.lastPathComponent, CampusMediaPaths.accountHash(accountA))
        let id = "0123456789abcdef0123456789abcdef.mov"
        let video = a.appendingPathComponent(id)
        try Data([4, 5, 6]).write(to: video)
        XCTAssertEqual(paths.privateFile(account: accountA, id: id), video)
        XCTAssertEqual(paths.video(video.path, account: accountA), video)
        XCTAssertNil(paths.video(video.path, account: nil))
        XCTAssertNil(paths.video(video.path, account: accountB))
        XCTAssertNil(paths.privateFile(account: accountB, id: id))
        XCTAssertNil(paths.privateFile(account: accountA, id: "../" + id))
        XCTAssertNil(paths.privateFile(account: "123456", id: id))
        let publicFile = try paths.publicDirectory().appendingPathComponent("video123.mov")
        try Data([7]).write(to: publicFile)
        XCTAssertNil(paths.video(publicFile.path, account: accountA))
    }

    func testBackdropAndMetadataContracts() throws {
        let root = try paths.backdropDirectory()
        let wallpaper = root.appendingPathComponent("photo123.jpg")
        try Data([1]).write(to: wallpaper)
        XCTAssertEqual(paths.backdrop(wallpaper.path), wallpaper)
        XCTAssertNil(paths.publicMedia(wallpaper.path))
        XCTAssertNil(paths.backdrop(root.appendingPathComponent("photo123.gif").path))
        XCTAssertEqual(CampusMediaPaths.safeName("  a/b\\c\u{202E}.txt  "), "a_b_c_.txt")
        XCTAssertEqual(CampusMediaPaths.safeName(".."), "附件")
        XCTAssertEqual(CampusMediaPaths.safeName(String(repeating: "字", count: 120)).unicodeScalars.count, 100)
        XCTAssertEqual(CampusMediaPaths.safeMime(" IMAGE/GIF "), "image/gif")
        XCTAssertEqual(CampusMediaPaths.safeMime("impossible"), "application/octet-stream")
        XCTAssertTrue(CampusMediaPaths.validRequest("a123_2"))
        XCTAssertFalse(CampusMediaPaths.validRequest("../invalid"))
        XCTAssertFalse(CampusMediaPaths.validRequest("a123_2\n"))
    }
}
