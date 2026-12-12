# VectorIQ MVP — Plan de implementación (Flutter + Gemma 4 local + pronóstico)

> **Para agentes:** SUB-SKILL REQUERIDO: usar superpowers:subagent-driven-development (recomendado) o superpowers:executing-plans para ejecutar este plan tarea por tarea. Los pasos usan checkbox (`- [ ]`).

**Goal:** Una app Flutter que, sin conexión, cruza el pronóstico de dengue del distrito del usuario (con alerta por lluvias e inundaciones) con una foto analizada por Gemma 4 en el teléfono, le da recomendaciones revisadas y, con su consentimiento, sube el reporte a un panel web.

**Architecture:** Tres frentes. (1) Python: Gabriel ingiere casos y clima, entrena LightGBM (Tweedie y cuantiles) a 1–4 semanas con los 43 distritos de Lima, calcula un semáforo de 4 niveles al estilo InfoDengue con alerta de inundación, y publica una tabla en Firestore cada semana. (2) App Flutter: GPS → distrito → pronóstico guardado en el teléfono; cámara → Gemma 4 visual → situación (regla) → Gemma 4 redacta sobre una base de recomendaciones fija → respuesta; reporte a Firestore y Storage. (3) Panel Flutter web que lee Firestore y muestra el mapa por distrito.

**Tech Stack:** Python 3 + pandas + LightGBM + scikit-learn (validación y métricas) + firebase-admin + pytest; Flutter/Dart + `flutter_gemma` (modelo `.litertlm`) + `cloud_firestore` + `firebase_storage` + `firebase_auth` + `geolocator` + `google_maps_flutter` + `fake_cloud_firestore` para pruebas; LiteRT-LM (API Python) para evaluar Gemma 4 en la laptop.

**Spec:** No hay documento aparte. Fuentes: diagrama `docs/vectoriq-arquitectura.png` y notas de kipo del 2026-12-11/12 (`kipo note list`). Datos verificados en `docs/datos-ml-mapa-calor-inundaciones.md`; receta del modelo en `docs/referencias-modelos-dengue.md` (sección 4). Reemplaza a `2026-12-11-vectoriq-mvp-app-recoleccion.md`.

## Supuestos a confirmar

- No conozco la fecha de entrega ni el tamaño exacto del equipo. Responsables conocidos: Gabriel (frente Python) y Jose (Flutter). V1, K1 y G1 no tienen dueño.
- ~~Bloqueante: dataset de CDC-MINSA con ubigeo y semana~~ **Verificado (2026-12-12):** trae ubigeo y semana de 2000 a 2025 (1 065 274 casos, Latin-1). 2026 solo está en la sala situacional del CDC (descarga manual).
- **Decidido (2026-12-12):** el MVP entrena solo con los 43 distritos de Lima. Riesgo conocido: casi todos los casos están en 2023 y 2024, así que el modelo verá pocos brotes. Ampliar a la costa (Tumbes…Ica) queda para después del MVP.
- Los umbrales marcados como *(supuesto)* son míos y deben revisarse con el equipo.
- Cloud Run queda **fuera** de este plan: el panel lee Firestore directo. Si deciden alojar Gemma como respaldo en la nube, se agrega después.

## Global Constraints

