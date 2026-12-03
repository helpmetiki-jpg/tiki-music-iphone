import Foundation

@main
struct ServerOriginChecks {
    static func main() throws {
        let origin = try ServerOrigin("  https://EXAMPLE.com:443/some-path?token=ignored#fragment  ")
        precondition(origin.url.absoluteString == "https://example.com")
        precondition(origin.musicURL.absoluteString == "https://example.com/music")
        precondition(origin.contains(URL(string: "https://example.com/music?q=track")!))
        precondition(origin.contains(URL(string: "https://EXAMPLE.com:443/")!))
        precondition(!origin.contains(URL(string: "http://example.com/")!))
        precondition(!origin.contains(URL(string: "https://other.example.com/")!))
        precondition(!origin.contains(URL(string: "https://example.com:444/")!))
        precondition(!origin.contains(URL(string: "https://user:secret@example.com/")!))
        let customPort = try ServerOrigin("https://example.com:8443")
        precondition(customPort.contains(URL(string: "https://example.com:8443/music")!))
        precondition(!customPort.contains(URL(string: "https://example.com/music")!))
        for bad in ["", "example.com", "http://example.com", "javascript:alert(1)",
                    "https://user:secret@example.com", "https://example.com:0"] {
            do {
                _ = try ServerOrigin(bad)
                fatalError("Accepted an invalid server origin")
            } catch is ServerOrigin.ValidationError {}
        }
        print("Server origin checks passed")
    }
}
