import XCTest
@testable import HookParsing

final class HTTPRequestParseTests: XCTestCase {
    private func raw(_ s: String) -> Data { Data(s.utf8) }

    private func post(_ body: String, path: String = "/claude", extraHeaders: String = "") -> Data {
        raw("POST \(path) HTTP/1.1\r\nHost: 127.0.0.1:48765\r\nContent-Type: application/json\r\n"
            + extraHeaders
            + "Content-Length: \(Data(body.utf8).count)\r\n\r\n\(body)")
    }

    // MARK: Temel ayrıştırma

    func testParsesCompletePost() throws {
        let body = #"{"session_id":"s1","hook_event_name":"Stop"}"#
        let req = try XCTUnwrap(HTTPRequest.parse(post(body)))
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.path, "/claude")
        XCTAssertEqual(req.body, Data(body.utf8))
        XCTAssertEqual(req.headers["content-type"], "application/json")
    }

    func testGetWithoutBodyAndQuery() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("GET /snapshot?view=claude HTTP/1.1\r\nHost: x\r\n\r\n")))
        XCTAssertEqual(req.method, "GET")
        XCTAssertEqual(req.path, "/snapshot?view=claude")
        XCTAssertTrue(req.body.isEmpty)
    }

    func testHeaderNamesAreLowercasedAndValuesTrimmed() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(post("{}", extraHeaders:
            "X-Claude-Config-Dir:   /Users/t/.claude-is  \r\nX-HOST-BUNDLE:com.googlecode.iterm2\r\n")))
        XCTAssertEqual(req.headers["x-claude-config-dir"], "/Users/t/.claude-is")
        XCTAssertEqual(req.headers["x-host-bundle"], "com.googlecode.iterm2")
    }

    func testHeaderValueMayContainColon() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("GET / HTTP/1.1\r\nHost: 127.0.0.1:48765\r\n\r\n")))
        XCTAssertEqual(req.headers["host"], "127.0.0.1:48765")
    }

    func testEmptyHeaderValueIsKept() throws {
        // Hook betiği boş X-Agent / X-Host-Bundle gönderebilir.
        let req = try XCTUnwrap(HTTPRequest.parse(post("{}", extraHeaders: "X-Agent: \r\nX-Host-Bundle:\r\n")))
        XCTAssertEqual(req.headers["x-agent"], "")
        XCTAssertEqual(req.headers["x-host-bundle"], "")
    }

    func testUTF8Body() throws {
        let body = #"{"message":"İzin gerekiyor: çğüşöı 🎉"}"#
        let req = try XCTUnwrap(HTTPRequest.parse(post(body)))
        XCTAssertEqual(String(data: req.body, encoding: .utf8), body)
    }

    // MARK: Parça parça gelen veri (TCP)

    func testIncompleteHeadersReturnNil() {
        XCTAssertNil(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length: 2\r\n")))
    }

    func testIncompleteBodyReturnsNilUntilAllBytesArrive() throws {
        let full = post(#"{"session_id":"abc"}"#)
        // Her bayt sınırında: tam veri gelene kadar nil, sonra istek.
        for cut in 0..<full.count {
            XCTAssertNil(HTTPRequest.parse(full.prefix(cut)), "cut at \(cut)")
        }
        XCTAssertNotNil(HTTPRequest.parse(full))
    }

    func testIncrementalAppendLikeReceiveLoop() throws {
        let full = post(#"{"session_id":"abc","hook_event_name":"Stop"}"#)
        var buf = Data()
        var parsed: HTTPRequest?
        var offset = 0
        // receive() döngüsü gibi 7 baytlık parçalarla ekle.
        while parsed == nil && offset < full.count {
            let end = min(offset + 7, full.count)
            buf.append(full[offset..<end])
            offset = end
            parsed = HTTPRequest.parse(buf)
        }
        XCTAssertEqual(offset, full.count)
        XCTAssertEqual(parsed?.body, Data(#"{"session_id":"abc","hook_event_name":"Stop"}"#.utf8))
    }

    func testSeparatorSplitAcrossChunks() {
        let a = raw("GET /status HTTP/1.1\r\nHost: x\r\n\r")
        XCTAssertNil(HTTPRequest.parse(a))
        var b = a; b.append(raw("\n"))
        XCTAssertNotNil(HTTPRequest.parse(b))
    }

    // MARK: Content-Length

    func testMissingContentLengthMeansEmptyBody() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nHost: x\r\n\r\n{\"a\":1}")))
        XCTAssertTrue(req.body.isEmpty)
    }

    func testExtraBytesAfterContentLengthAreIgnored() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length: 2\r\n\r\n{}GARBAGE")))
        XCTAssertEqual(req.body, Data("{}".utf8))
    }

    func testContentLengthIsByteCountNotCharacterCount() throws {
        let body = "ğü"  // 2 karakter, 4 bayt
        XCTAssertNil(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length: 4\r\n\r\nğ")))
        let req = try XCTUnwrap(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length: 4\r\n\r\n\(body)")))
        XCTAssertEqual(String(data: req.body, encoding: .utf8), body)
    }

    func testContentLengthHeaderIsCaseInsensitive() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\ncontent-LENGTH: 2\r\n\r\n{}")))
        XCTAssertEqual(req.body, Data("{}".utf8))
    }

    func testContentLengthWithSurroundingSpaces() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length:   2  \r\n\r\n{}")))
        XCTAssertEqual(req.body, Data("{}".utf8))
    }

    func testNonNumericContentLengthFallsBackToEmptyBody() throws {
        // Mevcut davranış: sayı değilse 0 sayılır.
        let req = try XCTUnwrap(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length: abc\r\n\r\n{}")))
        XCTAssertTrue(req.body.isEmpty)
    }

    func testNegativeContentLengthDoesNotCrash() {
        // Düzeltmeden önce bodyStart..<(bodyStart - 5) aralığı çökertirdi.
        XCTAssertNil(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length: -5\r\n\r\n{}")))
    }

    func testZeroContentLength() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("POST /claude HTTP/1.1\r\nContent-Length: 0\r\n\r\n")))
        XCTAssertTrue(req.body.isEmpty)
    }

    // MARK: Transfer-Encoding: chunked (desteklenmiyor)

    func testChunkedBodyIsNotDecoded() throws {
        // Ayrıştırıcı chunked kodlamayı bilmez: Content-Length yoksa gövde boş kalır
        // ve olay sessizce düşer. Hook betiği curl --data-binary ile Content-Length
        // gönderdiği için bugün sorun değil; bu test davranışı belgeler.
        let data = raw("POST /claude HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"
                       + "7\r\n{\"a\":1}\r\n0\r\n\r\n")
        let req = try XCTUnwrap(HTTPRequest.parse(data))
        XCTAssertEqual(req.headers["transfer-encoding"], "chunked")
        XCTAssertTrue(req.body.isEmpty)
    }

    // MARK: Bozuk istekler

    func testRequestLineWithoutPathReturnsNil() {
        XCTAssertNil(HTTPRequest.parse(raw("GARBAGE\r\n\r\n")))
    }

    func testHeaderLineWithoutColonIsSkipped() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("GET /status HTTP/1.1\r\nnot-a-header\r\nA: b\r\n\r\n")))
        XCTAssertEqual(req.headers, ["a": "b"])
    }

    func testNonUTF8HeadReturnsNil() {
        var data = Data("GET /".utf8)
        data.append(contentsOf: [0xFF, 0xFE])
        data.append(Data(" HTTP/1.1\r\n\r\n".utf8))
        XCTAssertNil(HTTPRequest.parse(data))
    }

    func testDuplicateHeaderLastWins() throws {
        let req = try XCTUnwrap(HTTPRequest.parse(raw("GET / HTTP/1.1\r\nX-Agent: claude\r\nX-Agent: codex\r\n\r\n")))
        XCTAssertEqual(req.headers["x-agent"], "codex")
    }
}
