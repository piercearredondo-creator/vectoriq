# VectorIQ · conexiones de Google Cloud

Guía para configurar y revisar la parte de GCP de la arquitectura (diagrama: `vectoriq-arquitectura.png`, v5).
Fecha: 12 dic 2026. Lo marcado **[confirmar]** no lo pude verificar en la documentación y hay que revisarlo en la consola.

## 1. Un solo proyecto

- Un proyecto de Firebase **es** un proyecto de GCP. Usar uno solo para todo: el **proyecto del evento** que da Google Builders Hub (ID en la página del evento), con su cuenta de facturación temporal.
- **La facturación temporal se cierra cuando vence el crédito (12 dic, 21:58 hora de Lima)**: después, Cloud Run, Vertex AI y Firestore dejan de funcionar. Alcanza para el demo de las 18:00; para seguir después hay que vincular otra cuenta de facturación.
- Agregar Firebase a ese proyecto: Firebase console → "Agregar proyecto" → elegir el proyecto de GCP existente (queda en plan Blaze con esa facturación). **[confirmar con los organizadores]** que el crédito cubre Vertex AI, Cloud Run y Firebase.
- Trabajar desde **Cloud Shell** (botón en la página del evento): trae `gcloud`, `firebase` y `pwsh`. La laptop corporativa no puede correr `.ps1` sin firmar (directiva `AllSigned`) y no tiene `gcloud`.
- **Google Maps Platform** a veces queda fuera de los créditos promocionales. **[confirmar]**; tiene su propio uso gratuito mensual.
- Crear una **alerta de presupuesto** (Billing → Budgets) al 50 % y al 90 % de los créditos.

## 2. APIs a habilitar

| API | Para qué |
|---|---|
| Vertex AI (`aiplatform.googleapis.com`) | Gemini Flash y Gemma 4 |
| Cloud Run, Cloud Build, Artifact Registry | detector acústico y job semanal |
| Firestore, Cloud Storage, Firebase Auth | datos, modelos, usuarios |
| Maps JavaScript API | mapa del panel web (la APK no muestra mapa) |

Scripts: `infra/00_habilitar_apis.ps1` (APIs + Firestore + bucket) y `infra/01_cuenta_servicio.ps1`; orden completo en `infra/README.md`.

Además, en Model Garden: habilitar el modelo **Gemma 4 26B A4B IT (MaaS)** y aceptar sus términos.

## 3. Las cinco conexiones

### A. Celular → Detector acústico (Cloud Run)

- Servicio **Cloud Run** con el FastAPI de `audio/audio_service.py` (no una Cloud Function: necesita librosa, scipy y el modelo, que pesan más de lo cómodo para una función).
- La app graba ~4 s con el micrófono (WEBM o WAV, menos de 5 MB) y envía `POST /api/v1/audio/classify` con `file`, `lat`, `lng`, `district` y `ubigeo`.
- En la app: **Firebase Auth anónimo** (`FirebaseAuth.instance.signInAnonymously()` al abrir; sin registro ni contraseña). La app manda el token en `Authorization: Bearer <idToken>`.
- El servicio verifica el token con `firebase_admin.auth.verify_id_token` y responde 401 si falta o no es válido (`audio/integrations.py`). Para pruebas locales sin Firebase: `AUTH_DISABLED=1`.
- Despliegue: `infra/02_desplegar_detector.ps1` (cuenta de servicio `vectoriq-detector`, `STORE=firestore`, `GOOGLE_CLOUD_PROJECT`, `GEMINI_MODEL`, `GEMMA_MODEL`); prueba: `infra/03_probar_detector.ps1`. Falta `audio/models/audio_rf.joblib`: sin él el build falla.
- Cloud Run con acceso público (`--allow-unauthenticated`), porque la protección la da el token de Firebase. `--min-instances 1` para evitar arranque en frío; `--memory 1Gi`, `--cpu 1`.
- El modelo: para hoy, copiar `models/audio_rf.joblib` dentro de la imagen del contenedor. Más adelante, leerlo de `gs://<bucket>/modelo/` al arrancar.
- El contenedor necesita **ffmpeg** instalado para leer WEBM.
- La app se entrega como **APK de Android**. **App Check queda fuera del MVP.**
- **El audio no se guarda**: solo el resultado. Una grabación puede captar voces dentro de una casa.

### B. Detector acústico → Gemini Flash / Gemma 4 (Vertex AI)

