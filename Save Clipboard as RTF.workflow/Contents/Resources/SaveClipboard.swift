import AppKit
import Foundation
import Darwin
import UniformTypeIdentifiers

enum ClipError: LocalizedError {
    case empty
    var errorDescription: String? { String(localized: "Copy some text first.") }
}

func attributedText(rtf: Data? = nil, html: Data? = nil, plain: String? = nil) throws -> NSAttributedString {
    // RTF retains formatting and links without needing an editor.
    if let data = rtf,
       let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil),
       !text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
    // Web browsers usually supply HTML rather than RTF.
    if let data = html,
       let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.html], documentAttributes: nil),
       !text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
    guard let plain = plain,
          !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ClipError.empty }
    return NSAttributedString(string: plain, attributes: [.font: NSFont.systemFont(ofSize: 13)])
}

func filename(for text: String) -> String {
    let first = text.components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first { !$0.isEmpty } ?? "Clipboard"
    let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
    let safe = first.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }.joined()
        .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    // Allow 60 characters before .rtf and leave filesystem room for Unicode and duplicate numbers.
    var result = ""
    for (index, character) in safe.enumerated() {
        if index >= 60 || result.utf8.count + String(character).utf8.count > 180 {
            if character != " ", result.last != " ", let boundary = result.lastIndex(of: " ") {
                result = String(result[..<boundary])
            }
            break
        }
        result.append(character)
    }
    let stem = result.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    return stem.isEmpty ? "Clipboard" : stem
}

func readableRTF(_ text: NSAttributedString) throws -> Data {
    let normalized = NSMutableAttributedString(attributedString: text)
    let range = NSRange(location: 0, length: normalized.length)
    normalized.enumerateAttribute(.font, in: range) { value, run, _ in
        let font = value as? NSFont ?? NSFont.systemFont(ofSize: 18)
        let readable = NSFontManager.shared.convert(font, toSize: max(18, font.pointSize))
        normalized.addAttribute(.font, value: readable, range: run)
    }
    normalized.addAttributes([.foregroundColor: NSColor.black, .backgroundColor: NSColor.white], range: range)
    return try normalized.data(from: range, documentAttributes: [
        .documentType: NSAttributedString.DocumentType.rtf,
        .backgroundColor: NSColor.white
    ])
}

func finderLineComment(for text: String) -> String {
    var count = 0
    text.enumerateLines { _, _ in count += 1 }
    return "lines: \(count)"
}

