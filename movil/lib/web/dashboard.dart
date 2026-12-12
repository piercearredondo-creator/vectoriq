import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../shared/design.dart';
import '../shared/data.dart';
import 'epidemiology.dart';
import 'reports.dart';

const _nav = [
  ('/', 'Resumen', Icons.grid_view_rounded),
  ('/mapa', 'Mapa de riesgo', Icons.map_outlined),
  ('/pronostico', 'Pronóstico', Icons.trending_up_rounded),
  ('/priorizacion', 'Priorización', Icons.flag_outlined),
  ('/reportes', 'Reportes', Icons.assignment_outlined),
];
final weekProvider = NotifierProvider<Week, int>(Week.new);

class Week extends Notifier<int> {
  @override
  int build() => 50;
  void select(int value) => state = value;
}

final _router = GoRouter(
  routes: [
    ShellRoute(
      builder: (context, state, child) => WebShell(state.uri.path, child),
      routes: [
        ..._nav.map(
          (entry) => GoRoute(
            path: entry.$1,
            pageBuilder: (_, state) => _webPage(state),
          ),
        ),
        GoRoute(
          path: '/distrito/:id',
          pageBuilder: (_, state) => _webPage(state),
        ),
      ],
    ),
  ],
);

Page<void> _webPage(GoRouterState state) => CustomTransitionPage(
  key: state.pageKey,
  child: WebContent(state.uri.path, state.pathParameters['id']),
  transitionDuration: const Duration(milliseconds: 180),
  transitionsBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
);