- Con el resultado (especie, estado, confianza) y el semáforo del distrito, el servicio pide a **Gemini Flash** que redacte qué hacer según MINSA/OPS. Es texto, no audio: Gemini no escucha el zumbido.
- Implementado en `audio/integrations.py` (`advise`): la respuesta de `/api/v1/audio/classify` trae `advice` y `advice_model` (`gemini`, `gemma` o `fijo`). Si el resultado es ruido no se llama al modelo. Variable `risk_level` opcional con el semáforo que ya tiene la app.
- Cuenta de servicio del servicio con `roles/aiplatform.user`. Si Gemini falla → **Gemma 4** `gemma-4-26b-a4b-it-maas` en `global` (Experimental, sin SLA). Si los dos fallan, la app muestra un texto fijo por estado.
- Modelo Gemini: **`gemini-3.5-flash-lite`** (probado el 12 dic en `global`: ~3 s, respuesta completa con 300 tokens). `gemini-2.5-flash` ya no existe (404); `gemini-3.8-flash` gasta el límite pensando y corta el texto; `gemini-4-hydrogen` tarda ~15 s (el límite del detector); `gemini-4-neon` dio 429 (sin cuota). Gemma 4 MaaS responde.
- **Referencias** (textos MINSA/OPS): en el prompt del sistema.
- Las bases de la hackatón piden usar Gemini o Gemma: este paso es el que cumple ese requisito.

### C. Carga manual → Cloud Storage → Cloud Run Job (pronóstico semanal)

- **Sin Cloud Scheduler**: los casos de 2026 solo salen de la sala situacional del CDC con descarga manual, así que programar el job no aporta.
- Cada semana: alguien descarga la tabla del CDC y la sube a `gs://<bucket>/entrada/cdc/2026-SExx.csv`; luego ejecuta el job:
  `gcloud run jobs execute pronostico --region <región>` (o el botón "Ejecutar" en la consola).
- Archivos que se suben una sola vez: CSV histórico de dengue, población INEI, SUNASS, límites distritales. Van en `entrada/fijos/`.
- Lo automático lo baja el propio job en cada corrida: clima (Open-Meteo), El Niño (NOAA) y caudal (GloFAS).
- Job en Python con scikit-learn (`HistGradientBoostingRegressor`) + semáforo + alerta de inundación. Lo define Gabriel.
- **Para el MVP de hoy**: `job_semaforo/semaforo.py` calcula el semáforo **observado** (casos de la última semana y tasa por 100 mil) y lo escribe en `pronosticos/{ubigeo}`. Se corre a mano (laptop o Cloud Shell) con `gcloud auth application-default login`; `--salida json` deja datos de prueba para el panel. Necesita `job_semaforo/datos/poblacion_lima.csv` (plantilla con los 43 ubigeos; la población se llena desde MINSA REUNIS o INEI).
- **El entrenamiento se hace fuera de GCP** (laptop o Colab). El modelo entrenado se guarda con `joblib.dump(modelo, "modelo.joblib")` y se sube a `gs://<bucket>/modelo/`. El job en GCP **solo predice**: carga el `.joblib`, arma las variables de la semana y escribe el resultado. Reentrenar es repetir esto y volver a subir el archivo.
- Fijar la **misma versión de scikit-learn** al entrenar y en el contenedor del job (`requirements.txt`); un `.joblib` de otra versión puede fallar al cargar.
- No hace falta Vertex AI para este modelo: un endpoint de predicción queda encendido y cobra todo el tiempo, y aquí solo se predice una vez por semana.
- La cuenta de servicio del job necesita `roles/storage.objectViewer` (leer la entrada), `roles/datastore.user` (escribir Firestore) y `roles/storage.objectCreator` (subir el GeoJSON). Quien ejecuta el job necesita `roles/run.developer` o `roles/run.invoker` sobre el job.
- Si después el CDC publica los datos de forma automática, se agrega Cloud Scheduler sin cambiar nada más.

### D. Firebase → celular y panel (lectura)

- El job escribe un documento por distrito: `pronosticos/{ubigeo}` con `ubigeo, distrito, anio, semana, nivel, casos, tasa_100k, alerta_inundacion, actualizado` (ISO 8601 UTC), más `meta/ultima_corrida`. El riesgo 1–4 semanas del modelo se agregará a los mismos documentos.
- Niveles: verde 0 casos; amarillo ≥ 1 caso y tasa < 6; naranja 6–12; rojo ≥ 12 por 100 mil por semana (`UMBRAL_TASA`; cortes amarillo/naranja *supuestos*).
- La app lo descarga una vez por semana y Firestore lo guarda en el celular (persistencia offline incluida en el SDK).
- Reglas (`infra/firestore.rules`, publicar con `infra/04_publicar_reglas.ps1` o pegarlas en la consola): `pronosticos` y `meta` lectura para usuarios autenticados, escritura **nadie** (el job usa su cuenta de servicio, que se salta las reglas).
- **Panel web** (Flutter web, carpeta `panel/`). Usa **Auth anónimo**, igual que la app (sin login con Google): lee `pronosticos` de Firestore y los cuadrantes de `GET /api/v1/map/quadrants` del detector. No escribe nada.
- Se publica en **Firebase Hosting**. Una sola API key de Maps, restringida al dominio de Hosting y a Maps JavaScript API.
- El panel se registra como **app web** en el mismo proyecto de Firebase; la APK como **app Android**. Cada una tiene su propia configuración.

### E. Detector → Firebase (detecciones) → panel

