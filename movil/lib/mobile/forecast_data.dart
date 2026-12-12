import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/design.dart';

enum ForecastLevel {
  green('verde', 'Verde', Color(0xff08775c), Color(0xffd1fae7)),
  yellow('amarillo', 'Amarillo', Color(0xff855000), Color(0xfffff1c1)),
  orange('naranja', 'Naranja', Color(0xffa43d14), Color(0xffffe4ce)),
  red('rojo', 'Rojo', Color(0xffb91c1c), Color(0xffffe0dd));

  const ForecastLevel(this.code, this.label, this.color, this.tint);
  final String code, label;
  final Color color, tint;

  static ForecastLevel? fromCode(Object? value) =>
      values.where((level) => level.code == value).firstOrNull;

  Widget badge() => Pill(label, color: color, background: tint);
}

class DistrictForecast {
  const DistrictForecast({
    required this.ubigeo,
    required this.level,
    required this.cases,
    required this.rate,
    required this.year,
    required this.week,
    required this.updated,
    required this.floodAlert,
  });

  final String ubigeo;
  final ForecastLevel level;
  final int cases, year, week;
  final double rate;
  final DateTime updated;
  final bool floodAlert;

  static DistrictForecast? parse(String id, Map<String, dynamic> data) {
    final level = ForecastLevel.fromCode(data['nivel']);
    final time = data['actualizado'];
    final updated = switch (time) {
      Timestamp value => value.toDate(),
      String value => DateTime.tryParse(value),
      _ => null,
    };
    final cases = data['casos'], rate = data['tasa_100k'];
    final year = data['anio'], week = data['semana'];
    if (!RegExp(r'^\d{6}$').hasMatch(id) ||
        (data['ubigeo'] != null && data['ubigeo'].toString() != id) ||
        level == null ||
        updated == null ||
        cases is! int ||
        cases < 0 ||
        rate is! num ||
        !rate.isFinite ||
        rate < 0 ||
        year is! int ||
        week is! int ||
        week < 1 ||
        week > 53) {
      return null;
    }
    return DistrictForecast(
      ubigeo: id,
      level: level,
      cases: cases,
      rate: rate.toDouble(),
      year: year,
      week: week,
      updated: updated,
      floodAlert: data['alerta_inundacion'] == true,
    );
  }
}

typedef Forecasts = ({
  Map<String, DistrictForecast> districts,
  bool demo,
  bool cached,
});

final mobileFirebaseProvider = FutureProvider<FirebaseApp?>(
  (_) async => null,
  retry: (_, _) => null,
);

Future<FirebaseApp?> initializeMobileFirebase() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  const config = MethodChannel('vectoriq/config');
  if (await config.invokeMethod<bool>('firebaseConfigured') != true) {
    return null;
  }
  return Firebase.initializeApp();
}

final firebaseUserProvider = FutureProvider<User?>((ref) async {
  final app = await ref.watch(mobileFirebaseProvider.future);
  if (app == null) return null;
  final auth = FirebaseAuth.instanceFor(app: app);
  return auth.currentUser ??
      (await auth.signInAnonymously().timeout(const Duration(seconds: 20)))
          .user;
}, retry: (_, _) => null);

final mobileForecastsProvider = FutureProvider<Forecasts>((ref) async {
  final app = await ref.watch(mobileFirebaseProvider.future);
  if (app == null) {
    final json = jsonDecode(
      await rootBundle.loadString('assets/pronosticos.json'),
    ) as Map<String, dynamic>;
    final documents = json['pronosticos'] as Map<String, dynamic>;
    final data = <String, DistrictForecast>{};
    for (final doc in documents.entries) {
      final forecast = DistrictForecast.parse(
        doc.key,
        doc.value as Map<String, dynamic>,
      );
      if (forecast != null) data[doc.key] = forecast;
    }
    return (districts: data, demo: true, cached: false);
  }
  final user = await ref.watch(firebaseUserProvider.future);
  if (user == null) throw StateError('No se pudo iniciar la sesión anónima.');
  final snapshot = await FirebaseFirestore.instanceFor(app: app)
      .collection('pronosticos')
      .get()
      .timeout(const Duration(seconds: 20));
  if (snapshot.metadata.isFromCache && snapshot.docs.isEmpty) {
    throw StateError(
      'No hay pronósticos guardados para consultar sin conexión.',
    );
  }
  final data = <String, DistrictForecast>{};
  for (final doc in snapshot.docs) {
    final forecast = DistrictForecast.parse(doc.id, doc.data());
    if (forecast != null) data[doc.id] = forecast;
  }
  return (districts: data, demo: false, cached: snapshot.metadata.isFromCache);
}, retry: (_, _) => null);