- Distritos: Lima Metropolitana, 43 distritos, ubigeo de 6 dígitos `1501xx`, **siempre como texto** (nunca número). Los mismos para entrenar, evaluar y mostrar en la app.
- Horizontes 1–4 semanas; cuantiles 0.1, 0.5 y 0.9; `REZAGO_SEMANAS = 3` (las 3 semanas más recientes no se usan como objetivo de entrenamiento).
- Semáforo del pronóstico, 4 niveles al estilo InfoDengue (no canal endémico: Lima no tiene historia suficiente). En orden de prioridad: `rojo` si la tasa Q50 ≥ `UMBRAL_TASA = 12` casos por 100 mil por semana (≈ 50/mes de Mills y Donnelly); `naranja` si Q50 sube 2 semanas seguidas o `rsi_4s > 70`; `amarillo` si el clima es favorable (`TMIN_FAVORABLE = 20` °C, media de 2 semanas *(supuesto)*) y hubo al menos un caso en 2 semanas; si no, `verde`.
- Alerta de inundación: sube el semáforo un nivel durante `ALERTA_SEMANAS = 4` desde la fecha del evento *(supuesto)*.
- Visión: salida JSON `{"recipiente": <enum>, "agua": bool, "nivel": "bajo"|"medio"|"alto", "confianza": 0..1}`; recipiente ∈ {tanque, cilindro, balde, llanta, florero, botella, canaleta, otro, ninguno}. Revisión obligatoria si confianza < 0.6.
- Términos: "criadero potencial" y "riesgo de transmisión", nunca "foco infeccioso".
- Respuestas al usuario: solo texto derivado de la base de recomendaciones. Prohibido dosis, medicamentos o manejo clínico, salvo "no automedicarse, no usar AINEs, acudir al centro de salud ante signos de alarma".
- Foto: lado mayor ≤ 1280 px, JPEG 0.8. Reporte solo con consentimiento explícito. El mapa público muestra agregados por distrito, nunca coordenadas exactas.
- Auth anónima en la app. `pronosticos` lo escribe solo el script de Gabriel (credencial de servicio); `reportes` lo crea cualquier usuario autenticado y lo lee solo el equipo.

## Review Focus

1. Ubigeo que pierde el cero inicial o se vuelve número al leer CSV/Excel → F1 lo prueba.
2. Semanas recientes incompletas por rezago que el modelo toma como "bajada de casos" → F2 lo prueba.
3. Usuario sin GPS, con permiso denegado o fuera de los 43 distritos (Callao) → A5 lo prueba: analiza la foto, pero no muestra pronóstico ni guarda reporte, y lo dice.
4. Gemma devuelve texto que no es JSON, un recipiente fuera del enum, o recomendaciones inventadas → A4 lo prueba, con respaldo que muestra la base tal cual.
5. Pronóstico guardado de hace semanas cuando no hay señal → A3 lo prueba: se muestra con su antigüedad.

## Orden y paralelismo

- **Día 1, en paralelo:** F1 (Gabriel), V1 (rúbrica y fotos), K1 (base de recomendaciones), A1 (Jose), G1 (Firebase).
- **Después:** F2 → F3. A2, A3 y A4 en paralelo → A5 → A6. W1 al final.
- **Si falta tiempo, recortar en este orden:** W1 al mínimo (lista sin mapa); solo Q50 en F2 (sin Q10/Q90); susceptibilidad a inundación (dejar solo la alerta por eventos).

**Ciclo de cada tarea:** escribir la prueba → verla fallar → implementar → verla pasar → commit.

---

## Frente Python (Gabriel)

### Task F1: Ingesta y verificación de datos

**Files:**
- Create: `forecast/ingest/cases.py`, `forecast/ingest/climate.py`, `forecast/ingest/static.py`, `forecast/build_panel.py`, `forecast/tests/test_panel.py`
- Output: `data/processed/panel.parquet`

**Interfaces:**
- Produces: `build_panel() -> pd.DataFrame` con columnas `ubigeo: str, anio: int, semana: int, casos: int, poblacion: int, tmin: float, tmax: float, humedad: float, punto_rocio: float, lluvia: float, nino12: float, cobertura_agua: float, corte_agua: bool, decreto_activo: bool, pct_area_inundable: float | NaN`; una fila por (ubigeo, anio, semana), solo para los 43 distritos de Lima.

- [x] **Step 0: Confirmar el dataset.** Hecho el 2026-12-12: el CSV de CDC-MINSA trae ubigeo y semana de 2000 a 2025. Fuentes y URLs en `docs/datos-ml-mapa-calor-inundaciones.md`.
- [ ] **Step 1: Pruebas fallidas:**

```python
def test_ubigeo_es_texto_de_6_digitos(panel): assert panel.ubigeo.str.fullmatch(r"1501\d{2}").all()
def test_43_distritos(panel): assert panel.ubigeo.nunique() == 43
def test_sin_duplicados(panel): assert not panel.duplicated(["ubigeo", "anio", "semana"]).any()
def test_semanas_sin_reporte_son_cero(panel): assert panel.casos.notna().all()
def test_total_lima_2024(panel):  # conteo directo del CSV: 74 040 en los 43 distritos
    assert 70_000 < panel[panel.anio == 2024].casos.sum() < 80_000
```

