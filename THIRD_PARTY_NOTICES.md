# Third-party notices

Cephal is published under the GNU Affero General Public License, version 3 or
later (see [LICENSE](LICENSE)). It is built on the software, models and data
listed here, each under its own license. The license file of each Dart package
is shipped with the app and shown in its "Licenses" page (Flutter's
`showLicensePage`); the table below summarizes them.

## Licenses that are not open source or not compatible with the AGPL

| Component | License | Problem | Status |
|---|---|---|---|
| `syncfusion_flutter_pdfviewer`, `syncfusion_flutter_pdf` and the 7 `syncfusion_*` packages they bring | Syncfusion Community License / commercial | Proprietary: not open source, cannot be redistributed under the AGPL, refused by F-Droid and Flathub | Replaced by `pdfrx` (BSD-3-Clause, PDFium) in a separate pull request |
| Google ML Kit text recognition, brought by `google_mlkit_text_recognition` on Android and iOS | The Dart plugin is MIT; the native ML Kit libraries it downloads are proprietary (Google APIs Terms of Service) | Not open source: blocks an F-Droid build, where it must be left out or replaced (for example by Tesseract, as on desktop). Google Play and the App Store accept it | Not changed yet |
| FFmpeg, brought by `whisper_ggml` through `ffmpeg_kit_flutter_new_min` on Android and iOS | LGPL-3.0 | Compatible with the AGPL. The LGPL asks that users can relink the app with another FFmpeg: on iOS, where libraries are linked into the app, that needs care for the App Store build | To check before the iOS release |

Every other package below is under a permissive license (MIT, BSD, Apache-2.0)
or a weak copyleft one (MPL-2.0, LGPL-3.0), all compatible with the AGPL.

## Dart and Flutter packages

Every package of `client/pubspec.lock`, direct and transitive, with the license
read in its `LICENSE` file. The table is written by
`client/tool/third_party_notices.dart`: run it again after a change of the lock
file. "dev" packages are build tools, not shipped in the app. The `LICENSE`
file of each package is the reference; this table only summarizes it.

