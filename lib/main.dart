import 'package:flutter/material.dart';

/// Placeholder entry point for stage 2. Real capture / analysis UI is not part
/// of this stage; the domain and processor layers are plain Dart and carry the
/// actual contracts and tests.
const String kAppDisplayVersion = '0.1.0+1';

void main() => runApp(const GelPatrolApp());

class GelPatrolApp extends StatelessWidget {
  const GelPatrolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GelPatrol',
      home: Scaffold(
        appBar: AppBar(title: const Text('GelPatrol')),
        body: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('GelPatrol', style: TextStyle(fontSize: 28)),
              SizedBox(height: 12),
              Text('阶段二'),
              SizedBox(height: 8),
              Text('版本 $kAppDisplayVersion'),
            ],
          ),
        ),
      ),
    );
  }
}