- [ ] **Step 2: Implementar.**
  - Casos: CSV de datos abiertos (Latin-1, 112 MB), leer `ubigeo` con `dtype=str`, contar filas por (ubigeo, ano, semana) sumando confirmados y probables, y rellenar con 0 las semanas sin reporte. 2026: CSV de la sala situacional del CDC, descargado a mano en `data/manual/`.
  - Clima: archivo de Open-Meteo (ERA5) en el centroide de cada distrito (GeoJSON de juaneladio, campo `IDDIST`), diario y luego semanal. La lluvia de ERA5 subestima la costa: úsese como señal relativa.
  - ENSO: Niño 1+2 semanal de NOAA (ICEN del IGP si se consigue).
  - Estáticos: población INEI (descarga manual), cobertura de agua y cortes del dataset de declaratorias de SUNASS (2017, 2023, 2024), decreto de emergencia activo, y susceptibilidad a inundación (PDF de CENEPRED 2026) si se consigue; si no, `NaN`.
- [ ] **Step 3: Verificar:** `pytest forecast/tests/test_panel.py -v` → 5 passed.
- [ ] **Step 4: Commit** `feat(forecast): panel distrito-semana`

### Task F2: Variables, modelos y evaluación

**Files:**
- Create: `forecast/features.py`, `forecast/train.py`, `forecast/evaluate.py`, `forecast/tests/test_features.py`, `forecast/tests/test_model.py`

**Interfaces:**
- Consumes: `build_panel()` de F1.
- Produces: `build_features(panel, h: int) -> tuple[pd.DataFrame, pd.Series]`; `train_all(panel) -> dict[tuple[int, str], lgb.Booster]` con clave (horizonte, `"tweedie"|"q10"|"q50"|"q90"`); `baseline_last_week(panel, h) -> pd.Series`; `rsi(serie, n=4) -> pd.Series`.

- [ ] **Step 1: Pruebas fallidas:**

```python
def test_objetivo_es_casos_en_t_mas_h(): y en la fila t == casos en t+h del mismo ubigeo
def test_sin_fuga_de_futuro(): cambiar filas posteriores a t no cambia X en t
def test_excluye_semanas_con_rezago(): ninguna fila de entrenamiento tiene objetivo en las últimas 3 semanas
def test_q50_supera_linea_base(): WAPE(Q50, holdout Lima 2024) < WAPE(baseline_last_week, holdout Lima 2024)
def test_rsi(): rsi([1,2,3,4,5]) == 100 en la última semana; rsi de una serie plana == 50; rsi_4s en t usa solo semanas ≤ t-1
```

- [ ] **Step 2: Implementar.** Receta completa en `docs/referencias-modelos-dengue.md`, sección 4.
  - Variables: rezagos de casos 1–4, medias móviles 4/8/12, `rsi_4s` con rezago 1, casos de distritos vecinos (rezago 1–2); clima (Tmin, Tmax, humedad, punto de rocío, lluvia) en medias móviles 4/8/12 con rezago 1; Niño 1+2 con rezagos 4/8/12; seno y coseno de la semana, indicador de verano; estáticos de F1.
  - Modelos por horizonte: LightGBM `objective="tweedie"` para el punto (maneja los ceros: ~86 % de semanas sin casos en Lima) y `objective="quantile"` con `alpha` ∈ {0.1, 0.5, 0.9} para el intervalo. Offset con log(población) o tasa por 100 mil.
  - Validación con origen móvil (`TimeSeriesSplit`); prueba en Lima 2024 y, si llega la descarga del CDC, en 2026.
  - Reportar MAE, WAPE, CRPS (aproximado con los cuantiles), cobertura [Q10, Q90], brotes detectados y falsas alarmas con `UMBRAL_TASA`. Nunca MAPE.
- [ ] **Step 3: Verificar:** `pytest forecast/tests -v` → todo pasa, y `python -m forecast.evaluate` imprime la tabla de métricas.
- [ ] **Step 4: Commit** `feat(forecast): LightGBM Tweedie y cuantiles 1-4 semanas`

