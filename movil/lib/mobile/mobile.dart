import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'community.dart';
import 'inspection.dart';
import 'information.dart';
import 'history.dart';
import 'permissions.dart';
import 'mobile_home.dart';
import 'onboarding.dart';
import 'acoustic.dart';

final connection = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  bool available(List<ConnectivityResult> results) =>
      results.any((item) => item != ConnectivityResult.none);
  yield available(await connectivity.checkConnectivity());
  yield* connectivity.onConnectivityChanged.map(available).distinct();
});

enum PlaceMode { demo, located, manual, unavailable, outside }

typedef Place = ({
  String? name,
  String? ubigeo,
  PlaceMode mode,
  DateTime? saved,
});
final placeProvider = NotifierProvider<PlaceController, Place>(
  PlaceController.new,
);

class PlaceController extends Notifier<Place> {
  @override
  Place build() {
    final box = ref.read(boxProvider);
    final name = box.get('district') as String?;
    return name == null
        ? (
            name: sampleDistrict,
            ubigeo: sampleDistrictId,
            mode: PlaceMode.demo,
            saved: null,
          )
        : (
            name: name,
            ubigeo: box.get('districtUbigeo') as String?,
            mode: box.get('districtManual') == true
                ? PlaceMode.manual
                : PlaceMode.located,
            saved: DateTime.tryParse(
              box.get('districtUpdated', defaultValue: '') as String,
            ),
          );
  }

  Future<String?> locate() async {
    const unknown = (
      name: null,
      ubigeo: null,
      mode: PlaceMode.unavailable,
      saved: null,
    );
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        state = unknown;
        return 'Activa la ubicación en los ajustes del teléfono.';
      }
      final permission = await MobilePermissions.request(
        MobilePermission.location,
      );
      if (!permission.allowed) {
        state = unknown;
        return 'Puedes revisar el acceso a tu ubicación en Permisos.';
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 12),
        ),
      );
      final districts = await ref.read(districtsProvider.future);
      final district = districts
          .where((d) => d.contains(LatLng(p.latitude, p.longitude)))
          .firstOrNull;
      if (district == null) {
        state = (
          name: null,
          ubigeo: null,
          mode: PlaceMode.outside,
          saved: null,
        );
        return null;
      }
      final now = DateTime.now();
      await ref.read(boxProvider).putAll({
        'district': district.name,
        'districtUbigeo': district.ubigeo,
        'districtManual': false,
        'districtUpdated': now.toIso8601String(),
      });
      state = (
        name: district.name,
        ubigeo: district.ubigeo,
        mode: PlaceMode.located,
        saved: now,
      );
      return null;
    } catch (_) {
      state = unknown;
      return 'La ubicación no está disponible. Inténtalo nuevamente.';
    }
  }

  void select(District district) {
    final now = DateTime.now();
    state = (
      name: district.name,
      ubigeo: district.ubigeo,
      mode: PlaceMode.manual,
      saved: now,
    );
    ref.read(boxProvider).putAll({
      'district': district.name,
      'districtUbigeo': district.ubigeo,
      'districtManual': true,
      'districtUpdated': now.toIso8601String(),
    });
  }
}

GoRouter _createRouter(bool showPermissionIntro, bool showWelcome) => GoRouter(
  initialLocation: showWelcome
      ? '/bienvenida'
      : (showPermissionIntro ? '/permisos' : '/'),
  routes: [
    _route('/permisos', const PermissionsPage()),
    _route('/bienvenida', const WelcomePage()),
    _route('/perfil', const ProfilePage()),
    _route('/accesibilidad', const AccessibilityPage()),
    _route('/notificaciones', const NotificationsPage()),
    _route('/mapa', const MobileMapPage()),
    ShellRoute(
      builder: (context, state, child) => MobileShell(state.uri.path, child),
      routes: [
        _route('/', const MobileHome()),
        _route('/revisar', const InspectionCamera()),
        _route('/revisar/zumbido', const AcousticPage()),
        GoRoute(
          path: '/revisar/resultado',
          pageBuilder: (context, state) => _page(
            state,
            state.extra is Inspection
                ? InspectionResult(state.extra as Inspection)
                : const InspectionCamera(),
          ),
        ),
        GoRoute(
          path: '/revisar/corregir',
          pageBuilder: (context, state) => _page(state, switch (state.extra) {
            (Inspection inspection, bool returnToResult) => CorrectionForm(
              inspection,
              returnToResult: returnToResult,
            ),
            Inspection inspection => CorrectionForm(inspection),
            _ => const InspectionCamera(),
          }),
        ),
        _route('/reportes', const MobileHistory()),
        _route('/sintomas', const Symptoms()),
        _route('/guia', const PreventionGuide()),
        _route('/sin-conexion', const OfflineGuide()),
      ],
    ),
  ],
);

