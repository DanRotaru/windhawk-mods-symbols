# Only run on the disposable GitHub Actions runner.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Use -ModulePath for local generation' }
$products = Invoke-RestMethod 'https://edgeupdates.microsoft.com/api/products?view=enterprise' -MaximumRetryCount 2 -RetryIntervalSec 5
$release = ($products | Where-Object Product -eq 'Stable').Releases |
    Where-Object { $_.Platform -eq 'Windows' -and $_.Architecture -eq 'x64' } |
    Sort-Object { [version]$_.ProductVersion } -Descending | Select-Object -First 1
$artifact = $release.Artifacts | Where-Object ArtifactName -eq 'msi' | Select-Object -First 1
if (!$artifact) { throw 'No Edge Stable x64 MSI found' }
$msi = Join-Path $env:RUNNER_TEMP 'edge.msi'
curl.exe -fsSL --proto '=https' --retry 2 -o $msi $artifact.Location
if ($LASTEXITCODE) { throw 'Edge download failed' }
$signature = Get-AuthenticodeSignature $msi
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Microsoft Corporation,') {
    throw 'Unexpected Edge installer signature'
}
$install = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -WindowStyle Hidden -Wait -PassThru
if ($install.ExitCode -notin 0, 3010, 1638) { throw "Edge install failed ($($install.ExitCode))" }
