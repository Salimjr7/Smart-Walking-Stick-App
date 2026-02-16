import 'package:flutter/material.dart';
import 'package:smart_stick_app/screens/auth_gate.dart';

void main() {
  runApp(const SmartStickApp());
}

class SmartStickApp extends StatelessWidget {
  const SmartStickApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Stick Companion',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        // High contrast / accessible theme settings could go here
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}