GoRoute _route(String path, Widget widget) =>
    GoRoute(path: path, pageBuilder: (_, state) => _page(state, widget));
Page<Object?> _page(GoRouterState state, Widget child) => CustomTransitionPage(
  key: state.pageKey,
  child: child,
  transitionDuration: const Duration(milliseconds: 180),
  transitionsBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
);

class MobileApp extends ConsumerStatefulWidget {
  const MobileApp({
    super.key,
    this.showPermissionIntro = false,
    this.showWelcome = false,
  });
  final bool showPermissionIntro;
  final bool showWelcome;

  @override
  ConsumerState<MobileApp> createState() => _MobileAppState();
}

class _MobileAppState extends ConsumerState<MobileApp> {
  late final router = _createRouter(
    widget.showPermissionIntro,
    widget.showWelcome,
  );

  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(preferencesProvider);
    return MaterialApp.router(
      title: 'VectorIQ',
      debugShowCheckedModeBanner: false,
      theme: vectorTheme(contrast: p.contrast),
      darkTheme: vectorTheme(brightness: Brightness.dark, contrast: p.contrast),
      themeMode: p.dark ? ThemeMode.dark : ThemeMode.light,
      routerConfig: router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        if (p.scale == 1) return child!;
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(media.textScaler.scale(p.scale)),
          ),
          child: child!,
        );
      },
    );
  }
}

class MobileShell extends ConsumerWidget {
  const MobileShell(this.path, this.child, {super.key});
  final String path;
  final Widget child;
  static const destinations = ['/', '/revisar', '/reportes', '/sintomas'];
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(connection).asData?.value ?? false;
    final home = path == '/';
    final scheme = Theme.of(context).colorScheme;
    final index = destinations.indexWhere(
      (item) => item != '/' && path.startsWith(item),
    );
    final secondaryPage = path == '/guia' || path == '/sin-conexion';
    return Scaffold(
      appBar: home
          ? AppBar(
              toolbarHeight: 0,
              backgroundColor: navy,
              automaticallyImplyLeading: false,
              systemOverlayStyle: SystemUiOverlayStyle.light,
            )
          : AppBar(
              actions: [
                IconButton(
                  tooltip: 'Permisos',
                  onPressed: () => context.push('/permisos'),
                  icon: const Icon(Icons.verified_user_outlined, size: 21),
                ),
              ],
              toolbarHeight: 52,
              automaticallyImplyLeading: false,
              titleSpacing: 16,
              title: Row(
                children: [
                  if (secondaryPage)
                    IconButton(
                      tooltip: 'Volver al inicio',
                      onPressed: () => context.go('/'),
                      icon: const Icon(Icons.arrow_back, size: 19),
                    ),
                  Brand(light: scheme.brightness == Brightness.dark),
                  const Spacer(),
                  Flexible(
                    flex: 3,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => context.go('/sin-conexion'),
                      child: Pill(
                        online
                            ? 'Modo local · demostración'
                            : 'Sin conexión · todo funciona',
                        icon: online ? Icons.circle : Icons.signal_wifi_off,
                        color: muted,
                        background: const Color(0xffe8edee),
                      ),
                    ),
                  ),
                ],
              ),
            ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: home || path == '/sin-conexion'
                ? child
                : Theme(
                    data: vectorTheme(
                      contrast: ref.watch(preferencesProvider).contrast,
                    ),
                    child: ColoredBox(color: canvas, child: child),
                  ),
          ),
        ),
      ),
      floatingActionButton: home
          ? FloatingActionButton.small(
              tooltip: 'SOS · signos de alarma',
              onPressed: () => context.go('/sintomas'),
              backgroundColor: const Color(0xffdc3547),
              foregroundColor: Colors.white,
              shape: const CircleBorder(),
              child: const Icon(Icons.sos),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        height: 64,
        backgroundColor: scheme.surface,
        indicatorColor: mint,
        selectedIndex: index < 0 ? 0 : index,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
        onDestinationSelected: (i) => context.go(destinations[i]),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: teal),
            label: 'Inicio',
          ),
          NavigationDestination(
            icon: Icon(Icons.search_rounded),
            selectedIcon: Icon(Icons.search_rounded, color: teal),
            label: 'Revisar',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment, color: teal),
            label: 'Reportes',
          ),
          NavigationDestination(
            icon: Icon(Icons.medical_services_outlined),
            selectedIcon: Icon(Icons.medical_services, color: teal),
            label: 'Síntomas',
          ),
        ],
      ),
    );
  }
}

class MobilePage extends StatelessWidget {
  const MobilePage({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(16, 20, 16, 24),
  });
  final List<Widget> children;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) =>
      ListView(padding: padding, children: children);
}
