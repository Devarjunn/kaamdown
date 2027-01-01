import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/planner_art.dart';
import 'google_auth_service.dart';
import 'google_logo.dart';
import 'pico_auth_mascot.dart';

const emailCallback = 'kaamdown.egjzqcrcmldgcfmzgkuv://auth/callback';

enum _Page {
  welcome('Create account'),
  login('Sign in'),
  register('Create account'),
  forgot('Send reset link'),
  change('Save new password'),
  account('Sign out');

  const _Page(this.action);
  final String action;
}

class HostedAuth extends StatefulWidget {
  const HostedAuth({
    required this.auth,
    required this.codes,
    this.googleAuth,
    this.onAuthenticated,
    this.onContinueOffline,
    this.notice,
    this.startRecovery = false,
    super.key,
  });

  final GoTrueClient auth;
  final Stream<String> codes;
  final GoogleAuthService? googleAuth;
  final VoidCallback? onAuthenticated;
  final VoidCallback? onContinueOffline;
  final String? notice;
  final bool startRecovery;

  @override
  State<HostedAuth> createState() => _HostedAuthState();
}

class _HostedAuthState extends State<HostedAuth> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _repeatFocus = FocusNode();
  final _inputLookRatio = ValueNotifier<double>(0.0);

  late final StreamSubscription<String> _links;
  late final StreamSubscription<AuthState> _sessions;
  late final AppLifecycleListener _lifecycle;

  static const _taglines = <String>[
    'Life gets busy. Kaamdown.',
    'Less on your mind. More in your day.',
    'You talk. We organise.',
    'Small steps, calm days.',
    'Speak it once. Sort it gently.',
  ];

  _Page _page = _Page.welcome;
  int _taglineIndex = 0;
  bool _busy = false;
  bool _busyGoogle = false;
  bool _showResend = false;
  bool _passwordObscured = true;
  bool _peekingPassword = false;
  bool _authSuccess = false;
  bool _excitedTransition = false;
  bool _hasError = false;
  bool _paused = false;
  String? _message;
  String? _pendingCode;
  Timer? _taglineTimer;
  Timer? _peekTimer;
  Timer? _excitedTimer;

  static const _invalidLink =
      'This link is invalid or expired. Request a new link and open the latest email on this phone.';
  static const _offline =
      'Could not reach Kaamdown. Check your connection and try again.';

  bool get _needsEmail =>
      _page == _Page.login || _page == _Page.register || _page == _Page.forgot;
  bool get _needsPassword =>
      _page == _Page.login || _page == _Page.register || _page == _Page.change;

  PicoAuthMood get _mood {
    if (_authSuccess) return PicoAuthMood.success;
    if (_busy) return PicoAuthMood.loading;
    if (_excitedTransition) return PicoAuthMood.excited;
    if (_page == _Page.welcome) return PicoAuthMood.wavingHi;
    if (_passwordFocus.hasFocus || _repeatFocus.hasFocus) {
      if (_peekingPassword && !_passwordObscured) {
        return PicoAuthMood.peekingPassword;
      }
      return PicoAuthMood.coveringEyes;
    }
    if (_emailFocus.hasFocus || _nameFocus.hasFocus) {
      return PicoAuthMood.lookingAtInput;
    }
    if (_hasError && _message != null) return PicoAuthMood.error;
    return PicoAuthMood.idle;
  }

  @override
  void initState() {
    super.initState();
    if (widget.startRecovery) {
      _page = _Page.forgot;
    } else if (widget.notice != null) {
      // Scenario B: returning from an expired session opens Sign in directly with notice.
      _page = _Page.login;
    }
    _message = widget.notice;
    _name.addListener(_onTextCaretChanged);
    _email.addListener(_onTextCaretChanged);
    _nameFocus.addListener(_onFocusChanged);
    _emailFocus.addListener(_onFocusChanged);
    _passwordFocus.addListener(_onFocusChanged);
    _repeatFocus.addListener(_onFocusChanged);
    _lifecycle = AppLifecycleListener(
      onHide: () => setState(() => _paused = true),
      onPause: () => setState(() => _paused = true),
      onResume: () => setState(() => _paused = false),
    );
    _sessions = widget.auth.onAuthStateChange.listen(
      (_) => _checkSession(),
      onError: (Object _) => _checkSession(),
    );
    _links = widget.codes.listen(_receive, onError: (Object _) => _receive(''));
    _startTaglineShuffle();
  }

  void _startTaglineShuffle() {
    _taglineTimer?.cancel();
    _taglineTimer = Timer.periodic(const Duration(milliseconds: 3400), (_) {
      if (!mounted ||
          _paused ||
          _page != _Page.welcome ||
          MediaQuery.disableAnimationsOf(context)) {
        return;
      }
      setState(() {
        _taglineIndex = (_taglineIndex + 1) % _taglines.length;
      });
    });
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (!_passwordFocus.hasFocus && !_repeatFocus.hasFocus) {
      _peekTimer?.cancel();
      _peekingPassword = false;
    }
    setState(() {});
  }

  // Paint-only horizontal caret look ratio for Name/Email fields (ZERO rebuilds while typing!).
  // Never inspects password characters!
  void _onTextCaretChanged() {
    if (!mounted) return;
    final ctrl = _nameFocus.hasFocus
        ? _name
        : _emailFocus.hasFocus
        ? _email
        : null;
    if (ctrl == null) return;
    final len = ctrl.text.length;
    final offset = ctrl.selection.baseOffset;
    final effective = offset >= 0 ? offset : len;
    final nextRatio = ((effective / 24.0).clamp(0.0, 1.0) * 2.0) - 1.0;
    if ((nextRatio - _inputLookRatio.value).abs() > 0.04) {
      _inputLookRatio.value = nextRatio;
    }
  }

  void _onPasswordObscuredChanged(bool obscured) {
    if (!mounted) return;
    _passwordObscured = obscured;
    _peekTimer?.cancel();
    if (!obscured && (_passwordFocus.hasFocus || _repeatFocus.hasFocus)) {
      setState(() => _peekingPassword = true);
      _peekTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _peekingPassword = false);
      });
    } else {
      setState(() => _peekingPassword = false);
    }
  }

  void _triggerExcitedTransition() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _excitedTimer?.cancel();
    setState(() => _excitedTransition = true);
    _excitedTimer = Timer(const Duration(milliseconds: 520), () {
      if (mounted) setState(() => _excitedTransition = false);
    });
  }

  @override
  void dispose() {
    _taglineTimer?.cancel();
    _peekTimer?.cancel();
    _excitedTimer?.cancel();
    unawaited(_links.cancel());
    unawaited(_sessions.cancel());
    _name.removeListener(_onTextCaretChanged);
    _email.removeListener(_onTextCaretChanged);
    _nameFocus.removeListener(_onFocusChanged);
    _emailFocus.removeListener(_onFocusChanged);
    _passwordFocus.removeListener(_onFocusChanged);
    _repeatFocus.removeListener(_onFocusChanged);
    _nameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _repeatFocus.dispose();
    _inputLookRatio.dispose();
    _lifecycle.dispose();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _checkSession() {
    if (!mounted || _busy || widget.auth.currentSession != null) {
      return;
    }
    if (_page == _Page.account || _page == _Page.change) {
      _show(
        _Page.login,
        'Your session expired. Sign in or request a new link.',
      );
    }
  }

  void _show(_Page page, [String? message, bool celebrate = false]) {
    if (!mounted) {
      return;
    }
    _password.clear();
    _repeat.clear();
    _passwordObscured = true;
    _peekingPassword = false;
    _peekTimer?.cancel();
    if (page == _Page.account || page == _Page.change) {
      _email.clear();
      _name.clear();
      _showResend = false;
    }
    setState(() {
      _page = page;
      _message = message;
      _hasError = false;
      _authSuccess = page == _Page.account;
    });
    if (celebrate) {
      _triggerExcitedTransition();
    }
    if (page == _Page.account) {
      widget.onAuthenticated?.call();
    }
  }

  // A link can arrive while an email request is still returning.
  void _receive(String code) {
    if (!mounted || _page == _Page.account || _page == _Page.change) {
      return;
    }
    if (_busy) {
      _pendingCode = code;
      return;
    }
    if (code.isEmpty) {
      _show(_Page.login, _invalidLink);
      return;
    }
    unawaited(
      _run(() async {
        final result = await widget.auth.exchangeCodeForSession(code);
        if (result.redirectType == AuthChangeEvent.passwordRecovery.name) {
          _show(_Page.change);
        } else {
          _show(_Page.account, 'Email confirmed.');
        }
      }, fromLink: true),
    );
  }

  String _authError(AuthException error) {
    if (error.code == 'email_not_confirmed' && _page == _Page.login) {
      _showResend = true;
      return 'Confirm your email first. Tap Resend confirmation for a new link.';
    }
    return switch (error.code) {
      'weak_password' => 'Choose a longer, stronger password.',
      'same_password' => 'Choose a different password from your current one.',
      'over_email_send_rate_limit' || 'over_request_rate_limit' =>
        'Too many requests. Wait a few minutes before trying again.',
      'user_already_exists' ||
      'email_exists' => 'Try signing in or request a password reset.',
      _ when _page == _Page.login =>
        'Sign-in failed. Check your email and password or reset your password.',
      _ when _page == _Page.change => 'Could not update your password. Try a different one or request a new link.',
      _ => 'Request failed. Check your details and try again.',
    };
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool fromLink = false,
  }) async {
    if (_busy) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
      _hasError = false;
    });
    String? error;
    try {
      await action();
    } on AuthRetryableFetchException {
      error = _offline;
    } on AuthException catch (e) {
      if (mounted) {
        error = fromLink ? _invalidLink : _authError(e);
      }
    } on PlatformException {
      error = 'Could not access email verification on this phone. Try again.';
    } catch (_) {
      error = _offline;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          if (error != null) {
            _message = error;
            _hasError = true;
          }
        });
        _checkSession();
        final pending = _pendingCode;
        _pendingCode = null;
        if (pending != null) {
          _receive(pending);
        }
      }
    }
  }

  Future<void> _signOut() async {
    try {
      await widget.auth.signOut(scope: SignOutScope.local);
      _show(_Page.login, 'Signed out.');
    } catch (_) {
      if (widget.auth.currentSession != null) {
        rethrow;
      }
      _show(
        _Page.login,
        'Signed out on this phone. Server sign-out could not be confirmed.',
      );
    }
  }

  Future<void> _signInWithGoogle() async {
    final google = widget.googleAuth;
    if (google == null || _busy || _busyGoogle) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _busyGoogle = true;
      _message = null;
      _hasError = false;
    });
    GoogleSignInResult result;
    try {
      result = await google.signInWithSupabase(widget.auth);
    } catch (_) {
      result = const GoogleSignInFailure(
        'Google sign-in failed. Check your connection and try again.',
      );
    }
    if (!mounted) return;
    final pending = _pendingCode;
    _pendingCode = null;
    setState(() {
      _busy = false;
      _busyGoogle = false;
    });
    switch (result) {
      case GoogleSignInSuccess():
        _show(_Page.account, null, true);
        return;
      case GoogleSignInCancelled():
        // Silent graceful cancellation — no scary error message.
        break;
      case GoogleSignInFailure(:final message):
        setState(() {
          _message = message;
          _hasError = true;
        });
    }
    if (pending != null) _receive(pending);
  }

  bool _validEmail(String email) =>
      RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(email);

  void _resendSignup() {
    if (_busy) {
      return;
    }
    final email = _email.text.trim();
    if (!_validEmail(email)) {
      setState(() {
        _message = 'Enter your email address first.';
        _hasError = true;
      });
      return;
    }
    unawaited(
      _run(() async {
        await widget.auth.resend(
          type: OtpType.signup,
          email: email,
          emailRedirectTo: emailCallback,
        );
        _show(
          _Page.login,
          'If confirmation is pending, open the latest link on this phone.',
        );
      }),
    );
  }

  void _submit() {
    if (_busy) {
      return;
    }
    final email = _email.text.trim();
    final name = _name.text.trim();
    final password = _password.text;
    if ((_needsEmail && !_validEmail(email)) ||
        (_page == _Page.register && name.isEmpty)) {
      setState(() {
        _message = 'Fill in all fields and check your email address.';
        _hasError = true;
      });
      return;
    }
    if (_needsPassword && password.isEmpty) {
      setState(() {
        _message = 'Enter a password.';
        _hasError = true;
      });
      return;
    }
    if (_page == _Page.change && password != _repeat.text) {
      setState(() {
        _message = 'The passwords do not match.';
        _hasError = true;
      });
      return;
    }
    final auth = widget.auth;
    unawaited(
      _run(() async {
        switch (_page) {
          case _Page.welcome:
            _show(_Page.register, null, true);
          case _Page.login:
            final result = await auth.signInWithPassword(
              email: email,
              password: password,
            );
            if (result.session != null) {
              _show(_Page.account);
            } else {
              _show(
                _Page.login,
                'Sign-in failed. Check your email and password.',
              );
              if (mounted) setState(() => _hasError = true);
            }
          case _Page.register:
            final result = await auth.signUp(
              email: email,
              password: password,
              data: {'name': name},
              emailRedirectTo: emailCallback,
            );
            if (result.session != null) {
              _show(_Page.account);
            } else {
              if (!mounted) return;
              _showResend = true;
              _show(
                _Page.login,
                'Check your email. Open the confirmation link on this phone.',
                true,
              );
            }
          case _Page.forgot:
            await auth.resetPasswordForEmail(email, redirectTo: emailCallback);
            _show(
              _Page.login,
              'If the account exists, open the latest reset link on this phone.',
            );
          case _Page.change:
            await auth.updateUser(UserAttributes(password: password));
            _show(_Page.account, 'Password updated.');
          case _Page.account:
            await _signOut();
        }
      }),
    );
  }

  Widget _linkButton(String label, VoidCallback action, {double size = 14}) =>
      TextButton(
        style: TextButton.styleFrom(
          foregroundColor: HoneyPot.isDark(context)
              ? HoneyPot.vanilla
              : HoneyPot.teal,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: _busy ? null : action,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: HoneyPot.type(
            size,
            700,
            color: HoneyPot.isDark(context) ? HoneyPot.vanilla : HoneyPot.teal,
          ),
        ),
      );

  Widget _buildWelcomeScreen(BuildContext context) {
    final dark = HoneyPot.isDark(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final gradientColors = dark
        ? const [Color(0xFF105B63), Color(0xFF092F34)]
        : const [Color(0xFFFFFAD5), Color(0xFFFFE9A8)];
    final ink = dark ? HoneyPot.vanilla : HoneyPot.teal;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: gradientColors,
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 44).clamp(0.0, 2000.0),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Wordmark(
                          color: dark ? HoneyPot.vanilla : HoneyPot.teal,
                        ),
                      ),
                      const Spacer(flex: 2),
                      Center(
                        child: PicoAuthMascot(
                          mood: _mood,
                          inputLookRatio: _inputLookRatio,
                          perchedOnArch: false,
                          size: constraints.maxHeight < 640 ? 140 : 196,
                          reducedMotion: reduced,
                          paused: _paused,
                        ),
                      ),
                      const Spacer(flex: 2),
                      Semantics(
                        header: true,
                        child: Text(
                          'Come on in.',
                          textAlign: TextAlign.center,
                          style: HoneyPot.type(34, 800, color: ink),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 46),
                        child: AnimatedSwitcher(
                          duration: Duration(milliseconds: reduced ? 0 : 420),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.18),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: Text(
                            _taglines[_taglineIndex],
                            key: ValueKey(_taglineIndex),
                            textAlign: TextAlign.center,
                            style: HoneyPot.type(
                              16,
                              600,
                              color: ink.withValues(alpha: 0.78),
                              height: 1.35,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      _PillButton(
                        label: 'Create account',
                        backgroundColor: HoneyPot.honey,
                        foregroundColor: HoneyPot.teal,
                        fontSize: 20,
                        reducedMotion: reduced,
                        glossy: true,
                        onPressed: () {
                          unawaited(HapticFeedback.lightImpact());
                          _show(_Page.register, null, true);
                        },
                      ),
                      const SizedBox(height: 12),
                      _PillButton(
                        label: 'I already have an account',
                        backgroundColor: dark
                            ? Colors.white.withValues(alpha: 0.12)
                            : Colors.white.withValues(alpha: 0.76),
                        foregroundColor: ink,
                        fontSize: 16,
                        reducedMotion: reduced,
                        onPressed: () {
                          unawaited(HapticFeedback.lightImpact());
                          _show(_Page.login);
                        },
                      ),
                      if (widget.onContinueOffline != null) ...[
                        const SizedBox(height: 10),
                        _linkButton(
                          'Continue offline (on this device)',
                          widget.onContinueOffline!,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurvedAuthScreen(BuildContext context) {
    final signedIn = _page == _Page.account;
    final dark = HoneyPot.isDark(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 100;
    final reduced = MediaQuery.disableAnimationsOf(context);

    final heroBg = dark ? HoneyPot.teal : HoneyPot.honey;
    final sheetBg = dark ? HoneyPot.night : HoneyPot.vanilla;
    final heroInk = dark ? HoneyPot.vanilla : HoneyPot.teal;
    final bodyInk = dark ? HoneyPot.vanilla : HoneyPot.teal;
    final primaryBg = dark ? HoneyPot.honey : HoneyPot.teal;
    final primaryFg = dark ? HoneyPot.teal : HoneyPot.vanilla;
    final mascotDim = keyboardOpen ? 112.0 : 156.0;

    final heading = switch (_page) {
      _Page.welcome => 'Come on in.',
      _Page.account => 'Signed in',
      _Page.change => 'Choose a new password',
      _Page.forgot => 'Reset password',
      _Page.login => 'Welcome back!',
      _Page.register => "Let's get started!",
    };

    final backTarget = switch (_page) {
      _Page.login => _Page.welcome,
      _Page.register => _Page.welcome,
      _Page.forgot => _Page.login,
      _ => null,
    };

    return Scaffold(
      backgroundColor: sheetBg,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Full-bleed curved-arch hero header ("Peek"-inspired, ZERO blocky cards!).
            ColoredBox(
              color: heroBg,
              child: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Row(
                        children: [
                          if (backTarget != null && !_busy)
                            IconButton(
                              tooltip: 'Back',
                              onPressed: () => _show(backTarget),
                              icon: Icon(
                                Icons.arrow_back_rounded,
                                color: heroInk,
                              ),
                            )
                          else
                            const SizedBox(width: 48, height: 48),
                          Expanded(
                            child: Center(child: Wordmark(color: heroInk)),
                          ),
                          const SizedBox(width: 48, height: 48),
                        ],
                      ),
                    ),
                    SizedBox(height: keyboardOpen ? 0 : 6),
                    SizedBox(
                      width: double.infinity,
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          // Smooth sweeping convex arch spanning FULL phone width edge-to-edge!
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: -1,
                            height: 42,
                            child: CustomPaint(
                              painter: _ArchCurvePainter(color: sheetBg),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: PicoAuthMascot(
                              mood: _mood,
                              inputLookRatio: _inputLookRatio,
                              perchedOnArch: true,
                              size: mascotDim,
                              reducedMotion: reduced,
                              paused: _paused,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Seamless edge-to-edge form area (NO card border, NO box shadow clutter!).
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, keyboardOpen ? 8 : 14, 24, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 13,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            heading,
                            textAlign: TextAlign.center,
                            style: HoneyPot.type(
                              keyboardOpen ? 24 : 28,
                              800,
                              color: bodyInk,
                            ),
                          ),
                        ),
                        if (signedIn)
                          Text(
                            widget.auth.currentUser?.email ?? '',
                            textAlign: TextAlign.center,
                            style: HoneyPot.type(
                              15,
                              600,
                              color: bodyInk.withValues(alpha: 0.8),
                            ),
                          ),
                        if (_page == _Page.register)
                          _ArchField(
                            label: 'Name',
                            controller: _name,
                            focusNode: _nameFocus,
                            icon: Icons.person_outline_rounded,
                            enabled: !_busy,
                            dark: dark,
                          ),
                        if (_needsEmail)
                          _ArchField(
                            label: 'Email',
                            controller: _email,
                            focusNode: _emailFocus,
                            icon: Icons.mail_outline_rounded,
                            email: true,
                            enabled: !_busy,
                            dark: dark,
                          ),
                        if (_needsPassword)
                          _ArchField(
                            label: _page == _Page.change
                                ? 'New password'
                                : 'Password',
                            controller: _password,
                            focusNode: _passwordFocus,
                            icon: Icons.lock_outline_rounded,
                            password: true,
                            enabled: !_busy,
                            dark: dark,
                            onObscuredChanged: _onPasswordObscuredChanged,
                          ),
                        if (_page == _Page.change)
                          _ArchField(
                            label: 'Repeat new password',
                            controller: _repeat,
                            focusNode: _repeatFocus,
                            icon: Icons.lock_outline_rounded,
                            password: true,
                            enabled: !_busy,
                            dark: dark,
                            onObscuredChanged: _onPasswordObscuredChanged,
                          ),
                        if (_message != null)
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    (_hasError
                                            ? Theme.of(context)
                                                  .colorScheme
                                                  .error
                                            : HoneyPot.teal)
                                        .withValues(alpha: 0.11),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                _message!,
                                textAlign: TextAlign.center,
                                style: HoneyPot.type(
                                  14,
                                  650,
                                  color: _hasError
                                      ? Theme.of(context).colorScheme.error
                                      : bodyInk,
                                ),
                              ),
                            ),
                          ),
                        if (_page == _Page.login && !_busy)
                          _actions(context, [
                            _linkButton(
                              'Forgot password?',
                              () => _show(_Page.forgot),
                            ),
                            if (_showResend)
                              _linkButton('Resend confirmation', _resendSignup),
                          ]),
                        if (_busy && !_busyGoogle)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: const LinearProgressIndicator(
                                minHeight: 6,
                              ),
                            ),
                          )
                        else ...[
                          _PillButton(
                            label: _page.action,
                            backgroundColor: primaryBg,
                            foregroundColor: primaryFg,
                            fontSize: 18,
                            showArrow: !signedIn,
                            reducedMotion: reduced,
                            glossy: dark,
                            onPressed: () {
                              if (_busyGoogle) return;
                              unawaited(HapticFeedback.lightImpact());
                              _submit();
                            },
                          ),
                          if (widget.googleAuth != null &&
                              (_page == _Page.login ||
                                  _page == _Page.register)) ...[
                            _OrDivider(color: bodyInk),
                            _GoogleSignInButton(
                              dark: dark,
                              busy: _busyGoogle,
                              reducedMotion: reduced,
                              onPressed: () {
                                unawaited(HapticFeedback.lightImpact());
                                unawaited(_signInWithGoogle());
                              },
                            ),
                          ],
                          if (_page == _Page.login) ...[
                            _linkButton(
                              'Create account',
                              () => _show(_Page.register, null, true),
                              size: 20,
                            ),
                            if (widget.onContinueOffline != null)
                              _linkButton(
                                'Continue offline (on this device)',
                                widget.onContinueOffline!,
                              ),
                          ] else if (_page == _Page.register) ...[
                            _linkButton(
                              'I already have an account',
                              () => _show(_Page.login),
                              size: 15,
                            ),
                          ] else if (_page == _Page.change) ...[
                            _linkButton(
                              'Cancel and sign out',
                              () => _run(_signOut),
                            ),
                          ] else if (!signedIn) ...[
                            _linkButton(
                              'Back to sign in',
                              () => _show(_Page.login),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actions(BuildContext context, List<Widget> buttons) {
    if (HoneyPot.largeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: buttons,
      );
    }
    return Row(
      mainAxisAlignment: buttons.length == 1
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      spacing: 8,
      children: [for (final button in buttons) Expanded(child: button)],
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 280,
    ),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    child: KeyedSubtree(
      key: ValueKey(_page == _Page.welcome ? 'welcome' : 'arch'),
      child: _page == _Page.welcome
          ? _buildWelcomeScreen(context)
          : _buildCurvedAuthScreen(context),
    ),
  );
}

/// Smooth sweeping convex arch bridging the hero color band into the form surface.
class _ArchCurvePainter extends CustomPainter {
  const _ArchCurvePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..quadraticBezierTo(
        size.width / 2,
        -size.height * 0.45,
        size.width,
        size.height,
      )
      ..lineTo(size.width, size.height + 2)
      ..lineTo(0, size.height + 2)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArchCurvePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Clean airy rounded input inspired by "Peek" (zero blocky card framing!).
class _ArchField extends StatefulWidget {
  const _ArchField({
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.icon,
    required this.dark,
    this.email = false,
    this.password = false,
    this.enabled = true,
    this.onObscuredChanged,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final IconData icon;
  final bool dark;
  final bool email;
  final bool password;
  final bool enabled;
  final ValueChanged<bool>? onObscuredChanged;

  @override
  State<_ArchField> createState() => _ArchFieldState();
}

class _ArchFieldState extends State<_ArchField> {
  bool _obscured = true;

  @override
  void didUpdateWidget(_ArchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) _obscured = true;
  }

  @override
  Widget build(BuildContext context) {
    final fill = widget.dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.92);
    final border = widget.dark
        ? Colors.white.withValues(alpha: 0.16)
        : HoneyPot.teal.withValues(alpha: 0.16);
    final focusedBorder = widget.dark ? HoneyPot.honey : HoneyPot.teal;
    final ink = widget.dark ? HoneyPot.vanilla : HoneyPot.teal;

    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      obscureText: widget.password && _obscured,
      enableSuggestions: !widget.password,
      autocorrect: !widget.password && !widget.email,
      keyboardType: widget.email
          ? TextInputType.emailAddress
          : TextInputType.text,
      style: HoneyPot.type(16, 650, color: ink),
      decoration: InputDecoration(
        labelText: widget.label,
        labelStyle: HoneyPot.type(15, 600, color: ink.withValues(alpha: 0.68)),
        filled: true,
        fillColor: fill,
        prefixIcon: Icon(
          widget.icon,
          color: ink.withValues(alpha: 0.65),
          size: 21,
        ),
        suffixIcon: widget.password
            ? IconButton(
                tooltip: _obscured ? 'Show password' : 'Hide password',
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: ink.withValues(alpha: 0.72),
                  size: 21,
                ),
                onPressed: () {
                  setState(() => _obscured = !_obscured);
                  widget.onObscuredChanged?.call(_obscured);
                },
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: border, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: focusedBorder, width: 2.0),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: border.withValues(alpha: 0.5)),
        ),
      ),
    );
  }
}

/// Crisp, tactile pill button with spring press compression.
/// Wraps a real `TextButton` to preserve accessibility & existing widget-test contracts.
class _PillButton extends StatefulWidget {
  const _PillButton({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.fontSize,
    required this.reducedMotion,
    required this.onPressed,
    this.showArrow = false,
    this.glossy = false,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final double fontSize;
  final bool reducedMotion;
  final VoidCallback onPressed;
  final bool showArrow;
  final bool glossy;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => setState(() => _pressed = true),
    onPointerUp: (_) => setState(() => _pressed = false),
    onPointerCancel: (_) => setState(() => _pressed = false),
    child: AnimatedScale(
      scale: _pressed && !widget.reducedMotion ? 0.97 : 1.0,
      duration: Duration(milliseconds: widget.reducedMotion ? 0 : 120),
      curve: Curves.easeOutBack,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          children: [
            if (widget.glossy)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 24,
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: 0.34),
                            Colors.white.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: widget.foregroundColor,
                  minimumSize: const Size.fromHeight(56),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                onPressed: widget.onPressed,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        widget.label,
                        textAlign: TextAlign.center,
                        style: HoneyPot.type(
                          widget.fontSize,
                          800,
                          color: widget.foregroundColor,
                        ),
                      ),
                    ),
                    if (widget.showArrow) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 20,
                        color: widget.foregroundColor,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _OrDivider extends StatelessWidget {
  const _OrDivider({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    final line = color.withValues(alpha: 0.22);
    return Row(
      children: [
        Expanded(child: Divider(color: line, thickness: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'or',
            style: HoneyPot.type(13, 650, color: color.withValues(alpha: 0.65)),
          ),
        ),
        Expanded(child: Divider(color: line, thickness: 1)),
      ],
    );
  }
}

/// Branding-compliant "Continue with Google" pill button (light & dark themes).
class _GoogleSignInButton extends StatefulWidget {
  const _GoogleSignInButton({
    required this.dark,
    required this.busy,
    required this.reducedMotion,
    required this.onPressed,
  });

  final bool dark;
  final bool busy;
  final bool reducedMotion;
  final VoidCallback onPressed;

  @override
  State<_GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<_GoogleSignInButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.dark ? const Color(0xFF131314) : Colors.white;
    final border = widget.dark
        ? const Color(0xFF8E918F)
        : const Color(0xFF747775).withValues(alpha: 0.45);
    final fg = widget.dark ? const Color(0xFFE3E3E3) : const Color(0xFF1F1F1F);

    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed && !widget.reducedMotion ? 0.97 : 1.0,
        duration: Duration(milliseconds: widget.reducedMotion ? 0 : 120),
        curve: Curves.easeOutBack,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: border, width: 1.2),
          ),
          child: SizedBox(
            width: double.infinity,
            child: TextButton(
              key: const ValueKey('google_sign_in_button'),
              style: TextButton.styleFrom(
                foregroundColor: fg,
                minimumSize: const Size.fromHeight(54),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              onPressed: widget.busy ? null : widget.onPressed,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.busy)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: fg,
                      ),
                    )
                  else
                    const GoogleLogo(size: 20),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'Continue with Google',
                      textAlign: TextAlign.center,
                      style: HoneyPot.type(16, 700, color: fg),
                    ),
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
