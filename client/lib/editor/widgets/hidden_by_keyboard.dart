import 'package:material_ui/material_ui.dart';

/// Shows [child] only while the on-screen keyboard is down. Its state is kept
/// meanwhile.
///
/// The keyboard is read from the window: the pages around a note (the home's
/// tabs, a `Scaffold`) take it out of the [MediaQuery] they give.
class HiddenByKeyboard extends StatefulWidget {
  const HiddenByKeyboard({super.key, required this.child});

  final Widget child;

  @override
  State<HiddenByKeyboard> createState() => _HiddenByKeyboardState();
}

class _HiddenByKeyboardState extends State<HiddenByKeyboard>
    with WidgetsBindingObserver {
  var _keyboard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard = _isUp;
  }

  @override
  void didChangeMetrics() {
    if (_isUp != _keyboard) setState(() => _keyboard = _isUp);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _isUp => View.of(context).viewInsets.bottom > 0;

  @override
  Widget build(BuildContext context) =>
      Visibility(visible: !_keyboard, maintainState: true, child: widget.child);
}
