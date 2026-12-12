# Configuración común. Los scripts la cargan con: . "$PSScriptRoot\config.ps1"
# Definir antes en la terminal:
#   $env:PROJECT_ID = "<id del proyecto Firebase/GCP>"
#   $env:REGION     = "southamerica-west1"   # [confirmar]; si algo no está disponible, us-central1
# Opcionales: $env:BUCKET, $env:GEMINI_MODEL, $env:GEMMA_MODEL

$ErrorActionPreference = "Stop"

if (-not $env:PROJECT_ID) { throw "Falta `$env:PROJECT_ID (id del proyecto)." }
$PROJECT_ID = $env:PROJECT_ID
$REGION = if ($env:REGION) { $env:REGION } else { "southamerica-west1" }
$BUCKET = $env:BUCKET   # p. ej. "$PROJECT_ID-datos"; vacío = no se usa

# Nombres de recursos (cambiar aquí si hace falta)
$SERVICIO_DETECTOR = "vectoriq-detector"
$SA_DETECTOR = "vectoriq-detector"
$SA_JOB = "vectoriq-job"
$SA_DETECTOR_EMAIL = "$SA_DETECTOR@$PROJECT_ID.iam.gserviceaccount.com"
$SA_JOB_EMAIL = "$SA_JOB@$PROJECT_ID.iam.gserviceaccount.com"

# Modelos de Vertex AI (mismos valores por defecto que audio/integrations.py) [confirmar en Model Garden]
$GEMINI_MODEL = if ($env:GEMINI_MODEL) { $env:GEMINI_MODEL } else { "gemini-3.5-flash-lite" }
$GEMMA_MODEL = if ($env:GEMMA_MODEL) { $env:GEMMA_MODEL } else { "google/gemma-4-26b-a4b-it-maas" }

$RAIZ = Split-Path -Parent $PSScriptRoot

function Invoke-Gcloud {
    # Muestra el comando antes de ejecutarlo y corta si falla. Función simple: $args recibe también --flags.
    Write-Host "> gcloud $($args -join ' ')" -ForegroundColor Cyan
    & gcloud @args
    if ($LASTEXITCODE -ne 0) { throw "gcloud falló (código $LASTEXITCODE)" }
}

function Test-Gcloud {
    # $true si el comando gcloud termina bien (para "ya existe?"). Silencia stderr sin cortar el script
    # (en Windows PowerShell 5.1, 2>$null con ErrorActionPreference=Stop lanza error).
    $prev = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { & gcloud @args 2>&1 | Out-Null; return ($LASTEXITCODE -eq 0) } finally { $ErrorActionPreference = $prev }
}

Write-Host "Proyecto: $PROJECT_ID   Región: $REGION" -ForegroundColor Yellow
