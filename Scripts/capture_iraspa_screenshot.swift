import AppKit
import ScreenCaptureKit
import UniformTypeIdentifiers

@main
struct Capture {
  static func main() async {
    // ScreenCaptureKit / window enumeration need a GUI session connection
    _ = NSApplication.shared
    do {
      try await run()
    } catch {
      fputs("error: \(error)\n", stderr)
      exit(1)
    }
  }

  static func run() async throws {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let window = content.windows.first(where: {
      $0.owningApplication?.applicationName == "iRASPA" && $0.frame.width > 200
    }) else {
      fputs("iRASPA window not found among \(content.windows.count) windows\n", stderr)
      for w in content.windows.prefix(30) {
        fputs("  \(w.owningApplication?.applicationName ?? "?") \(w.frame)\n", stderr)
      }
      exit(2)
    }

    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = SCStreamConfiguration()
    config.width = 1440
    config.height = 900
    config.showsCursor = false
    config.capturesAudio = false
    config.sourceRect = CGRect(origin: .zero, size: window.frame.size)

    let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    let outURL = URL(fileURLWithPath: "/Users/dubbelda/Research/iRASPA-COCOA/Scripts/iraspa_screenshot_1440x900.png")

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: nil,
      width: 1440,
      height: 900,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
      fputs("no context\n", stderr); exit(3)
    }
    ctx.interpolationQuality = .high
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1440, height: 900))
    guard let outImage = ctx.makeImage() else { fputs("no out image\n", stderr); exit(4) }

    guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
      fputs("no destination\n", stderr); exit(5)
    }
    CGImageDestinationAddImage(dest, outImage, nil)
    guard CGImageDestinationFinalize(dest) else { fputs("write failed\n", stderr); exit(6) }
    print("saved \(outURL.path) capture=\(cgImage.width)x\(cgImage.height) window=\(Int(window.frame.width))x\(Int(window.frame.height))")
  }
}
