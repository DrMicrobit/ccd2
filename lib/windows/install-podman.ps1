<#
.SYNOPSIS
  Installs WSL and podman on Windows and creates the default podman machine for ccd.

.DESCRIPTION
  Run it from a normal terminal, not as administrator: the podman machine belongs to the account
  that creates it, and on many company laptops an administrator terminal runs as another
  account. The script refuses an elevated shell. Only the WSL installation asks for
  administrator rights (UAC); winget asks by itself if the podman installer needs them.

  Every step first checks what is already there and skips what is done, so the script can be run
  again at any time. After WSL was installed, Windows must be restarted: the script then ends
  with exit code 3010 (easy-install.ps1 tells it from a finished run by it); run it again after
  the restart to finish.

  Steps: a check of this computer's network (proxy variables; the LLM gateway of
  ANTHROPIC_BASE_URL in site\site.conf, if set), WSL with the Virtual Machine Platform
  feature and a running hypervisor (wsl --install --no-distribution --web-download), podman
  (winget, RedHat.Podman), the machine podman-machine-default with user-mode networking (traffic
  goes through a Windows process, so it works where WSL's NAT network has no internet, e.g.
  behind VPN clients), start, and a test: pull an image, run it with --userns=keep-id. If the
  pull fails, it lists the likely causes and their fixes.

  Start it with:
    powershell -ExecutionPolicy Bypass -File .\lib\windows\install-podman.ps1

  The machine's memory is not managed yet. On WSL it is set for all distros in
  %USERPROFILE%\.wslconfig ([wsl2] memory=), not per podman machine.

.PARAMETER PodmanVersion
  Install this podman version with winget (default: the newest). An installed podman is kept.

.PARAMETER SkipTest
  Do not run the test container at the end.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\lib\windows\install-podman.ps1 -WhatIf
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
  Justification = 'Interactive installer: status lines for the person running it')]
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string] $PodmanVersion,
  [switch] $SkipTest
)

# ccd.ps1 is dot-sourced for its site helpers (it does not run its main then). It sets
# StrictMode and $ErrorActionPreference, so this script sets its own after it.
. (Join-Path $PSScriptRoot 'ccd.ps1')

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$MachineName = 'podman-machine-default'
# Exit code when Windows must be restarted before the script can go on (as the Windows installer's
# ERROR_SUCCESS_REBOOT_REQUIRED)
$RestartExitCode = 3010
$MinPodman = [version] '5.0'
$TestImage = 'docker.io/library/debian:trixie-slim'
# Result of the gateway check, for the hints if the test fails ('' = not checked)
$script:GatewayProblem = ''

function Write-Step {
  param([string] $Text)
  Write-Host ''
  Write-Host "== $Text" -ForegroundColor Cyan
}

function Exit-WithError {
  param([string] $Text)
  Write-Host "ERROR: $Text" -ForegroundColor Red
  exit 1
}

# Runs a native command; returns its output lines and sets $script:NativeExit
function Invoke-Native {
  param([string] $Command, [string[]] $Arguments)
  # Windows PowerShell 5.1 turns stderr lines into errors under 'Stop'
  $ErrorActionPreference = 'Continue'
  $script:NativeExit = 0
  $output = $null
  try {
    $output = & $Command @Arguments 2>&1
    $script:NativeExit = $LASTEXITCODE
  } catch {
    $script:NativeExit = 1
    $output = $_.Exception.Message
  }
  return @($output | ForEach-Object { "$_" })
}

