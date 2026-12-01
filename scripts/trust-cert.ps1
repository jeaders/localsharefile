# Rende affidabile la CA di NODO su questo PC Windows: dopo, Chrome/Edge non
# mostrano piu' l'avviso del certificato. Va lanciato una volta sola, da
# PowerShell aperto come amministratore.
#
# Uso:  .\trust-cert.ps1            (cerca nodo-ca.pem accanto allo script)
#       .\trust-cert.ps1 C:\percorso\nodo-ca.pem

param(
    [string]$CaPath = (Join-Path $PSScriptRoot "nodo-ca.pem")
)

$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Serve PowerShell come amministratore: tasto destro su PowerShell -> Esegui come amministratore." -ForegroundColor Yellow
    exit 1
}

if (-not (Test-Path $CaPath)) {
    Write-Host "File CA non trovato: $CaPath" -ForegroundColor Red
    Write-Host "Scaricalo dal server: http://<IP-del-server>:3000/api/ca"
    exit 1
}

Write-Host "Installo NODO Local CA in 'Autorita' di certificazione radice attendibili'..."
certutil -addstore -f Root $CaPath | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host "certutil ha fallito con codice $LASTEXITCODE." -ForegroundColor Red
    exit $LASTEXITCODE
}

Write-Host "Fatto. Chiudi e riapri Chrome." -ForegroundColor Green
