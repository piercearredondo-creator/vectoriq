import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'dashboard.dart';

class RiskMap extends StatefulWidget {
  const RiskMap(this.districts, {super.key, this.compact = false});
  final List<District> districts;
  final bool compact;
  @override
  State<RiskMap> createState() => _RiskMapState();
}

class _RiskMapState extends State<RiskMap> {
  final controller = MapController();
  late final points = widget.districts
      .expand((d) => d.polygons.expand((shape) => shape.first))
      .toList();
  District? selected;
  Risk? filter;
  bool ready = false;

  CameraFit fitFor(List<LatLng> points) => CameraFit.coordinates(
    coordinates: points,
    padding: const EdgeInsets.all(27),
    maxZoom: 13,
  );
  late final initialFit = fitFor(points);
  void select(District? district, {bool zoom = false}) {
    setState(() => selected = district);
    if (ready && zoom && district != null) {
      controller.fitCamera(
        fitFor(district.polygons.expand((p) => p.first).toList()),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const IconTile(Icons.map_outlined),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Mapa de riesgo distrital', style: heading(19)),
                  const Text(
                    'Selecciona un distrito para ver su situación',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (widget.compact)
              IconButton(
                tooltip: 'Abrir mapa completo',
                onPressed: () => context.go('/mapa'),
                icon: const Icon(Icons.open_in_full, size: 17),
              ),
          ],
        ),
        const SizedBox(height: 13),
        if (!widget.compact) ...[
          Autocomplete<District>(
            displayStringForOption: (d) => d.name,
            optionsBuilder: (value) {
              final query = searchKey(value.text);
              return query.isEmpty
                  ? const Iterable<District>.empty()
                  : widget.districts.where(
                      (d) => searchKey(d.name).contains(query),
                    );
            },
            onSelected: (district) => select(district, zoom: true),
            fieldViewBuilder: (context, text, focus, submit) => TextField(
              controller: text,
              focusNode: focus,
              onSubmitted: (_) => submit(),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar entre 43 distritos',
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: SizedBox(
            height: widget.compact ? 345 : 480,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(
                  color: Color(0xffe8f2f2),
                  child: CustomPaint(painter: _MapGrid()),
                ),
                FlutterMap(
                  mapController: controller,
                  options: MapOptions(
                    backgroundColor: Colors.transparent,
                    initialCameraFit: initialFit,
                    minZoom: 8,
                    maxZoom: 15,
                    onMapReady: () => ready = true,
                    interactionOptions: const InteractionOptions(
                      flags:
                          InteractiveFlag.all &
                          ~InteractiveFlag.rotate &
                          ~InteractiveFlag.scrollWheelZoom,
                    ),
                    onTap: (_, point) {
                      final district = widget.districts
                          .where((d) => d.contains(point))
                          .firstOrNull;
                      select(district);
                    },
                  ),
                  children: [
                    PolygonLayer(
                      polygons: [
                        for (final d in widget.districts)
                          for (final rings in d.polygons)
                            Polygon(
                              points: rings.first,
                              holePointsList: rings.skip(1).toList(),
                              color:
                                  filter == null ||
                                      filter == d.risk ||
                                      selected == d
                                  ? d.risk.fill.withValues(
                                      alpha: selected == d ? 1 : .77,
                                    )
                                  : const Color(0xffcfdcda),
                              borderColor: selected == d ? teal : Colors.white,
                              borderStrokeWidth: selected == d ? 3 : 1.3,
                            ),
                        if (selected case final district?)
                          for (final rings in district.polygons)
                            Polygon(
                              points: rings.first,
                              holePointsList: rings.skip(1).toList(),
                              color: Colors.transparent,
                              borderColor: teal,
                              borderStrokeWidth: 3,
                            ),
                      ],
                    ),
                    MarkerLayer(
                      markers: const [
                        Marker(
                          point: LatLng(-12.13, -77.17),
                          height: 23,
                          width: 120,
                          child: IgnorePointer(
                            child: Center(
                              child: Text(
                                'OCÉANO PACÍFICO',
                                style: TextStyle(
                                  color: Color(0xff517e80),
                                  fontSize: 9,
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Positioned(
                  right: 9,
                  top: 9,
                  child: Column(
                    children: [
                      _control('Acercar', Icons.add, () => _zoom(1)),
                      const SizedBox(height: 5),
                      _control('Alejar', Icons.remove, () => _zoom(-1)),
                      const SizedBox(height: 5),
                      _control(
                        'Ver todos los distritos',
                        Icons.my_location,
                        () {
                          if (ready) {
                            select(null);
                            controller.fitCamera(initialFit);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: 9,
                  top: 11,
                  child: Pill(
                    'Lima Metropolitana',
                    icon: Icons.place_outlined,
                    background: Colors.white,
                  ),
                ),
                const Positioned(
                  bottom: 7,
                  right: 8,
                  child: Text(
                    'Límites simplificados · INEI / Peru-maps',
                    style: TextStyle(
                      fontSize: 9,
                      color: Color(0xff365654),
                      backgroundColor: Color(0xbfffffff),
                    ),
                  ),
                ),
                if (selected case final d?)
                  Positioned(
                    left: 10,
                    bottom: 24,
                    right: 10,
                    child: Panel(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Expanded(child: Text(d.name, style: heading(14))),
                          const SizedBox(width: 7),
                          d.risk.badge(),
                          IconButton(
                            tooltip: 'Ver detalle de ${d.name}',
                            icon: const Icon(Icons.arrow_forward, size: 19),
                            onPressed: () => context.go('/distrito/${d.id}'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 11),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 7,
          runSpacing: 5,
          children: [
            const Text(
              'Nivel de riesgo',
              style: TextStyle(
                color: muted,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
            for (final risk in Risk.values.reversed)
              FilterChip(
                selected: filter == risk,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                avatar: CircleAvatar(backgroundColor: risk.fill),
                label: Text(risk.label, style: const TextStyle(fontSize: 11)),
                onSelected: (checked) =>
                    setState(() => filter = checked ? risk : null),
              ),
          ],
        ),
      ],
    ),
  );

  void _zoom(int delta) {
    if (!ready) return;
    final camera = controller.camera;
    controller.move(
      camera.center,
      (camera.zoom + delta).clamp(8, 15).toDouble(),
    );
  }

  Widget _control(String label, IconData icon, VoidCallback action) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(8),
    child: IconButton(
      tooltip: label,
      onPressed: action,
      icon: Icon(icon, size: 18, color: teal),
      constraints: const BoxConstraints.tightFor(width: 38, height: 36),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
  );
}

class _MapGrid extends CustomPainter {
  const _MapGrid();
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = const Color(0xffd9e7e7)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 31) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), stroke);
    }
    for (double y = 0; y < size.height; y += 31) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class AlertPanel extends StatelessWidget {
  const AlertPanel(this.districts, {super.key});
  final List<District> districts;
  @override
  Widget build(BuildContext context) {
    final high = districts.where((d) => d.risk == Risk.high).toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(
                Icons.notifications_active_outlined,
                color: red,
                background: Color(0xffffe4df),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('Alertas distritales', style: heading(18))),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Distritos con riesgo alto en el escenario de demostración.',
            style: secondary,
          ),
          const SizedBox(height: 9),
          for (final d in high.take(4)) ...[
            const Divider(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              visualDensity: VisualDensity.compact,
              title: Text(d.name, style: heading(14)),
              subtitle: Text(
                'Índice de riesgo ${d.score}/100',
                style: const TextStyle(color: muted),
              ),
              trailing: const Icon(Icons.chevron_right, color: teal, size: 21),
              onTap: () => context.go('/distrito/${d.id}'),
            ),
          ],
          const SizedBox(height: 9),
          TextButton.icon(
            onPressed: () => context.go('/priorizacion'),
            icon: const Icon(Icons.arrow_forward, size: 16),
            label: const Text('Ver todos los distritos'),
          ),
        ],
      ),
    );
  }
}

class MapPage extends StatelessWidget {
  const MapPage(this.districts, {super.key});
  final List<District> districts;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PageTitle(
        'Mapa de riesgo',
        'Explora los 43 distritos de Lima Metropolitana por nivel de riesgo.',
      ),
      const SizedBox(height: 20),
      AdaptivePair(RiskMap(districts), AlertPanel(districts)),
    ],
  );
}

String searchKey(String value) {
  const from = 'áéíóúüñ', to = 'aeiouun';
  var normalized = value.toLowerCase().trim();
  for (var i = 0; i < from.length; i++) {
    normalized = normalized.replaceAll(from[i], to[i]);
  }
  return normalized;
}

class EpiChart extends StatelessWidget {
  const EpiChart(this.district, this.week, {super.key, this.projected = false});
  final District district;
  final int week;
  final bool projected;

  @override
  Widget build(BuildContext context) {
    final historic = district.series(week);
    final prediction = district.forecast(week);
    final start = week - 7;
    final base = xAxis(historic, start);
    final lines = [
      if (!projected) ...[
        _line(xAxis(List.filled(8, 28), start), green, dashed: true),
        _line(xAxis(List.filled(8, 54), start), amber, dashed: true),
        _line(xAxis(List.filled(8, 78), start), red, dashed: true),
      ],
      _line(base, teal, dots: !projected),
      if (projected)
        _line(
          xAxis(prediction, week),
          const Color(0xff157bb3),
          dashed: true,
          dots: true,
        ),
    ];
    final labels = projected
        ? [(teal, 'Observado'), (const Color(0xff157bb3), 'Proyección')]
        : [
            (teal, 'Casos'),
            (green, 'Éxito'),
            (amber, 'Seguridad'),
            (red, 'Alerta'),
          ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            projected ? 'Pronóstico a 4 semanas' : 'Canal endémico',
            style: heading(20),
          ),
          const SizedBox(height: 3),
          Text(
            '${district.name} · Casos semanales simulados',
            style: secondary,
          ),
          const SizedBox(height: 17),
          SizedBox(
            height: 228,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: 145,
                minX: start.toDouble(),
                maxX: (week + (projected ? 4 : 0)).toDouble(),
                lineBarsData: lines,
                gridData: const FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: 25,
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 29,
                      interval: 25,
                      maxIncluded: false,
                      getTitlesWidget: (v, _) => Text(
                        '${v.toInt()}',
                        style: const TextStyle(fontSize: 10, color: muted),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 27,
                      interval: 2,
                      getTitlesWidget: (v, meta) => SideTitleWidget(
                        meta: meta,
                        space: 7,
                        child: Text(
                          'SE ${((v.toInt() - 1) % 52) + 1}',
                          style: const TextStyle(fontSize: 9, color: muted),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 13,
            runSpacing: 6,
            children: [
              for (final (color, label) in labels)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 9, color: color),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: const TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<FlSpot> xAxis(List<double> input, int start) => [
    for (final (i, value) in input.indexed)
      FlSpot((start + i).toDouble(), value),
  ];
  LineChartBarData _line(
    List<FlSpot> points,
    Color color, {
    bool dashed = false,
    bool dots = false,
  }) => LineChartBarData(
    spots: points,
    color: color,
    dashArray: dashed ? [6, 4] : null,
    barWidth: dashed ? 2 : 3,
    dotData: FlDotData(show: dots),
    isStrokeCapRound: true,
  );
}

class DistrictPage extends StatelessWidget {
  const DistrictPage(this.district, this.week, {super.key});
  final District? district;
  final int week;
  @override
  Widget build(BuildContext context) {
    final d = district;
    if (d == null) {
      return Panel(
        child: Column(
          children: [
            const Text('Distrito no encontrado.'),
            TextButton(
              onPressed: () => context.go('/mapa'),
              child: const Text('Volver al mapa'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => context.go('/mapa'),
            icon: const Icon(Icons.arrow_back, size: 17),
            label: const Text('Mapa de riesgo'),
          ),
        ),
        PageTitle(
          d.name,
          'Detalle distrital · Lima Metropolitana',
          trailing: const WeekPicker(),
        ),
        const SizedBox(height: 20),
        AdaptivePair(
          EpiChart(d, week),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconTile(Icons.monitor_heart_outlined),
                const SizedBox(height: 10),
                Text('Situación distrital', style: heading(19)),
                const SizedBox(height: 8),
                d.risk.badge(prefix: true),
                const Divider(height: 24),
                Text(
                  '${d.score}/100 en el índice de riesgo',
                  style: heading(15),
                ),
                const SizedBox(height: 6),
                Text(
                  '${d.series(week).last.round()} casos simulados en la semana $week',
                  style: secondary,
                ),
                const SizedBox(height: 5),
                Text(
                  '${d.reports} reportes en el escenario distrital',
                  style: secondary,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        EpiChart(d, week, projected: true),
      ],
    );
  }
}

class ForecastPage extends StatefulWidget {
  const ForecastPage(this.districts, this.week, {super.key});
  final List<District> districts;
  final int week;
  @override
  State<ForecastPage> createState() => _ForecastPageState();
}

class _ForecastPageState extends State<ForecastPage> {
  String id = sampleDistrictId;
  @override
  Widget build(BuildContext context) {
    final d = widget.districts.firstWhere((item) => item.id == id);
    final forecast = d.forecast(widget.week);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageTitle(
          'Pronóstico epidemiológico',
          'Consulta la evolución simulada de las próximas cuatro semanas.',
          trailing: WeekPicker(),
        ),
        const SizedBox(height: 19),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 360,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: id,
              decoration: const InputDecoration(
                labelText: 'Distrito',
                prefixIcon: Icon(Icons.place_outlined),
              ),
              items: [
                for (final district in widget.districts)
                  DropdownMenuItem(
                    value: district.id,
                    child: Text(district.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => id = value);
              },
            ),
          ),
        ),
        const SizedBox(height: 15),
        AdaptivePair(
          EpiChart(d, widget.week, projected: true),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Estimación por semana', style: heading(18)),
                const SizedBox(height: 5),
                d.risk.badge(prefix: true),
                for (int i = 1; i <= 4; i++) ...[
                  const Divider(height: 17),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Semana ${((widget.week + i - 1) % 52) + 1}',
                          style: secondary,
                        ),
                      ),
                      Text('${forecast[i].round()} casos', style: heading(14)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class PriorityPage extends StatefulWidget {
  const PriorityPage(this.districts, {super.key});
  final List<District> districts;
  @override
  State<PriorityPage> createState() => _PriorityPageState();
}

class _PriorityPageState extends State<PriorityPage> {
  String query = '';
  Risk? risk;
  bool descending = true;
  @override
  Widget build(BuildContext context) {
    final ranked = widget.districts.toList()
      ..sort(
        (a, b) => descending
            ? b.score.compareTo(a.score)
            : a.score.compareTo(b.score),
      );
    final visible = ranked
        .where(
          (d) =>
              (risk == null || d.risk == risk) &&
              searchKey(d.name).contains(searchKey(query)),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageTitle(
          'Priorización de distritos',
          'Ordena y filtra los distritos por el índice de riesgo de demostración.',
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 255,
                    child: TextField(
                      onChanged: (value) => setState(() => query = value),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Buscar distrito',
                        isDense: true,
                      ),
                    ),
                  ),
                  FilterChip(
                    label: const Text('Todos'),
                    selected: risk == null,
                    onSelected: (_) => setState(() => risk = null),
                  ),
                  for (final r in Risk.values.reversed)
                    FilterChip(
                      label: Text(r.label),
                      selected: risk == r,
                      onSelected: (value) =>
                          setState(() => risk = value ? r : null),
                    ),
                  TextButton.icon(
                    onPressed: () => setState(() => descending = !descending),
                    icon: Icon(
                      descending ? Icons.arrow_downward : Icons.arrow_upward,
                      size: 16,
                    ),
                    label: const Text('Ordenar por índice'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text('${visible.length} distritos', style: secondary),
              if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: Text('No se encontraron distritos.'),
                ),
              for (final d in visible) ...[
                const Divider(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: d.risk.tint,
                    foregroundColor: d.risk.ink,
                    child: Text('${d.score}'),
                  ),
                  title: Text(d.name, style: heading(15)),
                  subtitle: const Text(
                    'Índice sobre 100',
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                  trailing: d.risk.badge(),
                  onTap: () => context.go('/distrito/${d.id}'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
