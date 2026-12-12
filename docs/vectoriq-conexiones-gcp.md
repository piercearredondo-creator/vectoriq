# VectorIQ · conexiones de Google Cloud

Guía para configurar y revisar la parte de GCP de la arquitectura (diagrama: `vectoriq-arquitectura.png`, v5).
Fecha: 12 dic 2026. Lo marcado **[confirmar]** no lo pude verificar en la documentación y hay que revisarlo en la consola.

## 1. Un solo proyecto

- Un proyecto de Firebase **es** un proyecto de GCP. Crear uno solo (p. ej. `vectoriq-dengue`) y usarlo para todo.
- Plan **Blaze** de Firebase vinculado a la cuenta de facturación que recibe los créditos. **[confirmar con los organizadores]** que los créditos cubren Vertex AI, Cloud Run y Firebase.
- **Google Maps Platform** a veces queda fuera de los créditos promocionales. **[confirmar]**; tiene su propio uso gratuito mensual.
- Crear una **alerta de presupuesto** (Billing → Budgets) al 50 % y al 90 % de los créditos.

## 2. APIs a habilitar

| API | Para qué |
|---|---|
| Vertex AI (`aiplatform.googleapis.com`) | Gemini Flash y Gemma 4 |
| Cloud Run, Cloud Build, Artifact Registry | detector acústico y job semanal |
| Firestore, Cloud Storage, Firebase Auth | datos, modelos, usuarios |
| Maps JavaScript API | mapa del panel web (la APK no muestra mapa) |

Además, en Model Garden: habilitar el modelo **Gemma 4 26B A4B IT (MaaS)** y aceptar sus términos.

## 3. Las cinco conexiones

### A. Celular → Detector acústico (Cloud Run)

- Servicio **Cloud Run** con el FastAPI de `audio/audio_service.py` (no una Cloud Function: necesita librosa, scipy y el modelo, que pesan más de lo cómodo para una función).
- La app graba ~4 s con el micrófono (WEBM o WAV, menos de 5 MB) y envía `POST /api/v1/audio/classify` con `file`, `lat`, `lng`, `district` y `ubigeo`.
- En la app: **Firebase Auth anónimo** (`FirebaseAuth.instance.signInAnonymously()` al abrir; sin registro ni contraseña). La app manda el token en `Authorization: Bearer <idToken>`.
- El servicio verifica el token con `firebase_admin.auth.verify_id_token` y responde 401 si falta o no es válido (`audio/integrations.py`). Para pruebas locales sin Firebase: `AUTH_DISABLED=1`.
- Cloud Run con acceso público (`--allow-unauthenticated`), porque la protección la da el token de Firebase. `--min-instances 1` para evitar arranque en frío; `--memory 1Gi`, `--cpu 1`.
- El modelo: para hoy, copiar `models/audio_rf.joblib` dentro de la imagen del contenedor. Más adelante, leerlo de `gs://<bucket>/modelo/` al arrancar.
- El contenedor necesita **ffmpeg** instalado para leer WEBM.
- La app se entrega como **APK de Android**. **App Check queda fuera del MVP.**
- **El audio no se guarda**: solo el resultado. Una grabación puede captar voces dentro de una casa.

### B. Detector acústico → Gemini Flash / Gemma 4 (Vertex AI)

- Con el resultado (especie, estado, confianza) y el semáforo del distrito, el servicio pide a **Gemini Flash** que redacte qué hacer según MINSA/OPS. Es texto, no audio: Gemini no escucha el zumbido.
- Implementado en `audio/integrations.py` (`advise`): la respuesta de `/api/v1/audio/classify` trae `advice` y `advice_model` (`gemini`, `gemma` o `fijo`). Si el resultado es ruido no se llama al modelo. Variable `risk_level` opcional con el semáforo que ya tiene la app.
- Cuenta de servicio del servicio con `roles/aiplatform.user`. Si Gemini falla → **Gemma 4** `gemma-4-26b-a4b-it-maas` en `global` (Experimental, sin SLA). Si los dos fallan, la app muestra un texto fijo por estado.
- Nombre exacto del modelo Gemini Flash: **[confirmar]** en Vertex AI → Model Garden.
- **Referencias** (textos MINSA/OPS): en el prompt del sistema.
- Las bases de la hackatón piden usar Gemini o Gemma: este paso es el que cumple ese requisito.

### C. Carga manual → Cloud Storage → Cloud Run Job (pronóstico semanal)

- **Sin Cloud Scheduler**: los casos de 2026 solo salen de la sala situacional del CDC con descarga manual, así que programar el job no aporta.
- Cada semana: alguien descarga la tabla del CDC y la sube a `gs://<bucket>/entrada/cdc/2026-SExx.csv`; luego ejecuta el job:
  `gcloud run jobs execute pronostico --region <región>` (o el botón "Ejecutar" en la consola).
