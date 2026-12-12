import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_iq/mobile/acoustic.dart';
import 'package:vector_iq/mobile/demo_buzz.dart';
import 'package:vector_iq/mobile/forecast_data.dart';
import 'package:vector_iq/mobile/mobile.dart';
import 'package:vector_iq/mobile/permissions.dart';
import 'package:vector_iq/shared/data.dart';
import 'package:vector_iq/web/dashboard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('El mapa empaquetado contiene los 43 distritos con geometría', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final data = await container.read(districtsProvider.future);
    expect(data.map((district) => district.id).toSet(), hasLength(43));
    expect(data.every((district) => district.polygons.isNotEmpty), isTrue);
    expect(
      data.singleWhere((district) => district.id == '150137').name,
      'Santa Anita',
    );
  });

  test('El contrato acústico reconoce los cuatro estados', () {
    for (final status in AcousticStatus.values) {
      final result = AcousticResult.fromJson({
        'status': status.code,
        'windows_matched': 3,
        'windows_total': 4,
      }, demo: false);
      expect(result.status, status);
      expect(result.windowAgreement, (matched: 3, total: 4));
    }
    expect(
      AcousticResult.fromJson({
        'status': 'inconclusive',
        'windows_matched': 5,
        'windows_total': 4,
      }, demo: false).windowAgreement,
      isNull,
    );
    expect(
      () => AcousticResult.fromJson({'status': 'unknown'}, demo: false),
      throwsFormatException,
    );
  });

  test('La prueba de zumbido reconoce la muestra y distingue el silencio', () {
    final data = File('assets/zumbido_demo.wav').readAsBytesSync();
    expect(analyzeDemoBuzz(data), DemoBuzz.matched);
    final silent = Uint8List.fromList(data)..fillRange(44, data.length, 0);
    expect(analyzeDemoBuzz(silent), DemoBuzz.quiet);
    final unrelated = Uint8List.fromList(data);
    for (var offset = 44; offset < unrelated.length; offset += 2) {
      unrelated[offset] = 0;
      unrelated[offset + 1] = 8; // A constant level has no target frequencies.
    }
    expect(analyzeDemoBuzz(unrelated), DemoBuzz.otherSound);
  });

  test('Los ejemplos del semáforo se indexan por UBIGEO', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final data = await container.read(mobileForecastsProvider.future);
    expect(data.demo, isTrue);
    expect(data.districts[sampleDistrictId]?.cases, 150);
    expect(
      data.districts.values.map((district) => district.level).toSet(),
      ForecastLevel.values.toSet(),
    );
  });

  test('Una semana fuera de rango se omite sin descartar el pronóstico', () {
    final forecast = DistrictForecast.parse('150132', {
      'ubigeo': '150132',
      'nivel': 'rojo',
      'casos': 201,
      'tasa_100k': 15.45,
      'anio': 2026,
      'semana': 622,
      'actualizado': '2026-12-12T21:21:44.807041+00:00',
    });
    expect(forecast?.level, ForecastLevel.red);
    expect(forecast?.cases, 201);
    expect(forecast?.rate, 15.45);
    expect(forecast?.week, isNull);
  });

  testWidgets('La guía móvil sigue disponible sin conexión', (tester) async {
    final temp = Directory.systemTemp.createTempSync('vectoriq-test-');
    final box = (await tester.runAsync(
      () =>
          openReports('vectoriq_test_mobile', directory: temp.path, web: false),
    ))!;
    addTearDown(() async {
      await box.close();
      await temp.delete(recursive: true);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          boxProvider.overrideWithValue(box),
          connection.overrideWith((ref) => Stream.value(false)),
          districtsProvider.overrideWith((ref) async => const []),
        ],
        child: const MobileApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(sampleDistrict), findsOneWidget);
    final offline = find.text('Sin conexión · todo funciona');
    await tester.ensureVisible(offline);
    await tester.pumpAndSettle();
    await tester.tap(offline);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Lavado de depósitos'), 140);
    expect(find.text('Lavado de depósitos'), findsOneWidget);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Síntomas'));
    await tester.pumpAndSettle();
    expect(find.text('Signos de alarma'), findsOneWidget);
  });

  testWidgets(
    'La bienvenida conecta con el inicio, el perfil y las notificaciones',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync('vectoriq-welcome-');
      final box = (await tester.runAsync(
        () => openReports(
          'vectoriq_test_welcome',
          directory: temp.path,
          web: false,
        ),
      ))!;
      addTearDown(() async {
        await box.close();
        await temp.delete(recursive: true);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            boxProvider.overrideWithValue(box),
            connection.overrideWith((ref) => Stream.value(true)),
            districtsProvider.overrideWith((ref) async => const []),
          ],
          child: const MobileApp(showWelcome: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bienvenido a VectorIQ'), findsOneWidget);
      await tester.tap(find.text('Comenzar'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué puedes hacer?'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('¡Listo!'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Configurar permisos'));
        await box.flush();
      });
      await tester.pumpAndSettle();
      expect(find.text('Permisos de VectorIQ'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Ir al inicio'));
        await box.flush();
      });
      await tester.pumpAndSettle();
      expect(find.text(sampleDistrict), findsOneWidget);
      await tester.tap(find.byTooltip('Notificaciones'));
      await tester.pumpAndSettle();
      expect(find.text('Alerta en tu distrito'), findsOneWidget);
      await tester.tap(find.text('Reportes').first);
      await tester.pumpAndSettle();
      expect(find.text('Alerta en tu distrito'), findsNothing);
    },
  );

  testWidgets('Los permisos son opcionales y se solicitan individualmente', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('vectoriq-permissions-');
    final box = (await tester.runAsync(
      () => openReports(
        'vectoriq_test_permissions',
        directory: temp.path,
        web: false,
      ),
    ))!;
    addTearDown(() async {
      await box.close();
      await temp.delete(recursive: true);
    });
    final requested = <String>[];
    final waitingForMic = Completer<String>();
    var cameraGranted = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(MobilePermissions.channel, (call) async {
      final permission = call.arguments['permission'] as String;
      if (call.method == 'request') {
        requested.add(permission);
        if (permission == 'microphone') return waitingForMic.future;
        cameraGranted = requested.length == 2;
      }
      return permission == 'camera' && cameraGranted ? 'granted' : 'denied';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(MobilePermissions.channel, null);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          boxProvider.overrideWithValue(box),
          connection.overrideWith((ref) => Stream.value(false)),
          districtsProvider.overrideWith((ref) async => const []),
        ],
        child: const MobileApp(showPermissionIntro: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Permisos de VectorIQ'), findsOneWidget);
    expect(requested, isEmpty);
    final allowCamera = find.text('Permitir cámara');
    await tester.ensureVisible(allowCamera);
    await tester.tap(allowCamera);
    await tester.pumpAndSettle();
    expect(find.text('Sin permiso'), findsNWidgets(3));
    await tester.ensureVisible(allowCamera);
    await tester.pumpAndSettle();
    await tester.tap(allowCamera);
    await tester.pumpAndSettle();
    expect(find.text('Concedido'), findsOneWidget);
    expect(requested, ['camera', 'camera']);
    final allowMic = find.text('Permitir micrófono');
    await tester.ensureVisible(allowMic);
    await tester.tap(allowMic);
    await tester.pump();
    expect(requested.last, 'microphone');
    await tester.runAsync(() async {
      await tester.tap(find.text('Ir al inicio'));
      await box.flush();
    });
    await tester.pumpAndSettle();
    expect(find.text(sampleDistrict), findsOneWidget);
    expect(box.get(permissionsIntroSeen), isTrue);
    waitingForMic.complete('denied');
  });

  testWidgets('La web carga el resumen y navega a sus reportes', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('vectoriq-test-');
    final box = (await tester.runAsync(
      () => openReports('vectoriq_test_web', directory: temp.path, web: true),
    ))!;
    addTearDown(() async {
      await box.close();
      await temp.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          boxProvider.overrideWithValue(box),
          districtsProvider.overrideWith((ref) async => ref.read(_fixture)),
        ],
        child: const VectorWeb(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dashboard epidemiológico'), findsOneWidget);
    await tester.tap(find.text('Reportes'));
    await tester.pumpAndSettle();
    expect(find.text('Reportes comunitarios'), findsOneWidget);
    expect(find.text('18 reportes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Un recipiente sin agua se clasifica como riesgo bajo', () {
    final report = VectorReport(
      id: '1',
      type: 'Llanta',
      water: false,
      district: sampleDistrict,
      status: 'Pendiente',
      date: DateTime(2026, 12, 12),
    );
    expect(report.risk, Risk.low);
    expect(
      VectorReport.fromMap(report.withStatus('Validado').toMap()).status,
      'Validado',
    );
  });
}

final _fixture = Provider<List<District>>(
  (ref) => const [
    District(sampleDistrictId, sampleDistrict, [
      [
        [
          LatLng(-11.94, -77.04),
          LatLng(-11.90, -77.02),
          LatLng(-11.96, -76.98),
          LatLng(-11.94, -77.04),
        ],
      ],
    ]),
  ],
);
