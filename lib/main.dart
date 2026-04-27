import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:webrtc_app/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase (replace with your firebase_options.dart from FlutterFire CLI)
  await Firebase.initializeApp();

  // For demo / local testing without real Firebase, comment the line above
  // and use the mock signaling service instead (see signaling_service.dart)

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter WebRTC Chat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6C63FF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0F0F1A),
      ),
      home: const HomeScreen(),
    );
  }
}
