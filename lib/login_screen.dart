import 'package:flutter/material.dart';

import 'core.dart';
import 'home_screen.dart';
import 'push.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final phone = TextEditingController();
  final pass = TextEditingController();
  bool loading = false;
  bool hide = true;

  @override
  void dispose() {
    phone.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    if (phone.text.trim().length < 9) {
      return showMsg(context, 'Please enter your mobile number');
    }
    if (pass.text.isEmpty) {
      return showMsg(context, 'Please enter your password');
    }
    setState(() => loading = true);
    try {
      final d = toMap(await Api.post(
          'login', {'phone': phone.text.trim(), 'password': pass.text}));
      await Api.saveToken(toS(d['token']));
      Push.register(); // turn on notifications for this rider
      if (!mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const HomeScreen()));
    } on ApiException catch (e) {
      if (mounted) showMsg(context, e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final green = Theme.of(context).colorScheme.primary;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 40),
            CircleAvatar(
              radius: 44,
              backgroundColor: green,
              child: const Icon(Icons.two_wheeler, size: 48, color: Colors.white),
            ),
            const SizedBox(height: 16),
            const Text('Rider Login',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Tariq Hussan Grocery',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600)),
            const SizedBox(height: 32),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Mobile number',
                hintText: '05XXXXXXXX',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: pass,
              obscureText: hide,
              onSubmitted: (_) => _login(),
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => hide = !hide),
                  icon: Icon(hide ? Icons.visibility_off : Icons.visibility),
                ),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: loading ? null : _login,
                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Text('Login', style: TextStyle(fontSize: 17)),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Your account is created by the store admin.\nAsk the admin if you forgot your password.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
