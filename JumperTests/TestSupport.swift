import Foundation
import XCTest

/// A scratch config folder per test.
final class TempDir {
    let url: URL
    init() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jumper-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func write(_ name: String, _ text: String, executable: Bool = false) -> URL {
        let file = url.appendingPathComponent(name)
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: file, atomically: true, encoding: .utf8)
        if executable {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        return file
    }
}

func testAction(_ name: String, input: ActionManifest.Input = .optional) -> Action {
    Action(
        id: name.lowercased(),
        manifest: ActionManifest(name: name, input: input, runner: .bash, entry: "main.sh"),
        directory: URL(fileURLWithPath: "/tmp/jumper-test-actions/\(name.lowercased())")
    )
}
