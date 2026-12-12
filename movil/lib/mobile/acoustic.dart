import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'community.dart';
import 'demo_buzz.dart';
import 'forecast_data.dart';
import 'permissions.dart';

const _host = 'https://vectoriq-detector-6iqgmdjl6a-tl.a.run.app';
const _microphone = MethodChannel('vectoriq/acoustic');
const _demoSound = MethodChannel('vectoriq/demo_sound');

enum AcousticStatus {
  confirmed(
    'confirmed',
    'Zumbido compatible con Aedes',
    Icons.graphic_eq,
    'Revisa los depósitos y recipientes con agua acumulada.',
  ),
  inconclusive(
    'inconclusive',
    'Resultado no concluyente',
    Icons.help_outline,
    'Acerca el teléfono al sonido y vuelve a grabar.',
  ),
  rejectedNoise(
    'rejected_noise',
    'Demasiado ruido de fondo',
    Icons.volume_off_outlined,
    'Intenta grabar en un lugar más silencioso.',
  ),
  nonTarget(
    'non_target',
    'Zumbido distinto de Aedes',
    Icons.pest_control_outlined,
    'La muestra no coincide con el sonido buscado.',
  );

  const AcousticStatus(this.code, this.title, this.icon, this.guidance);
  final String code, title, guidance;
  final IconData icon;

  String get remoteTitle => switch (this) {
    confirmed => 'Se detectó un zumbido compatible con Aedes',
    inconclusive => 'El modelo no pudo confirmar la detección',
    rejectedNoise => 'No se detectó Aedes en esta grabación',
    nonTarget => 'Se detectó otro tipo de zumbido',
  };
}

class AcousticResult {
  const AcousticResult(
    this.status, {
    required this.demo,
    this.confidence,
    this.advice,
    this.windowAgreement,
  });
  final AcousticStatus status;
  final bool demo;
  final double? confidence;
  final String? advice;
  final ({int matched, int total})? windowAgreement;

  factory AcousticResult.fromJson(
    Map<String, dynamic> json, {
    required bool demo,
  }) {
    final status = AcousticStatus.values
        .where((value) => value.code == json['status'])
        .firstOrNull;
    if (status == null) throw const FormatException('Estado acústico inválido');
    final confidence = json['confidence'];
    final advice = json['advice'];
    final matched = json['windows_matched'], total = json['windows_total'];
    return AcousticResult(
      status,
      demo: demo,
      confidence: confidence is num && confidence >= 0 && confidence <= 1
          ? confidence.toDouble()
          : null,
      advice: advice is String && advice.trim().isNotEmpty
          ? advice.trim()
          : null,
      windowAgreement:
          matched is int &&
              total is int &&
              total > 0 &&
              matched >= 0 &&
              matched <= total
          ? (matched: matched, total: total)
          : null,
    );
  }
}

enum AcousticAvailability {
  live,
  missingFirebase,
  modelUnavailable,
  unreachable,
}

final acousticAvailabilityProvider =
    FutureProvider.autoDispose<AcousticAvailability>((ref) async {
      final app = await ref.watch(mobileFirebaseProvider.future);
      if (app == null) return AcousticAvailability.missingFirebase;
      try {
        final response = await http
            .get(Uri.parse('$_host/health'))
            .timeout(const Duration(seconds: 7));
        if (response.statusCode != 200) return AcousticAvailability.unreachable;
        final health = jsonDecode(response.body);
        if (health is! Map || health['ok'] != true) {
          return AcousticAvailability.unreachable;
        }
        return health['model'] == true
            ? AcousticAvailability.live
            : AcousticAvailability.modelUnavailable;
      } catch (_) {
        return AcousticAvailability.unreachable;
      }
    });

class _AcousticFailure implements Exception {
  const _AcousticFailure(this.message);
  final String message;
}

