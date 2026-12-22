import CoreGraphics
import Foundation
import ImageIO
import Vision

/// The text of an image (FR-9.3), read by the system's Vision framework:
/// nothing to ship or download, nothing leaves the device. An image that
/// cannot be read throws; it never ends the app (#259).
///
/// No Flutter here: `ios/text_reader_check/` runs this file alone in CI.
enum TextReader {
  enum Failure: Error { case notAnImage }

  /// Larger photos are read at this size: enough for the text of a page.
  static let maxPixels = 4096

  /// The lines read in the file at [path], from top to bottom. [languages]
  /// are tried in this order ("fr-FR"); those the system lacks are left out.
  /// Blocks: call it off the main thread.
  static func read(path: String, languages: [String]) throws -> String {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      // Turned the way it was taken.
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
    ]
    guard
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { throw Failure.notAnImage }

    do {
      return try lines(of: image, languages: languages, level: .accurate)
    } catch {
      // The accurate models do not run everywhere: a virtual Mac, as in CI,
      // refuses them. The fast ones do, accents included.
      return try lines(of: image, languages: languages, level: .fast)
    }
  }

  private static func lines(
    of image: CGImage, languages: [String], level: VNRequestTextRecognitionLevel
  ) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = level
    request.usesLanguageCorrection = true
    let known = try request.supportedRecognitionLanguages()
    let wanted = languages.filter { known.contains($0) }
    if !wanted.isEmpty { request.recognitionLanguages = wanted }
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    return (request.results ?? [])
      .compactMap { $0.topCandidates(1).first?.string }
      .joined(separator: "\n")
  }
}
