#ifndef RUNNER_SPELL_CHECK_CHANNEL_H_
#define RUNNER_SPELL_CHECK_CHANNEL_H_

#include <windows.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <spellcheck.h>
#include <wrl/client.h>

#include <map>
#include <memory>
#include <string>
#include <vector>

// The `cephal/spellcheck` channel (FR-3.25): the system's spell checker
// (ISpellChecker) for the editor. Methods: `languages` (the language tags
// installed), `unknown` ({language, words} -> the words not known) and
// `suggest` ({language, word} -> corrections). `language` is a short code
// such as "fr" or "en", matched against the installed tags ("fr-FR").
class SpellCheckChannel {
 public:
  explicit SpellCheckChannel(flutter::BinaryMessenger* messenger);

 private:
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                  result);

  std::vector<std::wstring> Languages();
  ISpellChecker* CheckerFor(const std::string& language);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  Microsoft::WRL::ComPtr<ISpellCheckerFactory> factory_;
  std::map<std::string, Microsoft::WRL::ComPtr<ISpellChecker>> checkers_;
};

#endif  // RUNNER_SPELL_CHECK_CHANNEL_H_
