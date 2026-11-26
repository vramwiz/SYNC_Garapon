param(
    [string]$PluginPath = 'C:\ProgramData\aviutl2\Plugin\SYNC_Garapon\SYNC_Garapon.auf2',
    [string]$ImageDirectory
)

# 本番 AUF2 を検査 EXE で読み込む。画像の保存は出力先を指定した場合に行う。
$ErrorActionPreference = 'Stop'
$buildDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'Win64\Verification'
$dcuDir = Join-Path $buildDir 'DCU'
$studio = 'C:\Program Files (x86)\Embarcadero\Studio\37.0'
$lib = Join-Path $studio 'lib\Win64\release'
$plugin = (Resolve-Path -LiteralPath $PluginPath).Path
$testArgs = @($plugin)
if ($ImageDirectory) { $testArgs += [IO.Path]::GetFullPath($ImageDirectory) }
New-Item -ItemType Directory -Path $dcuDir -Force | Out-Null
Push-Location $PSScriptRoot
try {
    $compilerArgs = @('--no-config', '-B', '-Q', '-TX.exe', '-$R+', '-$Q+',
        '-NSSystem;Winapi;Vcl;Vcl.Imaging', "-U$lib;$lib\JA", "-E$buildDir", "-NU$dcuDir", 'Garapon_Tests.dpr')
    & (Join-Path $studio 'bin\dcc64.exe') @compilerArgs
    if ($LASTEXITCODE -ne 0) { throw 'Garapon test build failed.' }
    & (Join-Path $buildDir 'Garapon_Tests.exe') @testArgs
    if ($LASTEXITCODE -ne 0) { throw 'Garapon AUF2 verification failed.' }
}
finally { Pop-Location }
