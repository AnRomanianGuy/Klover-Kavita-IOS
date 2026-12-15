import Foundation

enum Loadable<Value> {
    case loading
    case ready(Value)
    case failed(Error)

    var value: Value? {
        if case .ready(let value) = self { return value }
        return nil
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

// Runs the work and folds the outcome into a Loadable; cancellation is rethrown so a replaced load never shows as failed.
func loadable<T>(_ work: () async throws -> T) async throws -> Loadable<T> {
    do { return .ready(try await work()) } catch is CancellationError { throw CancellationError() } catch { return .failed(error) }
}

func describe(_ error: Error) -> String {
    switch error as? KavitaError {
    case .transport: String(localized: "Can't reach the server.")
    case .http(let code) where code == 401: String(localized: "You were signed out.")
    case .http(let code): String(localized: "The server answered with an error (\(code)).")
    case .decoding, .notKavita: String(localized: "The server's answer wasn't what Klover expected.")
    case .notSignedIn: String(localized: "Not signed in.")
    case nil: error.localizedDescription
    }
}
