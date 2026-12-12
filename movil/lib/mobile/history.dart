import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'mobile.dart';
import 'mobile_home.dart';
import 'onboarding.dart';

final _supportDirectory = FutureProvider<Directory>(
  (ref) => getApplicationSupportDirectory(),
);

class MobileHistory extends ConsumerStatefulWidget {
  const MobileHistory({super.key});

  @override
  ConsumerState<MobileHistory> createState() => _MobileHistoryState();
}

class _MobileHistoryState extends ConsumerState<MobileHistory> {
  bool examples = false;

  @override
  Widget build(BuildContext context) {
    final reports = ref
        .watch(reportsProvider)
        .where((report) => report.id.startsWith('demo-') == examples)
        .toList();
    final pending = reports
        .where((item) => item.status == localStatuses.first)
        .length;
    final needsDirectory = reports.any((report) => report.file != null);
    final support = needsDirectory ? ref.watch(_supportDirectory) : null;
    final directory = support?.asData?.value;
    return MobilePage(
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Mis reportes', style: heading(27)),
                  const Text(
                    'Historial de registros en este teléfono',
                    style: secondary,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            InkWell(
              onTap: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Reportes guardados'),
                  content: Text(
                    '$pending reportes están pendientes. La versión de demostración conserva los registros en este teléfono.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Entendido'),
                    ),
                  ],
                ),
              ),
              child: Pill(
                '$pending por enviar',
                icon: Icons.sync,
                color: Colors.white,
                background: const Color(0xff985235),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Mis registros'),
              selected: !examples,
              onSelected: (_) => setState(() => examples = false),
            ),
            ChoiceChip(
              label: const Text('Ejemplos'),
              selected: examples,
              onSelected: (_) => setState(() => examples = true),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (reports.isEmpty)
          Panel(
            child: Column(
              children: [
                const OnboardingArt(
                  'empty-camera',
                  Icons.photo_camera_outlined,
                  height: 155,
                ),
                const SizedBox(height: 13),
                Text('Sin reportes', style: heading(23)),
                const SizedBox(height: 7),
                const Text(
                  'Revisa un lugar con la cámara y registra tu primer hallazgo.',
                  textAlign: TextAlign.center,
                  style: secondary,
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => context.go('/revisar'),
                  child: const Text('Revisar ahora'),
                ),
              ],
            ),
          )
        else if (support?.isLoading == true)
          const MobileSkeleton()
        else if (support?.hasError == true)
          MobileFailure(retry: () => ref.invalidate(_supportDirectory))
        else
          for (final report in reports) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                children: [
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: switch ((
                            report.file,
                            report.asset,
                            directory,
                          )) {
                            (String file, _, Directory folder) => Image.file(
                              File('${folder.path}/$file'),
                              height: 117,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const SizedBox(
                                height: 117,
                                child: Icon(Icons.broken_image_outlined),
                              ),
                            ),
                            (_, String asset, _) => Photo(asset, height: 117),
                            _ => const SizedBox(
                              height: 70,
                              child: Icon(Icons.image_outlined),
                            ),
                          },
                        ),
                        const SizedBox(height: 11),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 7,
                          runSpacing: 5,
                          children: [
                            report.risk.badge(prefix: true),
                            Pill(
                              report.status,
                              icon: report.status == localStatuses.first
                                  ? Icons.schedule
                                  : Icons.smartphone_outlined,
                              color: muted,
                              background: soft,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(report.title, style: heading(18)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            _tag(Icons.place_outlined, report.district),
                            _tag(
                              Icons.calendar_today_outlined,
                              reportDate(report.date),
                            ),
                            if (report.demo)
                              _tag(Icons.science_outlined, 'Ejemplo'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 1,
                    bottom: 1,
                    width: 5,
                    child: ColoredBox(color: report.risk.fill),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 13),
          ],
      ],
    );
  }

  Widget _tag(IconData icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: muted),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 11, color: muted)),
    ],
  );
}
