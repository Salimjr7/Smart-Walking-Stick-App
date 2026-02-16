import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_stick_app/screens/home_screen.dart';
import 'package:smart_stick_app/screens/login_screen.dart';
import 'package:smart_stick_app/screens/sign_up_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  static const String isLoggedInKey = 'auth_is_logged_in';
  static const String emailKey = 'auth_email';

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool? _isLoggedIn;

  @override
  void initState() {
    super.initState();
    _loadAuthState();
  }

  Future<void> _loadAuthState() async {
    final prefs = await SharedPreferences.getInstance();
    final isLoggedIn = prefs.getBool(AuthGate.isLoggedInKey) ?? false;

    if (!mounted) return;
    setState(() {
      _isLoggedIn = isLoggedIn;
    });

    if (isLoggedIn) {
      await _requestPermissions();
    }
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.location,
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
      Permission.sms,
      Permission.microphone,
    ].request();
  }

  Future<void> _setLoggedIn(String email) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AuthGate.isLoggedInKey, true);
    await prefs.setString(AuthGate.emailKey, email);

    if (!mounted) return;
    setState(() {
      _isLoggedIn = true;
    });

    await _requestPermissions();
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AuthGate.isLoggedInKey, false);

    if (!mounted) return;
    setState(() {
      _isLoggedIn = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoggedIn == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_isLoggedIn == true) {
      return HomeScreen(onLogout: _logout);
    }

    return LoginScreen(
      onLogin: _setLoggedIn,
      onGoToSignUp: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const SignUpScreen(),
          ),
        );
      },
    );
  }
}
