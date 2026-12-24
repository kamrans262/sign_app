import 'package:flutter/material.dart';

import '../../../clients/presentation/screens/clients_screen.dart';
import '../../data/mobile_login_api.dart';
import 'login_screen.dart';
import 'otp_verification_screen.dart';

/// Uses the existing Figma login and OTP screens without a demo login bypass.
class ApiLoginFlow extends StatefulWidget {
  const ApiLoginFlow({super.key, this.api});
  final MobileLoginApi? api;

  @override
  State<ApiLoginFlow> createState() => _ApiLoginFlowState();
}

class _ApiLoginFlowState extends State<ApiLoginFlow> {
  late final MobileLoginApi _api = widget.api ?? MobileLoginApi();
  bool _restoring = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    bool verified = false;
    try {
      verified = await _api.restore();
    } catch (_) {
      verified = false;
    }
    if (!mounted) return;
    if (verified) {
      _openHome();
    } else {
      setState(() => _restoring = false);
    }
  }

  void _notice(Object error) {
    if (!mounted) return;
    final message = error is MobileLoginException
        ? error.message : 'Unable to sign in. Please try again.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _submit(String email, String password, bool rememberMe) async {
    if (_busy || _restoring) return;
    setState(() => _busy = true);
    try {
      final challenge = await _api.beginLogin(email, password);
      if (!mounted) return;
      final verified = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => _EmailOtpLoginPage(
            api: _api, challenge: challenge, rememberMe: rememberMe,
          ),
        ),
      );
      if (mounted && verified == true && _api.isAuthenticated) {
        _openHome();
      }
    } catch (error) {
      _notice(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openHome() {
    if (!mounted || !_api.isAuthenticated) return;
    Navigator.of(context).pushAndRemoveUntil<void>(
      MaterialPageRoute<void>(
        builder: (_) => const ClientsScreen(initialTab: 0),
      ),
      (_) => false,
    );
  }

  @override
  void dispose() {
    if (widget.api == null) _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_restoring) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return LoginScreen(onSubmit: _submit);
  }
}

class _EmailOtpLoginPage extends StatefulWidget {
  const _EmailOtpLoginPage({
    required this.api, required this.challenge, required this.rememberMe,
  });
  final MobileLoginApi api;
  final LoginChallenge challenge;
  final bool rememberMe;

  @override
  State<_EmailOtpLoginPage> createState() => _EmailOtpLoginPageState();
}

class _EmailOtpLoginPageState extends State<_EmailOtpLoginPage> {
  late LoginChallenge _challenge = widget.challenge;
  String? _twoFactorTicket;
  bool _busy = false;

  void _notice(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(error is MobileLoginException
          ? error.message : 'Unable to verify your code. Please try again.'),
    ));
  }

  Future<void> _verify(String code) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ticket = _twoFactorTicket;
      if (ticket != null) {
        await widget.api.verifyTwoFactor(ticket, code,
            rememberMe: widget.rememberMe);
      } else {
        final result = await widget.api.verifyEmailOtp(_challenge, code,
            rememberMe: widget.rememberMe);
        if (result.requiresTwoFactor) {
          if (mounted) setState(() => _twoFactorTicket = result.twoFactorTicket);
          return;
        }
      }
      if (mounted && widget.api.isAuthenticated) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      _notice(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _resend() async {
    if (_busy || _twoFactorTicket != null) return false;
    setState(() => _busy = true);
    try {
      final next = await widget.api.resend(_challenge);
      if (mounted) setState(() => _challenge = next);
      return mounted;
    } catch (error) {
      _notice(error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OtpVerificationScreen(
    key: ValueKey(_twoFactorTicket == null ? 'email-otp' : 'authenticator-otp'),
    authenticatorMode: _twoFactorTicket != null,
    onVerify: _verify,
    onResend: _twoFactorTicket == null ? _resend : null,
  );
}
