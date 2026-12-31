import Foundation

enum PromptToolNetwork {
    /// Freeze the destination before approval and never follow redirects or send stored credentials.
    static func fetch(_ kind: PromptTool, _ query: String, _ settings: PromptToolSettings,
                      _ approve: PromptApproval) async throws -> String {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PromptToolError("Supply a search query.")
        }
        let denied = PromptToolError("Request declined.")
        if kind == .custom {
            let url = try settings.bridge.validatedEndpointURL()
            let data = try JSONEncoder().encode(["query": query])
            guard await approve(url.absoluteString, query) else { throw denied }
            try Task.checkCancellation()
            return try await EvaluationLocalHTTPToolClient().post(body: data, to: url)
        }
        guard kind == .web, let url = newsURL(query) else { throw PromptToolError("Invalid news request.") }
        guard await approve("https://news.google.com/rss/search", query) else { throw denied }
        try Task.checkCancellation()
        let session = EvaluationHTTPPolicy.isolatedSession(timeout: 15)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw PromptToolError("News search unavailable.") }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw PromptToolError("News response too large.") }
            data.append(byte)
        }
        return try Headlines.parse(data)
    }

    /// Preserve the exact approved topic and select a fixed edition without sharing location.
    static func newsURL(_ query: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "news.google.com"
        components.path = "/rss/search"
        // Request an explicit edition to avoid the locale-selection redirect.
        components.queryItems = [.init(name: "q", value: query), .init(name: "hl", value: "en-GB"),
                                 .init(name: "gl", value: "GB"), .init(name: "ceid", value: "GB:en")]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// Collect plain headline text only, ignoring embedded links and HTML descriptions.
    final class Headlines: NSObject, XMLParserDelegate {
        private var inItem = false
        private var title: String?
        private var lines = [String]()
        private var rss = false

        /// Refuse malformed feeds and external entities.
        static func parse(_ data: Data) throws -> String {
            let reader = Headlines()
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false
            parser.delegate = reader
            guard parser.parse(), reader.rss else { throw PromptToolError("Unexpected news format.") }
            return LivePromptTools.results(reader.lines)
        }

        /// Only item titles are relevant to the summary.
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            if name == "rss" { rss = true }
            if name == "item" { inItem = true }
            if name == "title" && inItem && lines.count < 10 { title = "" }
        }

        /// Accumulate split text callbacks.
        func parser(_ parser: XMLParser, foundCharacters string: String) { title?.append(string) }

        /// Accept literal titles from feeds using CDATA.
        func parser(_ parser: XMLParser, foundCDATA data: Data) { title?.append(String(decoding: data, as: UTF8.self)) }

        /// End each headline before processing the rest of the item.
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "title", let title { lines.append(title); self.title = nil }
            if name == "item" { inItem = false }
        }
    }
}
