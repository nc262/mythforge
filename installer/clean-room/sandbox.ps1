# sandbox.ps1: the first install, from nothing, in a throwaway Windows.
#
#   iscc installer\Mythforge-Setup.iss
#   pwsh installer\clean-room\sandbox.ps1
#
# Needs Windows Sandbox (Pro and up), switched on once, by an administrator, and a restart:
#   Enable-WindowsOptionalFeature -Online -All -FeatureName Containers-DisposableClientVM
#
# It downloads 20.6 GB every time: Sandbox forgets everything when its window is closed.
# What happens inside is trial.ps1. It sees Setup, that script and the notes folder, nothing
# else of this PC. The notes: installer\Output\trial\trial.log and the game's own log.
$ErrorActionPreference = 'Stop'
$out = Join-Path (Split-Path -Parent $PSScriptRoot) 'Output'
if (-not (Test-Path "$out\Mythforge-Setup.exe")) { throw 'Build Setup first: iscc installer\Mythforge-Setup.iss' }
if (-not (Test-Path "$env:SystemRoot\System32\WindowsSandbox.exe")) { throw 'Windows Sandbox is switched off. The line to switch it on is at the top of this file.' }
$notes = Join-Path $out 'trial'
New-Item -ItemType Directory -Force $notes | Out-Null
function Folder($from, $to, $readOnly) {
    "<MappedFolder><HostFolder>$([Security.SecurityElement]::Escape($from))</HostFolder><SandboxFolder>$to</SandboxFolder><ReadOnly>$readOnly</ReadOnly></MappedFolder>"
}
@"
<Configuration>
<VGpu>Enable</VGpu><Networking>Enable</Networking><MemoryInMB>14336</MemoryInMB>
<AudioInput>Disable</AudioInput><VideoInput>Disable</VideoInput><ClipboardRedirection>Disable</ClipboardRedirection>
<MappedFolders>
$(Folder $out 'C:\setup' 'true')
$(Folder $PSScriptRoot 'C:\trial' 'true')
$(Folder $notes 'C:\notes' 'false')
</MappedFolders>
<LogonCommand><Command>powershell.exe -ExecutionPolicy Bypass -NoExit -File C:\trial\trial.ps1</Command></LogonCommand>
</Configuration>
"@ | Set-Content "$out\trial.wsb"
Start-Process "$env:SystemRoot\System32\WindowsSandbox.exe" "`"$out\trial.wsb`""
"Started. Notes: $notes\trial.log"
