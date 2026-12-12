import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'shared/data.dart';
import 'web/dashboard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final box = await openReports('vectoriq_web', web: true);
  runApp(
    ProviderScope(
      overrides: [boxProvider.overrideWithValue(box)],
      child: const VectorWeb(),
    ),
  );
}
