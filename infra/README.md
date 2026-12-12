# infra · Google Cloud de VectorIQ

Scripts PowerShell para preparar el proyecto y desplegar el detector acústico. Cada script muestra
cada comando `gcloud` antes de correrlo y se puede repetir. Guía de fondo: `docs/vectoriq-conexiones-gcp.md`.

## Dónde correrlos

La laptop corporativa tiene la directiva `AllSigned` (puesta por TI, `MachinePolicy`): **no ejecuta
`.ps1` sin firmar** y además no tiene `gcloud` ni `firebase`. No saltarse esa directiva. Opciones:

- Otra laptop del equipo con Google Cloud SDK y PowerShell, o
- **Cloud Shell** (consola de GCP > icono `>_`): ya trae `gcloud`, `firebase` y `pwsh`. Subir la carpeta
  del proyecto (o solo `infra/` y `audio/` con el modelo) y correr `pwsh ./00_habilitar_apis.ps1`, etc., o
- Pegar los comandos de cada script a mano en la terminal (los comandos sueltos sí se permiten).

## Antes

```powershell
gcloud auth login                           # no hace falta en Cloud Shell
$env:PROJECT_ID = "<id del proyecto>"       # el del evento (Google Builders Hub)
$env:REGION     = "southamerica-west1"     # [confirmar]; si algo falla por región, us-central1
$env:BUCKET     = "<PROJECT_ID>-datos"     # opcional: entrada del CDC y modelos
cd infra
```

## Orden

| # | Script | Qué hace |
|---|---|---|
| 0 | `00_habilitar_apis.ps1` | APIs (Run, Build, Artifact Registry, Firestore, Vertex AI, Firebase, Identity Toolkit, Storage, IAM), crea Firestore `(default)` **preguntando** (la región es permanente) y el bucket si `BUCKET` está definido. Al final lista lo que se hace a mano en la consola. |
| 1 | `01_cuenta_servicio.ps1` | `vectoriq-detector` (datastore.user, aiplatform.user) y `vectoriq-job` (datastore.user; storage.objectViewer y objectCreator en el bucket). |
| 2 | `02_desplegar_detector.ps1` | Verifica `audio/models/audio_rf.joblib` y hace `gcloud run deploy --source audio` público, `min-instances 1`, `1Gi`, `STORE=firestore`, `GEMINI_MODEL`, `GEMMA_MODEL`. Imprime la URL para la APK. |
| 3 | `03_probar_detector.ps1 -Url <url> -Wav <clip.wav> -ApiKey <Web API key>` | `/health`, 401 sin token y clasificación con token de un usuario anónimo de prueba. |
| 4 | `04_publicar_reglas.ps1` | Publica `firestore.rules` (en Cloud Shell antes: `firebase login --no-localhost`; o pegarlas en la consola). |

Claves: Gemini/Gemma **sin API key** (usan la cuenta de servicio de Cloud Run). `-ApiKey` del paso 3 es la
*Web API key* pública de la configuración de Firebase (Configuración del proyecto > General), solo para crear un
usuario anónimo de prueba: se pasa en la terminal y no se guarda en el repo. La única API key de la app web
es la de Maps del panel. Ninguna clave secreta va en la APK ni en el repo.

Después: semáforo por distrito con `job_semaforo/` (ver su README).

## Reglas de Firestore

- `pronosticos/*` y `meta/*`: lectura para cualquier usuario autenticado (app y panel, los dos con Auth anónimo).
- `detecciones_acusticas/*`: ningún cliente las lee (tienen lat/lng exactos de casas). El panel pinta el mapa
  con `GET /api/v1/map/quadrants` del detector (solo Aedes confirmado, agregado a 3 decimales). Sin login con Google.
- Ningún cliente escribe: lo hacen las cuentas de servicio (no pasan por las reglas).

## Despliegue del detector desde la laptop corporativa (sin .ps1)

Desplegar desde la raíz del repo `vectoriq/` (usa `audio/`, que tiene `MODEL_GCS_URI`, CORS y `.gcloudignore`). Con el modelo de Gabriel:

```powershell
gcloud.cmd storage cp audio_rf.joblib gs://gdp-event-rhgdh4-datos/modelo/audio_rf.joblib
```
```powershell
gcloud.cmd run deploy vectoriq-detector --source audio --region southamerica-west1 --project gdp-event-rhgdh4 --service-account vectoriq-detector@gdp-event-rhgdh4.iam.gserviceaccount.com --allow-unauthenticated --min-instances 1 --memory 1Gi --cpu 1 --timeout 60 --set-env-vars "STORE=firestore,GOOGLE_CLOUD_PROJECT=gdp-event-rhgdh4,GEMINI_MODEL=gemini-3.5-flash-lite,GEMMA_MODEL=google/gemma-4-26b-a4b-it-maas,MODEL_GCS_URI=gs://gdp-event-rhgdh4-datos/modelo/audio_rf.joblib"
```
```powershell
gcloud.cmd run services describe vectoriq-detector --region southamerica-west1 --project gdp-event-rhgdh4 --format "value(status.url)"
```

- `vectoriq-detector` tiene `storage.objectViewer` en el bucket para bajar el modelo al arrancar. Si la descarga
  falla, usa `audio/models/audio_rf.joblib` si viene en la imagen; si no hay ninguno, `/health` da `"model": false`
  y `/classify` responde 503.
- Para actualizar el modelo basta subir otro `.joblib` al mismo URI y desplegar de nuevo (o crear una revisión nueva).
- Prueba rápida: `curl.exe -s <URL>/health`. El clip de prueba `vectoriq/audio/tests/smoke_4s.wav` es un tono
  sintético de ~600 Hz (sin voces).

## Si algo falla

- **El crédito del evento vence el 12 dic a las 21:58**: ahí se cierra la facturación y todo se detiene.

- **Build sin permisos** (`--source` usa Cloud Build con la cuenta de cómputo por defecto):
  `gcloud projects add-iam-policy-binding $env:PROJECT_ID --member="serviceAccount:<NUMERO>-compute@developer.gserviceaccount.com" --role=roles/run.builder`
- **`advice_model: fijo`** en la prueba: Gemini/Gemma fallaron; ver
  `gcloud run services logs read vectoriq-detector --region $env:REGION --limit 50`. Revisar el nombre
  del modelo en Model Garden y que Gemma 4 MaaS tenga los términos aceptados.
- **401 con token**: el token es de otro proyecto de Firebase o expiró (dura 1 h).
- **Región no disponible**: volver a correr con `$env:REGION = "us-central1"` (Firestore ya creado no se mueve).
