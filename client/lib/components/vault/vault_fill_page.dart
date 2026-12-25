import 'dart:async';

import 'package:Cephal/components/vault/vault_open.dart';
import 'package:Cephal/components/vault/vault_widgets.dart';
import 'package:Cephal/l10n/app_localizations.dart';
import 'package:Cephal/vault/device_keys.dart';
import 'package:Cephal/vault/fill/fill.dart';
import 'package:Cephal/vault/fill/fill_host.dart';
import 'package:Cephal/vault/fill/site.dart';
import 'package:Cephal/vault/vault.dart';
import 'package:Cephal/vault/vault_item.dart';

import 'package:material_ui/material_ui.dart';

/// What was filled last: a site that asks for the name, then for the password
/// on another page, gets the same login without a question.
class LastFill {
  LastFill({
    required this.place,
    required this.id,
    required this.hadPassword,
    required this.at,
  });

  final String place;
  final String id;
  final bool hadPassword;
  final DateTime at;

  static const lasts = Duration(minutes: 2);
}

/// The screen over an app or a browser that fills a login from the vault, or
/// saves the one just typed (vault design §8.2).
class VaultFillPage extends StatefulWidget {
  const VaultFillPage({
    super.key,
    required this.vault,
    required this.request,
    required this.suffixes,
    required this.host,
    this.last,
    this.onFilled,
    this.onEnded,
    this.clock = DateTime.now,
  });

  /// Null when the app has to be opened once first.
  final Vault? vault;
  final FillRequest request;
  final PublicSuffixes suffixes;
  final FillHost host;
  final LastFill? last;
  final ValueChanged<LastFill>? onFilled;

  /// The answer was given, whatever it is.
  final VoidCallback? onEnded;
  final DateTime Function() clock;

  @override
  State<VaultFillPage> createState() => _VaultFillPageState();
}

class _VaultFillPageState extends State<VaultFillPage> {
  final _search = TextEditingController();
  Object? _error;
  var _asking = false;

  /// Whether what needs no question was looked at since the vault opened: a
  /// change made on this screen is not to be answered by itself.
  var _looked = false;

  /// The answer was given: nothing more is shown.
  var _done = false;

  FillRequest get _request => widget.request;
  FillTarget get _target => _request.target;
  bool get _saves => _request.typed != null;

  @override
  void initState() {
    super.initState();
    widget.vault?.addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    widget.vault?.removeListener(_look);
    _search.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final vault = widget.vault;
    if (vault == null) return;
    try {
      // What the app or a sync changed since the last time.
      await vault.reload();
    } catch (e) {
      debugPrint('Vault: reading it for the filling failed: ${e.runtimeType}');
      if (mounted) setState(() => _error = e);
      return;
    }
    if (!mounted) return;
    if (vault.state == VaultState.locked && vault.way == UnlockWay.device) {
      await _unlock();
    }
    _look();
  }

  Future<void> _unlock() async {
    if (_asking) return;
    setState(() {
      _asking = true;
      _error = null;
    });
    final reason = AppLocalizations.of(context).vaultReason;
    try {
      await widget.vault!.unlockWithDevice(reason: reason);
    } catch (e) {
      if (mounted) _error = e;
    }
    if (mounted) setState(() => _asking = false);
  }

  /// Once the vault is open: what needs no question is done at once.
  void _look() {
    final vault = widget.vault;
    if (!mounted || _done || vault == null) return;
    if (vault.state != VaultState.open) {
      _looked = false;
      return;
    }
    if (_looked) return;
    _looked = true;
    if (_request.typed case final typed?) {
      final plan = SavePlan.of(
        target: _target,
        username: typed.username,
        password: typed.password,
        items: vault.items,
        suffixes: widget.suffixes,
      );
      if (plan.isKnown) {
        _close(AppLocalizations.of(context).vaultFillKnown);
      }
      return;
    }
    if (!_target.isSure(widget.suffixes)) return;
    final matches = _target.matches(vault.items, widget.suffixes);
    final last = widget.last;
    final again =
        last != null &&
        last.place == _place &&
        widget.clock().difference(last.at) < LastFill.lasts;
    if (again && !last.hadPassword && _request.wantsPassword) {
      // The second page of a site that asks in two times.
      for (final item in matches) {
        if (item.id == last.id) return unawaited(_fill(item));
      }
    }
    // Asked twice for the same thing: it was not the right login.
    if (again && last.hadPassword == _request.wantsPassword) return;
    if (matches.length == 1) unawaited(_fill(matches.single));
  }

