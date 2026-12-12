import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../shared/data.dart';
import '../shared/design.dart';
import 'information.dart';
import 'mobile.dart';
import 'permissions.dart';

class Inspection {
  const Inspection({
    this.type,
    this.water,
    this.confidence,
    this.bytes,
    this.asset,
    this.reviewed = false,
  });
  final String? type;
  final bool? water;
  final double? confidence;
  final Uint8List? bytes;
  final String? asset;
  final bool reviewed;
  bool get isExample => asset != null;
}

Inspection _analyze(Uint8List bytes) {
  final decoded = image.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Formato de imagen no compatible.');
  }
  final oriented = image.bakeOrientation(decoded);
  final photo = math.max(oriented.width, oriented.height) > 1200
      ? image.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 1200 : null,
          height: oriented.height > oriented.width ? 1200 : null,
        )
      : oriented;
  final sample = image.copyResize(photo, width: 48);
  var blue = 0, total = 0;
  for (final pixel in sample) {
    if (pixel.b > 80 && pixel.b > pixel.r * 1.4 && pixel.b > pixel.g * 1.12) {
      blue++;
    }
    total++;
  }
  return Inspection(
    bytes: image.encodeJpg(photo, quality: 83),
    type: blue / total > .15 ? 'Tanque' : null,
  );
}

class InspectionCamera extends StatefulWidget {
  const InspectionCamera({super.key});
  @override
  State<InspectionCamera> createState() => _InspectionCameraState();
}

