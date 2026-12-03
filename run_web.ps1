param(
    [ValidateRange(1, 65535)]
    [int]$WebPort = 5174,
    [string]$ConfigFile = "env/appsettings.json"
)

$ErrorActionPreference = "Stop"
Push-Location $PSScriptRoot
try {
    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        throw "Khong tim thay Flutter trong PATH."
    }
    if (-not (Test-Path -LiteralPath $ConfigFile -PathType Leaf)) {
        throw "Khong tim thay file cau hinh: $ConfigFile"
    }
    $ConfigFile = (Resolve-Path -LiteralPath $ConfigFile).Path
    Write-Host "Chay Chrome tai http://localhost:$WebPort"
    flutter run -d chrome --web-hostname=localhost "--web-port=$WebPort" "--dart-define-from-file=$ConfigFile"
    if ($LASTEXITCODE -ne 0) { throw "Flutter chay that bai. Xem loi o phia tren." }
} finally {
    Pop-Location
}
