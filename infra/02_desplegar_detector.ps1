# 02 · Despliega el detector acústico (audio/) en Cloud Run desde el código fuente.
# Cloud Build construye la imagen con audio/Dockerfile (incluye ffmpeg).
# Modelo: audio\models\audio_rf.joblib dentro de la imagen, o $env:MODEL_GCS_URI
# (p. ej. gs://<bucket>/modelo/audio_rf.joblib) que el servicio baja al arrancar. Con los dos, manda GCS
# y el local queda de respaldo.
. "$PSScriptRoot\config.ps1"

$AUDIO = Join-Path $RAIZ "audio"
$MODELO = Join-Path (Join-Path $AUDIO "models") "audio_rf.joblib"
$MODEL_GCS_URI = $env:MODEL_GCS_URI
if ($MODEL_GCS_URI) {
    if (-not (Test-Gcloud storage objects describe $MODEL_GCS_URI --project $PROJECT_ID)) {
        throw "No existe $MODEL_GCS_URI (subirlo con: gcloud storage cp audio_rf.joblib $MODEL_GCS_URI)"
    }
    Write-Host "Modelo en Cloud Storage: $MODEL_GCS_URI" -ForegroundColor Green
} elseif (Test-Path $MODELO) {
    Write-Host "Modelo local: $MODELO ($([math]::Round((Get-Item $MODELO).Length / 1MB, 1)) MB)" -ForegroundColor Green
} else {
    throw @"
No hay modelo: falta $MODELO y `$env:MODEL_GCS_URI está vacío.
Pedir a Gabriel audio_rf.joblib y dejarlo en audio\models\ o subirlo al bucket y definir MODEL_GCS_URI.
"@
}

$envVars = "STORE=firestore,GOOGLE_CLOUD_PROJECT=$PROJECT_ID,GEMINI_MODEL=$GEMINI_MODEL,GEMMA_MODEL=$GEMMA_MODEL"
if ($MODEL_GCS_URI) { $envVars += ",MODEL_GCS_URI=$MODEL_GCS_URI" }

Invoke-Gcloud run deploy $SERVICIO_DETECTOR `
    --source $AUDIO `
    --region $REGION `
    --project $PROJECT_ID `
    --service-account $SA_DETECTOR_EMAIL `
    --allow-unauthenticated `
    --min-instances 1 `
    --memory 1Gi `
    --cpu 1 `
    --timeout 60 `
    --set-env-vars $envVars

$url = & gcloud run services describe $SERVICIO_DETECTOR --region $REGION --project $PROJECT_ID --format "value(status.url)"
Write-Host "`nDetector desplegado: $url" -ForegroundColor Green
Write-Host "Pasar esta URL a Jose (APK). Probar con: .\03_probar_detector.ps1 -Url $url -Wav <archivo.wav> -ApiKey <Web API key>"
