param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('debug', 'release')]
  [string]$Mode,

  [ValidateSet('all', 'android', 'windows')]
  [string]$Platform = 'all',

  [ValidatePattern('^[1-9]\d*$')]
  [string]$CandidateNumber,
  [switch]$SkipChecks,
  [switch]$ReuseFlutterBuilds
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $PSScriptRoot 'release_version.ps1')

function Invoke-NativeCommand {
  param(
    [Parameter(Mandatory = $true)][string]$FilePath,
    [Parameter(Mandatory = $true)][string[]]$ArgumentList
  )

  & $FilePath @ArgumentList
  if ($LASTEXITCODE -ne 0) {
    throw "Command failed with exit code $LASTEXITCODE`: $FilePath $($ArgumentList -join ' ')"
  }
}

function Remove-ArtifactPattern {
  param([Parameter(Mandatory = $true)][string]$Pattern)
  Get-ChildItem -Path $OutputDir -Filter $Pattern -File -ErrorAction SilentlyContinue |
    Remove-Item -Force
}

function Get-AndroidAapt {
  $SdkPaths = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)
  $LocalProperties = Join-Path $RepoRoot 'android\local.properties'
  if (Test-Path -LiteralPath $LocalProperties) {
    $SdkLine = Select-String -LiteralPath $LocalProperties -Pattern '^sdk\.dir=(.*)$'
    if ($SdkLine) {
      $SdkPaths += $SdkLine.Matches[0].Groups[1].Value.Replace('\\', '\').Replace('\:', ':')
    }
  }
  $SdkPaths += (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
  foreach ($SdkPath in ($SdkPaths | Where-Object { $_ })) {
    $Aapt = Get-ChildItem -LiteralPath (Join-Path $SdkPath 'build-tools') -Directory -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
      Sort-Object { [version]$_.Name } -Descending |
      ForEach-Object { Join-Path $_.FullName 'aapt.exe' } |
      Where-Object { Test-Path -LiteralPath $_ } |
      Select-Object -First 1
    if ($Aapt) { return $Aapt }
  }
  throw 'Android SDK build-tools with aapt.exe are required for release APK verification.'
}

function Publish-Artifact {
  param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Name
  )

  if (-not (Test-Path $Source)) {
    throw "Build artifact was not found: $Source"
  }

  $Destination = Join-Path $OutputDir $Name
  Copy-Item -Force $Source $Destination
  Write-Host "  $Name"
  return $Destination
}

