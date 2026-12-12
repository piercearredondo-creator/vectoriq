# 03 · Prueba el detector desplegado: /health, 401 sin token y /api/v1/audio/classify con un WAV.
# Token: pasar -Token <idToken> (p. ej. copiado de la app) o -ApiKey <Web API key de Firebase>
# para crear un usuario anónimo de prueba (requiere Auth anónimo activo en Firebase).
# Nota: cada clasificación exitosa guarda una detección de prueba en Firestore detecciones_acusticas.
param(
    [Parameter(Mandatory = $true)] [string] $Url,
    [Parameter(Mandatory = $true)] [string] $Wav,
    [string] $Token,
    [string] $ApiKey,
    [string] $Lat = "-12.046",
    [string] $Lng = "-77.043",
    [string] $Distrito = "LIMA",
    [string] $Ubigeo = "150101"
)
$ErrorActionPreference = "Stop"
$Url = $Url.TrimEnd("/")
if (-not (Test-Path $Wav)) { throw "No existe $Wav" }
# Windows: curl.exe y NUL; Cloud Shell (pwsh en Linux): curl y /dev/null
$enWindows = $PSVersionTable.PSEdition -eq "Desktop" -or $IsWindows
$curl = if ($enWindows) { "curl.exe" } else { "curl" }
$nulo = if ($enWindows) { "NUL" } else { "/dev/null" }

Write-Host "1) GET /health" -ForegroundColor Cyan
& $curl -s "$Url/health"
Write-Host ""

Write-Host "2) POST sin token (debe dar 401)" -ForegroundColor Cyan
& $curl -s -o $nulo -w "HTTP %{http_code}`n" -X POST "$Url/api/v1/audio/classify" `
    -F "file=@$Wav" --form-string "lat=$Lat" --form-string "lng=$Lng" `
    --form-string "district=$Distrito" --form-string "ubigeo=$Ubigeo"

if (-not $Token) {
    if (-not $ApiKey) { throw "Falta -Token o -ApiKey" }
    Write-Host "   Creando usuario anónimo de prueba..." -ForegroundColor DarkGray
    $r = Invoke-RestMethod -Method Post -ContentType "application/json" `
        -Uri "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$ApiKey" `
        -Body '{"returnSecureToken":true}'
    $Token = $r.idToken
}

Write-Host "3) POST /api/v1/audio/classify con token" -ForegroundColor Cyan
& $curl -s -w "`nHTTP %{http_code}`n" -X POST "$Url/api/v1/audio/classify" `
    -H "Authorization: Bearer $Token" `
    -F "file=@$Wav" --form-string "lat=$Lat" --form-string "lng=$Lng" `
    --form-string "district=$Distrito" --form-string "ubigeo=$Ubigeo" --form-string "risk_level=amarillo"

Write-Host "`nRevisar en la respuesta: status, confidence y advice_model (gemini / gemma / fijo)."
Write-Host "Si advice_model = fijo, ver logs: gcloud run services logs read vectoriq-detector --region <REGION> --limit 50"
