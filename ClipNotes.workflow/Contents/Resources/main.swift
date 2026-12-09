import AppKit
import Darwin

func destination(for paths: [String]) throws -> URL {
    guard paths.count == 1 else { throw CaptureError.destination }
    let url = URL(fileURLWithPath: paths[0])
    let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
    return info.isDirectory == true && info.isPackage != true
        ? url : url.deletingLastPathComponent()
}

func chooseFormat(for capture: Capture, in directory: URL) -> NoteFormat? {
    let alert = NSAlert()
    alert.messageText = "ClipNote"
    alert.informativeText = "\(capture.kind) on clipboard\nSave in \(directory.lastPathComponent.isEmpty ? directory.path : directory.lastPathComponent)"
    let formats = capture.formats
    for format in formats { alert.addButton(withTitle: format.title) }
    alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
    let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    return formats.indices.contains(index) ? formats[index] : nil
}

func testFinderCapture() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let text = NSAttributedString(string: "Example\nA note", attributes: [.link: URL(string: "https://example.org")!])
    let capture = Capture(text: text, isRich: true)
    precondition(capture.formats == [.rtf, .md, .txt])
    for format in capture.formats {
        let url = try saveCapture(capture, as: format, in: directory)
        precondition(url.lastPathComponent == "Example.\(format.rawValue)")
        let duplicate = try saveCapture(capture, as: format, in: directory)
        precondition(duplicate.lastPathComponent == "Example (2).\(format.rawValue)")
        let folder = try destination(for: [directory.path])
        let selectedFile = try destination(for: [url.path])
        precondition(folder.path == directory.path && selectedFile.path == directory.path)
        if format == .txt || format == .md {
            let output = try String(contentsOf: url, encoding: .utf8)
            precondition(output == text.string)
        } else {
            let output = try NSAttributedString(url: url, options: [
                .documentType: format == .rtf ? NSAttributedString.DocumentType.rtf : NSAttributedString.DocumentType.rtfd
            ], documentAttributes: nil)
            precondition(output.string == text.string && output.attribute(.link, at: 0, effectiveRange: nil) != nil)
        }
    }
    func testPNG(transparent: Bool) -> Data {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let pixels = bitmap.bitmapData!
        pixels.initialize(repeating: 255, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        if transparent {
            for index in 0..<4 { pixels[index] = 0 }
        }
        return bitmap.representation(using: .png, properties: [:])!
    }
    let image = Capture(image: testPNG(transparent: false))
    let package = try saveCapture(image, as: .rtfd, in: directory)
    let jpeg = try Data(contentsOf: package.appendingPathComponent("Clipboard.jpg"))
    precondition(jpeg.starts(with: [0xff, 0xd8, 0xff]))
    let attachments = try NSAttributedString(url: package, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
    precondition(attachments.containsAttachments(in: NSRange(location: 0, length: attachments.length)))
    precondition(image.formats == [.rtfd])
    precondition(package.lastPathComponent.range(of: #"^Untitled\.\d{2}(\.\d{2}){5}\.rtfd$"#, options: .regularExpression) != nil)
    let mixed = Capture(text: text, image: image.image, isRich: true)
    let mixedURL = try saveCapture(mixed, as: .rtfd, in: directory)
    precondition(mixedURL.lastPathComponent == "Example.rtfd")
    let transparent = testPNG(transparent: true)
    let transparentPackage = try saveCapture(Capture(image: transparent), as: .rtfd, in: directory)
    let savedPNG = try Data(contentsOf: transparentPackage.appendingPathComponent("Clipboard.png"))
    precondition(savedPNG == transparent)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("Plain clip\nFull body", forType: .string)
    let plain = Capture(clipboard: board)
    precondition(plain.formats == [.md, .txt, .rtf])
    let markdown = try saveCapture(plain, as: .md, in: directory)
    precondition(markdown.lastPathComponent == "Plain clip.md")
    let body = try String(contentsOf: markdown, encoding: .utf8)
    precondition(body == "Plain clip\nFull body")
    board.setData(try readableRTF(text), forType: .rtf)
    precondition(Capture(clipboard: board).formats.first == .rtf)
    board.clearContents()
    board.setData(image.image!, forType: .png)
    precondition(Capture(clipboard: board).formats == [.rtfd])
    print("PASS: Finder destinations, clipboard format detection, exact Markdown text, RTF links, RTFD attachments and timestamped names")

}

if CommandLine.arguments == [CommandLine.arguments[0], "--self-test"] {
    try testFinderCapture()
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.activate(ignoringOtherApps: true)
    do {
        let directory = try destination(for: Array(CommandLine.arguments.dropFirst()))
        let capture = Capture(clipboard: .general)
        guard !capture.formats.isEmpty else { throw CaptureError.clipboard }
        if let format = chooseFormat(for: capture, in: directory) {
            let file = try saveCapture(capture, as: format, in: directory)
            print(file.path)
        }
    } catch {
        NSAlert(error: error).runModal()
        exit(1)
    }
}
