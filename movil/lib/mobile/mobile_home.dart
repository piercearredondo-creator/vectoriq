import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'community.dart';
import 'forecast_data.dart';
import 'mobile.dart';

class MobileHome extends ConsumerStatefulWidget {
  const MobileHome({super.key});
  @override
  ConsumerState<MobileHome> createState() => _MobileHomeState();
}

class _MobileHomeState extends ConsumerState<MobileHome> {
  bool locating = false;

  Future<void> _locate() async {
    setState(() => locating = true);
    final message = await ref.read(placeProvider.notifier).locate();
    if (!mounted) return;
    setState(() => locating = false);
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: 'Permisos',
            onPressed: () => context.push('/permisos'),
          ),
        ),
      );
    }
  }

  void _districtPicker(List<District> districts, Place place) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: .68,
        child: SafeArea(
          child: Column(
            children: [
              Text('Tu distrito', style: mobileTitle(sheetContext, 21)),
              ListTile(
                leading: const Icon(Icons.my_location),
                title: const Text('Detectar con GPS'),
                onTap: locating
                    ? null
                    : () {
                        Navigator.pop(sheetContext);
                        _locate();
                      },
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: districts.length,
                  itemBuilder: (context, i) {
                    final d = districts[i];
                    return ListTile(
                      title: Text(d.name),
                      selected: d.name == place.name,
                      trailing: d.name == place.name
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () {
                        ref.read(placeProvider.notifier).select(d);
                        Navigator.pop(sheetContext);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(placeProvider);
    final preferences = ref.watch(preferencesProvider);
    final online = ref.watch(connection).asData?.value ?? false;
    final districts = ref.watch(districtsProvider);
    final loaded = districts.asData?.value ?? const <District>[];
    final current = loaded
        .where(
          (d) => place.ubigeo == null
              ? d.name == place.name
              : d.ubigeo == place.ubigeo,
        )
        .firstOrNull;
    final forecasts = ref.watch(mobileForecastsProvider);
    final data = forecasts.asData?.value;
    final byDistrict = data?.districts ?? const <String, DistrictForecast>{};
    final forecast = byDistrict[place.ubigeo ?? current?.ubigeo];
    return MobilePage(
      padding: EdgeInsets.zero,
      children: [
        _Hero(
          name: preferences.name,
          place: place,
          locating: locating,
          pick: () => _districtPicker(loaded, place),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 27),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (place.name != null &&
                  (districts.isLoading || forecasts.isLoading))
                const MobileSkeleton()
              else if (districts.hasError)
                MobileFailure(retry: () => ref.invalidate(districtsProvider))
              else if (place.name != null && forecasts.hasError)
                MobileFailure(
                  message: 'No se pudieron cargar los pronósticos.',
                  retry: () {
                    ref.invalidate(mobileFirebaseProvider);
                    ref.invalidate(mobileForecastsProvider);
                  },
                )
              else if (forecast != null && data != null) ...[
                ForecastCard(forecast: forecast, data: data),
                const SizedBox(height: 9),
                const _UnavailableForecastSeries(),
              ] else if (place.name != null) ...[
                const _MissingForecast(),
              ] else
                MobileCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.location_off_outlined),
                      const SizedBox(height: 8),
                      Text(
                        place.mode == PlaceMode.outside
                            ? 'Fuera de Lima Metropolitana'
                            : 'Distrito sin configurar',
                        style: mobileTitle(context, 19),
                      ),
                      Text(
                        'Selecciona un distrito para consultar el pronóstico disponible.',
                        style: mobileBody(context),
                      ),
                      TextButton(
                        onPressed: () => _districtPicker(loaded, place),
                        child: const Text('Elegir distrito'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 9),
              MobileCard(
                padding: const EdgeInsets.all(11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Mapa de riesgo distrital',
                      style: mobileTitle(context, 16),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(
                        height: 125,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (loaded.isEmpty)
                              const ColoredBox(
                                color: Color(0xffe2f3ef),
                                child: Center(
                                  child: Icon(Icons.map_outlined, color: teal),
                                ),
                              )
                            else
                              IgnorePointer(
                                child: DistrictMap(
                                  districts: loaded,
                                  selected: current,
                                  forecasts: byDistrict,
                                ),
                              ),
                            Positioned(
                              right: 9,
                              bottom: 8,
                              child: FilledButton(
                                onPressed: () => context.push('/mapa'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 35),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                  ),
                                ),
                                child: const Text('Ver mapa'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    const RiskLegend(),
                    if (data?.demo == true)
                      Text(
                        'Datos de demostración',
                        style: mobileBody(context, 11),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => context.go('/revisar'),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Revisar un lugar con la cámara'),
              ),
              const SizedBox(height: 10),
              const PreventionTasks(),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Alertas de la comunidad',
                      style: mobileTitle(context, 17),
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push('/notificaciones'),
                    child: const Text('Ver todas'),
                  ),
                ],
              ),
              for (final notice in communityNotices.where(
                (n) => n.type == NoticeType.alert,
              )) ...[
                NoticeCard(notice, go: () => context.push('/notificaciones')),
                const SizedBox(height: 8),
              ],
              MobileCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: IconTile(
                    online ? Icons.smartphone : Icons.cloud_off_outlined,
                  ),
                  title: Text(
                    online
                        ? 'Modo local de demostración'
                        : 'Sin conexión · todo funciona',
                  ),
                  subtitle: const Text(
                    'Tus reportes quedan guardados en el teléfono.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/sin-conexion'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.name,
    required this.place,
    required this.locating,
    required this.pick,
  });
  final String name;
  final Place place;
  final bool locating;
  final VoidCallback pick;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: ColoredBox(color: navy)),
      Positioned.fill(
        child: Image.asset(
          'assets/lima-hero.jpg',
          fit: BoxFit.cover,
          alignment: const Alignment(0, .57),
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xb810243a), Color(0x7210243a), Color(0xc910243a)],
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(17, 13, 17, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Brand(light: true, size: 24),
                  ),
                ),
                IconButton(
                  onPressed: () => context.push('/notificaciones'),
                  tooltip: 'Notificaciones',
                  color: Colors.white,
                  icon: const Badge(
                    smallSize: 7,
                    child: Icon(Icons.notifications_outlined),
                  ),
                ),
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => context.push('/perfil'),
                  child: Semantics(
                    button: true,
                    label: 'Mi perfil',
                    child: ProfileAvatar(name),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            Text(
              'Hola, ${name.split(' ').first}',
              style: heading(27).copyWith(color: Colors.white),
            ),
            const SizedBox(height: 4),
            const Text(
              'Vigilancia y prevención del dengue',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 14),
            Material(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(15),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                leading: const Icon(Icons.location_on_rounded),
                title: Text(
                  locating
                      ? 'Buscando distrito…'
                      : (place.name ?? 'Seleccionar distrito'),
                  style: mobileTitle(context, 19),
                ),
                subtitle: Text(switch (place.mode) {
                  PlaceMode.demo => 'Distrito de ejemplo',
                  PlaceMode.manual => 'Distrito elegido',
                  PlaceMode.located => 'Tu distrito · GPS',
                  PlaceMode.outside || PlaceMode.unavailable => 'Tu distrito',
                }),
                trailing: const Icon(Icons.keyboard_arrow_down),
                onTap: pick,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class ForecastCard extends StatelessWidget {
  const ForecastCard({super.key, required this.forecast, required this.data});
  final DistrictForecast forecast;
  final Forecasts data;

  @override
  Widget build(BuildContext context) {
    final level = forecast.level;
    final fecha = forecast.updated.toUtc().subtract(const Duration(hours: 5));
    String two(int value) => value.toString().padLeft(2, '0');
    final date =
        '${two(fecha.day)}/${two(fecha.month)}/${fecha.year} · ${two(fecha.hour)}:${two(fecha.minute)} (Lima)';
    return MobileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            forecast.week == null
                ? 'Riesgo de dengue'
                : 'Riesgo de dengue · SE ${forecast.week}',
            style: mobileTitle(context, 18),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 91,
                height: 91,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: level.tint,
                  border: Border.all(color: level.color, width: 3),
                ),
                child: Icon(
                  Icons.monitor_heart_outlined,
                  color: level.color,
                  size: 32,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    level.badge(),
                    const SizedBox(height: 6),
                    Text(
                      '${forecast.cases} casos',
                      style: mobileTitle(context, 17),
                    ),
                    Text(
                      '${forecast.rate} por 100 000 habitantes',
                      style: mobileBody(context, 12),
                    ),
                    Text(
                      forecast.week == null
                          ? 'Pronóstico de ${forecast.year}'
                          : 'Semana ${forecast.week} de ${forecast.year}',
                      style: mobileBody(context, 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text('Actualizado: $date', style: mobileBody(context, 11)),
          if (forecast.floodAlert)
            Text('Alerta de inundación', style: mobileBody(context, 12)),
          if (data.demo) const Pill('Datos de demostración'),
          if (data.cached) const Pill('Última copia guardada'),
        ],
      ),
    );
  }
}

class _MissingForecast extends StatelessWidget {
  const _MissingForecast();
  @override
  Widget build(BuildContext context) => MobileCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sin pronóstico para este distrito',
          style: mobileTitle(context, 17),
        ),
        Text(
          'El distrito se muestra en gris en el mapa.',
          style: mobileBody(context),
        ),
      ],
    ),
  );
}

class _UnavailableForecastSeries extends StatelessWidget {
  const _UnavailableForecastSeries();
  @override
  Widget build(BuildContext context) => MobileCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Tendencia y próximas semanas', style: mobileTitle(context, 16)),
        const SizedBox(height: 6),
        Text(
          'Esta pantalla muestra el último corte publicado del distrito.',
          style: mobileBody(context, 12),
        ),
      ],
    ),
  );
}

class RiskLegend extends StatelessWidget {
  const RiskLegend({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      for (final level in ForecastLevel.values)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 9, color: level.color),
            const SizedBox(width: 4),
            Text(level.label, style: mobileBody(context, 11)),
          ],
        ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.circle, size: 9, color: Color(0xff94a3b8)),
          const SizedBox(width: 4),
          Text('Sin datos', style: mobileBody(context, 11)),
        ],
      ),
    ],
  );
}

