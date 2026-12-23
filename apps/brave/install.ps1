# Only run on the disposable GitHub Actions runner.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Use -ModulePath for local generation' }
$setup = Join-Path $env:RUNNER_TEMP 'BraveBrowserStandaloneSilentSetup.exe'
curl.exe -fsSL --proto '=https' --retry 2 -o $setup https://github.com/brave/brave-browser/releases/latest/download/BraveBrowserStandaloneSilentSetup.exe
if ($LASTEXITCODE) { throw 'Brave download failed' }
$signature = Get-AuthenticodeSignature $setup
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN="Brave Software, Inc\.",') {
    throw 'Unexpected Brave installer signature'
}
$install = Start-Process $setup -WindowStyle Hidden -PassThru
if (!$install.WaitForExit(600000)) { throw 'Brave install timed out' }
if ($install.ExitCode) { throw "Brave install failed ($($install.ExitCode))" }
