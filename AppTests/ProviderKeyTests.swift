import XCTest
@testable import Stardive

final class ProviderKeyTests: XCTestCase {
    func testKeyInput() {
        XCTAssertEqual(KeyProvider.cleaned("  example-key\n"), "example-key")
        for input in ["", " \n", "two words", "value\r\nHeader: other", "bad\u{0}key"] {
            XCTAssertNil(KeyProvider.cleaned(input))
        }
    }

    func testConnectionRequestsOnlySendTheKeyToItsProvider() {
        for (provider, endpoint) in [
            (KeyProvider.openRouter, "https://openrouter.ai/api/v1/key"),
            (.soniox, "https://api.soniox.com/v1/models")
        ] {
            let request = provider.request(key: "example-key")
            XCTAssertEqual(request.url?.absoluteString, endpoint)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-key")
        }
    }

    func testNvidiaCheckAsksForOneTokenBecauseItsModelListIsPublic() throws {
        let request = KeyProvider.nvidia.request(key: "example-key")
        XCTAssertEqual(request.url?.absoluteString, "https://integrate.api.nvidia.com/v1/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-key")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "nvidia/nemotron-3.5-super-vl-120b-a12b")
        XCTAssertEqual(body["max_tokens"] as? Int, 1)
        XCTAssertEqual(KeyProvider.nvidia.result(status: 200, data: Data(#"{"choices":[{"index":0}]}"#.utf8)), .accepted)
        XCTAssertNotEqual(KeyProvider.nvidia.result(status: 200, data: Data(#"{"data":[{"id":"model"}]}"#.utf8)), .accepted)
    }

    func testChecksRequireAnAuthenticatedProviderReply() {
        let router = Data(#"{"data":{"label":"example"}}"#.utf8)
        let speech = Data(#"{"models":[{"id":"stt"}]}"#.utf8)
        XCTAssertEqual(KeyProvider.openRouter.result(status: 200, data: router), .accepted)
        XCTAssertEqual(KeyProvider.soniox.result(status: 200, data: speech), .accepted)
        XCTAssertNotEqual(KeyProvider.openRouter.result(status: 200, data: speech), .accepted)
        XCTAssertNotEqual(KeyProvider.soniox.result(status: 200, data: router), .accepted)
        for provider in KeyProvider.allCases {
            XCTAssertNotEqual(provider.result(status: 200, data: Data("Login".utf8)), .accepted)
            for code in [301, 401, 403, 429, 500] {
                let result = provider.result(status: code, data: Data("sensitive response".utf8))
                XCTAssertNotEqual(result, .accepted)
                XCTAssertFalse(result.message.contains("sensitive"))
            }
        }
    }
}