class DistrictMap extends StatelessWidget {
  const DistrictMap({
    super.key,
    required this.districts,
    required this.forecasts,
    this.selected,
    this.onSelected,
  });
  final List<District> districts;
  final Map<String, DistrictForecast> forecasts;
  final District? selected;
  final ValueChanged<District>? onSelected;
  @override
  Widget build(BuildContext context) {
    final points = (selected == null ? districts : [selected!])
        .expand((d) => d.polygons)
        .expand((rings) => rings.first)
        .toList();
    if (points.isEmpty) return const Center(child: Icon(Icons.map_outlined));
    return FlutterMap(
      options: MapOptions(
        backgroundColor: const Color(0xffe5f3ef),
        initialCameraFit: CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(15),
          maxZoom: 12.5,
        ),
        initialCenter: const LatLng(-12.04, -77.02),
        initialZoom: 10,
        minZoom: 8,
        maxZoom: 15,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, point) {
          final district = districts
              .where((d) => d.contains(point))
              .firstOrNull;
          if (district != null) onSelected?.call(district);
        },
      ),
      children: [
        PolygonLayer(
          polygons: [
            for (final d in districts)
              for (final rings in d.polygons)
                Polygon(
                  points: rings.first,
                  holePointsList: rings.skip(1).toList(),
                  color:
                      (forecasts[d.ubigeo]?.level.color ??
                              const Color(0xff94a3b8))
                          .withValues(alpha: d == selected ? .96 : .62),
                  borderColor: d == selected ? teal : Colors.white,
                  borderStrokeWidth: d == selected ? 2 : 1,
                ),
          ],
        ),
      ],
    );
  }
}