function Sync-SessionPath {
  $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
  $user = [Environment]::GetEnvironmentVariable('Path', 'User')
  $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

# The client version from 'podman --version' ("podman version 5.4.1"), or $null; the output is
# kept in $script:PodmanVersionOutput. Not 'podman version': on Windows it also asks the machine
# for its version and fails while there is no running machine.
function Get-PodmanVersion {
  $out = Invoke-Native 'podman' @('--version')
  $script:PodmanVersionOutput = $out -join ' '
  if ($script:NativeExit -ne 0) { return $null }
  if ($script:PodmanVersionOutput -notmatch 'version\s+(\d+\.\d+(\.\d+)?)') { return $null }
  return [version] $Matches[1]
}

# The machine as an object from 'podman machine inspect', or $null if there is none. stdout
# only: a warning on stderr would break the JSON.
function Get-Machine {
  $ErrorActionPreference = 'Continue'
  $out = & podman machine inspect $MachineName 2>$null
  if ($LASTEXITCODE -ne 0 -or -not $out) { return $null }
  try {
    $parsed = ($out -join "`n") | ConvertFrom-Json
  } catch {
    Exit-WithError "Cannot read the output of podman machine inspect ${MachineName}: $($_.Exception.Message)"
  }
  return @($parsed)[0]
}

# $true / $false if the machine reports UserModeNetworking, $null if it does not (podman
# versions differ)
function Get-UserModeNetworking {
  param([object] $Machine)
  $p = $Machine.PSObject.Properties['UserModeNetworking']
  if (-not $p) { return $null }
  return [bool] $p.Value
}

# The host proxy variables (podman passes them into the machine when it starts)
function Get-ProxyVariable {
  return @(Get-ChildItem Env: | Where-Object { $_.Name -match '^(https?|all|no)_proxy$' } |
      ForEach-Object { $_.Name })
}

# ---------------------------------------------------------------- 1. preflight
function Assert-Windows {
  Write-Step 'Checking Windows'
  $os = [Environment]::OSVersion.Version
  if ($os.Major -lt 10 -or ($os.Major -eq 10 -and $os.Build -lt 19041)) {
    Exit-WithError "Windows 10 version 2004 (build 19041) or newer is needed, this is $os."
  }
  if (-not [Environment]::Is64BitOperatingSystem) {
    Exit-WithError 'A 64-bit Windows is needed.'
  }
  $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Exit-WithError ('This terminal runs as administrator: the podman machine would belong to this ' +
      "account, which may not be yours.`n       Run the script from a normal terminal; it asks for " +
      'administrator rights where needed.')
  }
  Write-Host "Windows $os, 64-bit: ok"
}

# Warnings only: what would break the machine's network later, and whether this computer reaches
# the LLM gateway (ANTHROPIC_BASE_URL in site\site.conf)
function Test-HostNetwork {
  Write-Step 'Network (this computer)'
  $vars = @(Get-ProxyVariable)
  if ($vars.Count -gt 0) {
    Write-Host "Warning: $($vars -join ', ') set. podman passes them into the machine; a proxy that" -ForegroundColor Yellow
    Write-Host '  needs Windows sign-on then answers every download with 407. If the test fails, remove' -ForegroundColor Yellow
    Write-Host '  them (user environment variables), open a new terminal and run this script again.' -ForegroundColor Yellow
  }
  $envs = @(Read-Site | Where-Object { (Get-ConfKey $_) -ceq 'env' } | ForEach-Object { Get-ConfRaw $_ })
  $url = Get-EnvValue $envs 'ANTHROPIC_BASE_URL'
  $uri = $null
  if (-not $url -or -not [Uri]::TryCreate($url, [UriKind]::Absolute, [ref] $uri)) {
    Write-Host 'No ANTHROPIC_BASE_URL in site\site.conf: gateway check skipped.'
    return
  }
  $gw = $uri.Host
  try {
    $null = [Net.Dns]::GetHostAddresses($gw)
  } catch {
    $script:GatewayProblem = "this computer cannot resolve the gateway $gw either: connect to the company network or VPN"
    Write-Host "Warning: $script:GatewayProblem (Claude Code needs it)." -ForegroundColor Yellow
    return
  }
  $client = New-Object Net.Sockets.TcpClient
  try {
    $ok = $client.ConnectAsync($gw, $uri.Port).Wait(5000)
  } catch {
    $ok = $false
  } finally {
    $client.Dispose()
  }
  if (-not $ok) {
    $script:GatewayProblem = "this computer resolves the gateway $gw but cannot connect to port $($uri.Port): check the VPN"
    Write-Host "Warning: $script:GatewayProblem (Claude Code needs it)." -ForegroundColor Yellow
    return
  }
  Write-Host "Gateway $gw reachable."
}

# ---------------------------------------------------------------------- 2. WSL
# Whether the Windows feature Virtual Machine Platform is enabled, $null if it cannot be read.
# WSL 2 runs its VMs on it; 'wsl --version' works without it.
function Test-VirtualMachinePlatform {
  [OutputType([object])]
  param()
  try {
    $feature = Get-CimInstance -ClassName Win32_OptionalFeature -Filter "Name='VirtualMachinePlatform'"
  } catch {
    return $null
  }
  if (-not $feature) { return $false }
  return ($feature.InstallState -eq 1)
}

