# 04 · Publica infra/firestore.rules con Firebase CLI (npm i -g firebase-tools; firebase login).
# Alternativa sin CLI: Firebase console > Firestore > Reglas, pegar el archivo y "Publicar".
$ErrorActionPreference = "Stop"
if (-not $env:PROJECT_ID) { throw "Falta `$env:PROJECT_ID" }
Push-Location $PSScriptRoot
try {
    Write-Host "> firebase deploy --only firestore:rules --project $env:PROJECT_ID" -ForegroundColor Cyan
    firebase deploy --only firestore:rules --project $env:PROJECT_ID
} finally { Pop-Location }
