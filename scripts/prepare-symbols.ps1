#requires -Version 7.2
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z0-9-]+$')][string]$App = 'chrome',
    [string]$ModulePath,
    # Overrides the app's symbol server: a PDB, or a zip containing it.
    [string]$PdbUrl,
    [string]$PdbRoot = "$env:ProgramData\Windhawk\Engine\Symbols",
    [switch]$Download,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$dir = "$PSScriptRoot/../apps/$App"
$config = Get-Content "$dir/app.json" -Raw | ConvertFrom-Json -AsHashtable
$server = $config['server']
$minCoverage = if ($null -ne $config['minCoverage']) { [double]$config['minCoverage'] } else { 0.7 }
if (!($minCoverage -ge 0 -and $minCoverage -le 1)) { throw 'minCoverage must be between 0 and 1' }
$symbols = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
$required = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($mod in $config.mods.Keys) {
    foreach ($line in (Get-Content "$dir/$mod.txt")) {
        if ($line -cnotmatch '^(required|optional) (public|private|data) ([^#\r\n]+)$') {
            throw "Invalid symbol in $mod - $line"
        }
        $need, $kind, $name = $Matches[1], $Matches[2], $Matches[3]
        if ($symbols.ContainsKey($name) -and $symbols[$name] -ne $kind) { throw "Conflicting kinds for $name" }
        $symbols[$name] = $kind
        if ($need -eq 'required') { [void]$required.Add($name) }
    }
}
if (!$symbols.Count) { throw 'No symbols configured' }

if (!$ModulePath) {
    $pattern = [Environment]::ExpandEnvironmentVariables($config.installed)
    $module = Get-ChildItem -Path $pattern -File |
        Sort-Object { $_.VersionInfo.FileVersionRaw } -Descending | Select-Object -First 1
    if (!$module) {
        if (!$server) {
            Write-Warning "$App - skipped: not installed, and the vendor publishes no PDBs"
            return
        }
        throw "No module matching $pattern"
    }
    $ModulePath = $module.FullName
}
# Electron apps rename electron.exe, so the PDB name below identifies the module.
$stream = [IO.File]::OpenRead((Resolve-Path -LiteralPath $ModulePath).Path)
$pe = $null
try {
    $pe = [System.Reflection.PortableExecutable.PEReader]::new($stream)
    $headers = $pe.PEHeaders
    if ($headers.CoffHeader.Machine -ne 'Amd64') { throw 'Expected x64 module' }
    $cv = $pe.ReadDebugDirectory() | Where-Object Type -eq CodeView | Select-Object -First 1
    $info = $pe.ReadCodeViewDebugDirectoryData($cv)
    if ([IO.Path]::GetFileName($info.Path) -ine $config.pdb) { throw 'Unexpected PDB name' }
    $id = $info.Guid.ToString('N').ToUpperInvariant() + $info.Age.ToString('X')
    $timestamp = $headers.CoffHeader.TimeDateStamp -band 0xffffffffL
    $size = $headers.PEHeader.SizeOfImage
    $sections = $headers.SectionHeaders
} finally {
    if ($pe) { $pe.Dispose() }
    $stream.Dispose()
}

function Test-CacheRows([string[]]$Rows) {
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $found = 0
    foreach ($row in $Rows) {
        $name, $address = $row.Split('#')
        if (!$symbols.ContainsKey($name) -or !$seen.Add($name)) { throw "Unexpected or duplicate symbol $name" }
        if (!$address) {
            if ($required.Contains($name)) { throw "Required symbol missing: $name" }
            continue
        }
        if ($address -notmatch '^[1-9][0-9]*$') { throw "Invalid offset for $name" }
        $rva = [uint32]$address
        $section = $sections | Where-Object {
            $rva -ge $_.VirtualAddress -and $rva -lt ($_.VirtualAddress + $_.VirtualSize)
        } | Select-Object -First 1
        if (!$section -or $rva -ge $size) { throw "Address outside image for $name" }
        $isCode = [bool]($section.SectionCharacteristics -band 0x20000000)
        $readable = [bool]($section.SectionCharacteristics -band 0x40000000)
        if ($symbols[$name] -eq 'data') {
            if ($isCode -or !$readable) { throw "Expected readable data for $name" }
        } elseif (!$isCode) { throw "Expected executable code for $name" }
        $found++
    }
    if ($seen.Count -ne $symbols.Count -or $found -lt [Math]::Max(1, [Math]::Floor($symbols.Count * $minCoverage))) {
        throw "Incomplete cache ($found addresses for $($symbols.Count) names)"
    }
    Write-Host "Verified $found addresses for $($symbols.Count) names"
}

