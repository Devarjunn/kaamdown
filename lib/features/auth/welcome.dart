import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';
import '../../shared/widgets/paper_page.dart';

class Welcome extends StatefulWidget {
  const Welcome({required this.auth, super.key});
  final GoTrueClient auth;

  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _create = false, _busy = false;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    final name = _name.text.trim();
    if ((_create && name.isEmpty) || !email.contains('@') || password.isEmpty) {
      setState(
        () => _message = 'Fill in each field with a valid email and password.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      final result = _create
          ? await widget.auth.signUp(
              email: email,
              password: password,
              data: {'name': name},
            )
          : await widget.auth.signInWithPassword(
              email: email,
              password: password,
            );
      if (result.session == null) {
        message =
            'Check the local test inbox for a confirmation link, then sign in.';
      }
    } on AuthRetryableFetchException {
      message =
          'Cannot reach local Supabase. Check the connection and try again.';
    } on AuthException catch (error) {
      message = switch (error.code) {
        'weak_password' => 'Choose a longer password for this test account.',
        'user_already_exists' => 'Account already exists. Try signing in.',
        'email_not_confirmed' =>
          'Confirm the address in the local test inbox first.',
        _ =>
          _create
              ? 'Could not create this account. Check your details.'
              : 'Sign-in failed. Check your email and password.',
      };
    } catch (_) {
      message =
          'Cannot reach local Supabase. Check the connection and try again.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = _create ? 'Create account' : 'Sign in';
    return PaperPage(
      'Welcome',
      'Local Supabase · Use a test account only.',
      children: [
        Text(label, style: HoneyPot.type(22, 800)),
        if (_create) PaperField('Name', _name, enabled: !_busy),
        PaperField('Email', _email, email: true, enabled: !_busy),
        PaperField('Password', _password, password: true, enabled: !_busy),
        if (_message != null)
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.error
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _message!,
                style: HoneyPot.type(
                  14,
                  650,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ),
        if (_busy)
          const LinearProgressIndicator()
        else ...[
          PaperButton(label, mic: true, onPressed: _submit),
          PaperButton(
            _create ? 'Back to sign in' : 'Create account',
            link: true,
            onPressed: () => setState(() {
              _create = !_create;
              _message = null;
              _password.clear();
            }),
          ),
        ],
      ],
    );
  }
}