### Task F3: Semáforo, alerta de inundación y publicación

**Files:**
- Create: `forecast/semaforo.py`, `forecast/publish.py`, `forecast/tests/test_semaforo.py`, `data/manual/eventos_inundacion.csv` (`ubigeo,fecha,fuente`)

**Interfaces:**
- Consumes: modelos de F2, panel de F1.
- Produces: `nivel_semaforo(q50_tasa: float, sube_2_semanas: bool, rsi_4s: float, clima_favorable: bool, casos_2s: int) -> str` (verde/amarillo/naranja/rojo); `aplicar_alerta(nivel: str, semanas_desde_evento: int | None) -> str`; documento Firestore `pronosticos/{ubigeo}`: `{semana_base, actualizado, alerta_inundacion: bool, horizontes: [{h, q10, q50, q90, nivel}]}`.

- [ ] **Step 1: Pruebas fallidas:**

```python
assert nivel_semaforo(13, False, 50, False, 0) == "rojo"      # tasa ≥ 12/100k
assert nivel_semaforo(5, True, 50, False, 3) == "naranja"     # sube 2 semanas
assert nivel_semaforo(5, False, 75, False, 3) == "naranja"    # RSI > 70
assert nivel_semaforo(5, False, 50, True, 1) == "amarillo"    # clima favorable + caso
assert nivel_semaforo(5, False, 50, True, 0) == "verde"       # clima sin casos
assert nivel_semaforo(5, False, 50, False, 4) == "verde"      # casos sin clima favorable
assert aplicar_alerta("verde", 1) == "amarillo"
assert aplicar_alerta("naranja", 1) == "rojo"
assert aplicar_alerta("rojo", 1) == "rojo"
assert aplicar_alerta("verde", 5) == "verde"     # la alerta vence a las 4 semanas
assert aplicar_alerta("amarillo", None) == "amarillo"
```

- [ ] **Step 2: Implementar.** Reglas del semáforo según Global Constraints (reescritas, no copiadas del código GPL de InfoDengue). Eventos de inundación: CSV manual y, como señal automática, caudal GloFAS del Rímac (Open-Meteo Flood API) sobre su percentil 95 *(supuesto)*. `publish.py` escribe los 43 documentos con firebase-admin.
- [ ] **Step 3: Verificar:** `pytest forecast/tests/test_semaforo.py -v` → 11 passed. Manual: los 43 documentos aparecen en la consola de Firebase.
- [ ] **Step 4: Commit** `feat(forecast): semáforo con alerta de inundación y publicación`

---

## Frente visual y contenido (sin dueño)

### Task V1: Rúbrica y prueba de Gemma 4 sin entrenar

**Files:**
- Create: `docs/rubrica-peligrosidad.md`, `eval/fotos/labels.csv` (`archivo,recipiente,agua,nivel`), `eval/prompt.txt`, `eval/run_gemma.py`, `eval/score.py`, `eval/tests/test_parse.py`

**Interfaces:**
- Produces: `parse_respuesta(texto: str) -> dict | None`, misma regla que A4 en Dart; `eval/prompt.txt`, que A4 reutiliza tal cual.

- [ ] **Step 1: Rúbrica.** Definir bajo, medio y alto con guías de MINSA y OPS; si se puede, que la valide alguien de salud.
- [ ] **Step 2: Fotos.** 50 a 100 fotos propias de Lima, con negativos (sin agua, sin recipiente), etiquetadas según la rúbrica. No se usan para ajustar el prompt: separar 20 para el ajuste y el resto para la prueba.
- [ ] **Step 3: Pruebas fallidas:**

```python
assert parse_respuesta('{"recipiente":"llanta","agua":true,"nivel":"alto","confianza":0.8}')["recipiente"] == "llanta"
assert parse_respuesta("no es json") is None
assert parse_respuesta('{"recipiente":"sofa","agua":true,"nivel":"alto","confianza":0.8}') is None
assert parse_respuesta('```json\n{"recipiente":"balde","agua":false,"nivel":"bajo","confianza":0.9}\n```')["agua"] is False
```

