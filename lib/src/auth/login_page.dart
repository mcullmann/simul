import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../skin/skin.dart';
import 'login_form.dart';
import 'no_account.dart';
import 'session_controller.dart';

class LoginPage extends ConsumerWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final skin = context.skin;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: skin.accent,
                        borderRadius: BorderRadius.circular(
                          skin.roundAvatars ? 28 : 16,
                        ),
                      ),
                      child: Icon(
                        Icons.chat_bubble_rounded,
                        color: skin.onAccent,
                        size: 26,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Simul',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.8,
                      color: skin.text,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Melde dich mit deinem Matrix-Konto an.',
                    style: TextStyle(color: skin.textMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  LoginForm(onSubmit: ref.read(sessionProvider.notifier).login),
                  const SizedBox(height: 12),
                  TextButton(
                    key: const Key('no-account'),
                    onPressed: () => showNoAccountDialog(context),
                    child: const Text('Noch kein Konto?'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
