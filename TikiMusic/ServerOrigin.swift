import Foundation

struct ServerOrigin: Equatable {
    let url: URL

    enum ValidationError: LocalizedError {
        case invalidAddress

        var errorDescription: String? {
            "Enter the HTTPS address of your Tiki server, without a username or password."
        }
    }

    init(_ address: String) throws {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.port.map({ (1...65535).contains($0) }) ?? true
        else { throw ValidationError.invalidAddress }

        components.scheme = "https"
        components.host = host.lowercased()
        if components.port == 443 { components.port = nil }
        components.path = ""
        components.query = nil
        components.fragment = nil
        guard let normalized = components.url else {
            throw ValidationError.invalidAddress
        }
        url = normalized
    }

    var musicURL: URL { url.appendingPathComponent("music") }

    func contains(_ candidate: URL) -> Bool {
        candidate.scheme?.lowercased() == "https"
            && candidate.host?.lowercased() == url.host?.lowercased()
            && (candidate.port ?? 443) == (url.port ?? 443)
            && candidate.user == nil && candidate.password == nil
    }
}
