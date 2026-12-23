# Extract chrome.dll from the latest stable Brave release and return its path.
# Nothing is installed.
param(
    [string]$Destination = (Join-Path ($env:RUNNER_TEMP ?? [IO.Path]::GetTempPath()) 'brave')
)
$ErrorActionPreference = 'Stop'
# The release page redirects to the tag, without the API's rate limit.
$url = curl.exe -fsSLI --proto '=https' --retry 2 -o NUL -w '%{url_effective}' https://github.com/brave/brave-browser/releases/latest
if ($LASTEXITCODE -or $url -notmatch '/releases/tag/(v\d+\.\d+\.\d+)$') { throw 'Unable to determine the latest Brave release' }
$tag = $Matches[1]
$name = "brave-$tag-win32-x64.zip"
$base = "https://github.com/brave/brave-browser/releases/download/$tag"
$dir = (New-Item -ItemType Directory (Join-Path $Destination $tag)).FullName
curl.exe -fsSL --proto '=https' --retry 2 -o "$dir\$name" "$base/$name" -o "$dir\sum.txt" "$base/$name.sha256"
if ($LASTEXITCODE) { throw 'Brave download failed' }
$sum = (Get-Content "$dir\sum.txt" -Raw).Trim() -split '\s+'
if ($sum[0] -notmatch '^[0-9a-f]{64}$' -or (Get-FileHash "$dir\$name").Hash -ine $sum[0]) { throw 'Brave checksum mismatch' }
$zip = [IO.Compression.ZipFile]::OpenRead("$dir\$name")
try {
    $entry = @($zip.Entries | Where-Object Name -eq 'chrome.dll')
    if ($entry.Count -ne 1) { throw 'Expected one chrome.dll in the archive' }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry[0], "$dir\chrome.dll")
} finally { $zip.Dispose() }
Remove-Item -LiteralPath "$dir\$name"
$signature = Get-AuthenticodeSignature "$dir\chrome.dll"
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN="Brave Software, Inc\.",') {
    throw 'Unexpected chrome.dll signature'
}
[pscustomobject]@{ ModulePath = "$dir\chrome.dll" }
