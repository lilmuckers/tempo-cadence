import Foundation

/// A `fiftypifs://` link: a pointer from one app's item to another's (a Reprise meeting or
/// digest, a Cadence event, a Tempo task). Shape: `fiftypifs://<app>/<kind>/<id>[?query]`.
///
/// Provisional: the integration doc defines the final grammar; until then this only parses,
/// validates and builds links, and treats anything after the id as opaque.
public struct FiftyPIFSLink: Hashable, Sendable, Codable, CustomStringConvertible {
    public static let scheme = "fiftypifs"

    public enum App: String, Sendable, Codable, CaseIterable {
        case tempo, cadence, reprise
    }

    public var app: App
    public var kind: String
    public var id: String
    public var query: [URLQueryItem]

    public init(app: App, kind: String, id: String, query: [URLQueryItem] = []) {
        self.app = app
        self.kind = kind
        self.id = id
        self.query = query
    }

    public init?(_ string: String) {
        guard let c = URLComponents(string: string), c.scheme == Self.scheme,
              let host = c.host, let app = App(rawValue: host.lowercased()) else { return nil }
        let parts = c.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        self.init(app: app, kind: parts[0], id: parts[1...].joined(separator: "/"), query: c.queryItems ?? [])
    }

    public var url: URL {
        var c = URLComponents()
        c.scheme = Self.scheme
        c.host = app.rawValue
        c.path = "/\(kind)/\(id)"
        if !query.isEmpty { c.queryItems = query }
        return c.url!
    }

    public var description: String { url.absoluteString }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let link = FiftyPIFSLink(s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a fiftypifs:// link: \(s)"))
        }
        self = link
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }
}
