import 'package:Cephal/services/photo_capture.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What a tap on the add button does: a note in the folder shown, or in the
/// Inbox (FR-4.8).
enum AddButtonTap { folder, inbox }

/// What a long press (or a right click) on the add button does: one of the
/// same notes, whatever the tap does, or a list of [actions] above it.
enum AddButtonLongPress { folder, inbox, actions }

/// The actions of the list, from the top of the screen to the button: the
/// last ones are the nearest to the thumb.
enum AddButtonAction {
  template,
  file,
  choosePhoto,
  photo,
  voiceNote,
  folder,
  inboxNote,
  folderNote,
}

/// What the add button of the home screen does (FR-4.5), chosen in the
/// settings. Kept in `shared_preferences`, on this device only: a phone and
/// a computer are not used the same way.
class AddButtonSettings extends ChangeNotifier {
  AddButtonSettings._();

  static final AddButtonSettings instance = AddButtonSettings._();

  static const _tapKey = 'add_button.tap';
  static const _longPressKey = 'add_button.long_press';

  /// The actions taken out, not the ones kept: an action added by a later
  /// version shows.
  static const _hiddenKey = 'add_button.hidden_actions';
  static const _microphoneKey = 'add_button.microphone';

  var _tap = AddButtonTap.folder;
  var _longPress = AddButtonLongPress.actions;
  var _hidden = <AddButtonAction>{};
  var _microphone = true;

  AddButtonTap get tap => _tap;
  AddButtonLongPress get longPress => _longPress;

  /// Whether the small microphone button is above the add button.
  bool get microphone => _microphone;

  /// The actions this device can do: no camera and no photo library on a
  /// computer.
  static List<AddButtonAction> available() => [
    for (final action in AddButtonAction.values)
      if (PhotoCapture.available ||
          (action != AddButtonAction.photo &&
              action != AddButtonAction.choosePhoto))
        action,
  ];

  /// The actions of the list, in its order; never empty.
  List<AddButtonAction> get actions {
    final shown = [
      for (final action in available())
        if (!_hidden.contains(action)) action,
    ];
    return shown.isEmpty ? const [AddButtonAction.folderNote] : shown;
  }

  /// Whether the long press opens the list.
  bool get opensList => _longPress == AddButtonLongPress.actions;

  /// Whether the button makes folders. When it does not, "Create folder" is
  /// in the strip under the home bar (`HomeListBar`) instead: there is always
  /// one place for it.
  bool get makesFolders =>
      opensList && actions.contains(AddButtonAction.folder);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _tap =
          AddButtonTap.values.asNameMap()[prefs.getString(_tapKey)] ??
          AddButtonTap.folder;
      _longPress =
          AddButtonLongPress.values.asNameMap()[prefs.getString(
            _longPressKey,
          )] ??
          AddButtonLongPress.actions;
      final hidden = prefs.getStringList(_hiddenKey) ?? const [];
      _hidden = {
        for (final action in AddButtonAction.values)
          if (hidden.contains(action.name)) action,
      };
      _microphone = prefs.getBool(_microphoneKey) ?? true;
      notifyListeners();
    } catch (e) {
      debugPrint('Reading the add button settings failed: $e');
    }
  }

  Future<void> setTap(AddButtonTap tap) async {
    if (tap == _tap) return;
    _tap = tap;
    notifyListeners();
    await _write((p) => p.setString(_tapKey, tap.name));
  }

  Future<void> setLongPress(AddButtonLongPress longPress) async {
    if (longPress == _longPress) return;
    _longPress = longPress;
    notifyListeners();
    await _write((p) => p.setString(_longPressKey, longPress.name));
  }

  /// Puts [action] in the list or takes it out. The last one stays: an
  /// empty list would leave a long press that does nothing.
  Future<void> setAction(AddButtonAction action, {required bool shown}) async {
    final now = actions;
    if (now.contains(action) == shown) return;
    if (!shown && now.length == 1) return;
    _hidden = {
      // What [actions] shows, even when everything had been taken out.
      for (final a in AddButtonAction.values)
        if (a == action ? !shown : _hidden.contains(a) && !now.contains(a)) a,
    };
    notifyListeners();
    await _write(
      (p) => p.setStringList(_hiddenKey, [for (final a in _hidden) a.name]),
    );
  }

  Future<void> setMicrophone(bool shown) async {
    if (shown == _microphone) return;
    _microphone = shown;
    notifyListeners();
    await _write((p) => p.setBool(_microphoneKey, shown));
  }

  Future<void> _write(Future<bool> Function(SharedPreferences) write) async {
    try {
      await write(await SharedPreferences.getInstance());
    } catch (e) {
      debugPrint('Saving the add button settings failed: $e');
    }
  }

  /// Back to the defaults, for tests.
  @visibleForTesting
  void reset() {
    _tap = AddButtonTap.folder;
    _longPress = AddButtonLongPress.actions;
    _hidden = {};
    _microphone = true;
    notifyListeners();
  }
}
