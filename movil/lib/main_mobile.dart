import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'mobile/mobile.dart';
import 'mobile/forecast_data.dart';
import 'mobile/onboarding.dart';
import 'mobile/permissions.dart';
import 'shared/data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final directory = await getApplicationSupportDirectory();
  final box = await openReports(
    'vectoriq_mobile',
    directory: directory.path,
    web: false,
  );
  runApp(
    ProviderScope(
      overrides: [
        boxProvider.overrideWithValue(box),
        districtsProvider.overrideWith(
          (_) => loadDistricts('assets/lima_distritos.geojson'),
        ),
        mobileFirebaseProvider.overrideWith((_) => initializeMobileFirebase()),
      ],
      child: MobileApp(
        showWelcome:
            box.get(welcomeSeen) != true &&
            box.get(permissionsIntroSeen) != true,
      ),
    ),
  );
}
