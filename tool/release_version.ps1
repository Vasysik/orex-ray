function Get-OrexRayVersion {
  $VersionFile = Join-Path $PSScriptRoot '..\VERSION'
  $Release = (Get-Content -LiteralPath $VersionFile -Raw).Trim()
  $Match = [regex]::Match($Release, '^(?<name>\d+\.\d+\.\d+)\+(?<build>[1-9]\d{0,2})$')
  if (!$Match.Success) {
    throw 'VERSION must contain X.Y.Z+N with an Android build number between 1 and 999.'
  }

  [pscustomobject]@{
    Label = $Release
    VersionName = $Match.Groups['name'].Value
    BuildNumber = $Match.Groups['build'].Value
  }
}
