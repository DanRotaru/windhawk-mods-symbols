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
    Write-Host 'Fixture tests passed'
} finally {
    Pop-Location
    if ($temp.Parent.FullName -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $temp.FullName -Recurse -Force
    }
}
