# check-downloads.ps1: can a STRANGER fetch everything the game fetches?
#
# Runs in a throwaway Linux container: no GitHub sign-in, no gh, no cached tokens. On the
# dev box every address works, because the dev box is signed in. On 2026-08-04 the published
# files were wrong while every harness was green, and nothing in the repo could see it.
#
# It asks each address in kit.json for its last 16 bytes: that proves the file is there for
# anybody, is exactly the size the game expects, and can be carried on from the middle.
# It cannot prove the bytes are right (the game checks the SHA-256 of what it gets) or that
# the game runs: there is no Windows and no graphics card in here.
#
#   pwsh installer/clean-room/run.ps1
param([string]$List = '/data/kit.json', [string]$Repo = $env:MF_REPO)
$ProgressPreference = 'SilentlyContinue'
$bad = 0
function Ask([string]$Label, [string]$Url, [int64]$Size) {
    try {
        $range = if ($Size -gt 0) { "bytes=$($Size - 16)-$($Size - 1)" } else { 'bytes=0-15' }
        $r = Invoke-WebRequest -Uri $Url -Headers @{ Range = $range } -MaximumRedirection 10 -TimeoutSec 60 -ErrorAction Stop
        $all = [int64](("$($r.Headers['Content-Range'])" -split '/')[-1])
        if ($r.StatusCode -ne 206) { throw "cannot be carried on from the middle (HTTP $($r.StatusCode))" }
        if ($Size -gt 0 -and $all -ne $Size) { throw "is $all bytes, not $Size" }
        "  ok    {0,-46} {1,8:N0} MB" -f $Label, ($all / 1MB)
    } catch {
        "  FAIL  {0,-46} {1}" -f $Label, $_.Exception.Message
        $script:bad++
    }
}
$parts = Get-Content $List -Raw | ConvertFrom-Json
foreach ($p in $parts) { Ask (Split-Path $p.to -Leaf) $p.url $p.size }
if ($Repo) { Ask 'Mythforge-Setup.exe (the latest release)' "https://github.com/$Repo/releases/latest/download/Mythforge-Setup.exe" 0 }
if ($bad) { "CLEAN-ROOM FAILED: $bad cannot be fetched by a stranger."; exit 1 }
"CLEAN-ROOM OK: all $($parts.Count) files, {0:N1} GB" -f (($parts | Measure-Object size -Sum).Sum / 1e9)
