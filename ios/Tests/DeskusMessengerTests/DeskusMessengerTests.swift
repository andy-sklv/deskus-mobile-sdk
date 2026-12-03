import XCTest
@testable import DeskusMessenger

final class DeskusMessengerTests: XCTestCase {
    func testParsesDeskusPush() {
        let push = DeskusPush.parse(["aps": ["alert": "Ответ"], "deskus": ["v": 1, "ticket": "T-1042", "app": "dma_zerno24"]])
        XCTAssertEqual(push, DeskusPush(ticketCode: "T-1042", appKey: "dma_zerno24"))
    }

    func testParsesFlatPush() {
        let push = DeskusPush.parse(["deskus": "1", "deskus_ticket": "T-7"])
        XCTAssertEqual(push?.ticketCode, "T-7")
    }

    func testIgnoresForeignPush() {
        XCTAssertNil(DeskusPush.parse(["aps": ["alert": "Скидка 10 %"]]))
        XCTAssertFalse(Deskus.isDeskusPush(["promo": "1"]))
    }

    func testHexToken() {
        XCTAssertEqual(Data([0x00, 0xab, 0xff]).deskusHexToken, "00abff")
    }

    func testExplicitPushEnvironment() {
        XCTAssertEqual(DeskusPushEnvironment.sandbox.resolved, "sandbox")
        XCTAssertEqual(DeskusPushEnvironment.production.resolved, "production")
    }
}
