param(
    [string]$DeviceId,
    [ValidateSet("production", "staging")]
    [string]$Flavor = "production",
    [string]$ConfigFile = "env/appsettings.json",
    [switch]$NoReverse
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
    $sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME }
        elseif ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT }
        else { "$env:LOCALAPPDATA\Android\Sdk" }
    $adb = Join-Path $sdk "platform-tools\adb.exe"
    if (-not (Test-Path -LiteralPath $adb -PathType Leaf)) {
        throw "Khong tim thay adb trong Android SDK. Kiem tra ANDROID_HOME."
    }

    $deviceOutput = & $adb devices
    if ($LASTEXITCODE -ne 0) { throw "Khong doc duoc danh sach thiet bi Android." }
    $ready = @($deviceOutput | ForEach-Object {
        if ($_ -match '^(\S+)\s+device\s*$') { $Matches[1] }
    })
    if ($DeviceId) {
        if ($DeviceId -notin $ready) {
            throw "Thiet bi $DeviceId chua san sang. Mo khoa may va cho phep USB debugging."
        }
    } elseif ($ready.Count -eq 1) {
        $DeviceId = $ready[0]
    } elseif ($ready.Count -eq 0) {
        throw "Chua co thiet bi san sang. Cam USB, bat USB debugging va bam Cho phep tren dien thoai."
    } else {
        throw "Co nhieu thiet bi ($($ready -join ', ')). Chay lai voi -DeviceId <ID>."
    }

    # Read endpoint ports locally; never print configuration values or credentials.
    if (-not $NoReverse) {
        try {
            $settings = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
        } catch {
            throw "File cau hinh khong phai JSON hop le."
        }
        $ports = @(
            foreach ($key in @("API_BASE_URL", "GRAPHQL_ENDPOINT")) {
                $endpoint = [string]$settings.$key
                if ([string]::IsNullOrWhiteSpace($endpoint)) { continue }
                $uri = $null
                if (-not [Uri]::TryCreate($endpoint, [UriKind]::Absolute, [ref]$uri) -or
                    $uri.Scheme -notin @("http", "https")) {
                    throw "Cau hinh $key phai la URL HTTP/HTTPS hop le."
                }
                if ($uri.IsLoopback) { $uri.Port }
            }
        ) | Sort-Object -Unique
        foreach ($port in $ports) {
            & $adb -s $DeviceId reverse "tcp:$port" "tcp:$port"
            if ($LASTEXITCODE -ne 0) { throw "Khong chuyen duoc cong $port qua USB." }
            Write-Host "Da noi cong localhost $port qua USB."
        }
    }

    Write-Host "Chay Android debug: $DeviceId, flavor $Flavor."
    flutter run -d $DeviceId --flavor $Flavor "--dart-define-from-file=$ConfigFile"
    if ($LASTEXITCODE -ne 0) { throw "Flutter chay that bai. Xem loi o phia tren." }
} finally {
    Pop-Location
}
