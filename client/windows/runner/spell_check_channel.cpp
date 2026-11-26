#include "spell_check_channel.h"

#include <flutter/standard_method_codec.h>
#include <objbase.h>

#include "utils.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int length = ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                     static_cast<int>(utf8.size()), nullptr, 0);
  if (length <= 0) return std::wstring();
  std::wstring utf16(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                        static_cast<int>(utf8.size()), utf16.data(), length);
  return utf16;
}

// The string argument [key] of a map of arguments, or an empty string.
std::string StringArgument(const EncodableMap& args, const char* key) {
  auto it = args.find(EncodableValue(key));
  if (it == args.end()) return std::string();
  const auto* value = std::get_if<std::string>(&it->second);
  return value ? *value : std::string();
}

// Every string of an IEnumString, freed as it is read.
std::vector<std::wstring> ReadAll(IEnumString* strings) {
  std::vector<std::wstring> result;
  if (!strings) return result;
  LPOLESTR item = nullptr;
  while (strings->Next(1, &item, nullptr) == S_OK) {
    result.emplace_back(item);
    ::CoTaskMemFree(item);
  }
  return result;
}

}  // namespace

SpellCheckChannel::SpellCheckChannel(flutter::BinaryMessenger* messenger) {
  ::CoCreateInstance(__uuidof(SpellCheckerFactory), nullptr,
                     CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory_));
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "cephal/spellcheck",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { Handle(call, std::move(result)); });
}

std::vector<std::wstring> SpellCheckChannel::Languages() {
  if (!factory_) return {};
  Microsoft::WRL::ComPtr<IEnumString> languages;
  if (FAILED(factory_->get_SupportedLanguages(&languages))) return {};
  return ReadAll(languages.Get());
}

ISpellChecker* SpellCheckChannel::CheckerFor(const std::string& language) {
  auto found = checkers_.find(language);
  if (found != checkers_.end()) return found->second.Get();
  Microsoft::WRL::ComPtr<ISpellChecker> checker;
  if (factory_) {
    const std::wstring wanted = Utf16FromUtf8(language);
    const std::wstring prefix = wanted + L"-";
    std::wstring tag;
    for (const auto& candidate : Languages()) {
      if (_wcsicmp(candidate.c_str(), wanted.c_str()) == 0) {
        tag = candidate;
        break;
      }
      if (tag.empty() && candidate.size() > prefix.size() &&
          _wcsnicmp(candidate.c_str(), prefix.c_str(), prefix.size()) == 0) {
        tag = candidate;
      }
    }
    if (!tag.empty()) {
      factory_->CreateSpellChecker(tag.c_str(), &checker);
    }
  }
  checkers_[language] = checker;
  return checker.Get();
}

void SpellCheckChannel::Handle(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const auto* args = std::get_if<EncodableMap>(call.arguments());
  const std::string& method = call.method_name();

  if (method == "languages") {
    EncodableList list;
    for (const auto& tag : Languages()) {
      list.emplace_back(Utf8FromUtf16(tag.c_str()));
    }
    result->Success(EncodableValue(list));
    return;
  }

  if (method == "unknown") {
    EncodableList unknown;
    ISpellChecker* checker =
        args ? CheckerFor(StringArgument(*args, "language")) : nullptr;
    auto words = args ? args->find(EncodableValue("words")) : EncodableMap::const_iterator();
    if (checker && words != args->end()) {
      if (const auto* list = std::get_if<EncodableList>(&words->second)) {
        for (const auto& value : *list) {
          const auto* word = std::get_if<std::string>(&value);
          if (!word) continue;
          Microsoft::WRL::ComPtr<IEnumSpellingError> errors;
          if (FAILED(checker->Check(Utf16FromUtf8(*word).c_str(), &errors))) {
            continue;
          }
          Microsoft::WRL::ComPtr<ISpellingError> error;
          if (errors && errors->Next(&error) == S_OK) {
            unknown.emplace_back(*word);
          }
        }
      }
    }
    result->Success(EncodableValue(unknown));
    return;
  }

  if (method == "suggest") {
    EncodableList suggestions;
    ISpellChecker* checker =
        args ? CheckerFor(StringArgument(*args, "language")) : nullptr;
    if (checker) {
      const std::wstring word = Utf16FromUtf8(StringArgument(*args, "word"));
      Microsoft::WRL::ComPtr<IEnumString> found;
      if (!word.empty() && SUCCEEDED(checker->Suggest(word.c_str(), &found))) {
        for (const auto& s : ReadAll(found.Get())) {
          suggestions.emplace_back(Utf8FromUtf16(s.c_str()));
        }
      }
    }
    result->Success(EncodableValue(suggestions));
    return;
  }

  result->NotImplemented();
}