- Archivos que se suben una sola vez: CSV histórico de dengue, población INEI, SUNASS, límites distritales. Van en `entrada/fijos/`.
- Lo automático lo baja el propio job en cada corrida: clima (Open-Meteo), El Niño (NOAA) y caudal (GloFAS).
- Job en Python con scikit-learn (`HistGradientBoostingRegressor`) + semáforo + alerta de inundación. Lo define Gabriel.
- **El entrenamiento se hace fuera de GCP** (laptop o Colab). El modelo entrenado se guarda con `joblib.dump(modelo, "modelo.joblib")` y se sube a `gs://<bucket>/modelo/`. El job en GCP **solo predice**: carga el `.joblib`, arma las variables de la semana y escribe el resultado. Reentrenar es repetir esto y volver a subir el archivo.
- Fijar la **misma versión de scikit-learn** al entrenar y en el contenedor del job (`requirements.txt`); un `.joblib` de otra versión puede fallar al cargar.
- No hace falta Vertex AI para este modelo: un endpoint de predicción queda encendido y cobra todo el tiempo, y aquí solo se predice una vez por semana.
- La cuenta de servicio del job necesita `roles/storage.objectViewer` (leer la entrada), `roles/datastore.user` (escribir Firestore) y `roles/storage.objectCreator` (subir el GeoJSON). Quien ejecuta el job necesita `roles/run.developer` o `roles/run.invoker` sobre el job.
- Si después el CDC publica los datos de forma automática, se agrega Cloud Scheduler sin cambiar nada más.

### D. Firebase → celular y panel (lectura)

- El job escribe un documento por distrito: `pronosticos/{ubigeo}` con riesgo 1–4 semanas, semáforo y alerta de inundación, más `meta/ultima_corrida`.
- La app lo descarga una vez por semana y Firestore lo guarda en el celular (persistencia offline incluida en el SDK).
- Reglas: `pronosticos` lectura para usuarios autenticados, escritura **nadie** (el job usa su cuenta de servicio, que se salta las reglas).
- **Panel web como proyecto aparte** (otro repositorio, otra persona, la tecnología que mejor conozca: Flutter web o React). Solo comparte con la app el proyecto de Firebase: lee `pronosticos` y `reportes`, no escribe nada.
- Se publica en **Firebase Hosting**, con login de Google para el equipo. Clave de Maps restringida al dominio de Hosting.
- El panel se registra como **app web** en el mismo proyecto de Firebase; la APK como **app Android**. Cada una tiene su propia configuración.

### E. Detector → Firebase (detecciones) → panel

- El servicio guarda cada detección en Firestore `detecciones_acusticas/{detection_id}` con el JSON del contrato (`species`, `confidence`, `status`, `windows_matched`, `lat`, `lng`, `district`, `ubigeo`, `timestamp`). Cuenta de servicio con `roles/datastore.user`.
- Con `STORE=firestore` (lo pone el `Dockerfile`) guarda en Firestore; en local usa `data/detections.jsonl`.
- El mapa del panel pinta **solo** `species == "aedes_aegypti"` y `status == "confirmed"`, agrupado por cuadrante (lat/lng a 3 decimales, ~110 m). Culex, `inconclusive`, `rejected_noise` y `non_target` solo se cuentan en métricas.
- Reglas: la app no escribe detecciones directamente (solo el servicio); el panel lee con login del equipo.
- Sin señal: la app guarda el clip en el teléfono y lo envía cuando vuelve la conexión.

## 4. Región

- Poner Firestore, Storage, el detector acústico y el job en la **misma región**. Lo más cercano a Lima es `southamerica-west1` (Santiago). **[confirmar]** que Firestore, Functions 2.ª gen. y Cloud Run Jobs están disponibles ahí; si no, `us-central1`.
- Vertex AI se llama en `global` (Gemma 4 MaaS solo está ahí; Gemini también lo admite).
- La ubicación de Firestore **no se puede cambiar** después de crearla.

## 5. Revisión del flujo

| Punto | Estado |
|---|---|
| Ninguna clave en la app; todo pasa por Auth anónimo y reglas | ok con A y E |
| Gemini cae → responde Gemma; Gemma cae → texto fijo por estado | hecho, probado con dobles; falta probar contra Vertex AI |
| Sin señal → pronóstico guardado; el clip espera en el teléfono | pendiente en la app |
| Pronóstico se escribe solo desde el job | ok con reglas de D |
| Gastos controlados | alerta de presupuesto + `min-instances 1` solo en el detector |
| Token de Firebase verificado en el detector | hecho, probado con dobles |
| Detecciones en Firestore (no en disco de Cloud Run) | hecho, probado con dobles |
| Gemma 4 MaaS experimental | riesgo: probar antes del demo |
| Créditos cubren Maps | **[confirmar]** |

## Fuentes

- Gemma 4 en Vertex AI (MaaS): https://docs.cloud.google.com/vertex-ai/generative-ai/docs/maas/google/gemma-4-26b-a4b-it
- Modelos de Google en Vertex AI: https://docs.cloud.google.com/vertex-ai/generative-ai/docs/maas/google
- Gemma 4 en Cloud Run: https://docs.cloud.google.com/run/docs/run-gemma-on-cloud-run
- Regiones de Cloud Run (GPU): https://docs.cloud.google.com/run/docs/locations
