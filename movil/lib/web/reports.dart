import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'dashboard.dart';
import 'epidemiology.dart';

class WebReports extends ConsumerStatefulWidget {
  const WebReports({super.key});
  @override
  ConsumerState<WebReports> createState() => _WebReportsState();
}

class _WebReportsState extends ConsumerState<WebReports> {
  String search = '';
  String? status;
  Risk? risk;

  @override
  Widget build(BuildContext context) {
    final reports = ref
        .watch(reportsProvider)
        .where(
          (item) =>
              (status == null || item.status == status) &&
              (risk == null || item.risk == risk) &&
              searchKey('${item.title} ${item.district} ${item.id}')
                  .contains(searchKey(search)),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageTitle(
          'Reportes comunitarios',
          'Consulta y gestiona los reportes de demostración almacenados en este navegador.',
        ),
        const SizedBox(height: 20),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 270,
                    child: TextField(
                      onChanged: (value) => setState(() => search = value),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Buscar recipiente o distrito',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: status ?? '',
                      decoration: const InputDecoration(
                        labelText: 'Estado',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('Todos')),
                        for (final s in webStatuses)
                          DropdownMenuItem(value: s, child: Text(s)),
                      ],
                      onChanged: (value) =>
                          setState(() => status = value == '' ? null : value),
                    ),
                  ),
                  SizedBox(
                    width: 144,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: risk?.name ?? '',
                      decoration: const InputDecoration(
                        labelText: 'Riesgo',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('Todos')),
                        for (final r in Risk.values)
                          DropdownMenuItem(value: r.name, child: Text(r.label)),
                      ],
                      onChanged: (value) => setState(
                        () => risk = Risk.values
                            .where((item) => item.name == value)
                            .firstOrNull,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              Text('${reports.length} reportes', style: secondary),
              const SizedBox(height: 7),
              if (reports.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: Text('No hay reportes con esos filtros.'),
                ),
              for (final report in reports) ...[
                const Divider(height: 13),
                InkWell(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => _ReportDetail(report),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: LayoutBuilder(
                      builder: (_, box) {
                        final metadata = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(report.title, style: heading(15)),
                            const SizedBox(height: 3),
                            Text(
                              report.district,
                              style: secondary.copyWith(fontSize: 12),
                            ),
                            if (box.maxWidth < 650) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 5,
                                runSpacing: 4,
                                children: [
                                  report.risk.badge(),
                                  _state(report.status),
                                ],
                              ),
                            ],
                          ],
                        );
                        return Row(
                          children: [
                            if (report.asset != null) ...[
                              SizedBox(
                                width: 63,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(7),
                                  child: Photo(report.asset!, height: 48),
                                ),
                              ),
                              const SizedBox(width: 11),
                            ],
                            Expanded(child: metadata),
                            if (box.maxWidth >= 650) ...[
                              Expanded(
                                child: Text(
                                  reportDate(report.date),
                                  style: secondary.copyWith(fontSize: 12),
                                ),
                              ),
                              SizedBox(
                                width: 95,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: report.risk.badge(),
                                ),
                              ),
                              SizedBox(
                                width: 110,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _state(report.status),
                                ),
                              ),
                            ],
                            const Icon(
                              Icons.chevron_right,
                              color: teal,
                              size: 20,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

Widget _state(String value) => switch (value) {
  'Validado' => Pill(value, color: green, background: const Color(0xffd1fae7)),
  'Pendiente' => Pill(value, color: amber, background: const Color(0xfffff1c1)),
  'Descartado' => Pill(value, color: muted, background: soft),
  _ => Pill(value),
};

class _ReportDetail extends ConsumerStatefulWidget {
  const _ReportDetail(this.report);
  final VectorReport report;
  @override
  ConsumerState<_ReportDetail> createState() => _ReportDetailState();
}

class _ReportDetailState extends ConsumerState<_ReportDetail> {
  late String status = widget.report.status;
  bool saving = false;
  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    return AlertDialog(
      title: Text(report.title),
      content: SizedBox(
        width: 470,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (report.asset != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Photo(report.asset!, height: 168),
                ),
                const SizedBox(height: 14),
              ],
              Text(report.district, style: heading(16)),
              const SizedBox(height: 4),
              Text(reportDate(report.date), style: secondary),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: report.risk.badge(prefix: true),
              ),
              const SizedBox(height: 15),
              DropdownButtonFormField<String>(
                initialValue: status,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Estado del reporte',
                ),
                onChanged: saving
                    ? null
                    : (value) {
                        if (value != null) setState(() => status = value);
                      },
                items: [
                  for (final s in webStatuses)
                    DropdownMenuItem(value: s, child: Text(s)),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
        FilledButton(
          onPressed: saving || status == report.status
              ? null
              : () async {
                  setState(() => saving = true);
                  try {
                    await ref
                        .read(reportsProvider.notifier)
                        .save(report.withStatus(status));
                    if (context.mounted) Navigator.pop(context);
                  } catch (_) {
                    if (!context.mounted) return;
                    setState(() => saving = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('No se pudo guardar el cambio.'),
                      ),
                    );
                  }
                },
          child: Text(saving ? 'Guardando…' : 'Guardar estado'),
        ),
      ],
    );
  }
}
