# Snapshot the hook lists so CI doesn't need access to another repository.
[CmdletBinding()]
param(
    [string]$App = 'chrome',
    [string]$ModsRoot = "$PSScriptRoot/../../windhawk-mods"
)
$ErrorActionPreference = 'Stop'
if ($App -cnotmatch '^[a-z0-9-]+$') { throw 'Invalid app name' }
$dir = "$PSScriptRoot/../apps/$App"
$config = Get-Content "$dir/app.json" -Raw | ConvertFrom-Json -AsHashtable
foreach ($mod in $config.mods.Keys) {
    $source = Get-Content "$ModsRoot/$mod/$mod.wh.cpp" -Raw
    $table = [regex]::Escape($config.mods[$mod])
    $body = [regex]::Match($source, "(?s)SYMBOL_HOOK\s+$table\s*\[\s*\]\s*=\s*\{(.*?)\};").Groups[1].Value
    $body = $body -replace '(?m)//.*$', ''
    $hooks = [regex]::Matches($body, '(?s)\{\s*\{([^{}]+)\}\s*,([^{}]+)\}')
    $lines = @(foreach ($hook in $hooks) {
        $names = [regex]::Matches($hook.Groups[1].Value, 'LR"\((.*?)\)"|L"([^"]+)"')
        if (!$names.Count) { throw "Unsupported symbol expression in $mod" }
        $required = $hook.Groups[2].Value -notmatch ',\s*true\s*$'
        if ($required -and $names.Count -gt 1) { throw "Required alternatives need manual review in $mod" }
        foreach ($match in $names) {
            $name = $match.Groups[1].Value + $match.Groups[2].Value
            $kind = if ($name -match '^\?\?_7|^[^@]+(?:@[^@]+)*@@3') { 'data' }
                    elseif ($name.StartsWith('?')) { 'public' } else { 'private' }
            $need = if ($required) { 'required' } else { 'optional' }
            "$need $kind $name"
        }
    })
    if (!$lines.Count -or $lines.Count -ne [regex]::Matches($body, 'LR?"').Count) {
        throw "Unsupported or empty hook table in $mod"
    }
    $lines | Set-Content "$dir/$mod.txt" -Encoding utf8NoBOM
    Write-Host "$mod - $($lines.Count) names"
}
