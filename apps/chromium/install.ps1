# Extract chrome.dll from a Chromium snapshot and return its path together with
# the matching symbol archive. The default is the first snapshot at or after the
# branch point of the current stable milestone. Nothing is installed.
param(
    [string]$Destination = (Join-Path ($env:RUNNER_TEMP ?? [IO.Path]::GetTempPath()) 'chromium'),
    [int]$Revision
)
$ErrorActionPreference = 'Stop'
$bucket = 'https://commondatastorage.googleapis.com/chromium-browser-snapshots'
if (!$Revision) {
    $release = @(Invoke-RestMethod 'https://chromiumdash.appspot.com/fetch_releases?channel=Stable&platform=Windows&num=1')[0]
    $position = [int]$release.chromium_main_branch_position
    if (!$position) { throw 'Unable to determine the stable branch position' }
    # Listing starts at the branch position. Not every revision has a build.
    $list = Invoke-RestMethod "https://www.googleapis.com/storage/v1/b/chromium-browser-snapshots/o?startOffset=Win_x64/$position/&prefix=Win_x64/&maxResults=1000&fields=items(name)"
    $names = [string[]]$list.items.name
    $Revision = $names | Where-Object { $_ -match '^Win_x64/(\d+)/chrome-win\.zip$' } |
        ForEach-Object { [int]$_.Split('/')[1] } | Sort-Object |
        Where-Object { $names -ccontains "Win_x64/$_/chrome-win32-syms.zip" } | Select-Object -First 1
    if (!$Revision) { throw "No snapshot with symbols near $position" }
}
$dir = (New-Item -ItemType Directory (Join-Path $Destination $Revision)).FullName
curl.exe -fsSL --proto '=https' --retry 2 -o "$dir\chrome-win.zip" "$bucket/Win_x64/$Revision/chrome-win.zip"
if ($LASTEXITCODE) { throw 'Chromium download failed' }
$zip = [IO.Compression.ZipFile]::OpenRead("$dir\chrome-win.zip")
try { [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry('chrome-win/chrome.dll'), "$dir\chrome.dll") }
finally { $zip.Dispose() }
Remove-Item -LiteralPath "$dir\chrome-win.zip"
[pscustomobject]@{
    ModulePath = "$dir\chrome.dll"
    PdbUrl = "$bucket/Win_x64/$Revision/chrome-win32-syms.zip"
}
