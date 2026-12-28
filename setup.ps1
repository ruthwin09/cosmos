$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
function Invoke-CosmosStep([string]$Program, [string[]]$Arguments) {
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed with code $LASTEXITCODE" }
}
Invoke-CosmosStep 'npm.cmd' @('install')
Invoke-CosmosStep 'npm.cmd' @('test')
Invoke-CosmosStep 'npm.cmd' @('--prefix','web','install')
Invoke-CosmosStep 'npm.cmd' @('--prefix','web','run','build')
if (Get-Command flutter -ErrorAction SilentlyContinue) {
    Push-Location mobile
    try {
        Invoke-CosmosStep 'dart' @('bootstrap.dart')
        Invoke-CosmosStep 'flutter' @('pub','get')
        Invoke-CosmosStep 'flutter' @('analyze','--no-fatal-infos','--no-fatal-warnings')
    } finally { Pop-Location }
}
Write-Host 'COSMOS staff demo at http://127.0.0.1:5000'
Invoke-CosmosStep 'npm.cmd' @('run','demo')
