# Authenticode signing for the Windows build. CI only, see windows-build.yml.
#
#   sign-windows.ps1 -Setup             prepare the runner (once per job)
#   sign-windows.ps1 <file> [<file>]    sign and verify, also called by Inno Setup
#
# SIGN_MODE=azure  Azure Artifact Signing. Needs AZURE_TENANT_ID, AZURE_CLIENT_ID,
#                  AZURE_CLIENT_SECRET when signing, and SIGN_ENDPOINT,
#                  SIGN_ACCOUNT, SIGN_PROFILE for -Setup.
# SIGN_MODE=test   Throwaway self-signed certificate, trusted on this runner only.
#                  Proves the pipeline without an Azure account. Never ship it.
param(
  [switch]$Setup,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$Files
)
$ErrorActionPreference = "Stop"
$configPath = Join-Path $env:RUNNER_TEMP "sign-windows.json"

if ($Setup) {
  $tool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\signtool.exe" |
    Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
  if (-not $tool) { throw "signtool.exe not found" }

  if ($env:SIGN_MODE -eq "azure") {
    foreach ($n in "SIGN_ENDPOINT", "SIGN_ACCOUNT", "SIGN_PROFILE") {
      if (-not [Environment]::GetEnvironmentVariable($n)) { throw "$n is not set" }
    }
    $pkg = Join-Path $env:RUNNER_TEMP "artifact-signing"
    nuget install Microsoft.ArtifactSigning.Client -Version 1.0.151 -x -OutputDirectory $pkg | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "nuget install failed" }
    $dlib = Get-ChildItem $pkg -Recurse -Filter "Azure.CodeSigning.Dlib.dll" |
      Where-Object { $_.Directory.Name -eq "x64" } | Select-Object -First 1
    if (-not $dlib) { throw "Azure.CodeSigning.Dlib.dll (x64) not found" }
    $meta = Join-Path $env:RUNNER_TEMP "artifact-signing.json"
    @{
      Endpoint               = $env:SIGN_ENDPOINT
      CodeSigningAccountName = $env:SIGN_ACCOUNT
      CertificateProfileName = $env:SIGN_PROFILE
    } | ConvertTo-Json | Set-Content $meta
    $identity = @("/dlib", $dlib.FullName, "/dmdf", $meta)
  }
  elseif ($env:SIGN_MODE -eq "test") {
    $cert = New-SelfSignedCertificate -Type CodeSigningCert -CertStoreLocation Cert:\CurrentUser\My `
      -Subject "CN=SELF-SIGNED TEST, DO NOT SHIP" -NotAfter (Get-Date).AddDays(2)
    $cer = Join-Path $env:RUNNER_TEMP "test-signing.cer"
    Export-Certificate -Cert $cert -FilePath $cer | Out-Null
    # LocalMachine, because importing a root for the current user opens a dialog.
    Import-Certificate -FilePath $cer -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
    $identity = @("/sha1", $cert.Thumbprint)
  }
  else { throw "unknown SIGN_MODE '$($env:SIGN_MODE)'" }

  @{ tool = $tool.FullName; identity = $identity } | ConvertTo-Json | Set-Content $configPath
  Write-Host "signing ready: $($env:SIGN_MODE), $($tool.FullName)"
  exit 0
}

if (-not $Files) { throw "no files to sign" }
$config = Get-Content $configPath -Raw | ConvertFrom-Json
$identity = @($config.identity)
foreach ($file in $Files) {
  # The timestamp keeps the signature valid after the certificate has expired.
  & $config.tool sign /v /fd SHA256 /tr http://timestamp.acs.microsoft.com /td SHA256 @identity $file | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "signing failed: $file" }
  & $config.tool verify /pa /tw $file | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "signature or timestamp not valid: $file" }
}
