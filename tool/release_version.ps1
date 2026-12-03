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

function Get-OrexRayBuildRevision {
  $RepoRoot = Split-Path -Parent $PSScriptRoot
  $Commit = git -C $RepoRoot rev-parse --verify HEAD
  if ($LASTEXITCODE -ne 0 -or $Commit -cnotmatch '^[0-9a-f]{40}$') {
    throw 'Could not resolve the Git commit for this build.'
  }

  $Changes = git -C $RepoRoot status --porcelain
  if ($LASTEXITCODE -ne 0) { throw 'Could not determine whether the checkout is clean.' }
  if ($Changes) { return "$Commit-dirty" }
  return $Commit
}
