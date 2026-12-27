import 'package:flutter/material.dart';

import 'ui/gel_patrol_page.dart';

/// App build version; algorithm version lives in config/algorithm.yaml.
const String kAppDisplayVersion = '0.1.0+1';

void main() => runApp(const GelPatrolApp());

/// Stage-3 minimal single-page entry: pick one image, run the real
/// DartGelProcessor and show key metrics plus artifact paths.
class GelPatrolApp extends StatelessWidget {
  const GelPatrolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GelPatrol',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1565C0)),
        useMaterial3: true,
      ),
      home: const GelPatrolPage(),
    );
  }
}
