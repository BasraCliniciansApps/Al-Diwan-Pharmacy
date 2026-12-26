import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _go() {
    final s = AppScope.read(context);
    if (!s.loginBusy) s.login(_user.text, _pass.text);
  }

  Widget _label(String t) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(padding: const EdgeInsets.only(bottom: 6, top: 4), child: Text(t, style: ts(13, FontWeight.w800, navy))));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [navy, Color(0xFF1B2F5C)])),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ClipRRect(borderRadius: BorderRadius.circular(20), child: Image.asset('assets/images/logo.jpg', width: 76, height: 76)),
                  const SizedBox(height: 10),
                  Text('صيدلية الديوان', maxLines: 1, style: rq(32, navy, 1.6)),
                  FittedBox(fit: BoxFit.scaleDown, child: Text('لوحة الصيدلي — سجّل دخولك للمتابعة', maxLines: 1, style: ts(13.5, FontWeight.w400, textSub))),
                  const SizedBox(height: 10),
                  _label('اسم المستخدم أو البريد'),
                  AppField(key: const Key('user'), controller: _user, hint: 'admin@diwan.com', ltr: true, fill: const Color(0xFFF7F9FC), keyboard: TextInputType.emailAddress),
                  const SizedBox(height: 8),
                  _label('كلمة المرور'),
                  AppField(key: const Key('pass'), controller: _pass, hint: '••••••••', ltr: true, obscure: true, fill: const Color(0xFFF7F9FC), onSubmitted: (_) => _go()),
                  if (s.loginError != null) ...[
                    const SizedBox(height: 10),
                    Text(s.loginError!, textAlign: TextAlign.center, style: ts(13, FontWeight.w700, danger)),
                    if (s.loginCode != null) Text(s.loginCode!, textDirection: TextDirection.ltr, style: ts(11, FontWeight.w400, textSub)),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(width: double.infinity, child: AppButton(s.loginBusy ? 'جاري التحقق...' : 'تسجيل الدخول', onTap: s.loginBusy ? null : _go)),
                  if (s.loginBusy) ...[const SizedBox(height: 10), const LinearProgressIndicator(color: gold, backgroundColor: border, minHeight: 3)],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
