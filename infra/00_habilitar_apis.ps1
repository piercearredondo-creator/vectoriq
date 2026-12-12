# 00 · Habilita APIs, crea la base Firestore (default) y, si $env:BUCKET está definido, el bucket.
# Se puede correr más de una vez.
. "$PSScriptRoot\config.ps1"

Invoke-Gcloud config set project $PROJECT_ID

Invoke-Gcloud services enable `
    run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com `
    firestore.googleapis.com aiplatform.googleapis.com firebase.googleapis.com `
    identitytoolkit.googleapis.com storage.googleapis.com iam.googleapis.com `
    --project $PROJECT_ID

# Firestore: la ubicación NO se puede cambiar después.
if (Test-Gcloud firestore databases describe --database="(default)" --project $PROJECT_ID) {
    Write-Host "Firestore (default) ya existe." -ForegroundColor Green
} else {
    $ok = Read-Host "Crear Firestore (default) en '$REGION'? La ubicación es permanente. (s/n)"
    if ($ok -eq "s") {
        Invoke-Gcloud firestore databases create --database="(default)" --location=$REGION --type=firestore-native --project $PROJECT_ID
    } else {
        Write-Host "Firestore no creado." -ForegroundColor Yellow
    }
}

if ($BUCKET) {
    if (Test-Gcloud storage buckets describe "gs://$BUCKET" --project $PROJECT_ID) {
        Write-Host "Bucket gs://$BUCKET ya existe." -ForegroundColor Green
    } else {
        Invoke-Gcloud storage buckets create "gs://$BUCKET" --location=$REGION --uniform-bucket-level-access --project $PROJECT_ID
    }
}

Write-Host @"

Pasos en la consola (no se hacen por gcloud):
  - Firebase console > Authentication > Sign-in method: activar 'Anónimo' (app y panel).
  - Vertex AI > Model Garden: habilitar 'Gemma 4 26B A4B IT (MaaS)' y aceptar los términos.
  - Billing > Budgets: alerta al 50 % y 90 % de los créditos.
"@
