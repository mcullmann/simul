import 'package:material_ui/material_ui.dart';

import '../core/messenger_core.dart';

/// Benutzername, Server und Passwort. Das Passwort bleibt nur im Feld.
class LoginForm extends StatefulWidget {
  const LoginForm({super.key, required this.onSubmit, this.homeserver = ''});

  /// Wirft eine [CoreException], wenn es nicht geklappt hat.
  final Future<void> Function({
    required String homeserver,
    required String username,
    required String password,
  })
  onSubmit;
  final String homeserver;

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  final _formKey = GlobalKey<FormState>();
  late final _homeserver = TextEditingController(text: widget.homeserver);
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _visible = false;
  String? _error;

  /// Der Server ist von Hand eingetragen und folgt nicht mehr der Matrix-ID.
  late bool _ownServer = widget.homeserver.isNotEmpty;

  @override
  void dispose() {
    _homeserver.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        homeserver: _homeserver.text.trim(),
        username: _username.text.trim(),
        password: _password.text,
      );
    } on CoreException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// In `@name:server.de` steht der Server schon drin.
  void _onUsername(String value) {
    if (_ownServer) return;
    final id = RegExp(r'^@[^:\s]+:(\S*)$').firstMatch(value.trim());
    _homeserver.text = id?[1] ?? '';
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Bitte ausfüllen' : null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('username'),
              controller: _username,
              decoration: const InputDecoration(
                labelText: 'Benutzername oder Matrix-ID',
                hintText: '@name:matrix.org',
              ),
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.username],
              textInputAction: TextInputAction.next,
              onChanged: _onUsername,
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('homeserver'),
              controller: _homeserver,
              decoration: const InputDecoration(
                labelText: 'Server',
                hintText: 'matrix.org',
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              onChanged: (_) => _ownServer = true,
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('password'),
              controller: _password,
              decoration: InputDecoration(
                labelText: 'Passwort',
                suffixIcon: IconButton(
                  key: const Key('show-password'),
                  tooltip: _visible
                      ? 'Passwort verbergen'
                      : 'Passwort anzeigen',
                  onPressed: () => setState(() => _visible = !_visible),
                  icon: Icon(
                    _visible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                  ),
                ),
              ),
              obscureText: !_visible,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _submit(),
              validator: (v) =>
                  (v == null || v.isEmpty) ? 'Bitte ausfüllen' : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const Key('login-error'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('login-button'),
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Anmelden'),
            ),
          ],
        ),
      ),
    );
  }
}
