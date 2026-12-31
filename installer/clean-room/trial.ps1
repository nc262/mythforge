# trial.ps1: runs INSIDE Windows Sandbox and behaves like a new player: run Setup, open the
# game, let it fetch everything. On the way it cuts the line once and closes the game once,
# because a real first evening does. Started by sandbox.ps1; Windows PowerShell 5.1.
if ($env:USERNAME -ne 'WDAGUtilityAccount') { throw 'Only inside Windows Sandbox. Start it with sandbox.ps1.' }
$app = "$env:LOCALAPPDATA\Mythforge"; $save = "$env:APPDATA\Godot\app_userdata\Mythforge"; $exe = "$app\Mythforge.exe"
function Say($s) { $l = "$(Get-Date -Format HH:mm:ss)  $s"; Write-Host $l; Add-Content C:\notes\trial.log $l -Encoding UTF8 }
function Runtime { $k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -EA SilentlyContinue; if ($k) { $k.Version } else { 'none' } }
function Free { [math]::Round((Get-PSDrive C).Free / 1GB, 1) }
function Got { [math]::Round((Get-ChildItem $app, "$save\models" -Recurse -File -EA SilentlyContinue | Measure-Object Length -Sum).Sum / 1GB, 2) }
function Notes { Copy-Item "$save\logs\*" C:\notes -Force -EA SilentlyContinue }
Set-Content C:\notes\trial.log '' -Encoding UTF8

Say "clean PC: Microsoft runtime $(Runtime); Vulkan $(Test-Path $env:SystemRoot\System32\vulkan-1.dll); curl $(Test-Path $env:SystemRoot\System32\curl.exe); free $(Free) GB"
Say "graphics: $((Get-CimInstance Win32_VideoController).Name -join ', ')"
$p = Start-Process C:\setup\Mythforge-Setup.exe '/SILENT /SUPPRESSMSGBOXES /NORESTART /TASKS="desktopicon" /LOG=C:\notes\setup.log' -PassThru -Wait
Say "Setup ended with $($p.ExitCode); Microsoft runtime $(Runtime); game there: $(Test-Path $exe)"
if (-not (Test-Path $exe)) { return }

# The button on the title screen, pressed: this is what the game writes down when it is.
New-Item -ItemType Directory -Force $save | Out-Null
Set-Content "$save\session.cfg" "[settings]`r`n`r`nkit_on=true`r`n" -Encoding ASCII
$game = Start-Process $exe -WorkingDirectory $app -PassThru
Say 'game opened, fetching'

$cut = $false; $closed = $false; $last = -1; $still = 0
while ($true) {
    Start-Sleep 30
    Notes
    $got = Got
    $here = @(Get-ChildItem "$save\models", "$app\baked", "$app\stable-diffusion.cpp", "$app\trellis" -Recurse -File -EA SilentlyContinue | Where-Object Extension -ne '.part')
    $half = @(Get-ChildItem "$save\models", "$app" -Recurse -File -Filter *.part -EA SilentlyContinue)
    Say "$got GB, $($here.Count) files here, on its way: $($half.Name -join ', '); game open: $(-not $game.HasExited); free $(Free) GB"
    if (-not $cut -and $got -gt 2) { Get-Process curl -EA SilentlyContinue | Stop-Process -Force; $cut = $true; Say 'CUT THE LINE' }
    elseif (-not $closed -and $got -gt 4) {
        Stop-Process $game -Force; Start-Sleep 3
        Say "CLOSED THE GAME; its downloader still running: $([bool](Get-Process curl -EA SilentlyContinue))"
        $game = Start-Process $exe -WorkingDirectory $app -PassThru; $closed = $true
    }
    if ((Test-Path "$app\trellis\bin\trellis-cli.exe") -and -not $half) { break }          # the last file of the list
    if ($got -eq $last) { $still++ } else { $still = 0 }; $last = $got
    if ($still -ge 20) { Say 'NOTHING MOVED FOR TEN MINUTES, giving up'; return }
}
Say 'EVERYTHING IS HERE'
Say "worlds: $((Get-ChildItem "$app\baked\*.zip").BaseName -join ', ')"

# Do the two helpers start on a PC like this? The storyteller is tried by playing.
$t = Start-Process "$app\trellis\bin\trellis-cli.exe" '--help' -PassThru -Wait -WindowStyle Hidden -RedirectStandardOutput C:\notes\sculptor.txt -RedirectStandardError C:\notes\sculptor-err.txt
Say ('sculptor --help ended with 0x{0:X8}' -f $t.ExitCode)
$s = Start-Process powershell.exe "-ExecutionPolicy Bypass -File `"$app\scripts\start-image-sdcpp.ps1`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput C:\notes\painter.txt -RedirectStandardError C:\notes\painter-err.txt
$null = $s.WaitForExit(150000)
Say "painter listening: $([bool](Get-NetTCPConnection -LocalPort 8189 -State Listen -EA SilentlyContinue))"
Notes
Say 'DONE. This window can be closed; the clean PC is gone with it. To try the storyteller, play.'
