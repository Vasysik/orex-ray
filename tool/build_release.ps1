param(
  [ValidateSet('all', 'android', 'windows')]
  [string]$Platform = 'all',
  [ValidatePattern('^[1-9]\d*$')]
  [string]$CandidateNumber,
  [switch]$SkipChecks,
  [switch]$ReuseFlutterBuilds
)

$ErrorActionPreference = 'Stop'

& (Join-Path $PSScriptRoot 'build_channel.ps1') -Mode release @PSBoundParameters
