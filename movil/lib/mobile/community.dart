import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'mobile.dart';

typedef Preferences = ({
  String name,
  double scale,
  bool contrast,
  bool dark,
  bool haptics,
});
final preferencesProvider = NotifierProvider<LocalPreferences, Preferences>(
  LocalPreferences.new,
);
final tasksProvider = NotifierProvider<LocalTasks, Set<int>>(LocalTasks.new);

class LocalPreferences extends Notifier<Preferences> {
  @override
  Preferences build() {
    final box = ref.watch(boxProvider);
    return (
      name: box.get('profileName', defaultValue: 'José Inca') as String,
      scale: (box.get('textScale', defaultValue: 1.0) as num).toDouble(),
      contrast: box.get('highContrast', defaultValue: false) as bool,
      dark: box.get('darkMode', defaultValue: false) as bool,
      haptics: box.get('haptics', defaultValue: false) as bool,
    );
  }

  void change({
    String? name,
    double? scale,
    bool? contrast,
    bool? dark,
    bool? haptics,
  }) {
    state = (
      name: name ?? state.name,
      scale: scale ?? state.scale,
      contrast: contrast ?? state.contrast,
      dark: dark ?? state.dark,
      haptics: haptics ?? state.haptics,
    );
    ref.read(boxProvider).putAll({
      'profileName': state.name,
      'textScale': state.scale,
      'highContrast': state.contrast,
      'darkMode': state.dark,
      'haptics': state.haptics,
    });
  }
}

class LocalTasks extends Notifier<Set<int>> {
  @override
  Set<int> build() {
    final saved = ref.watch(boxProvider).get('completedTasks') as List?;
    return saved?.whereType<int>().toSet() ?? {};
  }

  void toggle(int index) {
    final next = {...state};
    if (!next.remove(index)) next.add(index);
    state = next;
    ref.read(boxProvider).put('completedTasks', next.toList());
    if (ref.read(preferencesProvider).haptics) HapticFeedback.selectionClick();
  }
}

const navy = Color(0xff10243a);
const mint = Color(0xff87efe4);

TextStyle mobileTitle(BuildContext context, double size) =>
    heading(size).copyWith(color: Theme.of(context).colorScheme.onSurface);
TextStyle mobileBody(BuildContext context, [double size = 14]) =>
    secondary.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: size,
    );

class MobileCard extends StatelessWidget {
  const MobileCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(15),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Panel(
    padding: padding,
    color: Theme.of(context).colorScheme.surface,
    stroke: Theme.of(context).dividerColor,
    child: child,
  );
}

