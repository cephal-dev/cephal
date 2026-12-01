import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';

/// The localization delegates of the app: its own strings and the Material,
/// Cupertino and widgets ones.
///
/// Use this list, not `appLocalizationsDelegates`: the file
/// made by `flutter gen-l10n` (Flutter 3.50) still lists the delegates of
/// `flutter_localizations`, whose `MaterialLocalizations` and
/// `CupertinoLocalizations` are not the types the widgets of `material_ui` and
/// `cupertino_ui` look up, so they would fall back to English.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];
