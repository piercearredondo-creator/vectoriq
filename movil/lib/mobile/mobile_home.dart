import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'community.dart';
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
    final current = loaded.where((d) => d.name == place.name).firstOrNull;
    final demo = place.mode == PlaceMode.demo;
    final score = demo ? 72 : current?.score;
    final risk = demo ? Risk.high : current?.risk;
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
              if (districts.isLoading && !demo && place.name != null)
                const MobileSkeleton()
              else if (districts.hasError && !demo)
                MobileFailure(retry: () => ref.invalidate(districtsProvider))
              else if (score != null && risk != null) ...[
                _RiskCard(score: score, risk: risk),
                const SizedBox(height: 9),
                _TrendCard(score: score, risk: risk),
                const SizedBox(height: 9),
                _Forecast(risk: risk),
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
                        'Selecciona un distrito para consultar el escenario de demostración.',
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

class _RiskCard extends StatelessWidget {
  const _RiskCard({required this.score, required this.risk});
  final int score;
  final Risk risk;
  @override
  Widget build(BuildContext context) => MobileCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Riesgo de dengue (SE 49)',
                style: mobileTitle(context, 18),
              ),
            ),
            IconButton(
              tooltip: 'Acerca del riesgo',
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Índice de demostración'),
                  content: const Text(
                    'La escala de 0 a 100 ilustra un escenario local. Las cifras son simuladas.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Entendido'),
                    ),
                  ],
                ),
              ),
              icon: const Icon(Icons.info_outline, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            Semantics(
              label: 'Índice de riesgo $score de 100',
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 104,
                  height: 104,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 101,
                        child: CircularProgressIndicator(
                          value: score / 100,
                          strokeWidth: 11,
                          strokeCap: StrokeCap.round,
                          color: risk.fill,
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$score', style: mobileTitle(context, 31)),
                          Text('/100', style: mobileBody(context, 12)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Pill(
                    'Riesgo ${risk.label}',
                    icon: Icons.warning_amber_rounded,
                    color: risk.ink,
                    background: risk.tint,
                  ),
                  const SizedBox(height: 7),
                  Text(switch (risk) {
                    Risk.high =>
                      'Revisa recipientes y elimina el agua acumulada.',
                    Risk.medium => 'Mantén tapados los depósitos de agua.',
                    Risk.low => 'Continúa con las acciones preventivas.',
                  }, style: mobileBody(context, 13)),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.score, required this.risk});
  final int score;
  final Risk risk;
  @override
  Widget build(BuildContext context) {
    final points = [
      for (final (i, factor) in [
        .38,
        .55,
        .64,
        .72,
        .89,
        .93,
        .95,
        1.0,
      ].indexed)
        FlSpot(i.toDouble(), score * factor),
    ];
    return MobileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tendencia de riesgo',
                  style: mobileTitle(context, 16),
                ),
              ),
              Pill(
                'En aumento',
                icon: Icons.trending_up,
                color: risk.ink,
                background: risk.tint,
              ),
            ],
          ),
          Text(
            'Últimas 8 semanas · demostración',
            style: mobileBody(context, 11),
          ),
          const SizedBox(height: 10),
          Semantics(
            label:
                'Gráfico simulado de ocho semanas, de ${points.first.y.round()} a $score puntos.',
            child: SizedBox(
              height: 116,
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: 100,
                  minX: 0,
                  maxX: 7,
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    horizontalInterval: 25,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: Theme.of(context).dividerColor,
                      strokeWidth: 1,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: 25,
                        getTitlesWidget: (value, _) => Text(
                          '${value.round()}',
                          style: mobileBody(context, 9),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        interval: 1,
                        reservedSize: 22,
                        getTitlesWidget: (value, _) => Text(
                          '${42 + value.toInt()}',
                          style: mobileBody(context, 10),
                        ),
                      ),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: points,
                      color: risk.fill,
                      barWidth: 2.5,
                      isCurved: true,
                      dotData: FlDotData(
                        getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                          radius: 3,
                          color: risk.ink,
                          strokeWidth: 0,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        color: risk.fill.withValues(alpha: .19),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Forecast extends StatelessWidget {
  const _Forecast({required this.risk});
  final Risk risk;
  @override
  Widget build(BuildContext context) {
    final values = [
      risk,
      risk,
      Risk.values[(risk.index - 1).clamp(0, 2)],
      Risk.values[(risk.index - 1).clamp(0, 2)],
    ];
    return MobileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pronóstico · próximas 4 semanas',
            style: mobileTitle(context, 16),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              for (final (i, val) in values.indexed)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i < 3 ? 6 : 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 7,
                        horizontal: 2,
                      ),
                      decoration: BoxDecoration(
                        color: val.tint,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'Sem ${[50, 51, 52, 1][i]}',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 10, color: val.ink),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            val.label,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: val.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class RiskLegend extends StatelessWidget {
  const RiskLegend({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      for (final risk in Risk.values.reversed)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 9, color: risk.fill),
            const SizedBox(width: 4),
            Text(risk.label, style: mobileBody(context, 11)),
          ],
        ),
    ],
  );
}

class DistrictMap extends StatelessWidget {
  const DistrictMap({
    super.key,
    required this.districts,
    this.selected,
    this.onSelected,
  });
  final List<District> districts;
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
                  color: d.risk.fill.withValues(
                    alpha: d == selected ? .96 : .62,
                  ),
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
  Widget build(BuildContext context) => CommunityPage(
    title: 'Mapa de riesgo',
    children: [
      const Pill(
        '43 distritos · datos de demostración',
        icon: Icons.location_on_outlined,
      ),
      const SizedBox(height: 12),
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
                      selected: selected,
                      onSelected: (district) =>
                          setState(() => selected = district),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const RiskLegend(),
                const SizedBox(height: 12),
                if (selected case final district?)
                  MobileCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            district.name,
                            style: mobileTitle(context, 17),
                          ),
                        ),
                        district.risk.badge(prefix: true),
                      ],
                    ),
                  )
                else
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
  const MobileFailure({super.key, required this.retry});
  final VoidCallback retry;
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
          'No se pudo cargar la información',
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
