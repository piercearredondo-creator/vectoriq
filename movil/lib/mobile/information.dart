import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'community.dart';
import 'mobile.dart';

class ActionList extends StatelessWidget {
  const ActionList(this.actions, {super.key});
  final List<String> actions;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (index, action) in actions.indexed)
        Container(
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: soft,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: teal,
                foregroundColor: Colors.white,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(child: Text(action)),
            ],
          ),
        ),
    ],
  );
}

class Symptoms extends StatelessWidget {
  const Symptoms({super.key});
  static const signs = [
    (
      Icons.sick_outlined,
      'Dolor abdominal intenso',
      'Dolor continuo o sensibilidad al presionar el abdomen.',
    ),
    (
      Icons.cloud_upload_outlined,
      'Vómitos persistentes',
      'Vómitos repetidos o dificultad para retener líquidos.',
    ),
    (
      Icons.water_drop_outlined,
      'Sangrado de encías',
      'También vigila el sangrado nasal o la presencia de sangre en vómitos o heces.',
    ),
    (
      Icons.psychology_outlined,
      'Somnolencia o irritabilidad',
      'Cambios inusuales en el estado de conciencia o la conducta.',
    ),
    (
      Icons.air,
      'Dificultad para respirar',
      'Respiración rápida o sensación de falta de aire.',
    ),
  ];
  @override
  Widget build(BuildContext context) => MobilePage(
    children: [
      Text('Signos de alarma', style: heading(30)),
      const SizedBox(height: 9),
      const Text(
        'Si tienes alguno de estos signos, acude de inmediato al establecimiento de salud más cercano, aunque la fiebre haya bajado.',
        style: secondary,
      ),
      const SizedBox(height: 20),
      Panel(
        color: const Color(0xffffdcd8),
        stroke: const Color(0xffffaaa1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.warning_rounded, color: red),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Aviso importante',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: red,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Si sospechas dengue, evita la aspirina, el ibuprofeno y otros antiinflamatorios. Pueden aumentar el riesgo de sangrado.',
                    style: TextStyle(color: Color(0xff8f211c), height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 23),
      Text('Signos que requieren atención urgente', style: heading(18)),
      for (final (icon, name, detail) in signs) ...[
        const SizedBox(height: 10),
        Panel(
          child: Row(
            children: [
              IconTile(icon, color: red, background: const Color(0xffffdad5)),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: heading(15)),
                    const SizedBox(height: 3),
                    Text(detail, style: secondary.copyWith(fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 20),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Síntomas frecuentes', style: heading(18)),
            const SizedBox(height: 8),
            const Text(
              'Fiebre, dolor de cabeza o detrás de los ojos, dolor muscular o articular, náuseas y sarpullido.',
              style: secondary,
            ),
            const SizedBox(height: 12),
            Text('Fuente: OPS / OMS', style: secondary.copyWith(fontSize: 12)),
          ],
        ),
      ),
    ],
  );
}

class PreventionGuide extends StatelessWidget {
  const PreventionGuide({super.key});
  @override
  Widget build(BuildContext context) => MobilePage(
    children: [
      Text('Lavado de depósitos', style: heading(29)),
      const SizedBox(height: 7),
      const Text('Guía rápida disponible sin conexión.', style: secondary),
      const SizedBox(height: 18),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconTile(Icons.water_drop_outlined),
            const SizedBox(height: 10),
            Text('Cómo limpiar tus recipientes', style: heading(19)),
            const ActionList([
              'Vacía el recipiente.',
              'Cepilla las paredes interiores, incluso por encima del nivel del agua.',
              'Enjuaga y mantén el recipiente tapado después de llenarlo.',
            ]),
          ],
        ),
      ),
      const SizedBox(height: 15),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Evita el agua estancada', style: heading(19)),
            const ActionList(prevention),
          ],
        ),
      ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        onPressed: () => context.go('/sintomas'),
        icon: const Icon(Icons.medical_services_outlined),
        label: const Text('Conocer los signos de alarma'),
      ),
    ],
  );
}

class OfflineGuide extends ConsumerWidget {
  const OfflineGuide({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(placeProvider);
    final online = ref.watch(connection).asData?.value ?? false;
    final reports = ref
        .watch(reportsProvider)
        .where((r) => !r.id.startsWith('demo-'));
    final photos = reports.where((r) => r.file != null).length;
    final saved = place.saved;
    final days = saved == null
        ? null
        : DateTime.now().difference(saved).inDays.clamp(0, 999);
    return MobilePage(
      children: [
        MobileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: IconTile(Icons.cloud_sync_outlined)),
              const SizedBox(height: 12),
              Text(
                online ? 'Modo local' : 'Sin conexión',
                textAlign: TextAlign.center,
                style: mobileTitle(context, 25),
              ),
              const SizedBox(height: 8),
              Text(
                'Tus revisiones y fotos se conservan en este dispositivo.',
                textAlign: TextAlign.center,
                style: mobileBody(context),
              ),
              const SizedBox(height: 15),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.assignment_outlined),
                title: Text('Reportes en el teléfono · ${reports.length}'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.photo_outlined),
                title: Text('Fotos guardadas · $photos'),
              ),
              FilledButton.icon(
                onPressed: () {
                  ref.invalidate(connection);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Comprobando la conexión. Tus registros siguen guardados.',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Comprobar conexión'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        MobileCard(
          child: Row(
            children: [
              const Icon(Icons.history, color: teal),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  days == null
                      ? 'Datos de demostración incluidos en el teléfono'
                      : days == 0
                      ? 'Distrito guardado hoy en el teléfono'
                      : 'Distrito guardado hace $days días',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        MobileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Ubicación actual', style: mobileBody(context, 12)),
              Text(
                place.name ?? 'Ubicación no disponible',
                style: mobileTitle(context, 23),
              ),
              const SizedBox(height: 10),
              Text(
                'Puedes usar la cámara, revisar reportes y consultar la guía de prevención sin conexión. El pronóstico es de demostración.',
                style: mobileBody(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        Row(
          children: [
            Expanded(
              child: _guide(
                context,
                '/guia',
                Icons.water_drop_outlined,
                'Lavado de depósitos',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _guide(
                context,
                '/sintomas',
                Icons.medical_services_outlined,
                'Síntomas',
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        MobileCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Acciones recomendadas', style: mobileTitle(context, 19)),
              const SizedBox(height: 7),
              for (final item in prevention)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(item),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _guide(
    BuildContext context,
    String route,
    IconData icon,
    String label,
  ) => MobileCard(
    padding: EdgeInsets.zero,
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => context.go(route),
      child: SizedBox(
        height: 112,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: teal),
              Text(label, style: mobileTitle(context, 16)),
            ],
          ),
        ),
      ),
    ),
  );
}