  String get _place => switch (_target) {
    SiteTarget(:final address) => '$address',
    AppTarget(:final app) => '${app.package} ${app.cert}',
  };

  Future<void> _fill(VaultItem item) async {
    if (_done) return;
    setState(() => _done = true);
    widget.vault?.onUse?.call();
    widget.onFilled?.call(
      LastFill(
        place: _place,
        id: item.id,
        hadPassword: _request.wantsPassword,
        at: widget.clock(),
      ),
    );
    await widget.host.fill(
      username: item.data.username,
      password: item.data.password,
    );
    widget.onEnded?.call();
  }

  Future<void> _close([String? message]) async {
    if (_done) return;
    setState(() => _done = true);
    await widget.host.close(message: message);
    widget.onEnded?.call();
  }

  /// A login made for something else: the user is told what for, and says.
  Future<void> _fillOther(VaultItem item) async {
    final l10n = AppLocalizations.of(context);
    final data = item.data;
    final places = [
      for (final url in data.urls) SiteAddress.parse(url)?.host ?? url,
      for (final app in data.apps) app.name.isEmpty ? app.package : app.name,
    ];
    // A page that got a login by mistake must not get it again by itself.
    final canLink =
        _target.isSure(widget.suffixes) &&
        (_target is AppTarget || places.isEmpty);
    final answer = await showDialog<_Other>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(l10n.vaultFillOtherTitle(data.name, _target.name)),
            content: SingleChildScrollView(
              child: Text(
                places.isEmpty
                    ? l10n.vaultFillOtherNone
                    : _target is SiteTarget
                    ? l10n.vaultFillOtherSite(places.join(', '), _target.name)
                    : l10n.vaultFillOtherApp(places.join(', '), _target.name),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l10n.cancel),
              ),
              TextButton(
                key: const ValueKey('vault-fill-once'),
                onPressed: () => Navigator.pop(context, _Other.once),
                child: Text(l10n.vaultFillOnce),
              ),
              if (canLink)
                FilledButton(
                  key: const ValueKey('vault-fill-link'),
                  onPressed: () => Navigator.pop(context, _Other.always),
                  child: Text(l10n.vaultFillAlways),
                ),
            ],
          ),
    );
    if (answer == null || !mounted) return;
    if (answer == _Other.always) {
      try {
        await widget.vault!.change(
          item.id,
          _target.link(data, widget.suffixes),
        );
      } catch (e) {
        debugPrint('Vault: linking a login failed: ${e.runtimeType}');
        if (mounted) setState(() => _error = e);
        return;
      }
    }
    await _fill(item);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final vault = widget.vault;
    final Widget page;
    if (vault == null) {
      page = _frame(l10n, _openApp(l10n, l10n.vaultFillUpdate));
    } else {
      page = VaultFrame(
        vault: vault,
        open: false,
        child: ListenableBuilder(
          listenable: vault,
          builder: (context, _) => _frame(l10n, _body(l10n, vault)),
        ),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: page,
    );
  }

  Widget _frame(AppLocalizations l10n, Widget body) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      leading: IconButton(
        key: const ValueKey('vault-fill-close'),
        icon: const Icon(Icons.close),
        tooltip: l10n.cancel,
        onPressed: _close,
      ),
      title: Text(_saves ? l10n.vaultFillSaveTitle : l10n.vaultFillTitle),
    ),
    // Locked again meanwhile, or answered: nothing of the vault stays.
    body: _done ? const SizedBox.shrink() : body,
  );

  Widget _openApp(AppLocalizations l10n, String text) => VaultMessage(
    icon: Icons.lock_outline,
    title: l10n.vaultTitle,
    body: text,
    children: [
      VaultButton(
        key: const ValueKey('vault-fill-app'),
        label: l10n.vaultFillOpenApp,
        onPressed: () async {
          await widget.host.openApp();
          await _close();
        },
      ),
    ],
  );

  Widget _body(AppLocalizations l10n, Vault vault) => switch (vault.state) {
    VaultState.loading =>
      _error == null
          ? const Center(child: CircularProgressIndicator())
          : _openApp(l10n, vaultErrorText(l10n, _error!)),
    VaultState.none => _openApp(l10n, l10n.vaultFillNone),
    VaultState.away => _openApp(l10n, l10n.vaultFillAway),
    VaultState.locked => _locked(l10n, vault),
    VaultState.open =>
      _saves
          ? _SaveForm(
            vault: vault,
            request: _request,
            suffixes: widget.suffixes,
            onSaved: _close,
          )
          : _list(l10n, vault),
  };

  Widget _locked(AppLocalizations l10n, Vault vault) => VaultMessage(
    icon: Icons.lock_outline,
    title: l10n.vaultLockedTitle,
    body:
        _saves
            ? l10n.vaultFillLockedSave(_target.name)
            : l10n.vaultFillLocked(_target.name),
    children: [
      if (vault.way == UnlockWay.code)
        VaultCodeField(vault: vault)
      else ...[
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              vaultErrorText(l10n, error),
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        VaultButton(
          key: const ValueKey('vault-unlock'),
          icon: Icons.fingerprint,
          label: l10n.vaultUnlock,
          onPressed: _asking ? null : _unlock,
        ),
      ],
    ],
  );

  Widget _list(AppLocalizations l10n, Vault vault) {
    final logins = [
      for (final item in vault.items)
        if (item.data.kind == VaultItemKind.login) item,
    ];
    final sure = _target.isSure(widget.suffixes);
    final matches =
        sure ? _target.matches(logins, widget.suffixes) : const <VaultItem>[];
    final ids = {for (final m in matches) m.id};
    final others = [
      for (final item in searchVault(logins, _search.text))
        if (!ids.contains(item.id)) item,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 32),
      children: [
        if (_doubt(l10n, _target, widget.suffixes) case final doubt?)
          VaultNotice(
            key: const ValueKey('vault-fill-doubt'),
            icon: Icons.warning_amber_outlined,
            text: doubt,
            strong: true,
          ),
        if (_error case final error?)
          VaultNotice(
            icon: Icons.error_outline,
            text: vaultErrorText(l10n, error),
            strong: true,
          ),
        _title(
          matches.isEmpty
              ? l10n.vaultFillNothing(_target.name)
              : l10n.vaultFillFor(_target.name),
        ),
        for (final item in matches)
          _tile(item, 'vault-fill-${item.id}', () => _fill(item)),
        if (logins.length > matches.length) ...[
          const SizedBox(height: 8),
          _title(l10n.vaultFillOthers),
          Padding(
            padding: const EdgeInsets.all(8),
            child: VaultSearchField(
              controller: _search,
              onChanged: () => setState(() {}),
            ),
          ),
          for (final item in others)
            _tile(item, 'vault-fill-other-${item.id}', () => _fillOther(item)),
        ],
      ],
    );
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _tile(VaultItem item, String key, VoidCallback onTap) => ListTile(
    key: ValueKey(key),
    leading: VaultLetter(item: item),
    title: Text(item.data.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      item.data.username,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    onTap: onTap,
  );
}