func addFinderComment(for text: String, to file: URL) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", """
        on run arguments
            set targetFile to POSIX file (item 1 of arguments) as alias
            tell application id "com.apple.finder" to set comment of targetFile to item 2 of arguments
            return
        end run
        """, file.path, finderLineComment(for: text)]
    process.standardOutput = FileHandle.nullDevice
    do {
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            fputs("ClipNote: file saved, but Finder could not set its comment.\n", stderr)
        }
    } catch {
        fputs("ClipNote: file saved, but Finder comment failed: \(error.localizedDescription)\n", stderr)
    }
}

func selfTest() throws {
    precondition(finderLineComment(for: "One line") == "lines: 1")
    precondition(finderLineComment(for: "First\r\n\r\nThird\n") == "lines: 3")
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let plain = try attributedText(plain: "\n  A / title: with 🐙  \nAttributed to Jane\nBody")
    let a = try saveCapture(Capture(text: plain), as: .rtf, in: dir)
    let b = try saveCapture(Capture(text: plain), as: .rtf, in: dir)
    precondition(a.lastPathComponent == "A - title- with 🐙.rtf")
    precondition(b.lastPathComponent == "A - title- with 🐙 (2).rtf")
    let back = try NSAttributedString(url: a, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
    precondition(back.string == plain.string)
    precondition((back.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize >= 18)
    let smallBold = NSAttributedString(string: "Small bold", attributes: [.font: NSFont.boldSystemFont(ofSize: 9)])
    let bigger = try NSAttributedString(data: readableRTF(smallBold), options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
    let biggerFont = bigger.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
    precondition(biggerFont.pointSize >= 18)
    precondition(NSFontManager.shared.traits(of: biggerFont).contains(.boldFontMask))
    print("PASS: plain text roundtrip and duplicate filenames")
    let rich = NSAttributedString(string: "Rich title\nSource", attributes: [.foregroundColor: NSColor.white, .backgroundColor: NSColor.black, .font: NSFont.boldSystemFont(ofSize: 16), .link: URL(string: "https://example.org/source")!])
    let richData = try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    let richURL = try saveCapture(Capture(text: attributedText(rtf: richData), isRich: true), as: .rtf, in: dir)
    let richBack = try NSAttributedString(url: richURL, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
    precondition(richBack.attribute(.link, at: 0, effectiveRange: nil) != nil)
    let foreground = (richBack.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor).usingColorSpace(.deviceRGB)!
    let background = (richBack.attribute(.backgroundColor, at: 0, effectiveRange: nil) as! NSColor).usingColorSpace(.deviceRGB)!
    precondition(foreground.redComponent < 0.05 && background.redComponent > 0.95)
    precondition((richBack.attribute(.font, at: 0, effectiveRange: nil) as! NSFont).pointSize == 18)
    print("PASS: dark-mode input normalized to black on white; links and font size preserved")
    let htmlData = Data("<html><body><p><b>HTML title</b></p><p><a href='https://example.org'>Source</a></p></body></html>".utf8)
    let html = try attributedText(html: htmlData)
    precondition(html.string.contains("HTML title") && html.string.contains("Source"))
    let htmlURL = try saveCapture(Capture(text: html, isRich: true), as: .rtf, in: dir)
    precondition(htmlURL.pathExtension == "rtf")
    precondition(filename(for: String(repeating: "🐙", count: 200)).utf8.count <= 180)
    let sentence = String(repeating: "words ", count: 12) + "closing"
    precondition(filename(for: sentence) == String(repeating: "words ", count: 9) + "words")
    precondition(filename(for: String(repeating: "a", count: 55) + " longer") == String(repeating: "a", count: 55))
    precondition(filename(for: String(repeating: "a", count: 61)).count == 60)
    precondition(decoratedClipName("cliptext") == "cliptext")
    precondition(decoratedClipName("cliptext", prefix: " site ", postfix: "26.12.07") == "site.cliptext.26.12.07")
    precondition(decoratedClipName("cliptext", prefix: "A/B", postfix: "C:D") == "A-B.cliptext.C-D")
    let decorated = try saveCapture(Capture(text: plain), as: .md, in: dir, prefix: "site", postfix: "26.12.07")
    precondition(decorated.lastPathComponent == "site.A - title- with 🐙.26.12.07.md")
    let long = String(repeating: "🐙", count: 200)
    precondition(decoratedClipName(filename(for: long), prefix: long, postfix: long).utf8.count <= 238)
    do { _ = try attributedText(); preconditionFailure("Empty clipboard should fail") }
    catch ClipError.empty { }
    print("PASS: plain text, attribution text, RTF links, HTML input, filename safety, Unicode, duplicate filenames, empty clipboard. No clipboard access during tests.")
}

enum NoteFormat: String {
    case txt, md, rtf, rtfd

    var title: String { self == .md ? "Markdown" : rawValue.uppercased() }
}

enum CaptureError: LocalizedError {
    case destination, clipboard, unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .destination: String(localized: "Select one folder or file in Finder.")
        case .clipboard: String(localized: "Copy text or an image first.")
        case .unsupportedFormat: String(localized: "That format is unavailable for this clip.")
        }
    }
}

struct Capture {
    var text: NSAttributedString?
    var image: Data?
    var isRich: Bool

    init(text: NSAttributedString? = nil, image: Data? = nil, isRich: Bool = false) {
        self.text = text
        self.image = image
        self.isRich = isRich
    }

    init(clipboard: NSPasteboard) {
        let plain = clipboard.string(forType: .string)
        let rich = clipboard.data(forType: .rtfd).flatMap {
            try? NSAttributedString(data: $0, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
        } ?? (try? attributedText(rtf: clipboard.data(forType: .rtf), html: clipboard.data(forType: .html)))
        text = rich ?? (try? attributedText(plain: plain))
        isRich = rich != nil
        if !hasAttachments {
            let preferred: [NSPasteboard.PasteboardType] = [.png, .tiff]
            let otherImages = (clipboard.types ?? []).filter {
                !preferred.contains($0) && UTType($0.rawValue)?.conforms(to: .image) == true
            }
            image = (preferred + otherImages).lazy.compactMap { type -> Data? in
                guard let data = clipboard.data(forType: type),
                      let bitmap = NSBitmapImageRep(data: data) else { return nil }
                return type == .png ? data : bitmap.representation(using: .png, properties: [:])
            }.first
        }
    }

    private var hasAttachments: Bool {
        guard let text else { return false }
        return text.containsAttachments(in: NSRange(location: 0, length: text.length))
    }

    var plain: String { text?.string.replacingOccurrences(of: "\u{FFFC}", with: "") ?? "" }

    var formats: [NoteFormat] {
        if image != nil || hasAttachments { return [.rtfd] }
        if plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        return isRich ? [.rtf, .md, .txt] : [.md, .txt, .rtf]
    }

    var kind: String {
        if formats.first == .rtfd {
            return plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Image" : "Text + image"
        }
        return isRich ? "Formatted text" : "Plain text"
    }

    func document(as format: NoteFormat, markdown: String? = nil) throws -> FileWrapper {
        switch format {
        case .txt, .md:
            guard !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw CaptureError.unsupportedFormat }
            let content = format == .md ? markdown ?? plain : plain
            return FileWrapper(regularFileWithContents: Data(content.utf8))
        case .rtf:
            guard formats.contains(format) else { throw CaptureError.unsupportedFormat }
            return FileWrapper(regularFileWithContents: try readableRTF(text ?? NSAttributedString(string: plain)))
        case .rtfd:
            guard formats.contains(format) else { throw CaptureError.unsupportedFormat }
            let rich = NSMutableAttributedString(attributedString: text ?? NSAttributedString(string: ""))
            if let image {
                if rich.length > 0 { rich.append(NSAttributedString(string: "\n\n")) }
                rich.append(NSAttributedString(attachment: clipboardImageAttachment(image)))
            }
            return try rich.fileWrapper(from: NSRange(location: 0, length: rich.length), documentAttributes: [
                .documentType: NSAttributedString.DocumentType.rtfd
            ])
        }
    }
}

func clipboardImageAttachment(_ png: Data) -> NSTextAttachment {
    let jpeg = NSBitmapImageRep(data: png).flatMap { bitmap -> Data? in
        guard let image = bitmap.cgImage, isOpaque(image) else { return nil }
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }
    let file = FileWrapper(regularFileWithContents: jpeg ?? png)
    file.preferredFilename = jpeg == nil ? "Clipboard.png" : "Clipboard.jpg"
    return NSTextAttachment(fileWrapper: file)
}

private func isOpaque(_ image: CGImage) -> Bool {
    switch image.alphaInfo {
    case .none, .noneSkipFirst, .noneSkipLast:
        return true
    default:
        break
    }
    // Some screenshots advertise an alpha channel even though every pixel is opaque.
    let rgba = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: rgba),
          let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    for row in 0..<image.height {
        let bytes = pixels + row * context.bytesPerRow
        for column in 0..<image.width where bytes[column * 4 + 3] != 255 { return false }
    }
    return true
}

// AI 2026.12.07 - Share safe filename decoration between Settings and capture.
func decoratedClipName(_ base: String, prefix: String = "", postfix: String = "") -> String {
    func affix(_ value: String) -> String {
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
        let cleaned = value.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }.joined()
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        var safe = ""
        for character in cleaned {
            guard safe.utf8.count + String(character).utf8.count <= 28 else { break }
            safe.append(character)
        }
        return safe.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }
    return [affix(prefix), base, affix(postfix)]
        .filter { !$0.isEmpty }.joined(separator: ".")
}

func saveCapture(_ capture: Capture, as format: NoteFormat, in directory: URL,
                 prefix: String = "", postfix: String = "", markdown: String? = nil) throws -> URL {
    let staged = directory.appendingPathComponent(".saveclipnote-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: staged, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: staged) }
    let temporary = staged.appendingPathComponent("note.\(format.rawValue)")
    try capture.document(as: format, markdown: markdown).write(to: temporary, options: [], originalContentsURL: nil)

    let base: String
    if capture.plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yy.MM.dd.HH.mm.ss"
        base = "Untitled." + stamp.string(from: Date())
    } else {
        base = filename(for: capture.plain)
    }
    let decoratedName = decoratedClipName(base, prefix: prefix, postfix: postfix)
    for index in 1...10000 {
        let suffix = index == 1 ? "" : " (\(index))"
        let url = directory.appendingPathComponent("\(decoratedName)\(suffix).\(format.rawValue)")
        // Rename on the same volume and reserve the name without replacing an existing note.
        if renamex_np(temporary.path, url.path, UInt32(RENAME_EXCL)) == 0 { return url }
        if errno != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
    throw CocoaError(.fileWriteFileExists)
}

#if !CLIPNOTES_FINDER
@main
struct SaveClipboardCommand {
    static func main() {
        do {
            if CommandLine.arguments.contains("--self-test") {
                try selfTest()
            } else if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == "--repair" {
                let source = URL(fileURLWithPath: CommandLine.arguments[2])
                let destination = URL(fileURLWithPath: CommandLine.arguments[3])
                let text = try NSAttributedString(url: source, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
                try readableRTF(text).write(to: destination, options: .withoutOverwriting)
                print(destination.path)
            } else {
                let destination: FileManager.SearchPathDirectory = CommandLine.arguments.contains("--downloads") ? .downloadsDirectory : .desktopDirectory
                let directory = try FileManager.default.url(for: destination, in: .userDomainMask, appropriateFor: nil, create: false)
                let capture = Capture(clipboard: .general)
                guard let format = capture.formats.first else { throw CaptureError.clipboard }
                let url = try saveCapture(capture, as: format, in: directory)
                if !capture.plain.isEmpty { addFinderComment(for: capture.plain, to: url) }
                print(url.path)
            }
        } catch {
            fputs("ClipNote: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
#endif
