import Foundation

enum RawTokenTests {
    // A synthetic, non-verifiable fixture with an unpadded URL-safe signature.
    private static func fixture(expires: Int) -> String {
        func encode(_ bytes: Data) -> String {
            bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        let header = Data(#"{"alg":"RS256","typ":"JWT"}"#.utf8)
        let payload = Data(#"{"exp":\#(expires)}"#.utf8)
        return [header, payload, Data([251, 255, 0, 14])].map(encode).joined(separator: ".")
    }

    static func run() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RawTokenProtocol.self]
        let transport = URLSession(configuration: config)
        defer { transport.invalidateAndCancel() }
        let client = GarminClient(transport: transport)
        let mock = RawTokenProtocol.mock
        let now = Int(Date.now.timeIntervalSince1970)
        mock.reset(fixture(expires: now + 7200))
        for initial in [true, false] {
            let summary = try await client.fetch(key: mock.key, streets: false, forceNew: initial)
            precondition(summary.last?.pace == "8:00" && summary.total == 1)
            precondition(summary.track?.count == 3)
        }
        precondition(mock.counts == (1, 2, 1), "Expected one exchange, two searches and one route")

        mock.reset(fixture(expires: now + 7200), duplicateRun: true)
        do {
            _ = try await client.fetch(key: mock.key, streets: false, forceNew: true)
            preconditionFailure("Accepted a repeated activity ID on the first page")
        } catch Failure.incomplete {
            precondition(mock.counts == (1, 1, 0), "Expected rejection before fetching a route")
        }

        for invalid in ["<html>Unavailable</html>", "not-a-token", "bad.payload.here", fixture(expires: now - 3600)] {
            mock.reset(invalid, allowGET: false)
            do {
                _ = try await client.fetch(key: mock.key, streets: false, forceNew: true)
                preconditionFailure("Accepted an invalid raw token")
            } catch {
                precondition(mock.counts == (1, 0, 0), "Unexpected requests after token rejection")
            }
        }
        print("PASS raw text JWT, request headers, activity pagination, token reuse and invalid token rejection")
    }
}

private final class RawTokenProtocol: URLProtocol {
    final class Mock: @unchecked Sendable {
        let key = UUID().uuidString
        private let lock = NSLock()
        private var token = ""
        private var allowGET = false
        private var duplicateRun = false
        private var calls = (0, 0, 0)
        var counts: (Int, Int, Int) { lock.withLock { calls } }

        func reset(_ raw: String, allowGET: Bool = true, duplicateRun: Bool = false) {
            lock.withLock {
                token = raw
                self.allowGET = allowGET
                self.duplicateRun = duplicateRun
                calls = (0, 0, 0)
            }
        }

        func reply(_ request: URLRequest) -> (Int, String, Data) {
            lock.withLock {
                let url = request.url!
                precondition(url.scheme == "https" && url.host == "personal.connectapi.garmin.com")
                let auth = request.value(forHTTPHeaderField: "Authorization")
                let accept = request.value(forHTTPHeaderField: "Accept")
                if url.path == "/personalapitoken-service/personal-api/personal-api-key/token" {
                    calls.0 += 1
                    precondition(request.httpMethod == "POST" && auth == "ApiKey " + key && accept == "*/*")
                    return (200, "text/plain", Data(" \t\(token)\r\n".utf8))
                }
                precondition(allowGET, "Issued a GET with an invalid token")
                precondition(request.httpMethod == "GET" && auth == "Bearer " + token)
                if url.path == "/download-service/files/activity/42" {
                    calls.2 += 1
                    precondition(accept?.contains("application/x-zip-compressed") == true)
                    return (200, "application/x-zip-compressed", FixtureProtocol.archive)
                }
                precondition(accept == "application/json")
                if url.path == "/activitylist-service/activities/search/activities" {
                    calls.1 += 1
                    let params = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
                    precondition(params.contains(URLQueryItem(name: "start", value: "0")))
                    precondition(params.contains(URLQueryItem(name: "activityType", value: "running")))
                    let day = params.first { $0.name == "endDate" }!.value!
                    let run = #"{"startTimeLocal":"\#(day) 00:00:00","distance":1609.344,"duration":480,"activityId":42}"#
                    let json = duplicateRun ? "[\(run),\(run)]" : "[\(run)]"
                    return (200, "application/json", Data(json.utf8))
                }
                return (204, "application/json", Data())
            }
        }
    }

    static let mock = Mock()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let (status, type, data) = Self.mock.reply(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                       headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