Push-Location $RepoRoot
try {
  $Version = Get-OrexRayVersion
  $Release = $Version.Label
  $ArtifactChannel = $Mode
  if ($CandidateNumber) {
    if ($Mode -ne 'release' -or $ReuseFlutterBuilds) {
      throw 'A release candidate requires fresh release builds.'
    }
    $Release = "$($Version.VersionName)-rc.$CandidateNumber"
    $ArtifactChannel = 'rc'
  }
  $VersionArgs = @("--build-name=$($Version.VersionName)", "--build-number=$($Version.BuildNumber)")
  $OutputDir = Join-Path $RepoRoot "dist\$ArtifactChannel\$Release"
  New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

  Write-Host '========================================'
  Write-Host "OrexRay $Mode build"
  Write-Host "Version:  $Release"
  Write-Host "Platform: $Platform"
  Write-Host "Output:   $OutputDir"
  Write-Host '========================================'

  if (-not $SkipChecks) {
    Write-Host ''
    Write-Host '=== Quality gate ==='
    Invoke-NativeCommand -FilePath 'flutter' -ArgumentList @('pub', 'get')
    Invoke-NativeCommand -FilePath 'dart' -ArgumentList @('run', 'tool/check_preset_manifest.dart')
    Invoke-NativeCommand -FilePath 'flutter' -ArgumentList @('analyze', '--no-pub')
    Invoke-NativeCommand -FilePath 'flutter' -ArgumentList @('test', '--no-pub')
  }

  if (-not $ReuseFlutterBuilds) {
    $Revision = Get-OrexRayBuildRevision
    $VersionArgs += "--dart-define=OREXRAY_BUILD_REVISION=$Revision"
    Write-Host "Revision: $Revision"
  }

  if ($Platform -in @('all', 'android')) {
    Write-Host ''
    Write-Host "=== Android $Mode ==="
    if ($Mode -eq 'debug') {
      Remove-ArtifactPattern -Pattern "OrexRay-$Release-debug*.apk"
    }

    if (-not $ReuseFlutterBuilds) {
      if ($Mode -eq 'debug') {
        Invoke-NativeCommand -FilePath 'flutter' -ArgumentList (@(
          'build', 'apk', '--debug', '--no-pub'
        ) + $VersionArgs)
      } else {
        Invoke-NativeCommand -FilePath 'flutter' -ArgumentList (@(
          'build', 'apk', '--release', '--split-per-abi', '--no-pub'
        ) + $VersionArgs)
      }
    }

    if ($Mode -eq 'debug') {
      $DebugApk = Join-Path $RepoRoot 'build\app\outputs\flutter-apk\app-debug.apk'
      Publish-Artifact `
        -Source $DebugApk `
        -Name "OrexRay-$Release-debug.apk" | Out-Null
    } else {
      $Aapt = Get-AndroidAapt
      $AndroidArtifacts = @(
        @{ Source = 'app-arm64-v8a-release.apk'; Abi = 'arm64-v8a'; AbiOffset = 2000 },
        @{ Source = 'app-armeabi-v7a-release.apk'; Abi = 'armeabi-v7a'; AbiOffset = 1000 },
        @{ Source = 'app-x86_64-release.apk'; Abi = 'x86_64'; AbiOffset = 4000 }
      )
      foreach ($Artifact in $AndroidArtifacts) {
        $Source = Join-Path $RepoRoot "build\app\outputs\flutter-apk\$($Artifact.Source)"
        $Badging = & $Aapt dump badging $Source
        if ($LASTEXITCODE -ne 0) { throw "Could not inspect APK: $Source" }
        $Code = $Artifact.AbiOffset + [int]$Version.BuildNumber
        $ExpectedPackage = "package: name='ru.orex.ray' versionCode='$Code' versionName='$($Version.VersionName)'"
        $ExpectedAbi = "native-code: '$($Artifact.Abi)'"
        if (-not ($Badging | Where-Object { $_.StartsWith($ExpectedPackage) }) -or
            $Badging -notcontains $ExpectedAbi) {
          throw "Unexpected APK metadata in $Source. Expected: $ExpectedPackage, $ExpectedAbi"
        }
      }
      foreach ($Artifact in $AndroidArtifacts) {
        $Source = Join-Path $RepoRoot "build\app\outputs\flutter-apk\$($Artifact.Source)"
        Publish-Artifact `
          -Source $Source `
          -Name "OrexRay-$Release-$($Artifact.Abi).apk" | Out-Null
      }
    }
  }

  if ($Platform -in @('all', 'windows')) {
    Write-Host ''
    Write-Host "=== Windows $Mode ==="
    if ($Mode -eq 'debug') {
      Remove-ArtifactPattern -Pattern "OrexRay-$Release-debug-x64*"
    } else {
      Remove-ArtifactPattern -Pattern "OrexRay-$Release-*-setup.exe"
    }

    $Configuration = if ($Mode -eq 'debug') { 'Debug' } else { 'Release' }
    $WindowsRunnerDir = Join-Path $RepoRoot "build\windows\x64\runner\$Configuration"

    if (-not $ReuseFlutterBuilds) {
      Invoke-NativeCommand -FilePath 'flutter' -ArgumentList (@(
        'build', 'windows', "--$Mode", '--no-pub'
      ) + $VersionArgs)
    } elseif (-not (Test-Path $WindowsRunnerDir)) {
      throw "Reusable Windows build was not found: $WindowsRunnerDir"
    }

    & (Join-Path $RepoRoot 'windows\installer\prepare_xray_core.ps1') `
      -Configuration $Configuration

    if ($Mode -eq 'debug') {
      if (-not (Test-Path (Join-Path $WindowsRunnerDir 'orex_ray.exe'))) {
        throw "Windows debug executable was not found in $WindowsRunnerDir"
      }
      $ZipName = "OrexRay-$Release-debug-x64.zip"
      $ZipPath = Join-Path $OutputDir $ZipName
      Remove-Item -Force -ErrorAction SilentlyContinue $ZipPath
      Compress-Archive -Path (Join-Path $WindowsRunnerDir '*') -DestinationPath $ZipPath -Force
      Write-Host "  $ZipName"
    } else {
      $Iscc = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
      ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
      if (-not $Iscc) {
        throw 'Inno Setup 6 not found. Install it with: winget install --id JRSoftware.InnoSetup -e'
      }

      $VersionInfo = "$($Version.VersionName).$($Version.BuildNumber)"
      $Runner = Get-Item -LiteralPath (Join-Path $WindowsRunnerDir 'orex_ray.exe')
      if ($Runner.VersionInfo.FileVersionRaw.ToString() -ne $VersionInfo) {
        throw "Unexpected Windows executable version. Expected $VersionInfo."
      }
      Invoke-NativeCommand -FilePath $Iscc -ArgumentList @(
        "/DMyAppVersion=$Release",
        "/DMyAppVersionInfo=$VersionInfo",
        'windows\installer\orexray.iss'
      )

      $Installer = Join-Path $RepoRoot "build\windows\x64\installer\OrexRay-Setup-$Release.exe"
      Publish-Artifact `
        -Source $Installer `
        -Name "OrexRay-$Release-x64-setup.exe" | Out-Null
    }
  }

  Write-Host ''
  Write-Host '=== SHA-256 ==='
  $HashFiles = @(
    Get-ChildItem -Path $OutputDir -File |
      Where-Object { $_.Name -ne 'SHA256SUMS.txt' } |
      Sort-Object Name
  )
  $HashLines = foreach ($File in $HashFiles) {
    $Hash = (Get-FileHash -Algorithm SHA256 $File.FullName).Hash.ToLowerInvariant()
    "$Hash  $($File.Name)"
  }
  Set-Content -Encoding ascii -Path (Join-Path $OutputDir 'SHA256SUMS.txt') -Value $HashLines

  Write-Host ''
  Write-Host '========================================'
  Write-Host 'Build completed successfully'
  Write-Host "Artifacts: $OutputDir"
  foreach ($File in $HashFiles) {
    Write-Host "  $($File.Name)"
  }
  Write-Host '  SHA256SUMS.txt'
  Write-Host '========================================'
} finally {
  Pop-Location
}
