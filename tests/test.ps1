# Exercise the complete resolver against a small local binary.
$ErrorActionPreference = 'Stop'
$temp = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()))
Push-Location $temp.FullName
try {
    Copy-Item "$PSScriptRoot/../scripts" . -Recurse
    New-Item -ItemType Directory apps/fixture | Out-Null
    '{"module":"fixture.dll","pdb":"fixture.pdb","mods":{"one":"hooks","two":"hooks"}}' |
        Set-Content apps/fixture/app.json
    'required public ?exampleFunction@@YAHXZ', 'optional public ?missing@@YAHXZ' |
        Set-Content apps/fixture/one.txt
    'required data ?exampleData@@3HA', 'required public ?exampleFunction@@YAHXZ' |
        Set-Content apps/fixture/two.txt
    $vs = & "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    & "$PSScriptRoot/build-fixture.cmd" $vs
    if ($LASTEXITCODE) { throw 'Fixture compilation failed' }
    $pe = [System.Reflection.PortableExecutable.PEReader]::new([IO.File]::OpenRead("$PWD/fixture.dll"))
    try {
        $cv = $pe.ReadDebugDirectory() | Where-Object Type -eq CodeView | Select-Object -First 1
        $info = $pe.ReadCodeViewDebugDirectoryData($cv)
        $id = $info.Guid.ToString('N').ToUpperInvariant() + $info.Age.ToString('X')
    } finally { $pe.Dispose() }
    New-Item -ItemType Directory "symbols/fixture.pdb/$id" | Out-Null
    Copy-Item fixture.pdb "symbols/fixture.pdb/$id/"
    $params = @{ App = 'fixture'; ModulePath = "$PWD/fixture.dll"; PdbRoot = "$PWD/symbols" }
    ./scripts/prepare-symbols.ps1 @params
    $path = "cache/fixture/pdb_$id.txt"
    $text = Get-Content $path -Raw
    if ($text -cnotmatch '^1#fixture\.dll#\d+-\d+#\?exampleFunction@@YAHXZ#\d+#\?missing@@YAHXZ##\?exampleData@@3HA#\d+\z') {
        throw "Unexpected cache $text"
    }
    $params.PdbRoot = "$PWD/empty"
    ./scripts/prepare-symbols.ps1 @params
    'required public ?missing@@YAHXZ' | Add-Content apps/fixture/one.txt
    $params.PdbRoot = "$PWD/symbols"
    $failed = $false
    try { ./scripts/prepare-symbols.ps1 @params -Force }
    catch { if ($_.Exception.Message -notlike 'Required symbol missing*') { throw }; $failed = $true }
    if (!$failed -or (Get-Content $path -Raw) -cne $text) { throw 'Required symbol check failed' }

    # Same module under another name, with the PDB fetched from a zip.
    Copy-Item fixture.dll Renamed.exe
    'required data ?exampleData@@3HA' | Set-Content apps/fixture/one.txt
    New-Item -ItemType Directory syms | Out-Null
    Copy-Item fixture.pdb syms/
    Compress-Archive syms syms.zip
    $params = @{ App = 'fixture'; ModulePath = "$PWD/Renamed.exe"; PdbRoot = "$PWD/empty" }
    $url = ([uri]"$PWD/syms.zip").AbsoluteUri
    ./scripts/prepare-symbols.ps1 @params -Force -Download -PdbUrl $url
    if ((Get-Content $path -Raw) -cnotmatch '^1#fixture\.dll#\d+-\d+#\?exampleData@@3HA#\d+#\?exampleFunction@@YAHXZ#\d+\z') {
        throw 'Unexpected cache from the zip'
    }

    # No published PDBs: skip with a warning and write nothing.
    Remove-Item -LiteralPath $path
    ./scripts/prepare-symbols.ps1 @params -Download -WarningVariable warnings -WarningAction SilentlyContinue
    if ((Test-Path $path) -or "$warnings" -notlike '*publishes no PDBs*') { throw 'Null server check failed' }

    # Coverage threshold, using a local PDB without a server.
    'a', 'b', 'c' | ForEach-Object { "optional public ?$_@@YAHXZ" } | Add-Content apps/fixture/one.txt
    $params.PdbRoot = "$PWD/symbols"
    $failed = $false
    try { ./scripts/prepare-symbols.ps1 @params }
    catch { if ($_.Exception.Message -notlike 'Incomplete cache*') { throw }; $failed = $true }
    if (!$failed -or (Test-Path $path)) { throw 'Default coverage check failed' }
    '{"module":"fixture.dll","pdb":"fixture.pdb","server":null,"minCoverage":0.4,"mods":{"one":"hooks","two":"hooks"}}' |
        Set-Content apps/fixture/app.json
    ./scripts/prepare-symbols.ps1 @params
    if (!(Test-Path $path)) { throw 'Custom coverage check failed' }

    # Every app definition in the repository is well formed.
    foreach ($app in (Get-ChildItem "$PSScriptRoot/../apps" -Directory)) {
        $config = Get-Content "$app/app.json" -Raw | ConvertFrom-Json -AsHashtable
        foreach ($key in 'module', 'pdb', 'server', 'installed', 'mods') {
            if (!$config.ContainsKey($key)) { throw "$($app.Name) lacks $key" }
        }
        if ($config.server -and $config.server -cnotlike 'https://*') { throw "$($app.Name) server isn't HTTPS" }
        foreach ($mod in $config.mods.Keys) {
            if (@(Get-Content "$app/$mod.txt") -cnotmatch '^(required|optional) (public|private|data) [^#]+$') {
                throw "$($app.Name)/$mod.txt is invalid"
            }
        }
    }
    Write-Host 'Fixture tests passed'
} finally {
    Pop-Location
    if ($temp.Parent.FullName -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $temp.FullName -Recurse -Force
    }
}