# Stops unless the hypervisor runs: with Virtual Machine Platform enabled it is missing if
# virtualisation is off in the firmware, hypervisorlaunchtype is off or Windows was not restarted
function Assert-Hypervisor {
  $system = Get-CimInstance -ClassName Win32_ComputerSystem
  if ($system.HypervisorPresent) {
    Write-Host 'Hypervisor is running.'
    return
  }
  $firmware = @(Get-CimInstance -ClassName Win32_Processor | Where-Object { -not $_.VirtualizationFirmwareEnabled })
  Write-Host 'The Windows hypervisor is not running, WSL 2 (and so podman) cannot start VMs.' -ForegroundColor Red
  Write-Host '- If Virtual Machine Platform was enabled just now: restart Windows and run this script again.'
  if ($firmware.Count -gt 0) {
    Write-Host '- Virtualisation is off in the firmware: enable Intel VT-x / AMD-V (SVM) in the BIOS/UEFI'
    Write-Host '  setup (Task Manager > Performance > CPU then shows "Virtualization: Enabled").'
  }
  Write-Host '- If this Windows runs in a VM: enable nested virtualisation in its hypervisor.'
  Write-Host '- In an administrator shell, "bcdedit /enum {current}" must not show hypervisorlaunchtype Off'
  Write-Host '  (fix: bcdedit /set hypervisorlaunchtype auto, then restart).'
  Write-Host '  More: https://aka.ms/enablevirtualization'
  Exit-WithError 'No hypervisor.'
}

# Returns $false if WSL or Virtual Machine Platform was installed just now: Windows must be
# restarted before going on
function Install-Wsl {
  [CmdletBinding(SupportsShouldProcess = $true)]
  [OutputType([bool])]
  param()
  Write-Step 'WSL'
  $null = Invoke-Native 'wsl.exe' @('--version')
  $hasWsl = ($script:NativeExit -eq 0)
  # $null (unknown) counts as enabled: Assert-Hypervisor still catches a missing platform
  $hasPlatform = ((Test-VirtualMachinePlatform) -ne $false)
  if ($hasWsl -and $hasPlatform) {
    Write-Host 'WSL and Virtual Machine Platform are installed.'
    Assert-Hypervisor
    return $true
  }
  $what = if ($hasWsl) { 'Enable Virtual Machine Platform' } else { 'Install WSL' }
  # --web-download: WSL from GitHub, not from the Microsoft Store (often blocked on managed PCs)
  $wslArgs = @('--install', '--no-distribution', '--web-download')
  if ($PSCmdlet.ShouldProcess('Windows', "$what (wsl $($wslArgs -join ' '), as administrator)")) {
    Write-Host "$what; confirm the administrator prompt ..."
    try {
      $proc = Start-Process -FilePath 'wsl.exe' -ArgumentList $wslArgs -Verb RunAs -Wait -PassThru
    } catch {
      Exit-WithError ("The administrator prompt was cancelled or refused ($($_.Exception.Message)).`n" +
        '       Installing WSL needs administrator rights once: get them, then run this script again.')
    }
    # 3010 and 1641: done, restart required
    if (@(0, 3010, 1641) -notcontains $proc.ExitCode) {
      Exit-WithError "wsl --install failed (exit code $($proc.ExitCode)). If it asks for a restart, restart Windows and run this script again."
    }
    Write-Host ''
    Write-Host 'Done. Restart Windows, then run this script again.' -ForegroundColor Green
    Write-Host 'If WSL still reports Virtual Machine Platform as missing, enable it in an administrator shell:'
    Write-Host '  dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart'
    return $false
  }
  Write-Host '(WhatIf: the script would stop here until Windows is restarted.)'
  return $true
}

# ------------------------------------------------------------------- 3. podman
function Install-Podman {
  [CmdletBinding(SupportsShouldProcess = $true)]
  param([string] $PodmanVersion)
  Write-Step 'podman'
  # The calling terminal may predate an earlier podman install: read PATH from the registry
  Sync-SessionPath
  if (Get-Command podman -ErrorAction SilentlyContinue) {
    Write-Host 'podman is installed.'
    return
  }
  $otherWay = ('Install podman another way (your company software portal, or the installer ' +
    'podman-<version>-setup.exe from https://github.com/containers/podman/releases), then run this script again.')
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Exit-WithError "winget not found. $otherWay"
  }
  $wingetArgs = @('install', '--id', 'RedHat.Podman', '--exact', '--source', 'winget',
    '--accept-package-agreements', '--accept-source-agreements')
  if ($PodmanVersion) { $wingetArgs += @('--version', $PodmanVersion) }
  if ($PSCmdlet.ShouldProcess('RedHat.Podman', "winget $($wingetArgs -join ' ')")) {
    & winget @wingetArgs
    # Already installed: 0x8A15002B (no applicable update), 0x8A150061 (package already installed)
    if (@(0, -1978335189, -1978335135) -notcontains $LASTEXITCODE) {
      Exit-WithError "winget install failed (exit code $LASTEXITCODE). $otherWay"
    }
    Sync-SessionPath
    if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
      Exit-WithError 'podman is installed (winget) but podman.exe is not on PATH. Open a new terminal and run this script again.'
    }
  }
}