class _InspectionCameraState extends State<InspectionCamera>
    with WidgetsBindingObserver {
  CameraController? camera;
  bool waiting = false, processing = false, flash = false, wantsCamera = false;
  bool showPermissionLink = false;
  int generation = 0;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recoverPhoto();
  }

  Future<void> _recoverPhoto() async {
    try {
      final lost = await ImagePicker().retrieveLostData();
      if (mounted && lost.files?.isNotEmpty == true) {
        await _process(lost.files!.first);
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'No se pudo recuperar la foto de la galería.');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (camera == null) return;
      generation++;
      camera?.dispose();
      setState(() {
        camera = null;
        flash = false;
      });
    } else if (state == AppLifecycleState.resumed &&
        wantsCamera &&
        camera == null &&
        !waiting &&
        !processing) {
      _start(askPermission: false);
    }
  }

  Future<void> _start({bool askPermission = true}) async {
    if (waiting) return;
    final token = ++generation;
    setState(() {
      waiting = true;
      wantsCamera = true;
      error = null;
      showPermissionLink = false;
    });
    CameraController? next;
    try {
      final permission = askPermission
          ? await MobilePermissions.request(MobilePermission.camera)
          : await MobilePermissions.status(MobilePermission.camera);
      if (!mounted || generation != token) return;
      if (!permission.allowed) {
        setState(() {
          wantsCamera = false;
          showPermissionLink = true;
          error = 'Cámara sin acceso. Puedes abrir la galería.';
        });
        return;
      }
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('NoCamera', 'No se encontró una cámara.');
      }
      next = CameraController(
        cameras
                .where((c) => c.lensDirection == CameraLensDirection.back)
                .firstOrNull ??
            cameras.first,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await next.initialize();
      if (!mounted || generation != token) {
        await next.dispose();
        return;
      }
      setState(() => camera = next);
    } catch (_) {
      await next?.dispose();
      if (mounted && generation == token) {
        setState(() {
          wantsCamera = false;
          error = 'Cámara no disponible. Revisa el permiso o elige una foto.';
        });
      }
    } finally {
      if (mounted && generation == token) setState(() => waiting = false);
    }
  }

  Future<void> _process(XFile file) async {
    try {
      final result = await compute(_analyze, await file.readAsBytes());
      if (mounted) context.push('/revisar/corregir', extra: result);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'No se pudo leer la imagen. Prueba otra foto.');
      }
    }
  }

  Future<void> _select({required bool gallery}) async {
    if (processing) return;
    setState(() {
      processing = true;
      error = null;
    });
    try {
      final file = gallery
          ? await ImagePicker().pickImage(
              source: ImageSource.gallery,
              maxWidth: 1600,
              maxHeight: 1600,
            )
          : await camera!.takePicture();
      if (file != null && mounted) {
        final activeCamera = camera;
        setState(() {
          wantsCamera = false;
          camera = null;
          flash = false;
        });
        await activeCamera?.dispose();
        if (mounted) await _process(file);
      } else if (mounted && wantsCamera && camera == null) {
        await _start(askPermission: false);
      }
    } catch (_) {
      if (mounted) setState(() => error = 'No se pudo obtener la foto.');
    } finally {
      if (mounted) setState(() => processing = false);
    }
  }

  Future<void> _toggleFlash() async {
    try {
      await camera!.setFlashMode(flash ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => flash = !flash);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'El flash no está disponible en esta cámara.');
      }
    }
  }

  Future<void> _listen() async {
    final activeCamera = camera;
    if (activeCamera != null) {
      setState(() {
        wantsCamera = false;
        waiting = true;
        camera = null;
        flash = false;
      });
      try {
        await activeCamera.dispose();
      } finally {
        if (mounted) setState(() => waiting = false);
      }
    }
    if (mounted) await context.push('/revisar/zumbido');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    generation++;
    camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = camera;
    return LayoutBuilder(
      builder: (context, size) {
        final frame = math.min(size.maxWidth * .73, size.maxHeight * .40);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (controller != null && controller.value.isInitialized)
              ClipRect(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: controller.value.previewSize!.height,
                    height: controller.value.previewSize!.width,
                    child: CameraPreview(controller),
                  ),
                ),
              )
            else
              const Photo('courtyard'),
            const ColoredBox(color: Color(0x460a1717)),
            Align(
              alignment: const Alignment(0, -.92),
              child: Pill(
                processing
                    ? 'Preparando imagen…'
                    : 'Análisis de demostración · sin internet',
                icon: Icons.smart_toy_outlined,
                background: canvas,
              ),
            ),
            Align(
              alignment: const Alignment(0, -.10),
              child: SizedBox.square(
                dimension: frame,
                child: CustomPaint(
                  painter: _FramePainter(),
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.all(17),
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xc7202c2c),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        controller == null
                            ? 'Encuadra el recipiente que acumula agua'
                            : 'Mantén el recipiente dentro del marco',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 13,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Pill(
                        error!,
                        color: red,
                        background: const Color(0xffffe2de),
                      ),
                    ),
                  if (showPermissionLink)
                    TextButton(
                      onPressed: () => context.push('/permisos'),
                      style: TextButton.styleFrom(
                        backgroundColor: const Color(0xc7202c2c),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Administrar permisos'),
                    ),
                  FilledButton.tonalIcon(
                    onPressed: processing || waiting ? null : _listen,
                    icon: const Icon(Icons.mic_none),
                    label: const Text('Escuchar zumbido'),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Abrir galería',
                        onPressed: processing
                            ? null
                            : () => _select(gallery: true),
                        icon: const Icon(Icons.photo_library_outlined),
                      ),
                      Semantics(
                        button: true,
                        label: controller == null
                            ? 'Activar cámara'
                            : 'Tomar foto',
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: processing || waiting
                              ? null
                              : controller == null
                              ? _start
                              : () => _select(gallery: false),
                          child: Container(
                            width: 74,
                            height: 74,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 4),
                              color: teal,
                            ),
                            child: Center(
                              child: processing || waiting
                                  ? const SizedBox.square(
                                      dimension: 25,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.camera,
                                      size: 29,
                                      color: Colors.white,
                                    ),
                            ),
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: flash ? 'Apagar flash' : 'Encender flash',
                        onPressed: controller == null || processing
                            ? null
                            : _toggleFlash,
                        icon: Icon(flash ? Icons.flash_on : Icons.flash_off),
                      ),
                    ],
                  ),
                  if (controller == null)
                    TextButton(
                      onPressed: processing
                          ? null
                          : () => context.push(
                              '/revisar/resultado',
                              extra: const Inspection(
                                type: 'Llanta',
                                water: true,
                                confidence: .94,
                                asset: 'tire',
                              ),
                            ),
                      style: TextButton.styleFrom(
                        backgroundColor: const Color(0xc7202c2c),
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Probar con una imagen de ejemplo'),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = tealSoft
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final rect = (Offset.zero & size).deflate(2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(9)),
      line,
    );
    line.strokeWidth = 4;
    line.strokeCap = StrokeCap.round;
    for (final (x, y, dx, dy) in [
      (rect.left, rect.top, 1, 1),
      (rect.right, rect.top, -1, 1),
      (rect.left, rect.bottom, 1, -1),
      (rect.right, rect.bottom, -1, -1),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x + 17 * dx, y)
          ..lineTo(x + 7 * dx, y)
          ..quadraticBezierTo(x, y, x, y + 7 * dy)
          ..lineTo(x, y + 17 * dy),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class InspectionPhoto extends StatelessWidget {
  const InspectionPhoto(this.inspection, {super.key, required this.height});
  final Inspection inspection;
  final double height;
  @override
  Widget build(BuildContext context) => inspection.bytes == null
      ? Photo(inspection.asset ?? 'tank', height: height)
      : Image.memory(
          inspection.bytes!,
          height: height,
          width: double.infinity,
          fit: BoxFit.cover,
        );
}

class InspectionResult extends ConsumerStatefulWidget {
  const InspectionResult(this.inspection, {super.key});
  final Inspection inspection;
  @override
  ConsumerState<InspectionResult> createState() => _InspectionResultState();
}

class _InspectionResultState extends ConsumerState<InspectionResult> {
  bool saving = false;
  late final String id = DateTime.now().microsecondsSinceEpoch.toString();
  late Inspection inspection = widget.inspection;

  Future<void> _correct() async {
    final corrected = await context.push<Inspection>(
      '/revisar/corregir',
      extra: (inspection, true),
    );
    if (mounted && corrected != null) {
      setState(() => inspection = corrected);
    }
  }

  Future<void> _save() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Registrar este reporte?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('La foto y los datos se guardarán en este dispositivo.'),
            const SizedBox(height: 13),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: InspectionPhoto(inspection, height: 110),
            ),
            const SizedBox(height: 8),
            Text(inspection.type!, style: heading(17)),
            Text(inspection.water == true ? 'Con agua' : 'Sin agua'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true) return;
    setState(() => saving = true);
    try {
      String? filename;
      final district =
          ref.read(placeProvider).name ?? 'Ubicación sin registrar';
      final reports = ref.read(reportsProvider.notifier);
      if (inspection.bytes != null) {
        final base = await getApplicationSupportDirectory();
        filename = 'report-$id.jpg';
        await File('${base.path}/$filename')
            .writeAsBytes(inspection.bytes!, flush: true);
      }
      await reports.save(
        VectorReport(
          id: id,
          type: inspection.type!,
          water: inspection.water ?? false,
          district: district,
          status: localStatuses.first,
          date: DateTime.now(),
          asset: inspection.asset,
          file: filename,
          demo: inspection.isExample,
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Reporte guardado en tu teléfono.')),
      );
      context.go('/reportes');
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo guardar el reporte. Inténtalo nuevamente.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (inspection.type == null || inspection.water == null) {
      return CorrectionForm(inspection);
    }
    final report = VectorReport(
      id: id,
      type: inspection.type!,
      water: inspection.water!,
      district: '',
      status: '',
      date: DateTime.now(),
    );
    final hasConfidence = inspection.confidence != null && !inspection.reviewed;
    final actions = report.type == 'Llanta'
        ? const [
            'Guárdala bajo techo o cúbrela.',
            'Vacía el agua y no la dejes a la intemperie.',
            'Si ya no la usas, consulta el recojo de inservibles de tu municipio.',
          ]
        : report.type == types.last
        ? const [
            'Revisa patios y techos en busca de otros puntos donde se acumule agua.',
          ]
        : prevention;
    return MobilePage(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(13),
                ),
                child: Stack(
                  children: [
                    InspectionPhoto(inspection, height: 230),
                    if (hasConfidence)
                      const Positioned(
                        left: 22,
                        top: 26,
                        right: 22,
                        bottom: 19,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.fromBorderSide(
                              BorderSide(color: Color(0xffda996f), width: 2),
                            ),
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Pill(
                        inspection.isExample
                            ? 'Imagen de demostración'
                            : 'Foto del reporte',
                        background: canvas,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      report.type == types.last
                          ? 'No hay recipiente'
                          : report.water
                          ? 'Posible criadero: ${report.title.toLowerCase()}'
                          : report.title,
                      style: heading(22),
                    ),
                    const SizedBox(height: 6),
                    if (hasConfidence) ...[
                      const Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Confianza simulada',
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ),
                          Text(
                            '94% Alta',
                            style: TextStyle(
                              fontSize: 11,
                              color: teal,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      LinearProgressIndicator(
                        value: inspection.confidence,
                        borderRadius: BorderRadius.circular(5),
                        minHeight: 7,
                      ),
                      const SizedBox(height: 7),
                    ] else
                      const Text(
                        'Clasificación confirmada manualmente',
                        style: secondary,
                      ),
                    Panel(
                      color: soft,
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            report.risk == Risk.low
                                ? Icons.info_outline
                                : Icons.warning_rounded,
                            color: report.risk.ink,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Nivel de riesgo: ${report.risk.label}',
                                  style: heading(14),
                                ),
                                const Text(
                                  'Valor orientativo de demostración',
                                  style: TextStyle(fontSize: 11, color: muted),
                                ),
                              ],
                            ),
                          ),
                          report.risk.badge(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: saving ? null : _save,
                            icon: const Icon(
                              Icons.check_circle_outline,
                              size: 16,
                            ),
                            label: Text(saving ? 'Guardando…' : 'Es correcto'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: saving ? null : _correct,
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: const Text('Corregir'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.task_alt, color: teal),
                  const SizedBox(width: 8),
                  Text('Qué hacer', style: heading(19)),
                ],
              ),
              ActionList(actions),
            ],
          ),
        ),
      ],
    );
  }
}

