import XCTest

final class FullDiskAccessTests: XCTestCase {
    private func outcome(_ kind: ActionOutcome.Kind, out: String = "", err: String = "") -> ActionOutcome {
        ActionOutcome(kind: kind, output: out, errorOutput: err)
    }

    func testNamedPermissionCountsEvenWhenTheScriptExitsCleanly() {
        let korean = "시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한에서 허용하세요."
        XCTAssertTrue(FullDiskAccess.isBlamed(for: outcome(.success, out: korean)))
        XCTAssertTrue(FullDiskAccess.isBlamed(for: outcome(.success, out: korean.decomposedStringWithCanonicalMapping)))
        XCTAssertTrue(FullDiskAccess.isBlamed(for: outcome(.failure("x"), err: "Grant Full Disk Access first")))
    }

    func testSystemErrorsCountOnlyWhenTheRunFailed() {
        let text = "ls: Containers: Operation not permitted"
        XCTAssertTrue(FullDiskAccess.isBlamed(for: outcome(.failure("x"), err: text)))
        XCTAssertFalse(FullDiskAccess.isBlamed(for: outcome(.success, out: text)))
        XCTAssertFalse(FullDiskAccess.isBlamed(for: outcome(.cancelled, err: text)))
        XCTAssertFalse(FullDiskAccess.isBlamed(for: outcome(.failure("x"), err: "Permission denied")))
    }
}
