import 'package:flutter/material.dart';

void main() {
  runApp(const GeoWalkApp());
}

class GeoWalkApp extends StatelessWidget {
  const GeoWalkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'geo-walk',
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
    return const Scaffold(
      body: Center(child: Text('geo-walk')),
    );
  }
}
