import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'shell.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController(text: '9820144872');
  final _otp = TextEditingController();
  bool _otpStage = false;
  bool _busy = false;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void dispose() {
    _phone.dispose();
    _otp.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _sendOtp() async {
    if (_phone.text.replaceAll(RegExp(r'\D'), '').length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid 10-digit mobile number')),
      );
      return;
    }
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _otpStage = true;
      _otp.text = '472913';
      _resendIn = 28;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn = _resendIn > 0 ? _resendIn - 1 : 0);
      if (_resendIn == 0) t.cancel();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Demo OTP 472913 filled in for you')),
    );
  }

  void _verify() async {
    if (_otp.text.length != 6) return;
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 420),
        pageBuilder: (_, a, __) => FadeTransition(opacity: a, child: const Shell()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        // The content is shorter than a tall phone, so without a minimum
        // height equal to the viewport the column collapsed to its natural
        // size and left the bottom half of the screen blank white.
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight - 40),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      PaytmLogo(size: 26),
                      SizedBox(width: 7),
                      Text('for Business',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: AppColors.navy)),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: AppColors.munimGradient,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome, size: 13, color: Colors.white),
                        SizedBox(width: 5),
                        Text('Munim AI',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 44),
              Text(
                _otpStage ? 'Enter the OTP' : 'Log in to your\nbusiness account',
                style: const TextStyle(
                  fontSize: 29,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  height: 1.22,
                  letterSpacing: -.9,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _otpStage
                    ? 'We sent a 6-digit code to +91 ${_phone.text}'
                    : 'Use the mobile number registered with your Paytm merchant account.',
                style: const TextStyle(fontSize: 14.5, color: AppColors.inkSoft, height: 1.5),
              ),
              const SizedBox(height: 32),
              if (!_otpStage) ...[
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: 1.2),
                  decoration: const InputDecoration(
                    counterText: '',
                    prefixIcon: Padding(
                      padding: EdgeInsets.fromLTRB(16, 14, 8, 14),
                      child: Text('+91',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkSoft)),
                    ),
                    prefixIconConstraints: BoxConstraints(minWidth: 0),
                    hintText: 'Mobile number',
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: _busy ? null : _sendOtp,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor: AlwaysStoppedAnimation(Colors.white)))
                      : const Text('Send OTP'),
                ),
              ] else ...[
                TextField(
                  controller: _otp,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                      fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 10),
                  decoration: const InputDecoration(counterText: '', hintText: '••••••'),
                  onChanged: (v) {
                    if (v.length == 6) _verify();
                  },
                ),
                const SizedBox(height: 14),
                Center(
                  child: _resendIn > 0
                      ? Text('Resend OTP in ${_resendIn}s',
                          style: const TextStyle(color: AppColors.inkSoft, fontSize: 13))
                      : TextButton(onPressed: _sendOtp, child: const Text('Resend OTP')),
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: _busy ? null : _verify,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor: AlwaysStoppedAnimation(Colors.white)))
                      : const Text('Verify and continue'),
                ),
                TextButton(
                  onPressed: () => setState(() => _otpStage = false),
                  child: const Text('Change number'),
                ),
              ],
              const Spacer(),
              const _Pillars(),
              const Spacer(),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.skyTint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const MunimAvatar(size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: RichText(
                        text: const TextSpan(
                          style: TextStyle(
                              fontSize: 13, color: AppColors.inkSoft, height: 1.5),
                          children: [
                            TextSpan(
                              text: 'Munim is now part of your account. ',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, color: AppColors.navy),
                            ),
                            TextSpan(
                              text:
                                  'It chases your udhaar, explains every rupee of your settlement, '
                                  'and tells you plainly whether a loan is worth taking.',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Center(
                child: Text(
                  'Hackathon prototype · demo data only',
                  style: TextStyle(fontSize: 11, color: AppColors.inkFaint),
                ),
              ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The three things Munim does, straight from the pitch. Fills the dead space
/// a login form leaves on a tall phone, and tells a judge what this is before
/// they have even signed in.
class _Pillars extends StatelessWidget {
  const _Pillars();

  static const _items = <(IconData, String, String)>[
    (Icons.call_made_rounded, 'Collects', 'Chases udhaar in their language'),
    (Icons.receipt_long_rounded, 'Explains', 'Every rupee of every settlement'),
    (Icons.insights_rounded, 'Guides', 'Tells you if a loan is worth it'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (icon, title, body) in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: AppColors.skyTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 17, color: AppColors.navy),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        body,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