# The installed podman version, checked against $MinPodman; $null if podman is not installed
# (only possible with -WhatIf: Install-Podman stops otherwise)
function Assert-PodmanVersion {
  if (-not (Get-Command podman -ErrorAction SilentlyContinue)) { return $null }
  $version = Get-PodmanVersion
  if (-not $version) {
    Exit-WithError "Could not read the podman version (podman --version): $script:PodmanVersionOutput"
  }
  if ($version -lt $MinPodman) {
    Exit-WithError "podman $version is too old, $MinPodman or newer is needed (winget upgrade RedHat.Podman)."
  }
  Write-Host "podman $version"
  return $version
}

# For -WhatIf without podman: the machine steps that would follow
function Show-PlannedMachineStep {
  Write-Host '(WhatIf: podman is not installed, so the machine steps are only listed.)'
  Write-Host "Would run: podman machine init --user-mode-networking $MachineName"
  Write-Host "Would run: podman machine start $MachineName"
}

# ------------------------------------------------------------------ 4. machine
# Creates the machine with user-mode networking, or switches an existing one that reports NAT.
# Returns nothing: the podman output must reach the screen, not the caller.
function Initialize-Machine {
  [CmdletBinding(SupportsShouldProcess = $true)]
  param()
  Write-Step "Machine $MachineName"
  $machine = Get-Machine
  if (-not $machine) {
    $initArgs = @('machine', 'init', '--user-mode-networking', $MachineName)
    if ($PSCmdlet.ShouldProcess($MachineName, "podman $($initArgs -join ' ')")) {
      Write-Host 'Creating the machine (downloads the machine image once, takes a few minutes) ...'
      & podman @initArgs
      if ($LASTEXITCODE -ne 0) {
        Exit-WithError "podman machine init failed (exit code $LASTEXITCODE). If WSL was installed just now, restart Windows first."
      }
    }
    return
  }
  $userMode = Get-UserModeNetworking $machine
  if ($null -eq $userMode) {
    # Not reported: leave the machine alone, the test shows whether it has a network
    Write-Host 'Machine exists; podman does not report its networking (the test checks it).'
    return
  }
  if ($userMode) {
    Write-Host 'Machine exists, user-mode networking.'
    return
  }
  if ($PSCmdlet.ShouldProcess($MachineName, 'Stop the machine and switch it to user-mode networking')) {
    Write-Host "The machine uses WSL's NAT network; switching it to user-mode networking ..."
    if ("$($machine.State)" -eq 'running') {
      & podman machine stop $MachineName
      if ($LASTEXITCODE -ne 0) { Exit-WithError 'podman machine stop failed.' }
    }
    & podman machine set --user-mode-networking $MachineName
    if ($LASTEXITCODE -ne 0) { Exit-WithError 'podman machine set --user-mode-networking failed.' }
  }
}

function Start-Machine {
  [CmdletBinding(SupportsShouldProcess = $true)]
  param()
  $machine = Get-Machine
  if (-not $machine) { return }  # only with -WhatIf: the machine was not created
  if ("$($machine.State)" -eq 'running') {
    Write-Host 'Machine is running.'
    return
  }
  if ($PSCmdlet.ShouldProcess($MachineName, 'podman machine start')) {
    & podman machine start $MachineName
    if ($LASTEXITCODE -ne 0) { Exit-WithError 'podman machine start failed.' }
  }
}

