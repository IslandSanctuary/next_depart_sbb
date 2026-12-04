import Foundation
import XCTest

/// A `URLProtocol` stub that serves scripted responses and records the
/// requests it saw. Used instead of the live API in every test.
final class URLProtocolStub: URLProtocol {
    enum Response {
        case success(statusCode: Int, body: Data)
        case failure(URLError)
    }

    private static let lock = NSLock()
    private static var queuedResponses: [Response] = []
    private static var recordedRequests: [URLRequest] = []

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        queuedResponses = []
        recordedRequests = []
    }

    static func enqueue(statusCode: Int = 200, data: Data = Data()) {
        enqueue(.success(statusCode: statusCode, body: data))
    }

    static func enqueue(failure: URLError) {
        enqueue(.failure(failure))
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    private static func enqueue(_ response: Response) {
        lock.lock()
        defer { lock.unlock() }
        queuedResponses.append(response)
    }

    private static func nextResponse(for request: URLRequest) -> Response {
        lock.lock()
        defer { lock.unlock() }
        recordedRequests.append(request)
        guard !queuedResponses.isEmpty else {
            return .failure(URLError(.resourceUnavailable))
        }
        return queuedResponses.removeFirst()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        switch Self.nextResponse(for: request) {
        case .success(let statusCode, let body):
            guard let url = request.url,
                  let response = HTTPURLResponse(
                    url: url,
                    statusCode: statusCode,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                  ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }

            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)

        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

/// Records the retry delays passed to the injected sleeper.
final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedDelays: [Duration] = []

    func record(_ delay: Duration) {
        lock.lock()
        defer { lock.unlock() }
        storedDelays.append(delay)
    }

    var delays: [Duration] {
        lock.lock()
        defer { lock.unlock() }
        return storedDelays
    }
}

/// An async gate that ignores task cancellation, so a test can cancel a task
/// and then release it into the API call.
actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen {
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        for waiter in waiters {
            waiter.resume()
        }
        waiters.removeAll()
    }
}

extension XCTestCase {
    /// Returns the components of the first request the stub recorded and
    /// asserts its path.
    func requestComponents(
        path: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> URLComponents {
        let request = try XCTUnwrap(URLProtocolStub.requests.first, file: file, line: line)
        let url = try XCTUnwrap(request.url, file: file, line: line)
        let components = try XCTUnwrap(
            URLComponents(url: url, resolvingAgainstBaseURL: false),
            file: file,
            line: line
        )
        XCTAssertEqual(components.path, path, file: file, line: line)
        return components
    }

    func queryValue(_ name: String, in components: URLComponents) -> String? {
        components.queryItems?.first(where: { $0.name == name })?.value
    }
}

/// Loads JSON fixtures from the test bundle.
enum Fixtures {
    static func data(_ name: String) throws -> Data {
        let bundle = Bundle(for: FixtureBundleToken.self)
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw FixtureError.missing(name)
        }
        return try Data(contentsOf: url)
    }

    enum FixtureError: Error {
        case missing(String)
    }

    private final class FixtureBundleToken {}
}
