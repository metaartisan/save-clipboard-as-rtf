#if DEBUG
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// AI 2026.12.07 - Export the real onboarding screen at an App Store screenshot size.
extension SettingsView {
    @MainActor
    func saveSettingsScreenshot() {
        do {
            let image = try renderSettingsScreenshot()
            let panel = NSSavePanel()
            panel.title = String(localized: "Save App Store Screenshot")
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "SaveClipNote Settings.png"
            if panel.runModal() == .OK, let url = panel.url {
                try writeSettingsScreenshot(image, to: url)
            }
        } catch {
            feedback.message = String(localized: "Couldn’t save the screenshot. \(error.localizedDescription)")
        }
    }

    @MainActor
    func saveRequestedScreenshot() async {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--settings-screenshot"),
              let path = arguments.dropFirst(flag + 1).first else { return }
        do {
            // Wait for the first Settings layout and the native controls.
            for _ in 0..<12 {
                try await Task.sleep(for: .milliseconds(150))
                guard let window = settingsWindow else { continue }
                window.setContentSize(NSSize(width: 1000, height: 760))
                window.displayIfNeeded()
                let image = try renderSettingsScreenshot()
                try writeSettingsScreenshot(image, to: URL(fileURLWithPath: path))
                return
            }
            throw CocoaError(.fileWriteUnknown)
        } catch {
            feedbackDebugLog("Couldn’t export the settings screenshot: " + error.localizedDescription)
        }
    }

    @MainActor
    private var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.isVisible && $0.title == String(localized: "SaveClipNote Settings") }
    }

    @MainActor
    private func renderSettingsScreenshot() throws -> CGImage {
        guard let window = settingsWindow, let view = window.contentView
        else { throw CocoaError(.fileWriteUnknown) }
        view.layoutSubtreeIfNeeded()
        let content = view.convert(window.contentLayoutRect, from: nil).intersection(view.bounds)
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: content)
        else { throw CocoaError(.fileWriteUnknown) }
        view.cacheDisplay(in: content, to: bitmap)
        let width = 2880
        let height = 1800
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let settings = bitmap.cgImage,
              let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let gradient = CGGradient(colorsSpace: space, colors: [
                NSColor(srgbRed: 0.98, green: 0.90, blue: 0.94, alpha: 1).cgColor,
                NSColor(srgbRed: 0.86, green: 0.89, blue: 0.98, alpha: 1).cgColor
              ] as CFArray, locations: nil)
        else { throw CocoaError(.fileWriteUnknown) }
        canvas.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(height)),
                                  end: CGPoint(x: CGFloat(width), y: 0), options: [])
        let scale = min(CGFloat(width - 184) / CGFloat(settings.width), CGFloat(height - 144) / CGFloat(settings.height))
        let size = CGSize(width: CGFloat(settings.width) * scale, height: CGFloat(settings.height) * scale)
        let rect = CGRect(x: (CGFloat(width) - size.width) / 2, y: (CGFloat(height) - size.height) / 2,
                          width: size.width, height: size.height).integral
        let shape = CGPath(roundedRect: rect, cornerWidth: 30, cornerHeight: 30, transform: nil)
        canvas.saveGState()
        canvas.setShadow(offset: CGSize(width: 0, height: -22), blur: 58,
                         color: NSColor.black.withAlphaComponent(0.24).cgColor)
        canvas.setFillColor(NSColor.windowBackgroundColor.cgColor)
        canvas.addPath(shape)
        canvas.fillPath()
        canvas.restoreGState()
        canvas.addPath(shape)
        canvas.clip()
        canvas.interpolationQuality = .high
        canvas.draw(settings, in: rect)
        guard let image = canvas.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        return image
    }

    private func writeSettingsScreenshot(_ image: CGImage, to url: URL) throws {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url, options: .atomic)
    }
}
#endif