<!-- packages:begin -->
| Package | Version | Kind | License | AGPL-compatible |
|---|---|---|---|---|
| [ansicolor](https://pub.dev/packages/ansicolor) | 2.0.3 | transitive | Apache-2.0 | yes |
| [any_link_preview](https://pub.dev/packages/any_link_preview) | 3.0.3 | direct | MIT | yes |
| [archive](https://pub.dev/packages/archive) | 4.7.1 | direct | MIT | yes |
| [args](https://pub.dev/packages/args) | 2.7.0 | transitive | BSD-3-Clause | yes |
| [async](https://pub.dev/packages/async) | 2.13.1 | transitive | BSD-3-Clause | yes |
| [audioplayers](https://pub.dev/packages/audioplayers) | 6.8.1 | direct | MIT | yes |
| [audioplayers_android](https://pub.dev/packages/audioplayers_android) | 5.3.0 | transitive | MIT | yes |
| [audioplayers_darwin](https://pub.dev/packages/audioplayers_darwin) | 6.5.0 | transitive | MIT | yes |
| [audioplayers_linux](https://pub.dev/packages/audioplayers_linux) | 4.3.0 | transitive | MIT | yes |
| [audioplayers_platform_interface](https://pub.dev/packages/audioplayers_platform_interface) | 7.2.0 | transitive | MIT | yes |
| [audioplayers_web](https://pub.dev/packages/audioplayers_web) | 5.3.0 | transitive | MIT | yes |
| [audioplayers_windows](https://pub.dev/packages/audioplayers_windows) | 4.4.1 | transitive | MIT | yes |
| [bonsoir](https://pub.dev/packages/bonsoir) | 7.1.5 | direct | MIT | yes |
| [bonsoir_android](https://pub.dev/packages/bonsoir_android) | 7.1.4 | transitive | MIT | yes |
| [bonsoir_darwin](https://pub.dev/packages/bonsoir_darwin) | 7.1.2 | transitive | MIT | yes |
| [bonsoir_linux](https://pub.dev/packages/bonsoir_linux) | 7.1.0 | transitive | MIT | yes |
| [bonsoir_platform_interface](https://pub.dev/packages/bonsoir_platform_interface) | 7.0.1 | transitive | MIT | yes |
| [bonsoir_windows](https://pub.dev/packages/bonsoir_windows) | 7.3.1 | transitive | MIT | yes |
| [boolean_selector](https://pub.dev/packages/boolean_selector) | 2.1.2 | transitive | BSD-3-Clause | yes |
| [characters](https://pub.dev/packages/characters) | 1.4.1 | transitive | BSD-3-Clause | yes |
| [checked_yaml](https://pub.dev/packages/checked_yaml) | 2.0.4 | transitive | BSD-3-Clause | yes |
| [cli_util](https://pub.dev/packages/cli_util) | 0.4.2 | transitive | BSD-3-Clause | yes |
| [clock](https://pub.dev/packages/clock) | 1.1.3 | transitive | Apache-2.0 | yes |
| [cnativeapi](https://pub.dev/packages/cnativeapi) | 0.6.2 | transitive | MIT | yes |
| [code_assets](https://pub.dev/packages/code_assets) | 2.2.0 | transitive | BSD-3-Clause | yes |
| [collection](https://pub.dev/packages/collection) | 1.19.1 | transitive | BSD-3-Clause | yes |
| [convert](https://pub.dev/packages/convert) | 3.1.2 | transitive | BSD-3-Clause | yes |
| [cross_file](https://pub.dev/packages/cross_file) | 0.3.5+5 | transitive | BSD-3-Clause | yes |
| [crypto](https://pub.dev/packages/crypto) | 3.0.8 | direct | BSD-3-Clause | yes |
| [cryptography](https://pub.dev/packages/cryptography) | 2.9.0 | direct | Apache-2.0 | yes |
| [csslib](https://pub.dev/packages/csslib) | 1.0.2 | transitive | BSD-3-Clause | yes |
| [cupertino_icons](https://pub.dev/packages/cupertino_icons) | 2.0.0 | direct | MIT | yes |
| [cupertino_ui](https://pub.dev/packages/cupertino_ui) | 1.1.7 | direct | BSD-3-Clause | yes |
| [dbus](https://pub.dev/packages/dbus) | 0.7.15 | transitive | MPL-2.0 | yes |
| [desktop_drop](https://pub.dev/packages/desktop_drop) | 0.8.4 | direct | Apache-2.0 | yes |
| [device_info_plus](https://pub.dev/packages/device_info_plus) | 12.4.0 | transitive | BSD-3-Clause | yes |
| [device_info_plus_platform_interface](https://pub.dev/packages/device_info_plus_platform_interface) | 7.0.3 | transitive | BSD-3-Clause | yes |
| [equatable](https://pub.dev/packages/equatable) | 3.0.0 | transitive | MIT | yes |
| [fake_async](https://pub.dev/packages/fake_async) | 1.3.3 | transitive | Apache-2.0 | yes |
| [ffi](https://pub.dev/packages/ffi) | 2.2.0 | transitive | BSD-3-Clause | yes |
| [ffmpeg_kit_flutter_new_min](https://pub.dev/packages/ffmpeg_kit_flutter_new_min) | 2.1.0 | transitive | LGPL-3.0 | yes |
| [ffmpeg_kit_flutter_platform_interface](https://pub.dev/packages/ffmpeg_kit_flutter_platform_interface) | 0.2.1 | transitive | MIT | yes |
| [file](https://pub.dev/packages/file) | 7.0.1 | transitive | BSD-3-Clause | yes |
| [file_picker](https://pub.dev/packages/file_picker) | 11.0.3 | direct | MIT | yes |
| [fixnum](https://pub.dev/packages/fixnum) | 1.1.1 | transitive | BSD-3-Clause | yes |
| [flutter](https://pub.dev/packages/flutter) | 0.0.0 | direct | BSD-3-Clause | yes |
| [flutter_launcher_icons](https://pub.dev/packages/flutter_launcher_icons) | 0.14.4 | dev (not shipped) | MIT | yes |
| [flutter_lints](https://pub.dev/packages/flutter_lints) | 6.0.0 | dev (not shipped) | BSD-3-Clause | yes |
| [flutter_local_notifications](https://pub.dev/packages/flutter_local_notifications) | 23.0.4 | direct | BSD-3-Clause | yes |
| [flutter_local_notifications_linux](https://pub.dev/packages/flutter_local_notifications_linux) | 9.0.0 | transitive | BSD-3-Clause | yes |
| [flutter_local_notifications_platform_interface](https://pub.dev/packages/flutter_local_notifications_platform_interface) | 13.0.0 | transitive | BSD-3-Clause | yes |
| [flutter_local_notifications_web](https://pub.dev/packages/flutter_local_notifications_web) | 2.0.0 | transitive | BSD-3-Clause | yes |
| [flutter_local_notifications_windows](https://pub.dev/packages/flutter_local_notifications_windows) | 4.0.1 | transitive | BSD-3-Clause | yes |
| [flutter_localizations](https://pub.dev/packages/flutter_localizations) | 0.0.0 | direct | BSD-3-Clause | yes |
| [flutter_native_splash](https://pub.dev/packages/flutter_native_splash) | 2.4.8 | dev (not shipped) | MIT | yes |
| [flutter_plugin_android_lifecycle](https://pub.dev/packages/flutter_plugin_android_lifecycle) | 2.0.35 | transitive | BSD-3-Clause | yes |
| [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage) | 10.3.4 | direct | BSD-3-Clause | yes |
| [flutter_secure_storage_darwin](https://pub.dev/packages/flutter_secure_storage_darwin) | 0.3.2 | transitive | BSD-3-Clause | yes |
| [flutter_secure_storage_linux](https://pub.dev/packages/flutter_secure_storage_linux) | 3.0.3 | transitive | BSD-3-Clause | yes |
| [flutter_secure_storage_platform_interface](https://pub.dev/packages/flutter_secure_storage_platform_interface) | 2.1.1 | transitive | BSD-3-Clause | yes |
| [flutter_secure_storage_web](https://pub.dev/packages/flutter_secure_storage_web) | 2.1.1 | transitive | BSD-3-Clause | yes |
| [flutter_secure_storage_windows](https://pub.dev/packages/flutter_secure_storage_windows) | 4.1.0 | transitive | BSD-3-Clause | yes |
| [flutter_svg](https://pub.dev/packages/flutter_svg) | 2.5.1 | transitive | MIT | yes |
| [flutter_test](https://pub.dev/packages/flutter_test) | 0.0.0 | dev (not shipped) | BSD-3-Clause | yes |
| [flutter_timezone](https://pub.dev/packages/flutter_timezone) | 5.1.1 | direct | Apache-2.0 | yes |
| [flutter_web_plugins](https://pub.dev/packages/flutter_web_plugins) | 0.0.0 | transitive | BSD-3-Clause | yes |
| [freezed_annotation](https://pub.dev/packages/freezed_annotation) | 3.1.0 | transitive | MIT | yes |
| [glob](https://pub.dev/packages/glob) | 2.2.0 | transitive | BSD-3-Clause | yes |
| [google_mlkit_commons](https://pub.dev/packages/google_mlkit_commons) | 1.0.3 | transitive | MIT | yes |
| [google_mlkit_text_recognition](https://pub.dev/packages/google_mlkit_text_recognition) | 1.0.3 | direct | MIT | yes |
| [hooks](https://pub.dev/packages/hooks) | 2.2.0 | transitive | BSD-3-Clause | yes |
| [hotkey_manager](https://pub.dev/packages/hotkey_manager) | 0.4.1 | direct | MIT | yes |
| [hotkey_manager_platform_interface](https://pub.dev/packages/hotkey_manager_platform_interface) | 0.2.0 | transitive | MIT | yes |
| [html](https://pub.dev/packages/html) | 0.15.7 | transitive | MIT | yes |
| [http](https://pub.dev/packages/http) | 1.6.0 | transitive | BSD-3-Clause | yes |
| [http_parser](https://pub.dev/packages/http_parser) | 4.1.2 | transitive | BSD-3-Clause | yes |
| [image](https://pub.dev/packages/image) | 4.13.1 | transitive | MIT | yes |
| [intl](https://pub.dev/packages/intl) | 0.20.3 | direct | BSD-3-Clause | yes |
| [jni](https://pub.dev/packages/jni) | 1.2.1 | transitive | BSD-3-Clause | yes |
| [jni_flutter](https://pub.dev/packages/jni_flutter) | 1.1.0 | transitive | BSD-3-Clause | yes |
| [jni_util](https://pub.dev/packages/jni_util) | 1.0.0 | transitive | BSD-3-Clause | yes |
| [json_annotation](https://pub.dev/packages/json_annotation) | 4.12.0 | transitive | BSD-3-Clause | yes |
| [leak_tracker](https://pub.dev/packages/leak_tracker) | 11.0.2 | transitive | BSD-3-Clause | yes |
| [leak_tracker_flutter_testing](https://pub.dev/packages/leak_tracker_flutter_testing) | 3.0.10 | transitive | BSD-3-Clause | yes |
| [leak_tracker_testing](https://pub.dev/packages/leak_tracker_testing) | 3.0.2 | transitive | BSD-3-Clause | yes |
| [lints](https://pub.dev/packages/lints) | 6.1.0 | transitive | BSD-3-Clause | yes |
| [listen](https://pub.dev/packages/listen) | 1.0.1 | transitive | BSD-3-Clause | yes |
| [local_auth](https://pub.dev/packages/local_auth) | 3.0.2 | direct | BSD-3-Clause | yes |
| [local_auth_android](https://pub.dev/packages/local_auth_android) | 2.3.1 | transitive | BSD-3-Clause | yes |
| [local_auth_darwin](https://pub.dev/packages/local_auth_darwin) | 2.0.5 | transitive | BSD-3-Clause | yes |
| [local_auth_platform_interface](https://pub.dev/packages/local_auth_platform_interface) | 1.1.0 | transitive | BSD-3-Clause | yes |
| [local_auth_windows](https://pub.dev/packages/local_auth_windows) | 2.0.2 | transitive | BSD-3-Clause | yes |
| [logging](https://pub.dev/packages/logging) | 1.3.0 | transitive | BSD-3-Clause | yes |
| [matcher](https://pub.dev/packages/matcher) | 0.12.20 | transitive | BSD-3-Clause | yes |
| [material_color_utilities](https://pub.dev/packages/material_color_utilities) | 0.13.0 | transitive | Apache-2.0 | yes |
| [material_ui](https://pub.dev/packages/material_ui) | 1.12.0 | direct | BSD-3-Clause | yes |
| [meta](https://pub.dev/packages/meta) | 1.19.0 | transitive | BSD-3-Clause | yes |
| [native_toolchain_c](https://pub.dev/packages/native_toolchain_c) | 0.19.6 | transitive | BSD-3-Clause | yes |
| [nativeapi](https://pub.dev/packages/nativeapi) | 0.6.2 | transitive | MIT | yes |
| [nativeapi_flutter](https://pub.dev/packages/nativeapi_flutter) | 0.6.2 | transitive | MIT | yes |
| [nested](https://pub.dev/packages/nested) | 1.0.0 | transitive | MIT | yes |
| [objective_c](https://pub.dev/packages/objective_c) | 9.6.4 | transitive | BSD-3-Clause | yes |
| [open_filex](https://pub.dev/packages/open_filex) | 5.0.0 | direct | BSD-3-Clause | yes |
| [package_config](https://pub.dev/packages/package_config) | 3.0.0 | transitive | BSD-3-Clause | yes |
| [path](https://pub.dev/packages/path) | 1.9.1 | direct | BSD-3-Clause | yes |
| [path_parsing](https://pub.dev/packages/path_parsing) | 1.1.0 | transitive | MIT | yes |
| [path_provider](https://pub.dev/packages/path_provider) | 2.1.6 | direct | BSD-3-Clause | yes |
| [path_provider_android](https://pub.dev/packages/path_provider_android) | 2.3.1 | transitive | BSD-3-Clause | yes |
| [path_provider_foundation](https://pub.dev/packages/path_provider_foundation) | 2.6.0 | transitive | BSD-3-Clause | yes |
| [path_provider_linux](https://pub.dev/packages/path_provider_linux) | 2.2.2 | transitive | BSD-3-Clause | yes |
| [path_provider_platform_interface](https://pub.dev/packages/path_provider_platform_interface) | 2.1.3 | transitive | BSD-3-Clause | yes |
| [path_provider_windows](https://pub.dev/packages/path_provider_windows) | 2.3.0 | transitive | BSD-3-Clause | yes |
| [petitparser](https://pub.dev/packages/petitparser) | 7.1.0 | transitive | MIT | yes |
| [platform](https://pub.dev/packages/platform) | 3.2.0 | transitive | BSD-3-Clause | yes |
| [plugin_platform_interface](https://pub.dev/packages/plugin_platform_interface) | 2.1.8 | transitive | BSD-3-Clause | yes |
| [posix](https://pub.dev/packages/posix) | 6.5.4 | transitive | MIT | yes |
| [process](https://pub.dev/packages/process) | 5.0.6 | transitive | BSD-3-Clause | yes |
| [provider](https://pub.dev/packages/provider) | 6.1.5+1 | direct | MIT | yes |
| [pub_semver](https://pub.dev/packages/pub_semver) | 2.2.1 | transitive | BSD-3-Clause | yes |
| [quick_actions](https://pub.dev/packages/quick_actions) | 1.1.1 | direct | BSD-3-Clause | yes |
| [quick_actions_android](https://pub.dev/packages/quick_actions_android) | 1.0.34 | transitive | BSD-3-Clause | yes |
| [quick_actions_ios](https://pub.dev/packages/quick_actions_ios) | 1.2.5 | transitive | BSD-3-Clause | yes |
| [quick_actions_platform_interface](https://pub.dev/packages/quick_actions_platform_interface) | 1.1.0 | transitive | BSD-3-Clause | yes |
| [record](https://pub.dev/packages/record) | 7.2.0 | direct | BSD-3-Clause | yes |
| [record_android](https://pub.dev/packages/record_android) | 2.3.0 | transitive | BSD-3-Clause | yes |
| [record_darwin](https://pub.dev/packages/record_darwin) | 2.0.0 | transitive | BSD-3-Clause | yes |
| [record_linux](https://pub.dev/packages/record_linux) | 2.2.0 | transitive | BSD-3-Clause | yes |
| [record_platform_interface](https://pub.dev/packages/record_platform_interface) | 2.2.0 | transitive | BSD-3-Clause | yes |
| [record_use](https://pub.dev/packages/record_use) | 1.1.1 | transitive | BSD-3-Clause | yes |
| [record_web](https://pub.dev/packages/record_web) | 2.2.0 | transitive | BSD-3-Clause | yes |
| [record_windows](https://pub.dev/packages/record_windows) | 2.4.0 | transitive | BSD-3-Clause | yes |
| [screen_retriever](https://pub.dev/packages/screen_retriever) | 0.2.2 | transitive | MIT | yes |
| [screen_retriever_linux](https://pub.dev/packages/screen_retriever_linux) | 0.2.2 | transitive | MIT | yes |
| [screen_retriever_macos](https://pub.dev/packages/screen_retriever_macos) | 0.2.2 | transitive | MIT | yes |
| [screen_retriever_platform_interface](https://pub.dev/packages/screen_retriever_platform_interface) | 0.2.2 | transitive | MIT | yes |
| [screen_retriever_windows](https://pub.dev/packages/screen_retriever_windows) | 0.2.2 | transitive | MIT | yes |
| [share_handler](https://pub.dev/packages/share_handler) | 0.0.25 | direct | MIT | yes |
| [share_handler_android](https://pub.dev/packages/share_handler_android) | 0.0.11 | transitive | MIT | yes |
| [share_handler_ios](https://pub.dev/packages/share_handler_ios) | 0.0.15 | transitive | MIT | yes |
| [share_handler_platform_interface](https://pub.dev/packages/share_handler_platform_interface) | 0.0.6 | transitive | MIT | yes |
| [shared_preferences](https://pub.dev/packages/shared_preferences) | 2.5.6 | direct | BSD-3-Clause | yes |
| [shared_preferences_android](https://pub.dev/packages/shared_preferences_android) | 2.5.5 | transitive | BSD-3-Clause | yes |
| [shared_preferences_foundation](https://pub.dev/packages/shared_preferences_foundation) | 2.6.2 | transitive | BSD-3-Clause | yes |
| [shared_preferences_linux](https://pub.dev/packages/shared_preferences_linux) | 2.4.1 | transitive | BSD-3-Clause | yes |
| [shared_preferences_platform_interface](https://pub.dev/packages/shared_preferences_platform_interface) | 2.4.2 | transitive | BSD-3-Clause | yes |
| [shared_preferences_web](https://pub.dev/packages/shared_preferences_web) | 2.4.3 | transitive | BSD-3-Clause | yes |
| [shared_preferences_windows](https://pub.dev/packages/shared_preferences_windows) | 2.4.1 | transitive | BSD-3-Clause | yes |
| [sky_engine](https://pub.dev/packages/sky_engine) | 0.0.0 | transitive | BSD-3-Clause | yes |
| [source_span](https://pub.dev/packages/source_span) | 1.10.2 | transitive | BSD-3-Clause | yes |
| [sqflite](https://pub.dev/packages/sqflite) | 2.4.6 | direct | BSD-2-Clause | yes |
| [sqflite_android](https://pub.dev/packages/sqflite_android) | 2.4.6 | transitive | BSD-2-Clause | yes |
| [sqflite_common](https://pub.dev/packages/sqflite_common) | 2.5.17 | transitive | BSD-2-Clause | yes |
| [sqflite_common_ffi](https://pub.dev/packages/sqflite_common_ffi) | 2.4.7 | direct | BSD-2-Clause | yes |
| [sqflite_darwin](https://pub.dev/packages/sqflite_darwin) | 2.4.6 | transitive | BSD-2-Clause | yes |
| [sqflite_platform_interface](https://pub.dev/packages/sqflite_platform_interface) | 2.4.4 | transitive | BSD-2-Clause | yes |
| [sqlite3](https://pub.dev/packages/sqlite3) | 3.9.2 | transitive | MIT | yes |
| [stack_trace](https://pub.dev/packages/stack_trace) | 1.12.2 | transitive | BSD-3-Clause | yes |
| [stream_channel](https://pub.dev/packages/stream_channel) | 2.1.4 | transitive | BSD-3-Clause | yes |
| [string_scanner](https://pub.dev/packages/string_scanner) | 1.4.1 | transitive | BSD-3-Clause | yes |
| [string_validator](https://pub.dev/packages/string_validator) | 1.2.0 | transitive | MIT | yes |
| [syncfusion_flutter_core](https://pub.dev/packages/syncfusion_flutter_core) | 33.2.15 | transitive | Syncfusion Community / commercial | **NO** |
| [syncfusion_flutter_pdf](https://pub.dev/packages/syncfusion_flutter_pdf) | 33.2.13 | direct | Syncfusion Community / commercial | **NO** |
| [syncfusion_flutter_pdfviewer](https://pub.dev/packages/syncfusion_flutter_pdfviewer) | 33.2.13 | direct | Syncfusion Community / commercial | **NO** |
| [syncfusion_flutter_signaturepad](https://pub.dev/packages/syncfusion_flutter_signaturepad) | 33.2.15 | transitive | Syncfusion Community / commercial | **NO** |
| [syncfusion_pdfviewer_linux](https://pub.dev/packages/syncfusion_pdfviewer_linux) | 33.2.15 | transitive | Syncfusion Community / commercial | **NO** |
| [syncfusion_pdfviewer_macos](https://pub.dev/packages/syncfusion_pdfviewer_macos) | 33.2.15 | transitive | Syncfusion Community / commercial | **NO** |
| [syncfusion_pdfviewer_platform_interface](https://pub.dev/packages/syncfusion_pdfviewer_platform_interface) | 33.2.15 | transitive | Syncfusion Community / commercial | **NO** |
| [syncfusion_pdfviewer_web](https://pub.dev/packages/syncfusion_pdfviewer_web) | 33.2.15 | transitive | Syncfusion Community / commercial | **NO** |
| [syncfusion_pdfviewer_windows](https://pub.dev/packages/syncfusion_pdfviewer_windows) | 33.2.15 | transitive | Syncfusion Community / commercial | **NO** |
| [synchronized](https://pub.dev/packages/synchronized) | 3.6.1+1 | transitive | MIT | yes |
| [term_glyph](https://pub.dev/packages/term_glyph) | 1.2.2 | transitive | BSD-3-Clause | yes |
| [test_api](https://pub.dev/packages/test_api) | 0.7.14 | transitive | BSD-3-Clause | yes |
| [timezone](https://pub.dev/packages/timezone) | 0.11.2 | direct | BSD-2-Clause | yes |
| [tray_manager](https://pub.dev/packages/tray_manager) | 0.9.1 | direct | MIT | yes |
| [typed_data](https://pub.dev/packages/typed_data) | 1.4.0 | transitive | BSD-3-Clause | yes |
| [uni_platform](https://pub.dev/packages/uni_platform) | 0.1.3 | transitive | MIT | yes |
| [universal_io](https://pub.dev/packages/universal_io) | 2.3.1 | transitive | Apache-2.0 | yes |
| [universal_platform](https://pub.dev/packages/universal_platform) | 1.1.0 | transitive | MIT | yes |
| [url_launcher](https://pub.dev/packages/url_launcher) | 6.3.3 | direct | BSD-3-Clause | yes |
| [url_launcher_android](https://pub.dev/packages/url_launcher_android) | 6.3.35 | transitive | BSD-3-Clause | yes |
| [url_launcher_ios](https://pub.dev/packages/url_launcher_ios) | 6.4.2 | transitive | BSD-3-Clause | yes |
| [url_launcher_linux](https://pub.dev/packages/url_launcher_linux) | 3.2.3 | transitive | BSD-3-Clause | yes |
| [url_launcher_macos](https://pub.dev/packages/url_launcher_macos) | 3.2.6 | transitive | BSD-3-Clause | yes |
| [url_launcher_platform_interface](https://pub.dev/packages/url_launcher_platform_interface) | 2.3.2 | transitive | BSD-3-Clause | yes |
| [url_launcher_web](https://pub.dev/packages/url_launcher_web) | 2.4.3 | transitive | BSD-3-Clause | yes |
| [url_launcher_windows](https://pub.dev/packages/url_launcher_windows) | 3.1.6 | transitive | BSD-3-Clause | yes |
| [uuid](https://pub.dev/packages/uuid) | 4.6.0 | direct | MIT | yes |
| [vector_graphics](https://pub.dev/packages/vector_graphics) | 1.3.2 | transitive | BSD-3-Clause | yes |
| [vector_graphics_codec](https://pub.dev/packages/vector_graphics_codec) | 1.2.0 | transitive | BSD-3-Clause | yes |
| [vector_graphics_compiler](https://pub.dev/packages/vector_graphics_compiler) | 1.3.4 | transitive | BSD-3-Clause | yes |
| [vector_math](https://pub.dev/packages/vector_math) | 2.4.4 | transitive | BSD-3-Clause | yes |
| [vm_service](https://pub.dev/packages/vm_service) | 15.4.0 | transitive | BSD-3-Clause | yes |
| [web](https://pub.dev/packages/web) | 1.1.2 | transitive | BSD-3-Clause | yes |
| [whisper_ggml](https://pub.dev/packages/whisper_ggml) | 2.10.0 | direct | MIT | yes |
| [win32](https://pub.dev/packages/win32) | 5.15.0 | transitive | BSD-3-Clause | yes |
| [win32_registry](https://pub.dev/packages/win32_registry) | 2.1.0 | transitive | BSD-3-Clause | yes |
| [window_manager](https://pub.dev/packages/window_manager) | 0.5.2 | direct | MIT | yes |
| [workmanager](https://pub.dev/packages/workmanager) | 0.10.10 | direct | MIT | yes |
| [workmanager_android](https://pub.dev/packages/workmanager_android) | 0.10.9 | transitive | MIT | yes |
| [workmanager_apple](https://pub.dev/packages/workmanager_apple) | 0.9.11 | transitive | MIT | yes |
| [workmanager_linux](https://pub.dev/packages/workmanager_linux) | 0.1.1+1 | transitive | MIT | yes |
| [workmanager_platform_interface](https://pub.dev/packages/workmanager_platform_interface) | 0.10.5 | transitive | MIT | yes |
| [workmanager_web](https://pub.dev/packages/workmanager_web) | 0.2.0 | transitive | MIT | yes |
| [xdg_directories](https://pub.dev/packages/xdg_directories) | 1.1.0 | transitive | BSD-3-Clause | yes |
| [xml](https://pub.dev/packages/xml) | 6.6.1 | transitive | MIT | yes |
| [yaml](https://pub.dev/packages/yaml) | 3.1.4 | transitive | MIT | yes |
<!-- packages:end -->


## Native libraries and system components

| Component | Where | License |
|---|---|---|
| Flutter engine and framework | every platform | BSD-3-Clause (and the licenses of its own dependencies, shown in the app's license page) |
| SQLite | bundled by `sqlite3` / `sqflite` | Public domain |
| whisper.cpp and ggml | built from source by `whisper_ggml` | MIT |
| PDFium (once Syncfusion is replaced) | bundled by `pdfrx` / `pdfium_flutter` | BSD-3-Clause and Apache-2.0 |
| nativeapi | built by the native-assets hook of `hotkey_manager` / `tray_manager` | MIT |
| Hunspell (`libhunspell`) | Linux, the system's library, opened at run time | MPL-1.1 / GPL-2.0 / LGPL-2.1 (tri-license) |
| Tesseract OCR | Linux and desktop, the system's program | Apache-2.0 |
| GStreamer | Linux, the system's library (audio playback) | LGPL-2.1 |
| PulseAudio `parecord` | Linux, the system's program (voice recording) | LGPL-2.1 |

## Machine-learning models

The models are not in the repository: the app downloads each one from
Hugging Face at a pinned commit and checks its SHA-256, only when the user turns
the feature on.

| Model | Used for | Source | License |
|---|---|---|---|
| bge-micro-v2 (`model.safetensors`, `vocab.txt`) | Semantic search (FR-7.8) | [TaylorAI/bge-micro-v2](https://huggingface.co/TaylorAI/bge-micro-v2) | MIT |
| Whisper base, `ggml-base-q5_1.bin` | Voice note transcription (FR-9.7) | [ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp), converted from [OpenAI Whisper](https://github.com/openai/whisper) | MIT |

The Python prototypes of `ia/` hold copies of two ONNX models for experiments,
not used by the app:

| Model | Path | License |
|---|---|---|
| all-MiniLM-L6-v2 ([sentence-transformers](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2)) | `ia/all-MiniLM-L6-v2-onnx/` | Apache-2.0 |
| bge-micro-v2 ([TaylorAI](https://huggingface.co/TaylorAI/bge-micro-v2)) | `ia/bge-micro-onnx/` | MIT |

## Spell check dictionaries

Not in the repository: `client/tool/fetch_dictionaries.dart` downloads them
from the [LibreOffice dictionaries](https://github.com/LibreOffice/dictionaries)
at a fixed tag before a Linux build, and the package ships them with their
readme files.

| Files | Language | Source | License |
|---|---|---|---|
| `fr.aff`, `fr.dic` | French | Grammalecte / Dicollecte | MPL-2.0 |
| `en_US.aff`, `en_US.dic` | English (US) | SCOWL | BSD-like (SCOWL license, `README_en_US.txt`) |

## Data

The repository held two sample texts for an early named-entity experiment:
`data/NER_1.txt`, the opening of the French Wikipedia article "Paris"
(CC BY-SA 4.0, © Wikipedia contributors), and `data/NER_2.txt`, invented
sentences. Nothing used them any more and they were removed; they remain in the
git history, where `data/NER_1.txt` is under CC BY-SA 4.0, from
[fr.wikipedia.org/wiki/Paris](https://fr.wikipedia.org/wiki/Paris).
