# Extract the newest release of each supported Electron major (the latest three)
# and return their paths. Nothing is installed.
param(
    [string]$Destination = (Join-Path ($env:RUNNER_TEMP ?? [IO.Path]::GetTempPath()) 'electron'),
    [string[]]$Version
)
$ErrorActionPreference = 'Stop'
if (!$Version) {
    $releases = Invoke-RestMethod https://releases.electronjs.org/releases.json
    $Version = $releases | Where-Object { $_.version -match '^\d+\.\d+\.\d+$' -and $_.files -contains 'win32-x64' } |
        Group-Object { ([version]$_.version).Major } | Sort-Object { [int]$_.Name } | Select-Object -Last 3 |
        ForEach-Object { ($_.Group.version | Sort-Object { [version]$_ })[-1] }
}
$Version | ForEach-Object -ThrottleLimit 3 -Parallel {
    $ErrorActionPreference = 'Stop'
    $name = "electron-v$_-win32-x64.zip"
    $base = "https://github.com/electron/electron/releases/download/v$_"
    $dir = (New-Item -ItemType Directory (Join-Path $using:Destination $_)).FullName
    curl.exe -fsSL --proto '=https' --retry 2 -o "$dir\$name" "$base/$name" -o "$dir\sums.txt" "$base/SHASUMS256.txt"
    if ($LASTEXITCODE) { throw "Electron $_ download failed" }
    $line = @(Get-Content "$dir\sums.txt" | Where-Object { $_ -match "^([0-9a-f]{64}) \*?$([regex]::Escape($name))$" })
    if ($line.Count -ne 1 -or (Get-FileHash "$dir\$name").Hash -ine $line[0].Substring(0, 64)) {
        throw "Electron $_ checksum mismatch"
    }
    $zip = [IO.Compression.ZipFile]::OpenRead("$dir\$name")
    try { [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('electron.exe'), "$dir\electron.exe") }
    finally { $zip.Dispose() }
    Remove-Item -LiteralPath "$dir\$name"
    [pscustomobject]@{ ModulePath = "$dir\electron.exe" }
}