# --------------------------------------------------------------------- 5. test
# Likely causes when the machine cannot download, most likely first
function Show-NetworkHint {
  Write-Host ''
  Write-Host 'The podman machine cannot download. Likely causes and fixes:' -ForegroundColor Yellow
  $machine = Get-Machine
  $userMode = if ($machine) { Get-UserModeNetworking $machine } else { $null }
  if ($userMode -ne $true) {
    $state = if ($null -eq $userMode) { 'podman does not report it' } else { 'it does not' }
    Write-Host "- The machine must use user-mode networking ($state): WSL's NAT network has no internet"
    Write-Host '  on many company networks. Recreate it (deletes its containers, images and volumes):'
    Write-Host "  podman machine rm -f $MachineName, then run this script again."
  }
  Write-Host '- The VPN was connected or disconnected, or Windows slept, since the machine started:'
  Write-Host "  podman machine stop $MachineName; podman machine start $MachineName"
  if ($script:GatewayProblem) {
    Write-Host "- Not on the company network? Above, $script:GatewayProblem."
  }
  $vars = @(Get-ProxyVariable)
  if ($vars.Count -gt 0) {
    Write-Host "- Set on this computer: $($vars -join ', '). podman passes proxy variables into the machine."
    Write-Host '  Remove them, open a new terminal, restart the machine (proxy= in site\site.conf is only'
    Write-Host '  for prepare-offline.ps1).'
  }
  $wslconfig = Join-Path $env:USERPROFILE '.wslconfig'
  if ((Test-Path -LiteralPath $wslconfig -PathType Leaf) -and
    ((Get-Content -LiteralPath $wslconfig -Raw) -match '(?im)^\s*networkingMode\s*=\s*(\S+)')) {
    Write-Host "- $wslconfig sets networkingMode=$($Matches[1]): remove that line, then wsl --shutdown"
    Write-Host '  and podman machine start (WSL then uses its default network, which podman expects).'
  }
  Write-Host '- Details: lib\windows\test-build-network.ps1 tests downloads from containers, image builds'
  Write-Host '  and this computer.'
  Write-Host 'Then run this script again: finished steps are skipped.'
}

function Test-Container {
  Write-Step 'Test'
  $null = Invoke-Native 'podman' @('info')
  if ($script:NativeExit -ne 0) {
    Exit-WithError "podman info failed: the machine is not reachable. Try: podman machine stop $MachineName; podman machine start $MachineName"
  }
  Write-Host "Pulling $TestImage ..."
  & podman pull $TestImage
  if ($LASTEXITCODE -ne 0) {
    Show-NetworkHint
    Exit-WithError "podman pull $TestImage failed."
  }
  Write-Host 'Running a test container with --userns=keep-id. The first keep-id start can take a few'
  Write-Host 'minutes ...'
  $out = Invoke-Native 'podman' @('run', '--rm', '--userns=keep-id:uid=1000,gid=1000', $TestImage, 'id', '-u')
  if ($script:NativeExit -ne 0) { Exit-WithError "Test container failed: $($out -join ' ')" }
  $uid = ($out | Select-Object -Last 1).Trim()
  if ($uid -ne '1000') { Exit-WithError "Test container runs as uid $uid, expected 1000." }
  Write-Host 'Test container: ok (uid 1000)'
}

# ------------------------------------------------------------------ 6. summary
function Show-Summary {
  param([version] $PodmanVersion)
  Write-Step 'Done'
  $machine = Get-Machine
  $userMode = if ($machine) { Get-UserModeNetworking $machine } else { $null }
  $networking = if ($userMode) { 'user-mode' } elseif ($null -eq $userMode) { 'not reported by podman' } else { 'NAT' }
  Write-Host "podman      : $PodmanVersion"
  Write-Host "Machine     : $MachineName"
  Write-Host "Networking  : $networking"
  Write-Host 'Memory      : not managed by this script yet (WSL: %USERPROFILE%\.wslconfig)'
  Write-Host ''
  Write-Host 'Next steps (docs\windows.md):'
  Write-Host "  $(Join-Path $script:BinDir 'ccd.cmd') install    (puts ccd on your PATH; then open a new terminal)"
  Write-Host "  $(Join-Path $script:WindowsDir 'prepare-offline.ps1')    (Claude Code, CA certificates of a TLS-inspecting proxy)"
  Write-Host ''
  Write-Host "After a restart of Windows: podman machine start $MachineName"
}

# --------------------------------------------------------------------- main
# -WhatIf and -Confirm reach the steps through $WhatIfPreference and $ConfirmPreference
function Main {
  param([string] $PodmanVersion, [switch] $SkipTest)
  Assert-Windows
  Test-HostNetwork
  if (-not (Install-Wsl)) { exit $RestartExitCode }
  Install-Podman -PodmanVersion $PodmanVersion
  $version = Assert-PodmanVersion
  if (-not $version) {
    Show-PlannedMachineStep
    return
  }
  Initialize-Machine
  Start-Machine
  if (-not $SkipTest -and -not $WhatIfPreference) { Test-Container }
  Show-Summary -PodmanVersion $version
}

Main -PodmanVersion $PodmanVersion -SkipTest:$SkipTest
