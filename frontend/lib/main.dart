import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'app/app.dart';
import 'app/app_dependencies.dart';

void main() {
  usePathUrlStrategy();
  final dependencies = AppDependencies.create();
  runApp(AnalyticsApp(dependencies: dependencies));
}
