import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'community.dart';

enum MobilePermission { location, camera, microphone, notifications }

enum PermissionState {
  denied,
  granted,
  approximate,
  settings;

  bool get allowed => this == granted || this == approximate;
}

class MobilePermissions {
  static const channel = MethodChannel('vectoriq/permissions');

  static Future<PermissionState> status(MobilePermission permission) =>
      _invoke('status', permission);

  static Future<PermissionState> request(MobilePermission permission) =>
      _invoke('request', permission);

  static Future<PermissionState> _invoke(
    String action,
    MobilePermission permission,
  ) async {
    final status = await channel
        .invokeMethod<String>(action, {'permission': permission.name})
        .timeout(Duration(seconds: action == 'status' ? 5 : 30));
    return PermissionState.values.byName(status ?? 'denied');
  }
}

const permissionsIntroSeen = 'permissionsIntroSeen';

class PermissionsPage extends ConsumerStatefulWidget {
  const PermissionsPage({super.key});

  @override
  ConsumerState<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends ConsumerState<PermissionsPage> {
  static const listedPermissions = [
    MobilePermission.location,
    MobilePermission.camera,
    MobilePermission.microphone,
  ];
  final states = <MobilePermission, PermissionState>{};
  MobilePermission? pending;
  bool? locationEnabled;
  bool leaving = false;
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final values = await Future.wait(
        listedPermissions.map(MobilePermissions.status),
      );
      final enabled = values.first.allowed
          ? await Geolocator.isLocationServiceEnabled()
          : null;
      if (!mounted) return;
      setState(() {
        for (final (i, permission) in listedPermissions.indexed) {
          states[permission] = values[i];
        }
        locationEnabled = enabled;
      });
    } catch (_) {
      _notice('No se pudo consultar el estado. Puedes volver a intentarlo.');
    }
  }

  void _notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _manage(MobilePermission permission) async {
    setState(() => pending = permission);
    try {
      final state = await MobilePermissions.status(permission);
      final usesLocation = permission == MobilePermission.location;
      if (state.allowed &&
          usesLocation &&
          !await Geolocator.isLocationServiceEnabled()) {
        if (!await Geolocator.openLocationSettings()) {
          _notice('Abre los ajustes de ubicación del teléfono.');
        }
      } else if (state == PermissionState.settings || state.allowed) {
        if (!await Geolocator.openAppSettings()) {
          _notice('Abre los ajustes del teléfono y selecciona VectorIQ.');
        }
      } else {
        await MobilePermissions.request(permission);
      }
      await _refresh();
    } catch (_) {
      _notice('No se pudo actualizar el permiso. Inténtalo nuevamente.');
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  Future<void> _finish({bool back = false}) async {
    if (leaving) return;
    setState(() => leaving = true);
    try {
      final box = ref.read(boxProvider);
      await box
          .put(permissionsIntroSeen, true)
          .timeout(const Duration(milliseconds: 600));
    } catch (_) {
      _notice('No se pudo guardar esta preferencia.');
    }
    if (!mounted) return;
    if (back && context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Brand(light: Theme.of(context).brightness == Brightness.dark),
      automaticallyImplyLeading: false,
      actions: [
        TextButton(
          onPressed: leaving ? null : () => _finish(back: true),
          child: const Text('Omitir'),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: IconTile(Icons.verified_user_outlined),
              ),
              const SizedBox(height: 14),
              Text('Permisos de VectorIQ', style: mobileTitle(context, 27)),
              const SizedBox(height: 6),
              Text(
                'Tú eliges los accesos. Puedes cambiarlos en cualquier momento.',
                style: mobileBody(context),
              ),
              const SizedBox(height: 20),
              _card(
                MobilePermission.location,
                Icons.location_on_outlined,
                'Ubicación',
                'Identifica tu distrito al usar el GPS. Puedes empezar con el distrito de ejemplo.',
              ),
              const SizedBox(height: 12),
              _card(
                MobilePermission.camera,
                Icons.photo_camera_outlined,
                'Cámara',
                'Toma fotos para revisar posibles criaderos. También puedes elegir una foto o usar el ejemplo.',
              ),
              const SizedBox(height: 12),
              _card(
                MobilePermission.microphone,
                Icons.mic_none,
                'Micrófono',
                'Graba al pulsar Escuchar zumbido. Si minimizas la app, el micrófono se apaga al completar los cuatro segundos.',
              ),
              const SizedBox(height: 20),
              Text(
                'Los reportes, la guía y los signos de alarma siguen disponibles sin estos permisos.',
                style: mobileBody(context),
              ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      child: FilledButton(
        onPressed: leaving ? null : _finish,
        child: const Text('Ir al inicio'),
      ),
    ),
  );

  Widget _card(
    MobilePermission permission,
    IconData icon,
    String title,
    String explanation,
  ) {
    final state = states[permission];
    final serviceOff =
        permission == MobilePermission.location &&
        state?.allowed == true &&
        locationEnabled == false;
    final label = serviceOff
        ? 'Ubicación del teléfono apagada'
        : switch (state) {
            null => 'Por consultar',
            PermissionState.denied => 'Sin permiso',
            PermissionState.approximate => 'Ubicación aproximada',
            PermissionState.granted => 'Concedido',
            PermissionState.settings => 'Requiere ajustes',
          };
    final action = serviceOff
        ? 'Activar ubicación del teléfono'
        : switch (state) {
            PermissionState.settings => 'Abrir ajustes',
            PermissionState.granted ||
            PermissionState.approximate => 'Administrar permiso',
            _ => 'Permitir ${title.toLowerCase()}',
          };
    return MobileCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: mobileTitle(context, 17)),
                const SizedBox(height: 4),
                Text(explanation, style: mobileBody(context)),
                const SizedBox(height: 6),
                Pill(
                  label,
                  icon: state?.allowed == true && !serviceOff
                      ? Icons.check_circle_outline
                      : Icons.info_outline,
                ),
                TextButton(
                  onPressed: pending != null || leaving
                      ? null
                      : () => _manage(permission),
                  child: Text(pending == permission ? 'Comprobando…' : action),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
