import 'package:flutter/foundation.dart';

import 'main_mobile.dart' as mobile;
import 'main_web.dart' as web;

Future<void> main() => kIsWeb ? web.main() : mobile.main();