Future<AcousticResult> _upload(
  http.Client client,
  Uint8List bytes,
  Position position,
  District district,
  ForecastLevel? level,
  User user,
) async {
  if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
    throw const _AcousticFailure('La grabación está vacía o supera los 5 MB.');
  }
  for (final refresh in [false, true]) {
    final token = await user
        .getIdToken(refresh)
        .timeout(const Duration(seconds: 15));
    if (token == null || token.isEmpty) {
      throw const _AcousticFailure(
        'No se pudo autenticar el envío. Inténtalo otra vez.',
      );
    }
    final request =
        http.MultipartRequest('POST', Uri.parse('$_host/api/v1/audio/classify'))
          ..headers['Authorization'] = 'Bearer $token'
          ..fields.addAll({
            'lat': position.latitude.toString(),
            'lng': position.longitude.toString(),
            'district': district.name,
            'ubigeo': district.ubigeo,
            if (level != null) 'risk_level': level.code,
          })
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: 'zumbido.wav',
              contentType: http.MediaType('audio', 'wav'),
            ),
          );
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 60));
    if (response.statusCode == 401 && !refresh) continue;
    if (response.statusCode == 200) {
      return AcousticResult.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
        demo: false,
      );
    }
    throw _AcousticFailure(switch (response.statusCode) {
      401 ||
      403 => 'El detector rechazó la sesión anónima. Inténtalo otra vez.',
      400 || 422 => 'El detector no pudo usar la grabación o la ubicación.',
      413 => 'El audio supera el límite de 5 MB.',
      415 => 'El detector no pudo leer el archivo WAV.',
      429 => 'El detector está recibiendo muchas solicitudes. Inténtalo en un momento.',
      503 => 'El modelo aún no está disponible. Puedes ver los resultados de demostración.',
      _ => 'El detector no pudo completar el análisis.',
    });
  }
  throw const _AcousticFailure('El detector no autorizó la sesión.');
}

class AcousticPage extends ConsumerStatefulWidget {
  const AcousticPage({super.key});

  @override
  ConsumerState<AcousticPage> createState() => _AcousticPageState();
}

class _AcousticPageState extends ConsumerState<AcousticPage> {
  bool? audioConsentForUpload;
  bool locationConsent = false;
  bool showSettings = false;
  bool recording = false;
  bool localOnly = false;
  DemoBuzz? demoBuzz;
  String? progress, error, localNotice;
  AcousticResult? result;
  Uint8List? recordingBytes;
  http.Client? client;