class MobileMapPage extends ConsumerStatefulWidget {
  const MobileMapPage({super.key});
  @override
  ConsumerState<MobileMapPage> createState() => _MobileMapPageState();
}

class _MobileMapPageState extends ConsumerState<MobileMapPage> {
  District? selected;
  @override
  Widget build(BuildContext context) {
    final forecasts = ref.watch(mobileForecastsProvider);
    final data = forecasts.asData?.value;
    final byDistrict = data?.districts ?? const <String, DistrictForecast>{};
    final selectedForecast = byDistrict[selected?.ubigeo];
    return CommunityPage(
      title: 'Mapa de riesgo',
      children: [
        Pill(
          data?.demo == true
              ? '43 distritos · datos de demostración'
              : '43 distritos de Lima',
          icon: Icons.location_on_outlined,
        ),
        const SizedBox(height: 12),
        if (forecasts.isLoading) const LinearProgressIndicator(),
        if (forecasts.hasError)
          MobileFailure(
            message: 'No se pudieron cargar los pronósticos.',
            retry: () {
              ref.invalidate(mobileFirebaseProvider);
              ref.invalidate(mobileForecastsProvider);
            },
          ),
        ref
            .watch(districtsProvider)
            .when(
              loading: () => const MobileSkeleton(),
              error: (_, _) =>
                  MobileFailure(retry: () => ref.invalidate(districtsProvider)),
              data: (items) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: SizedBox(
                      height: 410,
                      child: DistrictMap(
                        districts: items,
                        forecasts: byDistrict,
                        selected: selected,
                        onSelected: (district) =>
                            setState(() => selected = district),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const RiskLegend(),
                  const SizedBox(height: 12),
                  if (selected case final district?) ...[
                    Text(district.name, style: mobileTitle(context, 17)),
                    const SizedBox(height: 8),
                    if (selectedForecast != null && data != null)
                      ForecastCard(forecast: selectedForecast, data: data)
                    else if (!forecasts.isLoading && !forecasts.hasError)
                      const _MissingForecast(),
                  ] else
                    Text(
                      'Toca un distrito para consultar su nivel de riesgo.',
                      style: mobileBody(context),
                    ),
                ],
              ),
            ),
      ],
    );
  }
}

class MobileSkeleton extends StatelessWidget {
  const MobileSkeleton({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Cargando información',
    child: MobileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final width in [120.0, 220.0, 165.0, 240.0])
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: width,
                height: 15,
                margin: const EdgeInsets.symmetric(vertical: 5),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class MobileFailure extends StatelessWidget {
  const MobileFailure({
    super.key,
    required this.retry,
    this.message = 'No se pudo cargar la información',
  });
  final VoidCallback retry;
  final String message;
  @override
  Widget build(BuildContext context) => MobileCard(
    child: Column(
      children: [
        const IconTile(
          Icons.wifi_off,
          color: red,
          background: Color(0xfffee8e3),
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: mobileTitle(context, 18),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Reintentar'),
        ),
      ],
    ),
  );
}
