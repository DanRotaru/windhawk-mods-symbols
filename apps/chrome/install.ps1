# Only run on the disposable GitHub Actions runner.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Use -ModulePath for local generation' }
$msi = Join-Path $env:RUNNER_TEMP 'chrome.msi'
curl.exe -fsSL --retry 2 -o $msi https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi
if ($LASTEXITCODE) { throw 'Chrome download failed' }
$signature = Get-AuthenticodeSignature $msi
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Google LLC,') {
    throw 'Unexpected Chrome installer signature'
}
$install = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -WindowStyle Hidden -Wait -PassThru
if ($install.ExitCode -notin 0, 3010, 1638) { throw "Chrome install failed ($($install.ExitCode))" }
