// Prints the current canonical config hash (used to refresh the golden).
import 'dart:io';

import 'package:gel_patrol/domain/params.dart';

void main() {
  final params = AnalysisParams.loadFromFile('config/algorithm.yaml');
  stdout.writeln(params.configSha256);
}