- El servicio guarda cada detección en Firestore `detecciones_acusticas/{detection_id}` con el JSON del contrato (`species`, `confidence`, `status`, `windows_matched`, `lat`, `lng`, `district`, `ubigeo`, `timestamp`). Cuenta de servicio con `roles/datastore.user`.
- Con `STORE=firestore` (lo pone el `Dockerfile`) guarda en Firestore; en local usa `data/detections.jsonl`.
- El mapa del panel pinta **solo** `species == "aedes_aegypti"` y `status == "confirmed"`, agrupado por cuadrante (lat/lng a 3 decimales, ~110 m). Culex, `inconclusive`, `rejected_noise` y `non_target` solo se cuentan en métricas.
- Reglas: ningún cliente lee ni escribe `detecciones_acusticas` (lat/lng exactos de casas). El panel no lee esta colección: pinta el mapa con `GET /api/v1/map/quadrants` (solo Aedes confirmado, 3 decimales). Las métricas de Culex/ruido quedan para después (necesitan un endpoint agregado en `audio/`).
- Sin señal: la app guarda el clip en el teléfono y lo envía cuando vuelve la conexión.

## 4. Región

- Poner Firestore, Storage, el detector acústico y el job en la **misma región**. Lo más cercano a Lima es `southamerica-west1` (Santiago). **[confirmar]** que Firestore, Functions 2.ª gen. y Cloud Run Jobs están disponibles ahí; si no, `us-central1`.
- Vertex AI se llama en `global` (Gemma 4 MaaS solo está ahí; Gemini también lo admite).
- La ubicación de Firestore **no se puede cambiar** después de crearla.

## 5. Revisión del flujo

| Punto | Estado |
|---|---|
| Ninguna clave secreta en la APK ni en el repo; Gemini/Gemma sin API key (cuenta de servicio de Cloud Run); todo pasa por Auth anónimo y reglas | ok con A, B y E |
| Gemini cae → responde Gemma; Gemma cae → texto fijo por estado | hecho, probado con dobles; falta probar contra Vertex AI |
| Sin señal → pronóstico guardado; el clip espera en el teléfono | pendiente en la app |
| Pronóstico se escribe solo desde el job | ok con reglas de D (`infra/firestore.rules`) |
| Gastos controlados | alerta de presupuesto + `min-instances 1` solo en el detector |
| Token de Firebase verificado en el detector | hecho, probado con dobles |
| Detecciones en Firestore (no en disco de Cloud Run) | hecho, probado con dobles |
| Gemma 4 MaaS experimental | riesgo: probar antes del demo |
| Créditos cubren Maps | **[confirmar]** |
| APIs habilitadas en el proyecto del evento | hecho (12 dic) |
| CORS en el detector para que el panel (Hosting) llame a `/api/v1/map/quadrants` | hecho en `audio/` (solo GET, Hosting + localhost, `CORS_ORIGIN_REGEX`); entra al redesplegar |

## 6. Repositorio (GitHub) y entregas

GitHub solo guarda **código**. No hace falta conectarlo a GCP para el demo: se despliega desde la laptop.

| Pieza | En GitHub | Cómo llega a producción |
|---|---|---|
| Detector (`audio/`) | código, **sin** el modelo (`*.joblib` en `.gitignore`) | `infra/02_desplegar_detector.ps1` desde la laptop (`gcloud run deploy --source`) |
| Modelo de audio | no | Gabriel lo sube a `gs://<bucket>/modelo/audio_rf.joblib`; quien despliega lo baja a `audio/models/` con `gcloud storage cp` antes del paso 02 |
| Panel web (`panel/`) | código | `flutter build web` + `firebase deploy --only hosting` (Cesar) |
| APK (`app/`) | código | `flutter build apk --release` (Jose); se reparte como GitHub Release o Firebase App Distribution. La URL del detector va con `--dart-define`, no en el código |
| Job semáforo | código, **sin** `poblacion_lima.csv` real si no se quiere publicar | se corre a mano con `gcloud auth application-default login` |

Claves y archivos:
- **Nunca** en el repo: JSON de cuentas de servicio, `.env`, keystore de firma de Android (`*.jks`, `key.properties`).
- `google-services.json` (APK) y `firebase_options.dart` (panel) **no son secretos** (identifican el proyecto); se pueden subir, pero la seguridad real viene de las reglas, el token verificado en Cloud Run y las restricciones de cada API key (Android: paquete + SHA-1; web/Maps: dominio de Hosting).
- Gemini/Gemma no usan API key: el detector usa su cuenta de servicio.
- CI/CD (GitHub Actions → Cloud Run/Hosting) queda fuera del MVP; si se agrega, usar Workload Identity Federation, no claves JSON en los secretos de GitHub.

## Fuentes

- Gemma 4 en Vertex AI (MaaS): https://docs.cloud.google.com/vertex-ai/generative-ai/docs/maas/google/gemma-4-26b-a4b-it
- Modelos de Google en Vertex AI: https://docs.cloud.google.com/vertex-ai/generative-ai/docs/maas/google
- Gemma 4 en Cloud Run: https://docs.cloud.google.com/run/docs/run-gemma-on-cloud-run
- Regiones de Cloud Run (GPU): https://docs.cloud.google.com/run/docs/locations