- [ ] **Step 4: Implementar** `run_gemma.py` con LiteRT-LM (Python) y el mismo `.litertlm` que usará la app; `score.py` calcula el acierto por campo.
- [ ] **Step 5: Decisión.** Si recipiente ≥ 0.70 y agua ≥ 0.80 *(supuesto)*, se queda sin entrenar. Si no, el plan B es un clasificador entrenado. Medir también el tiempo por foto en el celular más modesto del equipo.
- [ ] **Step 6: Commit** `feat(eval): prueba de Gemma 4 sobre fotos propias`

### Task K1: Base de recomendaciones

**Files:**
- Create: `app/assets/kb/recomendaciones.json`, `app/test/kb_test.dart`

**Interfaces:**
- Produces: lista de `{id, aplica_a: [recipiente | "general" | "inundacion" | "alarma"], texto, fuente}`.

- [ ] **Step 1: Pruebas fallidas** (Dart):
  - cada recipiente del enum (salvo `ninguno`) tiene al menos una entrada;
  - existen entradas `general`, `inundacion` y `alarma`;
  - toda entrada tiene `fuente` no vacía;
  - ningún `texto` contiene `mg`, `ml/kg`, `dosis` ni nombres de medicamentos, salvo la entrada fija sobre AINEs.
- [ ] **Step 2: Redactar** desde la vista pública de MINSA y OPS (acciones por recipiente, signos de alarma, no AINEs, agua estancada después de lluvias, tapar el agua almacenada durante cortes).
- [ ] **Step 3: Verificar:** `flutter test test/kb_test.dart` → pasa. **Commit** `feat(kb): base de recomendaciones revisada`

### Task G1: Proyecto Firebase y reglas

**Files:**
- Create: `firebase/firestore.rules`, `firebase/storage.rules`, `firebase/README.md` (pasos de configuración)

- [ ] **Step 1: Configurar** el proyecto, Auth anónima, Firestore y Storage; registrar la app Android, iOS y web.
- [ ] **Step 2: Reglas:** `pronosticos` lectura pública y sin escritura de clientes; `reportes` `create` si `request.auth != null` y lectura solo para el equipo (lista de UIDs); Storage `reportes/{id}.jpg` con las mismas condiciones.
- [ ] **Step 3: Verificar a mano:** un usuario anónimo lee un pronóstico y crea un reporte, pero no lee reportes ajenos.
- [ ] **Step 4: Commit** `chore(firebase): reglas de seguridad`

---

## Frente Flutter (Jose)

### Task A1: Proyecto, modelos de dominio y distrito

**Files:**
- Create: `app/` (`flutter create`), `app/lib/domain/models.dart`, `app/lib/geo/distrito.dart`, `app/test/distrito_test.dart`, `app/assets/geo/lima_distritos.geojson`

**Interfaces:**
- Produces:

```dart
enum Recipiente { tanque, cilindro, balde, llanta, florero, botella, canaleta, otro, ninguno }
enum Nivel { verde, amarillo, naranja, rojo }
class Prediccion { final Recipiente recipiente; final bool agua; final String nivel; final double confianza; }
class Distrito { final String ubigeo; final String nombre; /* polígonos */ }
class PronosticoDistrito { final Nivel nivel; final bool alertaInundacion; final DateTime actualizado; }
class Recomendacion { final String id; final List<String> aplicaA; final String texto; final String fuente; }
Distrito? resolverDistrito(double lat, double lng, List<Distrito> distritos);
```

- [ ] **Step 1: Pruebas fallidas** (dos cuadrados contiguos de prueba; GeoJSON usa `[lng, lat]`): un punto en A devuelve A; un punto en B devuelve B; un punto fuera devuelve `null`; un MultiPolygon funciona.
- [ ] **Step 2: Implementar** punto en polígono por ray casting, sin dependencias.
- [ ] **Step 3: Verificar:** `flutter test test/distrito_test.dart` → 4 passed. **Commit** `feat(app): dominio y distrito`

### Task A2: Situación del usuario (regla)

**Files:**
- Create: `app/lib/riesgo/situacion.dart`, `app/test/situacion_test.dart`