class CommunityPage extends StatelessWidget {
  const CommunityPage({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title, style: mobileTitle(context, 19))),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
            children: children,
          ),
        ),
      ),
    ),
  );
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar(this.name, {super.key, this.radius = 19});
  final String name;
  final double radius;
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xffd3f9f6),
    foregroundColor: teal,
    child: Text(
      name
          .trim()
          .split(RegExp(r'\s+'))
          .where((part) => part.isNotEmpty)
          .take(2)
          .map((part) => part.substring(0, 1).toUpperCase())
          .join(),
      style: TextStyle(fontSize: radius * .63, fontWeight: FontWeight.w800),
    ),
  );
}

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(preferencesProvider);
    final place = ref.watch(placeProvider);
    return CommunityPage(
      title: 'Mi perfil',
      children: [
        const SizedBox(height: 8),
        Center(child: ProfileAvatar(preferences.name, radius: 45)),
        const SizedBox(height: 11),
        Center(
          child: Text(
            preferences.name,
            textAlign: TextAlign.center,
            style: mobileTitle(context, 24),
          ),
        ),
        Center(
          child: Text(
            place.name ?? 'Distrito sin configurar',
            textAlign: TextAlign.center,
            style: mobileBody(context),
          ),
        ),
        const SizedBox(height: 8),
        const Center(child: Pill('Perfil comunitario · local')),
        const SizedBox(height: 22),
        MobileCard(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              _row(
                Icons.person_outline,
                'Mi información',
                () => _editName(context, ref, preferences.name),
              ),
              _row(Icons.tune, 'Permisos', () => context.push('/permisos')),
              _row(
                Icons.accessibility_new_rounded,
                'Accesibilidad',
                () => context.push('/accesibilidad'),
              ),
              _row(
                Icons.lock_outline,
                'Privacidad y datos',
                () => _info(
                  context,
                  'Privacidad y datos',
                  'Tu nombre, preferencias, fotos y reportes se guardan en este dispositivo. Puedes revisar los permisos de cámara y ubicación desde el perfil.',
                ),
              ),
              _row(
                Icons.help_outline,
                'Ayuda y prevención',
                () => context.push('/guia'),
              ),
              _row(
                Icons.info_outline,
                'Bienvenida a VectorIQ',
                () => context.push('/bienvenida'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(IconData icon, String label, VoidCallback onTap) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );

  Future<void> _editName(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
    var value = name;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mi información'),
        content: TextFormField(
          initialValue: name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nombre para mostrar'),
          maxLength: 36,
          onChanged: (input) => value = input.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (value.isNotEmpty) Navigator.pop(context, value);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (result != null && context.mounted) {
      ref.read(preferencesProvider.notifier).change(name: result);
    }
  }

  void _info(BuildContext context, String title, String body) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
}

class AccessibilityPage extends ConsumerWidget {
  const AccessibilityPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(preferencesProvider);
    final settings = ref.read(preferencesProvider.notifier);
    return CommunityPage(
      title: 'Accesibilidad',
      children: [
        MobileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tamaño de texto', style: mobileTitle(context, 17)),
              Slider(
                value: p.scale,
                min: 1,
                max: 1.4,
                divisions: 4,
                label: '${(p.scale * 100).round()}%',
                onChanged: (value) => settings.change(scale: value),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('A', style: mobileTitle(context, 12)),
                  Text('A', style: mobileTitle(context, 21)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        MobileCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.contrast),
                title: const Text('Alto contraste'),
                value: p.contrast,
                onChanged: (value) => settings.change(contrast: value),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Modo oscuro'),
                value: p.dark,
                onChanged: (value) => settings.change(dark: value),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.vibration),
                title: const Text('Vibración en acciones'),
                value: p.haptics,
                onChanged: (value) {
                  settings.change(haptics: value);
                  if (value) HapticFeedback.selectionClick();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum NoticeType {
  alert('Alertas', Icons.warning_amber_rounded, red, Color(0xfffee8e3)),
  report(
    'Reportes',
    Icons.assignment_outlined,
    Color(0xff147ba0),
    Color(0xffdef6ff),
  ),
  system(
    'Sistema',
    Icons.settings_outlined,
    Color(0xff5351a6),
    Color(0xffece8ff),
  );

  const NoticeType(this.label, this.icon, this.color, this.tint);
  final String label;
  final IconData icon;
  final Color color, tint;
}

typedef Notice = ({NoticeType type, String title, String body, String time});
const communityNotices = <Notice>[
  (
    type: NoticeType.alert,
    title: 'Alerta en tu distrito',
    body: 'Consulta el nivel de riesgo del escenario de demostración.',
    time: 'Hace 10 min',
  ),
  (
    type: NoticeType.report,
    title: 'Reporte comunitario',
    body: 'Llanta con agua registrada en el escenario de ejemplo.',
    time: 'Hace 1 h',
  ),
  (
    type: NoticeType.alert,
    title: 'Campaña de limpieza',
    body: 'Jornada comunitaria de ejemplo para retirar inservibles.',
    time: 'Ayer',
  ),
  (
    type: NoticeType.system,
    title: 'Datos de demostración',
    body: 'Los indicadores y pronósticos de la app se consultan sin conexión.',
    time: 'Ayer',
  ),
];

class NoticeCard extends StatelessWidget {
  const NoticeCard(this.notice, {super.key, this.go});
  final Notice notice;
  final VoidCallback? go;
  @override
  Widget build(BuildContext context) => MobileCard(
    padding: const EdgeInsets.all(11),
    child: InkWell(
      onTap: go,
      borderRadius: BorderRadius.circular(8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(
            notice.type.icon,
            color: notice.type.color,
            background: notice.type.tint,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(notice.title, style: mobileTitle(context, 15)),
                const SizedBox(height: 4),
                Text(notice.body, style: mobileBody(context, 12)),
                const SizedBox(height: 5),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(notice.time, style: mobileBody(context, 11)),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});
  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  NoticeType? filter;
  @override
  Widget build(BuildContext context) {
    final reports = ref.watch(reportsProvider).where((r) => !r.demo);
    final items = <Notice>[
      for (final report in reports.take(5))
        (
          type: NoticeType.report,
          title: 'Reporte guardado',
          body: report.title,
          time: reportDate(report.date),
        ),
      ...communityNotices,
    ];
    return CommunityPage(
      title: 'Notificaciones',
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('Todas'),
              selected: filter == null,
              onSelected: (_) => setState(() => filter = null),
            ),
            for (final type in NoticeType.values)
              ChoiceChip(
                label: Text(type.label),
                selected: filter == type,
                onSelected: (_) => setState(() => filter = type),
              ),
          ],
        ),
        const SizedBox(height: 12),
        for (final notice in items.where(
          (item) => filter == null || item.type == filter,
        )) ...[
          NoticeCard(
            notice,
            go: () {
              switch (notice.type) {
                case NoticeType.report:
                  context.go('/reportes');
                case NoticeType.alert:
                  context.push('/mapa');
                case NoticeType.system:
                  context.push('/sin-conexion');
              }
            },
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class PreventionTasks extends ConsumerWidget {
  const PreventionTasks({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = ref.watch(tasksProvider);
    return MobileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.checklist_rtl_rounded, color: Color(0xff098f79)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mis tareas preventivas',
                  style: mobileTitle(context, 17),
                ),
              ),
              Pill('${done.length}/${prevention.length}', icon: Icons.task_alt),
            ],
          ),
          const SizedBox(height: 7),
          for (final (i, item) in prevention.indexed) ...[
            if (i > 0) const Divider(height: 1),
            CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: done.contains(i),
              title: Text(item),
              onChanged: (_) => ref.read(tasksProvider.notifier).toggle(i),
            ),
          ],
        ],
      ),
    );
  }
}
