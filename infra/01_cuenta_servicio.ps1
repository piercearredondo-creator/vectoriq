# 01 · Cuentas de servicio con roles mínimos (guía, secciones B, C y E).
#   vectoriq-detector: Firestore (detecciones_acusticas) + Vertex AI (Gemini/Gemma).
#   vectoriq-job:      Firestore (pronosticos) + leer/subir en Cloud Storage.
# Verificar el token de Firebase no necesita rol (usa los certificados públicos de Google).
. "$PSScriptRoot\config.ps1"

function New-CuentaServicio($nombre, $descripcion) {
    if (Test-Gcloud iam service-accounts describe "$nombre@$PROJECT_ID.iam.gserviceaccount.com" --project $PROJECT_ID) { Write-Host "Ya existe $nombre" -ForegroundColor Green; return }
    Invoke-Gcloud iam service-accounts create $nombre --display-name=$descripcion --project $PROJECT_ID
}

function Add-Rol($email, $rol) {
    Invoke-Gcloud projects add-iam-policy-binding $PROJECT_ID --member="serviceAccount:$email" --role=$rol --condition=None --quiet
}

New-CuentaServicio $SA_DETECTOR "VectorIQ detector acustico (Cloud Run)"
New-CuentaServicio $SA_JOB "VectorIQ job semaforo"

Add-Rol $SA_DETECTOR_EMAIL "roles/datastore.user"
Add-Rol $SA_DETECTOR_EMAIL "roles/aiplatform.user"

Add-Rol $SA_JOB_EMAIL "roles/datastore.user"
if ($BUCKET) {
    # Mejor a nivel de bucket que de proyecto.
    Invoke-Gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" --member="serviceAccount:$SA_JOB_EMAIL" --role=roles/storage.objectViewer
    Invoke-Gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" --member="serviceAccount:$SA_JOB_EMAIL" --role=roles/storage.objectCreator
} else {
    Write-Host "Sin `$env:BUCKET: no se asignan roles de Storage al job (definir BUCKET y volver a correr)." -ForegroundColor Yellow
}

Write-Host "Listo. Roles en: https://console.cloud.google.com/iam-admin/iam?project=$PROJECT_ID" -ForegroundColor Green
