import Foundation

nonisolated enum KavitaError: Error, Sendable {
    case notSignedIn
    case http(Int)
    case notKavita
    case transport(URLError)
    case decoding

    var isConnectionProblem: Bool {
        if case .transport = self { return true }
        return false
    }
}

nonisolated enum KavitaJSON {
    static let decoder = JSONDecoder()
    static let encoder = JSONEncoder()
}

nonisolated enum RefreshOutcome: Sendable {
    case renewed(UserDto)
    // the server said no to every way of getting a new token: the session is over
    case rejected
    // the server couldn't be asked (offline, timeout, 5xx): fail this request but keep the session
    case unavailable
}

nonisolated let pluginName = "Klover"

// All Kavita traffic. Paths resolve against the signed-in server and carry its bearer token. A 401 swaps the refresh
// token for a new JWT (or re-authenticates with the API key) and retries once; failing for good signs the user out.
actor KavitaClient {
    private(set) var session: Session?
    private let http: URLSession
    private var refreshing: Task<RefreshOutcome, Never>?

    // called after the tokens change or the session ends, so the app can persist and publish it
    private var onSessionChange: (@Sendable (Session?) -> Void)?

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60 // the server extracts archives on first page request
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 8
        DemoURLProtocol.install(in: config)
        http = URLSession(configuration: config)
    }

    func setSession(_ session: Session?) { self.session = session }

    func observeSession(_ handler: @escaping @Sendable (Session?) -> Void) { onSessionChange = handler }

    // MARK: sign in (absolute URLs, no session needed)

    func login(base: String, username: String, password: String, timeout: TimeInterval) async throws -> UserDto {
        let url = URL(string: "\(base)/api/Account/login")!
        return try await probe(url, body: LoginRequest(username: username, password: password), timeout: timeout)
    }

    func pluginAuthenticate(base: String, apiKey: String, timeout: TimeInterval) async throws -> UserDto {
        let url = URL(string: "\(base)/api/Plugin/authenticate?apiKey=\(apiKey.urlEncoded)&pluginName=\(pluginName)")!
        return try await probe(url, body: Optional<LoginRequest>.none, timeout: timeout)
    }

    private func probe<B: Encodable>(_ url: URL, body: B?, timeout: TimeInterval) async throws -> UserDto {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        if let body {
            request.httpBody = try KavitaJSON.encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await perform(request)
        guard (200..<300).contains(response.statusCode) else { throw KavitaError.http(response.statusCode) }
        do { return try KavitaJSON.decoder.decode(UserDto.self, from: data) } catch { throw KavitaError.notKavita }
    }

    // MARK: requests

    struct Reply: Sendable {
        let data: Data
        let response: HTTPURLResponse
    }

    func get<T: Decodable & Sendable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        try decode(try await send(path, method: "GET", query: query).data)
    }

    func post<T: Decodable & Sendable, B: Encodable & Sendable>(
        _ path: String, _ body: B, _ query: [String: String] = [:],
    ) async throws -> T {
        try decode(try await send(path, method: "POST", query: query, body: try KavitaJSON.encoder.encode(body)).data)
    }

    func postQuery(_ path: String, _ query: [String: String] = [:]) async throws -> Reply {
        try await send(path, method: "POST", query: query)
    }

    func post<B: Encodable & Sendable>(_ path: String, _ body: B, _ query: [String: String] = [:]) async throws -> Reply {
        try await send(path, method: "POST", query: query, body: try KavitaJSON.encoder.encode(body))
    }

    func raw(_ path: String, _ query: [String: String] = [:], accept: String? = nil) async throws -> Reply {
        try await send(path, method: "GET", query: query, accept: accept)
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        // endpoints that answer 204/empty for "nothing" decode as an empty collection/object where possible
        do { return try KavitaJSON.decoder.decode(T.self, from: data) } catch { throw KavitaError.decoding }
    }

    private func send(
        _ path: String, method: String, query: [String: String], body: Data? = nil, accept: String? = nil,
    ) async throws -> Reply {
        guard let current = session else { throw KavitaError.notSignedIn }
        var request = try build(current, path: path, method: method, query: query, body: body, accept: accept)
        var (data, response) = try await perform(request)

        if response.statusCode == 401 {
            let sentToken = current.token
            switch await renewSession(afterRejecting: sentToken) {
            case .renewed(let user):
                request.setValue("Bearer \(user.token)", forHTTPHeaderField: "Authorization")
                (data, response) = try await perform(request)
            case .rejected:
                signOut()
                throw KavitaError.http(401)
            case .unavailable:
                throw KavitaError.http(401)
            }
        }
        guard (200..<300).contains(response.statusCode) else { throw KavitaError.http(response.statusCode) }
        return Reply(data: data, response: response)
    }

    private func build(
        _ session: Session, path: String, method: String, query: [String: String], body: Data?, accept: String?,
    ) throws -> URLRequest {
        guard var components = URLComponents(string: session.serverUrl + "/" + path) else { throw KavitaError.notSignedIn }
        if !query.isEmpty {
            components.percentEncodedQueryItems = query.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value.urlEncoded) }
        }
        guard let url = components.url else { throw KavitaError.notSignedIn }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(session.token)", forHTTPHeaderField: "Authorization")
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await http.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw KavitaError.notKavita }
            if http.statusCode >= 400 { ProblemLog.shared.note("\(ProblemLog.describe(request)) answered \(http.statusCode)") }
            return (data, http)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            ProblemLog.shared.note("\(ProblemLog.describe(request)) failed: \(ProblemLog.name(of: error))")
            throw KavitaError.transport(error)
        }
    }

    // MARK: token refresh

    // One refresh at a time: concurrent 401s wait for the same answer instead of burning the refresh token twice.
    private func renewSession(afterRejecting sentToken: String) async -> RefreshOutcome {
        // another request already refreshed while this one was in flight
        if let now = session, now.token != sentToken { return .renewed(UserDto(token: now.token, refreshToken: now.refreshToken)) }
        if let refreshing { return await refreshing.value }
        guard let session else { return .rejected }
        let task = Task { await self.refresh(session) }
        refreshing = task
        let outcome = await task.value
        refreshing = nil
        if case .renewed(let user) = outcome, var updated = self.session {
            updated.token = user.token
            if let refresh = user.refreshToken { updated.refreshToken = refresh }
            self.session = updated
            onSessionChange?(updated)
        }
        return outcome
    }

    private enum Attempt { case renewed(UserDto), refused, failed }

    private func refresh(_ session: Session) async -> RefreshOutcome {
        var failed = false
        var attempts: [() async -> Attempt] = []
        if let refreshToken = session.refreshToken {
            attempts.append { await self.tryRefreshToken(session, refreshToken) }
        }
        if !session.apiKey.isEmpty {
            attempts.append { await self.tryPlugin(session) }
        }
        for attempt in attempts {
            switch await attempt() {
            case .renewed(let user): return .renewed(user)
            case .refused: break
            case .failed: failed = true
            }
        }
        // no try at all (no refresh token and no key) is as rejected as it gets: there is nothing to renew with
        return failed ? .unavailable : .rejected
    }

    private func tryRefreshToken(_ session: Session, _ refreshToken: String) async -> Attempt {
        guard let url = URL(string: "\(session.serverUrl)/api/Account/refresh-token") else { return .failed }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? KavitaJSON.encoder.encode(TokenRequest(token: session.token, refreshToken: refreshToken))
        return await attempt(request) { data in
            let tokens = try KavitaJSON.decoder.decode(TokenRequest.self, from: data)
            return UserDto(token: tokens.token, refreshToken: tokens.refreshToken)
        }
    }

    private func tryPlugin(_ session: Session) async -> Attempt {
        guard let url = URL(string: "\(session.serverUrl)/api/Plugin/authenticate?apiKey=\(session.apiKey.urlEncoded)&pluginName=\(pluginName)") else {
            return .failed
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        return await attempt(request) { try KavitaJSON.decoder.decode(UserDto.self, from: $0) }
    }

    private func attempt(_ request: URLRequest, parse: (Data) throws -> UserDto) async -> Attempt {
        do {
            let (data, response) = try await perform(request)
            if (200..<300).contains(response.statusCode) {
                guard let user = try? parse(data), !user.token.isEmpty else { return .failed }
                return .renewed(user)
            }
            // 4xx: the server understood and refused; a 5xx or a proxy's error page says nothing about the login
            return (400..<500).contains(response.statusCode) ? .refused : .failed
        } catch {
            return .failed
        }
    }

    private func signOut() {
        session = nil
        onSessionChange?(nil)
    }
}
