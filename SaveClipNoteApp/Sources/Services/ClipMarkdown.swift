import AppKit

// AI 2026.12.07 - Keep basic inline formatting when saving a rich clip as Markdown.
enum ClipMarkdown {
    private struct Style: Equatable {
        var bold = false
        var italic = false
        var link: URL?

        init(_ attributes: [NSAttributedString.Key: Any] = [:]) {
            if let font = attributes[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                bold = traits.contains(.bold)
                italic = traits.contains(.italic)
            }
            switch attributes[.link] {
            case let url as URL: link = url
            case let text as String: link = URL(string: text)
            default: break
            }
            if let scheme = link?.scheme?.lowercased(),
               !["https", "http", "mailto", "file"].contains(scheme) {
                link = nil
            }
        }
    }

    static func render(_ text: NSAttributedString) -> String {
        let source = text.string as NSString
        var result = ""
        var run = ""
        var style = Style()
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            let next = Style(attributes)
            if style != next {
                result += render(run, style: style)
                run = ""
                style = next
            }
            run += source.substring(with: range).replacingOccurrences(of: "\u{FFFC}", with: "")
        }
        return result + render(run, style: style)
    }

    private static func render(_ run: String, style: Style) -> String {
        run.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { renderLine($0, style: style) }
            .joined(separator: "\n")
    }

    private static func renderLine(_ line: Substring, style: Style) -> String {
        guard let first = line.firstIndex(where: { !$0.isWhitespace }),
              let last = line.lastIndex(where: { !$0.isWhitespace }) else { return String(line) }
        let special = #"\*_[]<>~!#`"#
        var content = line[first...last].map { special.contains($0) ? "\\" + String($0) : String($0) }.joined()
        if style.italic { content = "*" + content + "*" }
        if style.bold { content = "**" + content + "**" }
        if let url = style.link {
            let escaped = url.absoluteString.replacingOccurrences(of: "<", with: "%3C")
                .replacingOccurrences(of: ">", with: "%3E")
            content = "[" + content + "](<" + escaped + ">)"
        }
        return String(line[..<first]) + content + String(line[line.index(after: last)...])
    }
}
