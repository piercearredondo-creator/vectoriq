import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce/hive.dart';
import 'package:latlong2/latlong.dart';

import 'design.dart';

enum Risk {
  low('Bajo', green, Color(0xffd1fae7), Color(0xff31cc97)),
  medium('Medio', amber, Color(0xfffff1c1), Color(0xfffbbd20)),
  high('Alto', red, Color(0xffffe0dd), Color(0xfff07866));

  const Risk(this.label, this.ink, this.tint, this.fill);
  final String label;
  final Color ink, tint, fill;
  Widget badge({bool prefix = false}) => Pill(
    prefix ? 'Riesgo ${label.toLowerCase()}' : label,
    color: ink,
    background: tint,
  );
}

const sampleDistrict = 'San Juan de Lurigancho';
const sampleDistrictId = '150132';
const prevention = [
  'Lava y cepilla bien los recipientes donde almacenas agua.',
  'Tapa herméticamente cualquier tanque o cilindro.',
  'Elimina objetos que puedan acumular agua de lluvia.',
];

class District {
  const District(this.id, this.name, this.polygons);
  final String id, name;
  String get ubigeo => id;
  final List<List<List<LatLng>>> polygons;
  int get code => int.parse(id.substring(4));
  int get score => switch (code) {
    32 => 89,
    5 => 93,
    6 => 86,
    10 => 81,
    35 => 78,
    22 => 75,
    _ => 13 + (code * 13) % 57,
  };
  Risk get risk => score >= 75
      ? Risk.high
      : score >= 44
      ? Risk.medium
      : Risk.low;
  int get cases => score + code % 7 * 2;
  int get reports => 2 + score ~/ 5;
  List<double> series(int week) => List.generate(
    8,
    (i) => (cases * (.51 + i * .055) + (code * (i + 2) % 17) - (50 - week) * 2)
        .clamp(2, 120)
        .toDouble(),
  );
  List<double> forecast(int week) => List.generate(
    5,
    (i) =>
        (series(week).last +
                i * (risk == Risk.high ? 4 : 2) -
                (i.isOdd ? 2 : 0))
            .toDouble(),
  );
  bool contains(LatLng point) => polygons.any(
    (rings) =>
        _inside(point, rings.first) &&
        !rings.skip(1).any((ring) => _inside(point, ring)),
  );
}

bool _inside(LatLng point, List<LatLng> ring) {
  var inside = false;
  for (int i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i], b = ring[j];
    if ((a.latitude > point.latitude) != (b.latitude > point.latitude) &&
        point.longitude <
            (b.longitude - a.longitude) *
                    (point.latitude - a.latitude) /
                    (b.latitude - a.latitude) +
                a.longitude) {
      inside = !inside;
    }
  }
  return inside;
}

Future<List<District>> loadDistricts(String asset) async {
  final data =
      jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>;
  return (data['features'] as List).map((entry) {
    final props = entry['properties'];
    final geometry = entry['geometry'];
    final coordinates = geometry['coordinates'] as List;
    final polygons = geometry['type'] == 'Polygon'
        ? [coordinates]
        : coordinates;
    return District(
      (props['ubigeo'] ?? props['id']).toString(),
      (props['nombre'] ?? props['name']) as String,
      polygons
          .map(
            (polygon) => (polygon as List)
                .map(
                  (ring) => (ring as List)
                      .map(
                        (point) => LatLng(
                          (point[1] as num).toDouble(),
                          (point[0] as num).toDouble(),
                        ),
                      )
                      .toList(),
                )
                .toList(),
          )
          .toList(),
    );
  }).toList()..sort((a, b) => a.name.compareTo(b.name));
}

final districtsProvider = FutureProvider<List<District>>(
  (ref) => loadDistricts('assets/lima.geojson'),
);

const types = [
  'Tanque',
  'Cilindro',
  'Balde',
  'Llanta',
  'Florero',
  'Botella',
  'Canaleta',
  'Otro',
  'No hay recipiente',
];
const localStatuses = ['Pendiente de envío', 'Solo en tu teléfono'];
const webStatuses = ['Pendiente', 'En revisión', 'Validado', 'Descartado'];

class VectorReport {
  const VectorReport({
    required this.id,
    required this.type,
    required this.water,
    required this.district,
    required this.status,
    required this.date,
    this.asset,
    this.file,
    this.demo = false,
  });
  final String id, type, district, status;
  final bool water, demo;
  final DateTime date;
  final String? asset, file;
  Risk get risk => type == types.last || !water
      ? Risk.low
      : (type == 'Llanta' || type == 'Tanque' ? Risk.high : Risk.medium);
  String get title =>
      type == types.last ? type : '$type ${water ? 'con agua' : 'sin agua'}';
  Map<String, dynamic> toMap() => {
    'id': id,
    'type': type,
    'water': water,
    'district': district,
    'status': status,
    'date': date.toIso8601String(),
    'asset': asset,
    'file': file,
    'demo': demo,
  };
  factory VectorReport.fromMap(Map data) => VectorReport(
    id: data['id'],
    type: data['type'],
    water: data['water'],
    district: data['district'],
    status: data['status'],
    date: DateTime.parse(data['date']),
    asset: data['asset'],
    file: data['file'],
    demo: data['demo'] == true,
  );
  VectorReport withStatus(String value) => VectorReport(
    id: id,
    type: type,
    water: water,
    district: district,
    status: value,
    date: date,
    asset: asset,
    file: file,
    demo: demo,
  );
}

String reportDate(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}';
}

final boxProvider = Provider<Box<dynamic>>((ref) => throw UnimplementedError());
final reportsProvider = NotifierProvider<Reports, List<VectorReport>>(
  Reports.new,
);

class Reports extends Notifier<List<VectorReport>> {
  Box<dynamic> get box => ref.read(boxProvider);
  @override
  List<VectorReport> build() {
    final data = box.values.whereType<Map>().map(VectorReport.fromMap).toList();
    return data..sort((a, b) => b.date.compareTo(a.date));
  }

  Future<void> save(VectorReport report) async {
    await box.put(report.id, report.toMap());
    state = build();
  }
}

Future<Box<dynamic>> openReports(
  String name, {
  String? directory,
  required bool web,
}) async {
  if (directory != null) Hive.init(directory);
  final box = await Hive.openBox<dynamic>(name);
  if (!box.containsKey('seeded')) {
    const districts = [
      sampleDistrict,
      'Comas',
      'Ate',
      'Puente Piedra',
      'Carabayllo',
      'Villa María del Triunfo',
    ];
    const assets = ['tire', 'bucket', 'tank'];
    const containers = ['Llanta', 'Balde', 'Tanque'];
    await box.putAll({
      for (int i = 0; i < (web ? 18 : 3); i++)
        'demo-$i': VectorReport(
          id: 'demo-$i',
          type: containers[i % 3],
          water: i % 3 == 0,
          district: districts[i % districts.length],
          status: web
              ? webStatuses[i % webStatuses.length]
              : localStatuses[i == 0 ? 0 : 1],
          date: DateTime(2026, 12, 11 - i ~/ 2, 10 + i % 6, 45),
          asset: assets[i % 3],
          demo: true,
        ).toMap(),
      'seeded': true,
    });
  }
  return box;
}
