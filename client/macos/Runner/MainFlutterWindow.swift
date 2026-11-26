import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    SpellCheckChannel.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// The `cephal/spellcheck` channel (FR-3.25): the system's spell checker
/// (`NSSpellChecker`) for the editor. Methods: `languages` (the languages
/// installed), `unknown` ({language, words} -> the words not known) and
/// `suggest` ({language, word} -> corrections). `language` is a short code
/// such as "fr" or "en", matched against the installed ones ("fr_FR").
enum SpellCheckChannel {
  static var channel: FlutterMethodChannel?

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "cephal/spellcheck", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      handle(call, result: result)
    }
    self.channel = channel
  }

  /// The installed language matching [code]: the same, or the first
  /// regional variant of it.
  static func language(for code: String) -> String? {
    let available = NSSpellChecker.shared.availableLanguages
    if let same = available.first(where: { $0.lowercased() == code.lowercased() }) {
      return same
    }
    let prefixes = [code.lowercased() + "_", code.lowercased() + "-"]
    return available.first { candidate in
      prefixes.contains { candidate.lowercased().hasPrefix($0) }
    }
  }

  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let checker = NSSpellChecker.shared
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "languages":
      result(checker.availableLanguages)
    case "unknown":
      guard let code = args?["language"] as? String,
        let words = args?["words"] as? [String],
        let language = language(for: code)
      else {
        result([String]())
        return
      }
      var unknown: [String] = []
      for word in words {
        let range = checker.checkSpelling(
          of: word, startingAt: 0, language: language, wrap: false,
          inSpellDocumentWithTag: 0, wordCount: nil)
        if range.location != NSNotFound {
          unknown.append(word)
        }
      }
      result(unknown)
    case "suggest":
      guard let code = args?["language"] as? String,
        let word = args?["word"] as? String,
        let language = language(for: code)
      else {
        result([String]())
        return
      }
      let range = NSRange(location: 0, length: (word as NSString).length)
      let guesses =
        checker.guesses(
          forWordRange: range, in: word, language: language,
          inSpellDocumentWithTag: 0) ?? []
      result(guesses)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
