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

  /// The lines read in the file at [path], from top to bottom, with a blank
  /// line between two paragraphs. [languages]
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
    var text = ""
    var above: CGRect?
    for line in request.results ?? [] {
      guard let read = line.topCandidates(1).first?.string else { continue }
      if let above = above {
        text += startsParagraph(line.boundingBox, after: above) ? "\n\n" : "\n"
      }
      text += read
      above = line.boundingBox
    }
    return text
  }

  /// Whether the line in [box] starts a paragraph: further from the one
  /// [above] than two lines of a text are, of another size, or in another
  /// column. Vision counts from the bottom of the image.
  static func startsParagraph(_ box: CGRect, after above: CGRect) -> Bool {
    let gap = above.minY - box.maxY
    let small = min(box.height, above.height)
    let large = max(box.height, above.height)
    return gap > 0.8 * small || gap < -large || large > 1.6 * small
  }
}