**Interfaces:**
- Consumes: `Nivel`, `Prediccion` y `PronosticoDistrito` de A1.
- Produces: `class Situacion { final Nivel nivel; final bool revisar; final bool alertaInundacion; final Prediccion? foto; }` y `Situacion combinar(PronosticoDistrito? p, Prediccion? foto)`.

- [ ] **Step 1: Pruebas fallidas:**

```dart
// nivel = el mayor entre el pronóstico (h=1) y lo visual
combinar(pron(Nivel.verde), foto(Recipiente.llanta, agua: true, nivel: 'alto')).nivel == Nivel.rojo
// recipiente con agua sube al menos a amarillo
combinar(pron(Nivel.verde), foto(Recipiente.balde, agua: true, nivel: 'bajo')).nivel == Nivel.amarillo
combinar(null, foto(Recipiente.ninguno, agua: false, nivel: 'bajo')).nivel == Nivel.verde
combinar(pron(Nivel.amarillo), null).nivel == Nivel.amarillo
combinar(null, foto(..., confianza: 0.5)).revisar == true
combinar(pron(Nivel.verde, alerta: true), null).alertaInundacion == true
```

- [ ] **Step 2: Implementar** (`alto` → rojo, `medio` → amarillo, `bajo` → verde). **Verificar:** `flutter test test/situacion_test.dart` → 6 passed. **Commit** `feat(app): regla de situación`

### Task A3: Pronóstico local guardado

**Files:**
- Create: `app/lib/pronostico/repo.dart`, `app/test/pronostico_test.dart`

**Interfaces:**
- Consumes: `PronosticoDistrito` de A1.
- Produces: `Future<PronosticoDistrito?> obtener(String ubigeo)`; `int diasDeAntiguedad(PronosticoDistrito p, DateTime ahora)`.

- [ ] **Step 1: Pruebas fallidas** con `fake_cloud_firestore`: devuelve el documento existente; devuelve `null` si el ubigeo no existe; `diasDeAntiguedad` calcula bien con una fecha fija.
- [ ] **Step 2: Implementar** leyendo `pronosticos/{ubigeo}`. En Android y Apple, Firestore guarda offline por defecto: confirmarlo en la documentación de FlutterFire y activarlo explícitamente si no.
- [ ] **Step 3: Verificar:** `flutter test test/pronostico_test.dart` → 3 passed. **Commit** `feat(app): pronóstico local`

### Task A4: Gemma 4 en el dispositivo

**Files:**
- Create: `app/lib/ia/parse.dart`, `app/lib/ia/prompt.dart`, `app/lib/ia/gemma.dart`, `app/test/ia_test.dart`
- Copiar: `eval/prompt.txt` → `app/assets/ia/prompt_visual.txt`

**Interfaces:**
- Consumes: `Prediccion`, `Recipiente`, `Recomendacion` (A1); `Situacion` (A2); archivo de K1.
- Produces:

```dart
Prediccion? parseRespuesta(String texto);                       // misma regla que V1
List<Recomendacion> seleccionar(Situacion s, List<Recomendacion> base);
String construirPrompt(Situacion s, List<Recomendacion> elegidas);
abstract class ModeloVisual { Future<Prediccion?> analizar(Uint8List foto); }
abstract class Redactor { Future<String> redactar(Situacion s, List<Recomendacion> elegidas); }
String respuestaDeRespaldo(List<Recomendacion> elegidas);       // sin IA
```

- [ ] **Step 1: Pruebas fallidas:** los 4 casos de `parseRespuesta` de V1; `seleccionar` incluye siempre `alarma`, incluye `inundacion` si hay alerta y las del recipiente detectado; `construirPrompt` contiene el texto de cada recomendación elegida y la instrucción "usa solo estas recomendaciones"; si `Redactor` lanza un error, la pantalla usa `respuestaDeRespaldo`.
- [ ] **Step 2: Implementar** con `flutter_gemma`, Gemma 4 E2B en `.litertlm`, declarando `ModelFileType.litertlm`. Un solo modelo para visión y texto.
- [ ] **Step 3: Verificar:** `flutter test test/ia_test.dart` → pasa. Manual en Android físico y en iPhone físico (en el simulador de iOS no hay visión): 3 fotos reales con respuesta en menos de lo que el equipo considere aceptable.
- [ ] **Step 4: Commit** `feat(app): Gemma 4 local con respaldo`