  @override
  void dispose() {
    if (progress != null) {
      unawaited(
        _microphone.invokeMethod<void>('cancel').catchError((Object _) {}),
      );
    }
    client?.close();
    unawaited(_demoSound.invokeMethod<void>('stop').catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _showDemo(AcousticStatus status) async {
    try {
      final demo = status == AcousticStatus.confirmed
          ? AcousticResult.fromJson(
              jsonDecode(
                await rootBundle.loadString(
                  'assets/clasificacion_respuesta.json',
                ),
              ) as Map<String, dynamic>,
              demo: true,
            )
          : AcousticResult(status, demo: true);
      if (mounted) {
        setState(() {
          result = demo;
          demoBuzz = null;
          error = null;
          showSettings = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'No se pudo cargar el ejemplo.');
    }
  }

  Future<void> _record({required bool send}) async {
    if (audioConsentForUpload != send ||
        (send && !locationConsent) ||
        progress != null) {
      return;
    }
    setState(() {
      progress = 'Preparando la grabación…';
      result = null;
      demoBuzz = null;
      recordingBytes = null;
      localNotice = null;
      error = null;
      showSettings = false;
    });
    try {
      await _demoSound.invokeMethod<void>('stop');
      if (!mounted) return;
      final mic = await MobilePermissions.request(MobilePermission.microphone);
      if (!mounted) return;
      if (!mic.allowed) {
        showSettings = mic == PermissionState.settings;
        throw _AcousticFailure(
          mic == PermissionState.settings
              ? 'Habilita el micrófono en los ajustes de VectorIQ.'
              : 'El permiso de micrófono es necesario para grabar.',
        );
      }

      Position? position;
      District? district;
      User? user;
      if (send) {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw const _AcousticFailure(
            'Activa la ubicación del teléfono para enviar la detección.',
          );
        }
        if (!mounted) return;
        final location = await MobilePermissions.request(
          MobilePermission.location,
        );
        if (!mounted) return;
        if (!location.allowed) {
          showSettings = location == PermissionState.settings;
          throw const _AcousticFailure(
            'Permite el acceso a la ubicación para enviar la detección.',
          );
        }
        setState(() => progress = 'Buscando distrito por GPS…');
        position = await Geolocator.getCurrentPosition(
          locationSettings: AndroidSettings(
            forceLocationManager: true,
            timeLimit: Duration(seconds: 12),
          ),
        );
        if (!mounted) return;
        final districts = await ref.read(districtsProvider.future);
        if (!mounted) return;
        final point = LatLng(position.latitude, position.longitude);
        district = districts
            .where((candidate) => candidate.contains(point))
            .firstOrNull;
        if (district == null) {
          throw const _AcousticFailure(
            'El envío acústico cubre los 43 distritos de Lima Metropolitana.',
          );
        }
        user = await ref.read(firebaseUserProvider.future);
        if (!mounted) return;
        if (user == null) {
          throw const _AcousticFailure(
            'No se pudo iniciar una sesión anónima.',
          );
        }
      }

      setState(() {
        recording = true;
        progress = 'Grabando · 4 segundos…';
      });
      final bytes = await _microphone.invokeMethod<Uint8List>('record');
      if (!mounted) return;
      if (bytes == null || bytes.length <= 44) {
        throw const _AcousticFailure('El micrófono no produjo una grabación.');
      }
      setState(() {
        recording = false;
        recordingBytes = bytes;
      });
      if (!send) {
        final detected = analyzeDemoBuzz(bytes);
        setState(() {
          demoBuzz = detected;
          localNotice =
              'Audio analizado en el dispositivo. Se descarta al salir.';
        });
        return;
      }

      setState(() => progress = 'Enviando audio y ubicación…');
      final httpClient = http.Client();
      client = httpClient;
      final forecasts = ref.read(mobileForecastsProvider).asData?.value;
      final level = forecasts?.demo == false
          ? forecasts?.districts[district!.ubigeo]?.level
          : null;
      try {
        final response = await _upload(
          httpClient,
          bytes,
          position!,
          district!,
          level,
          user!,
        );
        if (mounted) setState(() => result = response);
      } finally {
        client = null;
        httpClient.close();
      }
    } on _AcousticFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } on PlatformException catch (failure) {
      if (mounted) {
        setState(
          () => error = switch (failure.code) {
            'cancelled' => 'Grabación cancelada.',
            'start_failed' => 'Abre VectorIQ para iniciar la grabación.',
            _ => 'No se pudo grabar. Revisa el permiso de micrófono.',
          },
        );
      }
    } on TimeoutException {
      if (mounted) {
        setState(
          () => error =
              'Se agotó el tiempo de espera. Comprueba el GPS o la conexión.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'No se pudo completar el análisis. Intenta nuevamente.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          recording = false;
          progress = null;
        });
      }
    }
  }

  Future<void> _playDemoSound() async {
    try {
      await _demoSound.invokeMethod<void>('play');
    } catch (_) {
      if (mounted) setState(() => error = 'No se pudo reproducir la muestra.');
    }
  }

  Future<void> _playRecording() async {
    final bytes = recordingBytes;
    if (bytes == null) return;
    try {
      await _demoSound.invokeMethod<void>('playRecording', bytes);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'No se pudo reproducir la grabación.');
      }
    }
  }

  Future<void> _enableRecordingNotifications() async {
    try {
      final permission = await MobilePermissions.request(
        MobilePermission.notifications,
      );
      if (!mounted) return;
      if (permission == PermissionState.settings) {
        await Geolocator.openAppSettings();
        return;
      }
      if (permission.allowed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Avisos de grabación habilitados.')),
        );
      }
    } on PlatformException {
      if (mounted) setState(() => error = 'Revisa los avisos en Ajustes.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final availability = ref.watch(acousticAvailabilityProvider);
    final mode = availability.asData?.value;
    final sending = mode == AcousticAvailability.live && !localOnly;
    final audioConsent = audioConsentForUpload == sending;
    final busy = progress != null;
    return CommunityPage(
      title: 'Escuchar zumbido',
      children: [
        MobileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: IconTile(Icons.mic_none),
              ),
              const SizedBox(height: 9),
              Text(
                sending ? 'Análisis de zumbido' : 'Prueba de zumbido · Demo',
                style: mobileTitle(context, 22),
              ),
              Text(
                'Inicia la grabación aquí. Puedes minimizar la app durante los cuatro segundos. Al terminar, el micrófono se apaga.',
                style: mobileBody(context),
              ),
              if (sending)
                Text(
                  'Cuando aparezca Grabando, acerca el teléfono al sonido. El modelo devolverá el resultado al terminar.',
                  style: mobileBody(context),
                ),
              const SizedBox(height: 10),
              if (availability.isLoading) const LinearProgressIndicator(),
              if (mode != null)
                Text(switch (mode) {
                  AcousticAvailability.live =>
                    sending
                        ? 'Análisis remoto disponible'
                        : 'Prueba local · muestra sintética',
                  AcousticAvailability.missingFirebase =>
                    'Demostración · configuración Firebase pendiente',
                  AcousticAvailability.modelUnavailable =>
                    'Demostración · modelo aún no disponible',
                  AcousticAvailability.unreachable =>
                    'Demostración · detector sin conexión',
                }, style: mobileBody(context, 12)),
              if (mode == AcousticAvailability.live)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          localOnly = !localOnly;
                          error = null;
                          result = null;
                          demoBuzz = null;
                          localNotice = null;
                          recordingBytes = null;
                        }),
                  child: Text(
                    sending
                        ? 'Cambiar a prueba local'
                        : 'Cambiar a análisis remoto',
                  ),
                ),
              if (availability.hasError)
                Text(
                  'No se pudo comprobar la conexión al detector.',
                  style: mobileBody(context, 12),
                ),
              if (availability.hasError ||
                  (!sending &&
                      mode != AcousticAvailability.missingFirebase &&
                      mode != null))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: busy
                        ? null
                        : () => ref.invalidate(acousticAvailabilityProvider),
                    child: const Text('Comprobar detector'),
                  ),
                ),
              if (!sending) ...[
                const SizedBox(height: 8),
                Text(
                  'Reproduce la muestra sintética en otro teléfono o una computadora. Pulsa Grabar mientras suena para comprobar si el micrófono la reconoce.',
                  style: mobileBody(context),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : _playDemoSound,
                  icon: const Icon(Icons.volume_up_outlined),
                  label: const Text('Oír muestra de zumbido'),
                ),
              ],
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: audioConsent,
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        audioConsentForUpload = value == true ? sending : null;
                      }),
                title: Text(
                  sending
                      ? 'Acepto grabar y enviar el audio para analizar este zumbido.'
                      : 'Acepto grabar audio de prueba en este dispositivo.',
                ),
              ),
              if (sending)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: locationConsent,
                  onChanged: busy
                      ? null
                      : (value) =>
                            setState(() => locationConsent = value ?? false),
                  title: const Text(
                    'Acepto enviar las coordenadas GPS y el distrito con esta grabación.',
                  ),
                ),
              FilledButton.icon(
                onPressed:
                    busy || !audioConsent || (sending && !locationConsent)
                    ? null
                    : () => _record(send: sending),
                icon: const Icon(Icons.mic),
                label: const Text('Grabar 4 segundos'),
              ),
              if (!busy)
                TextButton(
                  onPressed: _enableRecordingNotifications,
                  child: const Text(
                    'Permitir aviso para cancelar al minimizar',
                  ),
                ),
              if (busy) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(),
                Text(progress!),
                if (recording)
                  TextButton(
                    onPressed: () => _microphone.invokeMethod<void>('cancel'),
                    child: const Text('Cancelar grabación'),
                  ),
              ],
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: mobileBody(context)),
                if (showSettings)
                  TextButton(
                    onPressed: Geolocator.openAppSettings,
                    child: const Text('Abrir ajustes de VectorIQ'),
                  ),
              ],
              if (localNotice != null) ...[
                const SizedBox(height: 8),
                Text(localNotice!, style: mobileBody(context)),
              ],
              if (demoBuzz case final check?) ...[
                const SizedBox(height: 8),
                Text(switch (check) {
                  DemoBuzz.matched => 'Zumbido de prueba detectado',
                  DemoBuzz.otherSound => 'La muestra de prueba no coincide',
                  DemoBuzz.quiet => 'No se captó sonido suficiente',
                }, style: mobileTitle(context, 17)),
              ],
              if (result case final value?) ...[
                const SizedBox(height: 12),
                Pill(value.demo ? 'Ejemplo' : 'Resultado del modelo remoto'),
                const SizedBox(height: 6),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    value.demo ? value.status.title : value.status.remoteTitle,
                    style: mobileTitle(context, 20),
                  ),
                ),
                if (value.confidence case final score?)
                  Text(
                    '${value.demo ? 'Confianza del ejemplo' : 'Confianza de la clasificación'} · ${(score * 100).round()}%',
                    style: mobileBody(context, 12),
                  ),
                if (!value.demo)
                  if (value.windowAgreement case final agreement?)
                    Text(
                      'Coincidencia de la clase principal · ${agreement.matched} de ${agreement.total} segmentos',
                      style: mobileBody(context, 12),
                    ),
              ],
              if (recordingBytes != null && !busy)
                OutlinedButton.icon(
                  onPressed: _playRecording,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Reproducir mi grabación'),
                ),
              if (result case final value?) ...[
                const SizedBox(height: 6),
                Text(
                  value.advice ?? value.status.guidance,
                  style: mobileBody(context),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        MobileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ejemplos de clasificación',
                style: mobileTitle(context, 16),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final status in AcousticStatus.values)
                    ActionChip(
                      label: Text(status.title),
                      onPressed: busy ? null : () => _showDemo(status),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
