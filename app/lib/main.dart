import 'package:flutter/material.dart';

void main() {
  runApp(const SpawnwalkApp());
}

class SpawnwalkApp extends StatelessWidget {
  const SpawnwalkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'spawnwalk',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      home: const HomePage(),
    );
  }
}

/// 機能を実装するまでの仮の画面。
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('spawnwalk')));
  }
}
