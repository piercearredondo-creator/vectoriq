import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'community.dart';

const welcomeSeen = 'welcomeSeen';

class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});
  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  int step = 0;
  bool finishing = false;

  Future<void> _finish({bool openPermissions = false}) async {
    if (finishing) return;
    setState(() => finishing = true);
    try {
      await ref
          .read(boxProvider)
          .put(welcomeSeen, true)
          .timeout(const Duration(milliseconds: 600));
    } catch (_) {
      // A failed preference write should not block access to the app.
    } finally {
      if (mounted) context.go(openPermissions ? '/permisos' : '/');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: step == 0
            ? null
            : IconButton(
                tooltip: 'Anterior',
                onPressed: () => setState(() => step--),
                icon: const Icon(Icons.arrow_back),
              ),
        title: const Brand(),
        actions: [
          TextButton(
            onPressed: finishing ? null : _finish,
            child: const Text('Omitir'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: switch (step) {
                          0 => _intro(context),
                          1 => _features(context),
                          _ => _ready(context),
                        },
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final i in [0, 1, 2])
                            Container(
                              width: 7,
                              height: 7,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i == step
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context)
                                          .colorScheme
                                          .outlineVariant,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: finishing
                            ? null
                            : step == 2
                            ? () => _finish(openPermissions: true)
                            : () => setState(() => step++),
                        child: Text(
                          [
                            'Comenzar',
                            'Siguiente',
                            'Configurar permisos',
                          ][step],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _intro(BuildContext context) => Column(
    key: const ValueKey(0),
    children: [
      const SizedBox(height: 14),
      const OnboardingArt('welcome-mosquito', Icons.pest_control_outlined),
      const SizedBox(height: 22),
      Text(
        'Bienvenido a VectorIQ',
        textAlign: TextAlign.center,
        style: mobileTitle(context, 30),
      ),
      const SizedBox(height: 10),
      Text(
        'Detecta posibles criaderos, registra hallazgos y previene el dengue en tu comunidad.',
        textAlign: TextAlign.center,
        style: mobileBody(context, 15),
      ),
    ],
  );

  Widget _features(BuildContext context) => Column(
    key: const ValueKey(1),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('¿Qué puedes hacer?', style: mobileTitle(context, 26)),
      const SizedBox(height: 16),
      for (final (icon, title, detail) in const [
        (
          Icons.photo_camera_outlined,
          'Revisar lugares',
          'Encuentra recipientes que podrían acumular agua.',
        ),
        (
          Icons.location_on_outlined,
          'Conocer el riesgo',
          'Consulta el pronóstico de demostración del distrito.',
        ),
        (
          Icons.groups_outlined,
          'Reportar hallazgos',
          'Guarda tus revisiones en el teléfono.',
        ),
        (
          Icons.health_and_safety_outlined,
          'Informarte y prevenir',
          'Consulta acciones y signos de alarma.',
        ),
      ]) ...[
        MobileCard(
          child: Row(
            children: [
              IconTile(icon),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: mobileTitle(context, 16)),
                    Text(detail, style: mobileBody(context, 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
      ],
    ],
  );

  Widget _ready(BuildContext context) => Column(
    key: const ValueKey(2),
    children: [
      const OnboardingArt('welcome-ready', Icons.assignment_turned_in_outlined),
      const SizedBox(height: 13),
      Text('¡Listo!', style: mobileTitle(context, 29)),
      const SizedBox(height: 8),
      Text(
        'Comencemos a prevenir el dengue juntos.',
        textAlign: TextAlign.center,
        style: mobileBody(context, 15),
      ),
      const SizedBox(height: 15),
      MobileCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            ListTile(
              leading: const IconTile(Icons.verified_user_outlined),
              title: const Text('Cámara y ubicación'),
              subtitle: const Text(
                'Configura los permisos cuando los necesites',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/permisos'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const IconTile(Icons.location_on_outlined),
              title: const Text('Distrito de ejemplo'),
              subtitle: const Text(sampleDistrict),
            ),
          ],
        ),
      ),
    ],
  );
}

class OnboardingArt extends StatelessWidget {
  const OnboardingArt(this.asset, this.icon, {super.key, this.height = 190});
  final String asset;
  final IconData icon;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: Image.asset(
        'assets/$asset.jpg',
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => ColoredBox(
          color: const Color(0xffe2f8f6),
          child: Icon(icon, color: teal, size: 84),
        ),
      ),
    ),
  );
}
