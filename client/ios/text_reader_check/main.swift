// Checks `Runner/TextReader.swift` on a Mac (CI, ios.yml). A virtual Mac has only Vision's fast
// level, a real one or a phone the accurate one too:
//   swiftc ios/Runner/TextReader.swift ios/text_reader_check/main.swift -o /tmp/check && /tmp/check
// An image with French text is read, a file that is not an image is refused.
import AppKit

func fail(_ message: String) -> Never {
  print("error: \(message)")
  exit(1)
}

let folder = FileManager.default.temporaryDirectory
  .appendingPathComponent("text_reader_check-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }

let size = 1200
let bitmap = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size / 2, bitsPerSample: 8,
  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
  bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: size, height: size / 2).fill()
("Réunion à l'école\nmardi à dix heures" as NSString).draw(
  in: NSRect(x: 60, y: 60, width: size - 120, height: size / 2 - 120),
  withAttributes: [
    .font: NSFont.systemFont(ofSize: 90), .foregroundColor: NSColor.black,
  ])
("Entrée libre" as NSString).draw(
  in: NSRect(x: 60, y: 10, width: size - 120, height: 120),
  withAttributes: [
    .font: NSFont.systemFont(ofSize: 90), .foregroundColor: NSColor.black,
  ])
NSGraphicsContext.restoreGraphicsState()
let picture = folder.appendingPathComponent("picture.png")
try bitmap.representation(using: .png, properties: [:])!.write(to: picture)

let text = try TextReader.read(path: picture.path, languages: ["fr-FR", "en-US"])
print("read: \(text)")
for word in ["Réunion", "école", "mardi", "heures"] where !text.contains(word) {
  fail("\"\(word)\" not read")
}
// Two lines of one paragraph, then another one further down.
if text.components(separatedBy: "\n\n").count != 2 { fail("paragraphs not told apart") }

let broken = folder.appendingPathComponent("broken.jpg")
try Data("not an image".utf8).write(to: broken)
for path in [broken.path, folder.appendingPathComponent("missing.jpg").path] {
  do {
    _ = try TextReader.read(path: path, languages: ["fr-FR"])
    fail("\(path) was accepted")
  } catch TextReader.Failure.notAnImage {}
}
print("ok")
