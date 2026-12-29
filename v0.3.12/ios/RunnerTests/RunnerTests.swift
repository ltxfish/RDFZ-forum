import Foundation
import XCTest
@testable import Runner

/// Tests are executable on Xcode's iOS Simulator or a test device. Linux's
/// Flutter widget harness cannot substitute for these native sandbox checks.
class RunnerTests: XCTestCase {
  func testProtectedRootIsStableAcrossRepeatedPreparation() throws {
    let parent = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: parent) }
    let first = try CampusLocalRoot.prepare(in: parent)
    try Data("offline".utf8).write(to: first.appendingPathComponent("owned"), options: [.atomic])
    let again = try CampusLocalRoot.prepare(in: parent)
    XCTAssertEqual(first.standardizedFileURL, again.standardizedFileURL)
    XCTAssertEqual(try Data(contentsOf: again.appendingPathComponent("owned")), Data("offline".utf8))
    let values = try again.resourceValues(forKeys: [.isDirectoryKey, .isExcludedFromBackupKey])
    XCTAssertEqual(values.isDirectory, true)
    XCTAssertEqual(values.isExcludedFromBackup, true)
  }

  func testForeignSymlinkAtRootIsRejectedWithoutChangingDestination() throws {
    let parent = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
    let destination = parent.appendingPathComponent("foreign", isDirectory: true)
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parent) }
    let sentinel = destination.appendingPathComponent("keep")
    try Data([7]).write(to: sentinel)
    try FileManager.default.createSymbolicLink(at: parent.appendingPathComponent("ForumLocal"),
      withDestinationURL: destination)
    XCTAssertThrowsError(try CampusLocalRoot.prepare(in: parent))
    XCTAssertEqual(try Data(contentsOf: sentinel), Data([7]))
  }
}