class CorrectionForm extends StatefulWidget {
  const CorrectionForm(
    this.inspection, {
    super.key,
    this.returnToResult = false,
  });
  final Inspection inspection;
  final bool returnToResult;
  @override
  State<CorrectionForm> createState() => _CorrectionFormState();
}

class _CorrectionFormState extends State<CorrectionForm> {
  late String? selected = widget.inspection.type;
  late bool? water = widget.inspection.water;
  static const icons = [
    Icons.water_outlined,
    Icons.propane_tank_outlined,
    Icons.inbox_outlined,
    Icons.tire_repair,
    Icons.local_florist_outlined,
    Icons.local_drink_outlined,
    Icons.roofing_outlined,
    Icons.category_outlined,
    Icons.block,
  ];

  @override
  Widget build(BuildContext context) {
    final noContainer = selected == types.last;
    return MobilePage(
      children: [
        Panel(
          child: Row(
            children: [
              SizedBox(
                width: 74,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: InspectionPhoto(widget.inspection, height: 74),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Análisis de imagen · demostración',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      selected == null
                          ? 'No estamos seguros de lo que vemos. ¿Qué es?'
                          : 'Confirma el recipiente y si tiene agua',
                      style: heading(17),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Text('Selecciona el tipo de recipiente'),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: types.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisExtent: 87,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemBuilder: (context, i) => _Choice(
            types[i],
            selected == types[i],
            icon: icons[i],
            onTap: () => setState(() {
              selected = types[i];
              if (selected == types.last) water = null;
            }),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          noContainer ? 'Sin recipiente, no se registra agua.' : '¿Tiene agua?',
        ),
        if (!noContainer) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: _Choice(
                    'Sí',
                    water == true,
                    onTap: () => setState(() => water = true),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: _Choice(
                    'No',
                    water == false,
                    onTap: () => setState(() => water = false),
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 26),
        FilledButton.icon(
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_forward, size: 17),
          onPressed: selected == null || (!noContainer && water == null)
              ? null
              : () {
                  final result = Inspection(
                    type: selected,
                    water: noContainer ? false : water,
                    bytes: widget.inspection.bytes,
                    asset: widget.inspection.asset,
                    reviewed: true,
                  );
                  if (widget.returnToResult) {
                    context.pop(result);
                  } else {
                    context.pushReplacement(
                      '/revisar/resultado',
                      extra: result,
                    );
                  }
                },
          label: const Text('Continuar'),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(this.label, this.selected, {this.icon, required this.onTap});
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? const Color(0xffd8faf4) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? teal : border,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, color: teal, size: 23),
                const SizedBox(height: 5),
              ],
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