$outputDir = "$PSScriptRoot/../cache/$App"
$output = "$outputDir/pdb_$id.txt"
$prefix = "1#$($config.module)#$timestamp-$size#"
Write-Host "$ModulePath - $id"
if (!$Force -and (Test-Path -LiteralPath $output)) {
    $old = [IO.File]::ReadAllText($output)
    if (!$old.StartsWith($prefix)) { throw 'Cache header mismatch' }
    $fields = $old.Substring($prefix.Length).Split('#')
    if ($fields.Count -eq 2 * $symbols.Count) {
        $rows = for ($i = 0; $i -lt $fields.Count; $i += 2) { "$($fields[$i])#$($fields[$i+1])" }
        try {
            Test-CacheRows $rows
            Write-Host 'Cache is current'
            return
        } catch { Write-Warning $_ }
    }
}

$pdb = Join-Path ([IO.Path]::GetFullPath($PdbRoot, $PWD.Path)) "$($config.pdb)\$id\$($config.pdb)"
if (!(Test-Path -LiteralPath $pdb)) {
    if (!$PdbUrl -and !$server) {
        Write-Warning "$App - skipped: the vendor publishes no PDBs and there is no local $pdb"
        return
    }
    if (!$Download) { throw "Missing $pdb. Use -Download to fetch the PDB." }
    if (!$PdbUrl) { $PdbUrl = "$server/$($config.pdb)/$id/$($config.pdb)" }
}

$temp = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()))
Push-Location $temp.FullName
try {
    $vs = & "$([Environment]::GetFolderPath('ProgramFilesX86'))\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (!$vs) { throw 'Visual Studio x64 C++ tools required' }
    & "$PSScriptRoot/compile-symbols.cmd" $vs
    if ($LASTEXITCODE) { throw 'Compilation failed' }
    if (!(Test-Path -LiteralPath $pdb)) {
        $pdb = Join-Path $temp.FullName $config.pdb
        $isZip = $PdbUrl -like '*.zip'
        $file = if ($isZip) { "$pdb.zip" } else { $pdb }
        curl.exe -fsSL --proto '=https,file' --compressed --retry 2 -o $file $PdbUrl
        if ($LASTEXITCODE) { throw "PDB download failed for $id" }
        if ($isZip) {
            $zip = [IO.Compression.ZipFile]::OpenRead($file)
            try {
                $entry = @($zip.Entries | Where-Object Name -eq $config.pdb)
                if ($entry.Count -ne 1) { throw "Expected one $($config.pdb) in the archive" }
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry[0], $pdb)
            } finally { $zip.Dispose() }
            Remove-Item -LiteralPath $file
        }
    }
    $requests = foreach ($name in $symbols.Keys) { "$($symbols[$name]) $name" }
    $rows = @($requests | .\resolve-symbols.exe "$vs\DIA SDK\bin\amd64\msdia140.dll" $pdb $info.Guid.ToString('B') $info.Age)
    if ($LASTEXITCODE) { throw 'Symbol lookup failed' }
    Test-CacheRows $rows
    [void][IO.Directory]::CreateDirectory($outputDir)
    [IO.File]::WriteAllText("$output.tmp", $prefix + ($rows -join '#'))
    [IO.File]::Move("$output.tmp", $output, $true)
    Write-Host "Saved $output"
} finally {
    Pop-Location
    if ($temp.Parent.FullName -eq [IO.Path]::GetTempPath().TrimEnd('\')) {
        Remove-Item -LiteralPath $temp.FullName -Recurse -Force
    }
}
