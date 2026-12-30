# run.ps1: the clean-room check, in a throwaway container.
#
#   pwsh installer\clean-room\run.ps1             the files the game fetches
#   pwsh installer\clean-room\run.ps1 -Release    + Setup in the latest release
#
# The container is the point: it has no GitHub credentials and no session, so it fetches
# these addresses exactly the way a stranger's PC will.
param(
    [switch]$Release,
    [string]$Repo = 'nc262/mythforge',
    [string]$Image = 'mcr.microsoft.com/powershell:latest'
)
$ErrorActionPreference = 'Stop'
$data = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'godot\data'
docker run --rm -e "MF_REPO=$(if ($Release) { $Repo })" `
    -v "${PSScriptRoot}:/clean-room:ro" -v "${data}:/data:ro" `
    $Image pwsh -NoProfile -File /clean-room/check-downloads.ps1
exit $LASTEXITCODE
