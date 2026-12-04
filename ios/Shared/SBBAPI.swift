import Foundation

/// Errors surfaced by the SBB API client.
public indirect enum SBBAPIError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL
    case invalidResponse
    case transport(URLError.Code)
    case httpStatus(Int)
    case decoding
    case exhausted(attempts: Int, last: SBBAPIError)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The request URL is invalid."
        case .invalidResponse:
            return "The server returned an unexpected response."
        case .transport(let code):
            return URLError(code).localizedDescription
        case .httpStatus(let status):
            return "The server returned HTTP \(status)."
        case .decoding:
            return "The server response could not be decoded."
        case .exhausted(let attempts, let last):
            return "After \(attempts) attempts: \(last.localizedDescription)"
        }
    }
}

/// Client for the transport.opendata.ch locations and stationboard endpoints.
///
/// Mirrors the Go CLI's networking contract: a 15 s timeout per attempt, three
/// attempts with 500 ms / 1 s backoff on network and 5xx errors, and no retry
/// on 4xx responses or malformed JSON.
public struct SBBAPI: Sendable {
    public static let defaultLocationsURL = "https://transport.opendata.ch/v1/locations"
    public static let defaultStationboardURL = "https://transport.opendata.ch/v1/stationboard"

    static let requestTimeout: TimeInterval = 15
    static let defaultMaxAttempts = 3
    static let defaultRetryBaseDelay: Duration = .milliseconds(500)
    static let maxResponseSize = 1_048_576

    private let session: URLSession
    private let locationsURL: String
    private let stationboardURL: String
    private let maxAttempts: Int
    private let retryBaseDelay: Duration
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(session: URLSession = .shared) {
        self.init(
            session: session,
            locationsURL: Self.defaultLocationsURL,
            stationboardURL: Self.defaultStationboardURL,
            maxAttempts: Self.defaultMaxAttempts,
            retryBaseDelay: Self.defaultRetryBaseDelay,
            sleep: { try await Task.sleep(for: $0) }
        )
    }

    /// Injection point used by the URLProtocol-stub tests.
    init(
        session: URLSession,
        locationsURL: String,
        stationboardURL: String,
        maxAttempts: Int,
        retryBaseDelay: Duration,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        precondition(maxAttempts > 0, "maxAttempts must be positive")
        self.session = session
        self.locationsURL = locationsURL
        self.stationboardURL = stationboardURL
        self.maxAttempts = maxAttempts
        self.retryBaseDelay = retryBaseDelay
        self.sleep = sleep
    }

    /// Searches for stations matching `query`, dropping entries without an id
    /// or name the same way the Go client does.
    public func stations(matching query: String) async throws -> [StationMatch] {
        let url = try url(
            endpoint: locationsURL,
            queryItems: [
                URLQueryItem(name: "query", value: query),
                URLQueryItem(name: "type", value: "station"),
            ]
        )

        let response: LocationsResponse = try await fetch(url)
        return response.stations.filter { !$0.id.isEmpty && !$0.name.isEmpty }
    }

    /// Fetches the next departures for a station.
    public func departures(stationID: String, limit: Int = 10) async throws -> [Departure] {
        let url = try url(
            endpoint: stationboardURL,
            queryItems: [
                URLQueryItem(name: "station", value: stationID),
                URLQueryItem(name: "limit", value: String(limit)),
            ]
        )

        let response: StationboardResponse = try await fetch(url)
        return response.stationboard
    }

    private func url(endpoint: String, queryItems: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(string: endpoint) else {
            throw SBBAPIError.invalidURL
        }

        components.queryItems = (components.queryItems ?? []) + queryItems
        guard let url = components.url else {
            throw SBBAPIError.invalidURL
        }
        return url
    }

    private func fetch<Response: Decodable>(_ url: URL) async throws -> Response {
        var lastError: SBBAPIError?

        for attempt in 1...maxAttempts {
            do {
                try Task.checkCancellation()
                return try await perform(url)
            } catch let error as SBBAPIError {
                guard isRetryable(error) else {
                    throw error
                }
                lastError = error

                if attempt == maxAttempts {
                    break
                }

                let delay = retryBaseDelay * (1 << (attempt - 1))
                if delay > .zero {
                    try await sleep(delay)
                }
            }
        }

        guard let lastError else {
            throw SBBAPIError.invalidURL
        }
        throw SBBAPIError.exhausted(attempts: maxAttempts, last: lastError)
    }

    private func perform<Response: Decodable>(_ url: URL) async throws -> Response {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = Self.requestTimeout

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            if let error = error as? URLError {
                throw SBBAPIError.transport(error.code)
            }
            throw SBBAPIError.transport(.unknown)
        }

        guard let http = response as? HTTPURLResponse else {
            throw SBBAPIError.invalidResponse
        }
        guard http.statusCode == 200 else {
            throw SBBAPIError.httpStatus(http.statusCode)
        }
        guard data.count <= Self.maxResponseSize else {
            throw SBBAPIError.decoding
        }

        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw SBBAPIError.decoding
        }
    }

    private func isRetryable(_ error: SBBAPIError) -> Bool {
        switch error {
        case .transport:
            return true
        case .httpStatus(let status):
            return status >= 500
        case .invalidURL, .invalidResponse, .decoding, .exhausted:
            return false
        }
    }
}