### Task A5: Flujo de pantallas

**Files:**
- Create: `app/lib/ui/inicio.dart`, `app/lib/ui/captura.dart`, `app/lib/ui/respuesta.dart`, `app/lib/foto/comprimir.dart`, `app/test/flujo_test.dart`

**Interfaces:**
- Consumes: A1–A4.
- Produces: `({int ancho, int alto}) ajustar(int w, int h, int max)`; pantallas que reciben sus dependencias por constructor (para pruebas con fakes).

- [ ] **Step 1: Pruebas fallidas** (widget tests con fakes):
  - GPS denegado → se puede analizar la foto, no se muestra el pronóstico y aparece "Sin ubicación: no podemos mostrar el riesgo de tu zona";
  - punto fuera de los 43 distritos → "Fuera de la zona de cobertura (Lima Metropolitana)";
  - pronóstico con más de 7 días → se muestra con "Datos de hace N días";
  - `ajustar(4000, 3000, 1280)` = (1280, 960); `ajustar(800, 600, 1280)` = (800, 600);
  - `revisar == true` → la respuesta pide confirmar el recipiente antes de continuar.
- [ ] **Step 2: Implementar.**
- [ ] **Step 3: Verificar:** `flutter test test/flujo_test.dart` → pasa. Manual: el flujo completo en modo avión. **Commit** `feat(app): flujo del usuario`

### Task A6: Reporte con consentimiento y sincronización

**Files:**
- Create: `app/lib/reportes/reportes.dart`, `app/test/reportes_test.dart`

**Interfaces:**
- Produces: `Future<void> guardarReporte(Reporte r, {required bool consentimiento})`; `Future<int> subirFotosPendientes()`.

- [ ] **Step 1: Pruebas fallidas** con fakes:
  - sin consentimiento no se escribe nada;
  - el id del documento es el id del reporte, así que guardarlo dos veces deja un solo documento;
  - una foto que falla al subir queda pendiente y se reintenta en la siguiente llamada;
  - el reporte guarda ubigeo y nivel, y las coordenadas redondeadas a 3 decimales *(supuesto)*.
- [ ] **Step 2: Implementar.** El documento va a Firestore (offline por defecto). La foto queda en el teléfono y sube a Storage al abrir la app o al recuperar la señal.
- [ ] **Step 3: Verificar:** `flutter test test/reportes_test.dart` → 4 passed. Manual: crear un reporte en modo avión, reconectar y verlo en Firebase. **Commit** `feat(app): reportes con consentimiento`

---

### Task W1: Panel web

**Files:**
- Create: `app/lib/panel/agregar.dart`, `app/lib/panel/panel.dart`, `app/test/panel_test.dart` (mismo proyecto Flutter, destino web)

**Interfaces:**
- Consumes: `pronosticos` (F3) y `reportes` (A6).
- Produces: `List<ResumenDistrito> agregarPorDistrito(List<Map> reportes)` con `{ubigeo, nombre, total, rojo, naranja, amarillo, verde}`, ordenado por `rojo` y luego por `total`.

- [ ] **Step 1: Prueba fallida:** tres reportes (dos de un distrito y uno de otro) dan el resumen y el orden esperados.
- [ ] **Step 2: Implementar.** Mapa con `google_maps_flutter` (web): color por semáforo del distrito y capa de zonas inundables si existe; lista de distritos priorizada. Solo agregados, nunca puntos exactos.
- [ ] **Step 3: Verificar:** `flutter test test/panel_test.dart` → pasa. Manual: un reporte del celular cambia el conteo de su distrito. **Commit** `feat(panel): mapa por distrito`

---

## Fuera del MVP

Cloud Run (salvo que se decida alojar Gemma de respaldo), rutas de inspección con OR-Tools, vista de brigadas (larvicidas, índice aédico), vista médica, detección de varios objetos por foto, notificaciones.