enum _Other { once, always }

/// Why Cephal cannot say for sure who asks; null when it can.
String? _doubt(
  AppLocalizations l10n,
  FillTarget target,
  PublicSuffixes suffixes,
) => switch (target) {
  _ when target.isSure(suffixes) => null,
  SiteTarget(isBrowserKnown: false, :final browser) => l10n
      .vaultFillDoubtBrowser(
        browser.name.isEmpty ? browser.package : browser.name,
        target.name,
      ),
  SiteTarget(:final page) => l10n.vaultFillDoubtFrame(page.host, target.name),
  AppTarget() => l10n.vaultFillDoubtApp,
};

/// The login just typed, before it goes in the vault.
class _SaveForm extends StatefulWidget {
  const _SaveForm({
    required this.vault,
    required this.request,
    required this.suffixes,
    required this.onSaved,
  });

  final Vault vault;
  final FillRequest request;
  final PublicSuffixes suffixes;
  final void Function(String message) onSaved;

  @override
  State<_SaveForm> createState() => _SaveFormState();
}

class _SaveFormState extends State<_SaveForm> {
  FillTarget get _target => widget.request.target;

  late final SavePlan _plan;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _name;

  /// The login to change; empty for a new one.
  late String _choice;
  var _shown = false;
  var _saving = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    final typed = widget.request.typed!;
    _plan = SavePlan.of(
      target: _target,
      username: typed.username,
      password: typed.password,
      items: widget.vault.items,
      suffixes: widget.suffixes,
    );
    final suggested = _plan.suggested;
    _choice = suggested?.id ?? '';
    _username = TextEditingController(
      text:
          typed.username.isEmpty
              ? suggested?.data.username ?? ''
              : typed.username,
    );
    _password = TextEditingController(text: typed.password);
    _name = TextEditingController(
      text: SavePlan.nameFor(_target, widget.suffixes),
    );
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    final username = _username.text.trim();
    try {
      final before = widget.vault.item(_choice);
      final String name;
      if (before == null) {
        final typed = _name.text.trim();
        name =
            typed.isEmpty ? SavePlan.nameFor(_target, widget.suffixes) : typed;
        await widget.vault.add(
          SavePlan.login(
            target: _target,
            name: name,
            username: username,
            password: _password.text,
            suffixes: widget.suffixes,
          ),
        );
      } else {
        name = before.data.name;
        await widget.vault.change(before.id, {
          'password': _password.text,
          if (username.isNotEmpty && username != before.data.username)
            'username': username,
          ..._target.link(before.data, widget.suffixes),
        });
      }
      widget.onSaved(
        before == null
            ? l10n.vaultFillSaved(name)
            : l10n.vaultFillUpdated(name),
      );
    } catch (e) {
      debugPrint('Vault: saving a login failed: ${e.runtimeType}');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e;
      });
    }
  }

  Widget _text(
    String key,
    String label,
    TextEditingController controller, {
    bool secret = false,
    TextInputType? keyboard,
  }) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        key: ValueKey(key),
        controller: controller,
        obscureText: secret && !_shown,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          suffixIcon:
              secret
                  ? IconButton(
                    icon: Icon(
                      _shown
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    tooltip: _shown ? l10n.vaultHide : l10n.vaultShow,
                    onPressed: () => setState(() => _shown = !_shown),
                  )
                  : null,
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final doubt = _doubt(l10n, _target, widget.suffixes);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(
          l10n.vaultFillSaveFor(_target.name),
          style: theme.textTheme.titleMedium,
        ),
        if (doubt != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              doubt,
              key: const ValueKey('vault-fill-doubt'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        if (_plan.choices.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: RadioGroup<String>(
              groupValue: _choice,
              onChanged: (id) => setState(() => _choice = id ?? ''),
              child: Column(
                children: [
                  for (final item in _plan.choices)
                    RadioListTile<String>(
                      key: ValueKey('vault-fill-change-${item.id}'),
                      contentPadding: EdgeInsets.zero,
                      value: item.id,
                      title: Text(l10n.vaultFillChange(item.data.name)),
                      subtitle: Text(item.data.username),
                    ),
                  RadioListTile<String>(
                    key: const ValueKey('vault-fill-new'),
                    contentPadding: EdgeInsets.zero,
                    value: '',
                    title: Text(l10n.vaultFillNew),
                  ),
                ],
              ),
            ),
          ),
        if (_choice.isEmpty)
          _text('vault-fill-name', l10n.vaultFieldName, _name),
        _text(
          'vault-fill-username',
          l10n.vaultFieldUser,
          _username,
          keyboard: TextInputType.emailAddress,
        ),
        _text(
          'vault-fill-password',
          l10n.vaultFieldPassword,
          _password,
          secret: true,
        ),
        if (_choice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.vaultFillChangeHint,
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              vaultErrorText(l10n, error),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 20),
        VaultButton(
          key: const ValueKey('vault-fill-save'),
          label: _choice.isEmpty ? l10n.vaultSave : l10n.vaultFillUpdateButton,
          onPressed: _saving || _password.text.isEmpty ? null : _save,
        ),
      ],
    );
  }
}
