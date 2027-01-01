import Foundation

/// Release metadata retrieved from the GitHub Releases API.
struct GitHubReleaseInfo: Equatable, Sendable {
    let tagName: String
    let version: String
    let title: String
    let body: String
    let releasePageURL: URL
    let publishedAt: String?

    static let latestAPIURL = URL(string: "https://api.github.com/repos/creatorjosephkr/damda/releases/latest")!
    static let defaultReleasesURL = URL(string: "https://github.com/creatorjosephkr/damda/releases/latest")!
    static let developerBlogDownloadURL = URL(string: "https://blog.naver.com/josephk1010/224504820044")!
}

enum GitHubUpdateChecker {
    private struct APIResponse: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String?
        let published_at: String?
        let draft: Bool?
        let prerelease: Bool?
    }

    static func currentAppVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
    }

    /// Fetches the latest non-draft, non-prerelease GitHub release.
    static func fetchLatestRelease(session: URLSession = .shared) async throws -> GitHubReleaseInfo {
        var request = URLRequest(url: GitHubReleaseInfo.latestAPIURL)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("damda/\(currentAppVersion())", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
        let normalizedVersion = normalizeVersion(decoded.tag_name)
        let pageURL = decoded.html_url.flatMap(URL.init(string:)) ?? GitHubReleaseInfo.defaultReleasesURL
        let title = (decoded.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "담다 (damda) \(decoded.tag_name)"

        return GitHubReleaseInfo(
            tagName: decoded.tag_name,
            version: normalizedVersion,
            title: title,
            body: decoded.body ?? "",
            releasePageURL: pageURL,
            publishedAt: decoded.published_at
        )
    }

    /// Returns `true` if `remote` is strictly newer than `current` using numeric semantic version comparison.
    static func isNewerVersion(_ remote: String, than current: String) -> Bool {
        let rParts = versionComponents(remote)
        let cParts = versionComponents(current)
        let count = max(rParts.count, cParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let c = i < cParts.count ? cParts[i] : 0
            if r != c {
                return r > c
            }
        }
        return false
    }

    static func normalizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    private static func versionComponents(_ raw: String) -> [Int] {
        let clean = normalizeVersion(raw).split(separator: "-").first.map(String.init) ?? ""
        return clean.split(separator: ".").map { Int($0) ?? 0 }
    }
}

/// Converts GitHub release notes containing Markdown and/or raw HTML tags into a styled HTML document
/// suitable for rendering in a lightweight read-only `WKWebView`.
enum ReleaseNotesHTMLRenderer {
    static func renderHTML(from markdown: String) -> String {
        let bodyHTML = convertMarkdownKeepingHTML(markdown)
        return """
        <!doctype html>
        <html lang="ko">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
          :root { color-scheme: light; }
          * { box-sizing: border-box; }
          body {
            margin: 0;
            padding: 14px 16px;
            font-family: -apple-system, BlinkMacSystemFont, "Apple SD Gothic Neo", "SF Pro Text", sans-serif;
            font-size: 13px;
            line-height: 1.55;
            color: #1d1d1f;
            background: #f8f9fb;
            word-break: break-word;
          }
          h1, h2, h3, h4, h5, h6 {
            margin: 14px 0 6px;
            font-weight: 700;
            line-height: 1.3;
            color: #111827;
          }
          h1:first-child, h2:first-child, h3:first-child, p:first-child { margin-top: 0; }
          h1 { font-size: 17px; }
          h2 { font-size: 15px; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px; }
          h3 { font-size: 13.5px; }
          p { margin: 6px 0; }
          ul, ol { margin: 6px 0 8px 20px; padding: 0; }
          li { margin: 3px 0; }
          hr { border: 0; border-top: 1px solid #e5e7eb; margin: 12px 0; }
          a { color: #0a66c2; text-decoration: none; }
          a:hover { text-decoration: underline; }
          code {
            font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
            font-size: 12px;
            background: #ebedf0;
            padding: 1px 5px;
            border-radius: 4px;
          }
          pre {
            background: #1f2430;
            color: #f3f4f6;
            padding: 10px 12px;
            border-radius: 8px;
            overflow-x: auto;
            margin: 8px 0;
          }
          pre code {
            background: transparent;
            color: inherit;
            padding: 0;
          }
          blockquote {
            margin: 8px 0;
            padding: 4px 12px;
            border-left: 3px solid #cbd5e1;
            color: #4b5563;
            background: #f1f5f9;
            border-radius: 0 6px 6px 0;
          }
          strong { font-weight: 700; }
        </style>
        </head>
        <body>
        \(bodyHTML)
        </body>
        </html>
        """
    }

    private static func convertMarkdownKeepingHTML(_ source: String) -> String {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var output: [String] = []
        var inCodeBlock = false
        var codeBuffer: [String] = []
        var inUL = false
        var inOL = false

        func closeLists() {
            if inUL { output.append("</ul>"); inUL = false }
            if inOL { output.append("</ol>"); inOL = false }
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                closeLists()
                if inCodeBlock {
                    let escaped = escapeHTML(codeBuffer.joined(separator: "\n"))
                    output.append("<pre><code>\(escaped)</code></pre>")
                    codeBuffer.removeAll()
                    inCodeBlock = false
                } else {
                    inCodeBlock = true
                }
                continue
            }

            if inCodeBlock {
                codeBuffer.append(line)
                continue
            }

            if trimmed.isEmpty {
                closeLists()
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                closeLists()
                output.append("<hr>")
                continue
            }

            // Headings (# ... ######)
            if let headingMatch = trimmed.firstMatch(of: /^(#{1,6})\s+(.+)$/) {
                closeLists()
                let level = headingMatch.1.count
                let text = applyInlineMarkdown(String(headingMatch.2))
                output.append("<h\(level)>\(text)</h\(level)>")
                continue
            }

            // Blockquote
            if trimmed.hasPrefix("> ") {
                closeLists()
                let content = applyInlineMarkdown(String(trimmed.dropFirst(2)))
                output.append("<blockquote>\(content)</blockquote>")
                continue
            }

            // Unordered list (- / * / •)
            if let ulMatch = trimmed.firstMatch(of: /^[-*•]\s+(.+)$/) {
                if inOL { output.append("</ol>"); inOL = false }
                if !inUL { output.append("<ul>"); inUL = true }
                output.append("<li>\(applyInlineMarkdown(String(ulMatch.1)))</li>")
                continue
            }

            // Ordered list (1. ...)
            if let olMatch = trimmed.firstMatch(of: /^\d+\.\s+(.+)$/) {
                if inUL { output.append("</ul>"); inUL = false }
                if !inOL { output.append("<ol>"); inOL = true }
                output.append("<li>\(applyInlineMarkdown(String(olMatch.1)))</li>")
                continue
            }

            closeLists()

            // Preserve block-level raw HTML lines as-is
            if trimmed.hasPrefix("<") && trimmed.contains(">") {
                output.append(applyInlineMarkdown(line))
            } else {
                output.append("<p>\(applyInlineMarkdown(line))</p>")
            }
        }

        if inCodeBlock {
            output.append("<pre><code>\(escapeHTML(codeBuffer.joined(separator: "\n")))</code></pre>")
        }
        closeLists()
        return output.joined(separator: "\n")
    }

    private static func applyInlineMarkdown(_ text: String) -> String {
        var result = text

        // Inline code: `code` (escape inside backticks so HTML tags in code render literally)
        result = replaceRegex(in: result, pattern: #"`([^`]+)`"#) { groups in
            "<code>\(escapeHTML(groups[1]))</code>"
        }

        // Links: [label](url)
        result = replaceRegex(in: result, pattern: #"\[([^\]]+)\]\((https?://[^)\s]+)\)"#) { groups in
            "<a href=\"\(groups[2])\">\(groups[1])</a>"
        }

        // Bold: **text** or __text__
        result = replaceRegex(in: result, pattern: #"\*\*([^*]+)\*\*"#) { "<strong>\($0[1])</strong>" }
        result = replaceRegex(in: result, pattern: #"__([^_]+)__"#) { "<strong>\($0[1])</strong>" }

        // Italic: *text*
        result = replaceRegex(in: result, pattern: #"(?<!\*)\*([^*\n]+)\*(?!\*)"#) { "<em>\($0[1])</em>" }

        // Strikethrough: ~~text~~
        result = replaceRegex(in: result, pattern: #"~~([^~]+)~~"#) { "<del>\($0[1])</del>" }

        return result
    }

    private static func replaceRegex(
        in input: String,
        pattern: String,
        transform: ([String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }

        let mutable = NSMutableString(string: input)
        for match in matches.reversed() {
            var groups: [String] = []
            for idx in 0..<match.numberOfRanges {
                let r = match.range(at: idx)
                groups.append(r.location != NSNotFound ? ns.substring(with: r) : "")
            }
            mutable.replaceCharacters(in: match.range, with: transform(groups))
        }
        return mutable as String
    }

    private static func escapeHTML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