class VectorWeb extends StatelessWidget {
  const VectorWeb({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'VectorIQ | Vigilancia epidemiológica',
    debugShowCheckedModeBanner: false,
    theme: vectorTheme(),
    routerConfig: _router,
  );
}

class WebShell extends StatelessWidget {
  const WebShell(this.path, this.child, {super.key});
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 970;
      return Scaffold(
        drawer: wide
            ? null
            : Drawer(
                backgroundColor: Colors.white,
                child: _Sidebar(path, drawer: true),
              ),
        body: Row(
          children: [
            if (wide) SizedBox(width: 224, child: _Sidebar(path)),
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 69,
                    padding: EdgeInsets.symmetric(horizontal: wide ? 30 : 14),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(bottom: BorderSide(color: border)),
                    ),
                    child: Row(
                      children: [
                        if (!wide)
                          Builder(
                            builder: (context) => IconButton(
                              tooltip: 'Abrir menú',
                              onPressed: Scaffold.of(context).openDrawer,
                              icon: const Icon(Icons.menu),
                            ),
                          ),
                        Expanded(
                          child: wide
                              ? const Row(
                                  children: [
                                    Icon(
                                      Icons.public_outlined,
                                      size: 18,
                                      color: teal,
                                    ),
                                    SizedBox(width: 9),
                                    Flexible(
                                      child: Text(
                                        'Lima Metropolitana, Perú',
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : const Brand(size: 18),
                        ),
                        const SizedBox(width: 5),
                        const Pill(
                          'Datos de demostración',
                          icon: Icons.science_outlined,
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: child),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(this.path, {this.drawer = false});
  final String path;
  final bool drawer;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(right: BorderSide(color: border)),
    ),
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(23, 24, 16, 5),
            child: Brand(size: 23),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 12, 35),
            child: Text(
              'Vigilancia del dengue',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ),
          for (final (route, label, icon) in _nav)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 1, 12, 5),
              child: _NavLink(
                label,
                icon,
                path == route ||
                    (route == '/mapa' && path.startsWith('/distrito/')),
                () {
                  if (drawer) Navigator.of(context).pop();
                  context.go(route);
                },
              ),
            ),
          const Spacer(),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Panel(
              padding: EdgeInsets.all(11),
              color: canvas,
              child: Row(
                children: [
                  Icon(Icons.location_on_outlined, size: 18, color: teal),
                  SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Cobertura metropolitana\n43 distritos de Lima',
                      style: TextStyle(fontSize: 11, color: muted, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _NavLink extends StatelessWidget {
  const _NavLink(this.label, this.icon, this.active, this.action);
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback action;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    child: Material(
      color: active ? const Color(0xffd9f7f2) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: active ? teal : muted),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: active ? teal : ink,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class WebContent extends ConsumerWidget {
  const WebContent(this.path, this.id, {super.key});
  final String path;
  final String? id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(districtsProvider);
    final week = ref.watch(weekProvider);
    final page = path == '/reportes'
        ? const WebReports()
        : data.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (_, _) => Panel(
              child: Row(
                children: [
                  const Expanded(
                    child: Text('No se pudieron cargar los distritos.'),
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(districtsProvider),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
            data: (districts) => switch (path) {
              '/' => Overview(districts, week),
              '/mapa' => MapPage(districts),
              '/pronostico' => ForecastPage(districts, week),
              '/priorizacion' => PriorityPage(districts),
              _ => DistrictPage(
                districts.where((item) => item.id == id).firstOrNull,
                week,
              ),
            },
          );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        key: PageStorageKey(path),
        padding: EdgeInsets.all(box.maxWidth > 870 ? 30 : 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: SizedBox(width: double.infinity, child: page),
          ),
        ),
      ),
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.title, this.description, {super.key, this.trailing});
  final String title, description;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: heading(size.maxWidth > 650 ? 34 : 27)),
          const SizedBox(height: 5),
          Text(description, style: secondary),
        ],
      );
      return size.maxWidth >= 650
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: text),
                if (trailing != null) ...[const SizedBox(width: 16), trailing!],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                if (trailing != null) ...[
                  const SizedBox(height: 12),
                  trailing!,
                ],
              ],
            );
    },
  );
}

class WeekPicker extends ConsumerWidget {
  const WeekPicker({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => SizedBox(
    width: 208,
    child: DropdownButtonFormField<int>(
      isExpanded: true,
      initialValue: ref.watch(weekProvider),
      decoration: const InputDecoration(
        prefixIcon: Icon(Icons.calendar_today_outlined, size: 17),
        prefixIconConstraints: BoxConstraints.tightFor(width: 35, height: 36),
        isDense: true,
        contentPadding: EdgeInsets.all(11),
      ),
      items: [
        for (final week in [47, 48, 49, 50])
          DropdownMenuItem(
            value: week,
            child: Text(
              'Semana $week · 2026',
              style: const TextStyle(fontSize: 13),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (week) {
        if (week != null) ref.read(weekProvider.notifier).select(week);
      },
    ),
  );
}

class AdaptivePair extends StatelessWidget {
  const AdaptivePair(this.first, this.second, {super.key, this.firstFlex = 2});
  final Widget first, second;
  final int firstFlex;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => box.maxWidth > 740
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: firstFlex, child: first),
              const SizedBox(width: 17),
              Expanded(flex: 1, child: second),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 16), second],
          ),
  );
}

class Overview extends ConsumerWidget {
  const Overview(this.districts, this.week, {super.key});
  final List<District> districts;
  final int week;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sample = districts.firstWhere((d) => d.id == sampleDistrictId);
    final high = districts.where((d) => d.risk == Risk.high).length;
    final cases = districts.fold(
      0,
      (value, d) => value + d.series(week).last.round(),
    );
    final reports = ref.watch(reportsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageTitle(
          'Dashboard epidemiológico',
          'Monitoreo del dengue en los 43 distritos de Lima Metropolitana.',
          trailing: WeekPicker(),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (_, size) {
            final columns = size.maxWidth >= 860
                ? 4
                : size.maxWidth >= 420
                ? 2
                : 1;
            final width = (size.maxWidth - (columns - 1) * 13) / columns;
            return Wrap(
              spacing: 13,
              runSpacing: 13,
              children: [
                SizedBox(
                  width: width,
                  child: Metric(
                    'Casos en la semana',
                    '$cases',
                    'Escenario simulado',
                    Icons.monitor_heart_outlined,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: Metric(
                    'Distritos en riesgo alto',
                    '$high / 43',
                    'Prioridad de vigilancia',
                    Icons.warning_amber_rounded,
                    color: red,
                    tint: const Color(0xffffe4df),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: Metric(
                    'Distritos monitoreados',
                    '${districts.length}',
                    'Lima Metropolitana',
                    Icons.location_on_outlined,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: Metric(
                    'Reportes comunitarios',
                    '${reports.length}',
                    '${reports.where((r) => r.status == webStatuses.first).length} pendientes de revisión',
                    Icons.assignment_outlined,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        AdaptivePair(RiskMap(districts, compact: true), AlertPanel(districts)),
        const SizedBox(height: 19),
        AdaptivePair(
          EpiChart(sample, week),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconTile(Icons.flag_outlined),
                const SizedBox(height: 10),
                Text('Distritos prioritarios', style: heading(19)),
                const SizedBox(height: 6),
                const Text(
                  'Consulta la clasificación distrital y revisa los indicadores del escenario.',
                  style: secondary,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => context.go('/priorizacion'),
                  icon: const Icon(Icons.arrow_forward, size: 16),
                  label: const Text('Ver priorización'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class Metric extends StatelessWidget {
  const Metric(
    this.label,
    this.value,
    this.detail,
    this.icon, {
    super.key,
    this.color = teal,
    this.tint = const Color(0xffddf8f3),
  });
  final String label, value, detail;
  final IconData icon;
  final Color color, tint;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconTile(icon, color: color, background: tint),
          ],
        ),
        const SizedBox(height: 8),
        Text(value, style: heading(30)),
        const SizedBox(height: 5),
        Text(detail, style: const TextStyle(fontSize: 11, color: muted)),
      ],
    ),
  );
}
