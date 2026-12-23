<#
.SYNOPSIS
  Brings ccd2 to a runnable state on a Windows computer from a site package: site settings,
  PATH, WSL and podman, offline preparation, images. See docs\windows.md ("Easy Install").

.DESCRIPTION
  A site package holds the site settings of one site:
    <ccd2>\<NAME>\site\site.conf and <ccd2>\<NAME>\site\firewall\*.conf
        a package made for a company or team (git-ignored, see -NewSite)
    <ccd2>\site.examples\<name>\site.conf and ...\firewall\*.conf
        an example site; "home" works as it is
  A package with a TEMPLATE file (site.examples\company) has no usable values: it is refused,
  -NewSite copies it into a new package to fill in.

  Steps, each skipped when it is already done, so the script can be run again at any time (after
  the restart Windows needs once WSL is installed, and after unpacking a newer ccd2):
    1. checks: not as administrator, not from a temporary folder (a file opened inside a zip) or
       OneDrive, the image files have LF line endings; unblocks the ccd2 files (downloaded zip)
    2. checks the package: site.conf and firewall profiles parse, firewall= and profiles= name
       existing ones, no CR, no placeholder hosts (example.com)
    3. copies it to site\ and records which package and content it copied
       (site\.easy-install). A different site\ is replaced if it is that untouched copy of the
       same package (an update); otherwise (changed by hand, another package, or not copied by
       the easy install) the script stops, unless -Force: then it is deleted and replaced
    4. puts bin\ on the user PATH (ccd install)
    5. install-podman.ps1 (WSL, podman, the podman machine)
    6. prepare-offline.ps1 (Claude Code, CA certificates, kit downloads, base images)
    7. ccd build for the profiles of profiles= in site.conf (default claude-minimal), unless -NoBuild
  The output is also written to %LOCALAPPDATA%\ccd2\easy-install.log.

  A site package <NAME> is usually started by <name>_easyinstall.cmd next to lib\ (written by
  -NewSite): double-click it. Otherwise, from a normal terminal (not as administrator):
    powershell -ExecutionPolicy Bypass -File .\lib\windows\easy-install.ps1 home

  -NewSite <NAME> [-From <example>] (for whoever prepares a package) copies
  site.examples\<example> (default company) to <NAME>\site\, without its TEMPLATE file, writes
  <name>_easyinstall.cmd and prints what to fill in. Both must stay out of git.

.PARAMETER Site     Site package: a directory <NAME>\ next to lib\, or a directory of
                    site.examples\ (default: home)
.PARAMETER Force    Replace a different site\ (its contents are deleted)
.PARAMETER NoBuild  Do not build the images (the first ccd start builds them)
.PARAMETER NewSite  Create the site package <NAME> from an example (nothing is installed)
.PARAMETER From     Example of site.examples\ for -NewSite (default: company)

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\lib\windows\easy-install.ps1 home
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\lib\windows\easy-install.ps1 -NewSite ACME
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
  Justification = 'Interactive installer: status lines for the person running it')]
[CmdletBinding(DefaultParameterSetName = 'Install')]
param(
  [Parameter(Position = 0, ParameterSetName = 'Install')] [string] $Site = 'home',
  [Parameter(ParameterSetName = 'Install')] [switch] $Force,
  [Parameter(ParameterSetName = 'Install')] [switch] $NoBuild,
  [Parameter(Mandatory = $true, ParameterSetName = 'NewSite')] [string] $NewSite,
  [Parameter(ParameterSetName = 'NewSite')] [string] $From = 'company'
)

# ccd.ps1 is dot-sourced for its config, site and PATH helpers (it does not run its main then);
# its script-scope variables share this script's namespace
. (Join-Path $PSScriptRoot 'ccd.ps1')

# Exit code of install-podman.ps1 when Windows must be restarted before it can go on
$script:RestartExitCode = 3010
# Directories next to lib\ that are never a site package
$script:ReservedPackageNames = @('bin', 'lib', 'docs', 'site', 'site.examples')
# A site package with this file is an example to copy (-NewSite), not to install
$script:TemplateMarker = 'TEMPLATE'
$script:ExamplesDir = 'site.examples'
$script:ShimSuffix = '_easyinstall.cmd'
# In site\: which package the easy install copied there, and the fingerprint of what it copied
$script:SiteRecord = '.easy-install'
$script:PlaceholderHost = 'example.com'

# Die and Warn of ccd.ps1 (also for its functions called here), through the host instead of
# stderr: the log (Start-Transcript) records only what goes through the host
function Die {
  param([string] $Message, [string[]] $More = @())
  Write-Host "Error: $Message" -ForegroundColor Red
  foreach ($l in $More) { Write-Host $l }
  exit 1
}

function Warn([string] $Message) {
  Write-Host "Warning: $Message" -ForegroundColor Yellow
}

function Write-Step([string] $Text) {
  Write-Host ''
  Write-Host "== $Text" -ForegroundColor Cyan
}

# Names of the site packages under $Root: <NAME>\ with site\site.conf, and site.examples\<name>\
function Get-SitePackageName([string] $Root) {
  $names = New-Object System.Collections.Generic.List[string]
  foreach ($d in @(Get-ChildItem -LiteralPath $Root -Directory | Sort-Object Name)) {
    if ($script:ReservedPackageNames -contains $d.Name -or $d.Name.StartsWith('.')) { continue }
    if (Test-Path -LiteralPath (Join-Path $d.FullName 'site\site.conf') -PathType Leaf) { $names.Add($d.Name) }
  }
  $ex = Join-Path $Root $script:ExamplesDir
  if (Test-Path -LiteralPath $ex -PathType Container) {
    foreach ($d in @(Get-ChildItem -LiteralPath $ex -Directory | Sort-Object Name)) {
      $n = $d.Name
      if (Test-Path -LiteralPath (Join-Path $d.FullName $script:TemplateMarker) -PathType Leaf) { $n += ' (template)' }
      $names.Add($n)
    }
  }
  return $names.ToArray()
}

function Assert-PackageName([string] $Name, [string] $What) {
  if ($Name -cnotmatch '^[A-Za-z0-9][A-Za-z0-9_-]*$') {
    Die "$What expects a name of letters, digits, '_' and '-', got '$Name'"
  }
  if ($script:ReservedPackageNames -contains $Name) {
    Die "'$Name' is a directory of ccd2 itself, not a site package"
  }
}

# The site package $Name under $Root: Dir (the package), SiteDir (holds site.conf), Kind
# (package or example). Dies if it is missing or both kinds exist.
function Resolve-SitePackage([string] $Root, [string] $Name) {
  Assert-PackageName $Name 'site package'
  $top = Join-Path $Root $Name
  $example = Join-Path (Join-Path $Root $script:ExamplesDir) $Name
  $hasTop = Test-Path -LiteralPath $top -PathType Container
  $hasExample = Test-Path -LiteralPath $example -PathType Container
  if ($hasTop -and $hasExample) {
    Die "site package '$Name' is ambiguous: both $top and $example exist" @(
      "Rename $top.")
  }
  if ($hasTop) {
    $siteDir = Join-Path $top 'site'
    if (-not (Test-Path -LiteralPath $siteDir -PathType Container)) {
      Die "$top is no site package: it has no site\ directory" @(
        "A site package holds site\site.conf and site\firewall\*.conf.")
    }
    return [pscustomobject]@{ Name = $Name; Dir = $top; SiteDir = $siteDir; Kind = 'package' }
  }
  if ($hasExample) {
    return [pscustomobject]@{ Name = $Name; Dir = $example; SiteDir = $example; Kind = 'example' }
  }
  $known = @(Get-SitePackageName $Root)
  Die "no site package '$Name'" @(
    "Site packages: $(if ($known.Count -gt 0) { $known -join ', ' } else { 'none' })",
    "A site package is $Root\<NAME>\site\ or $Root\$($script:ExamplesDir)\<name>\.")
}

# Files of $Dir with a CR (Windows line ending), dotfiles skipped as by the image fingerprints
function Find-CrFile([string[]] $Dirs) {
  $found = New-Object System.Collections.Generic.List[string]
  foreach ($d in $Dirs) {
    if (-not (Test-Path -LiteralPath $d -PathType Container)) { continue }
    foreach ($f in @(Get-ChildItem -LiteralPath $d -Recurse -File -Force | Where-Object { -not $_.Name.StartsWith('.') })) {
      if ([Array]::IndexOf([System.IO.File]::ReadAllBytes($f.FullName), [byte]13) -ge 0) { $found.Add($f.FullName) }
    }
  }
  return $found.ToArray()
}

function Assert-NoCr([string[]] $Dirs, [string] $What) {
  $cr = @(Find-CrFile $Dirs)
  if ($cr.Count -eq 0) { return }
  $more = @($cr | Select-Object -First 5)
  if ($cr.Count -gt 5) { $more += "... ($($cr.Count) files)" }
  Die "$What has files with Windows line endings (CR)" ($more + @(
      'Take the ccd2 files again without CRLF conversion (e.g. the zip as it was handed out, or',
      'a git checkout with core.autocrlf=false), or convert these files to LF.'))
}

# Uncommented lines of the files of $Dir that still name the placeholder host of the examples
function Find-PlaceholderLine([string] $Dir) {
  $found = New-Object System.Collections.Generic.List[string]
  foreach ($f in @(Get-ChildItem -LiteralPath $Dir -Recurse -File -Filter '*.conf')) {
    $n = 0
    foreach ($raw in [System.IO.File]::ReadAllLines($f.FullName, $script:Utf8NoBom)) {
      $n++
      $line = Trim-Space $raw
      if ($line -eq '' -or $line.StartsWith('#')) { continue }
      if ($line.IndexOf($script:PlaceholderHost, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        $found.Add("$($f.FullName):${n}: $line")
      }
    }
  }
  return $found.ToArray()
}

# Checks the package (dies on the first problem); returns the lines of its site.conf
function Test-SitePackage([object] $Package) {
  $siteDir = $Package.SiteDir
  if (Test-Path -LiteralPath (Join-Path $siteDir $script:TemplateMarker) -PathType Leaf) {
    Die "site package '$($Package.Name)' is a template: its values are examples, not yours" @(
      "Make your own package from it, fill it in, then install that:",
      "  powershell -ExecutionPolicy Bypass -File $(Join-Path $script:WindowsDir 'easy-install.ps1') -NewSite <NAME> -From $($Package.Name)")
  }
  $conf = Join-Path $siteDir 'site.conf'
  if (-not (Test-Path -LiteralPath $conf -PathType Leaf)) { Die "site package '$($Package.Name)' has no $conf" }
  $fwDir = Join-Path $siteDir 'firewall'
  $fwNames = @(Get-FirewallNames $fwDir)
  if ($fwNames.Count -eq 0) {
    Die "site package '$($Package.Name)' has no firewall profiles ($fwDir\*.conf)" @(
      'Examples: site.examples\home\firewall\, site.examples\company\firewall\.')
  }
  Assert-NoCr @($siteDir) "site package '$($Package.Name)'"
  $lines = @(Read-Conf $conf $script:SiteKeys)
  foreach ($n in $fwNames) { [void](Read-FirewallProfile (Join-Path $fwDir "$n.conf")) }
  $fw = Get-ConfValue $lines 'firewall'
  if ($fw -ne '' -and $fw -cne 'off') {
    if ($fwNames -cnotcontains $fw) {
      Die "${conf}: firewall=$fw names no profile of $fwDir" @("Profiles there: $($fwNames -join ' ')")
    }
    $policy = (Read-FirewallProfile (Join-Path $fwDir "$fw.conf")).Lines
    $envValues = @($lines | Where-Object { (Get-ConfKey $_) -ceq 'env' } | ForEach-Object { Get-ConfRaw $_ })
    if ((Get-ConfValue $policy 'allow-gateway') -ceq 'yes' -and (Get-EnvValue $envValues 'ANTHROPIC_BASE_URL') -eq '') {
      Die "${conf}: firewall profile '$fw' allows the LLM gateway (allow-gateway=yes), but no env=ANTHROPIC_BASE_URL=<url> is set"
    }
  }
  foreach ($p in @(Get-SiteProfileName $lines)) { Assert-Named 'profile' $p }
  $placeholders = @(Find-PlaceholderLine $siteDir)
  if ($placeholders.Count -gt 0) {
    Die "site package '$($Package.Name)' still names the placeholder host $($script:PlaceholderHost)" ($placeholders +
      @('Fill in the values of your site.'))
  }
  return $lines
}

# The profiles to prepare and build: profiles= of site.conf, else the default profile
function Get-SiteProfileName([string[]] $SiteLines) {
  $p = @(Get-ConfWords $SiteLines 'profiles')
  if ($p.Count -eq 0) { return @($script:DefaultProfile) }
  return $p
}

# Relative paths of all files under $Dir but the record of the easy install, sorted
function Get-RelativeFilePath([string] $Dir) {
  if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return @() }
  $full = (Resolve-Path -LiteralPath $Dir).ProviderPath.TrimEnd('\', '/')
  [string[]]$rel = @(Get-ChildItem -LiteralPath $full -Recurse -File -Force |
    ForEach-Object { $_.FullName.Substring($full.Length + 1) } |
    Where-Object { $_ -cne $script:SiteRecord })
  [Array]::Sort($rel, [StringComparer]::OrdinalIgnoreCase)
  return $rel
}

# How the files of $Dst differ from $Src: "only in <label>: <file>", "differs: <file>"; none if
# they are the same
function Compare-SiteDir([string] $Src, [string] $Dst, [string] $SrcLabel, [string] $DstLabel) {
  $srcFiles = @(Get-RelativeFilePath $Src)
  $dstFiles = @(Get-RelativeFilePath $Dst)
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($f in $srcFiles) {
    if ($dstFiles -notcontains $f) { $out.Add("only in ${SrcLabel}: $f"); continue }
    $a = [System.IO.File]::ReadAllBytes((Join-Path $Src $f))
    $b = [System.IO.File]::ReadAllBytes((Join-Path $Dst $f))
    if ($a.Length -ne $b.Length -or [Convert]::ToBase64String($a) -cne [Convert]::ToBase64String($b)) {
      $out.Add("differs: $f")
    }
  }
  foreach ($f in $dstFiles) {
    if ($srcFiles -notcontains $f) { $out.Add("only in ${DstLabel}: $f") }
  }
  return $out.ToArray()
}

# SHA-256 (hex) of the files of $Dir but the record: their relative paths ('/') and contents
function Get-SiteFingerprint([string] $Dir) {
  $ms = New-Object System.IO.MemoryStream
  foreach ($f in @(Get-RelativeFilePath $Dir)) {
    Add-Bytes $ms ('file=' + $f.Replace('\', '/') + "`n")
    $bytes = [System.IO.File]::ReadAllBytes((Join-Path $Dir $f))
    $ms.Write($bytes, 0, $bytes.Length)
  }
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    return (($sha.ComputeHash($ms.ToArray()) | ForEach-Object { $_.ToString('x2') }) -join '')
  } finally {
    $sha.Dispose()
  }
}

# The record in $Dir as @{ Package; Fingerprint; Version }, or $null if there is none or it is
# unreadable (Version, of the ccd2 that wrote it, may be empty: it is only informative)
function Read-SiteRecord([string] $Dir) {
  $file = Join-Path $Dir $script:SiteRecord
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
  $rec = @{ Package = ''; Fingerprint = ''; Version = '' }
  foreach ($line in [System.IO.File]::ReadAllLines($file, $script:Utf8NoBom)) {
    if ($line -cmatch '^package=(.+)$') { $rec.Package = $Matches[1] }
    if ($line -cmatch '^fingerprint=([0-9a-f]{64})$') { $rec.Fingerprint = $Matches[1] }
    if ($line -cmatch '^version=(.+)$') { $rec.Version = $Matches[1] }
  }
  if ($rec.Package -eq '' -or $rec.Fingerprint -eq '') { return $null }
  return [pscustomobject]$rec
}

function Write-SiteRecord([string] $Dir, [string] $PackageName) {
  $text = "# Written by lib\windows\easy-install.ps1: the site package copied here and the fingerprint`n" +
    "# of what it copied. A later easy install of the same package replaces this directory only`n" +
    "# while its files still have that fingerprint (not changed by hand). version: of ccd2.`n" +
    "package=$PackageName`nfingerprint=$(Get-SiteFingerprint $Dir)`nversion=$(Get-Ccd2Version)`n"
  [System.IO.File]::WriteAllText((Join-Path $Dir $script:SiteRecord), $text, $script:Utf8NoBom)
}

# Copies the package's site directory to $Dst (site\) and records it there. Returns
#   copied     $Dst did not exist
#   unchanged  $Dst holds the same files
#   updated    $Dst was the untouched copy of an earlier version of the same package
#   replaced   -Force ($Replace): $Dst differed and was deleted
# Dies if $Dst differs otherwise and -Force is not given.
function Install-SiteDir([object] $Package, [string] $Dst, [bool] $Replace) {
  $label = "$(Split-Path -Leaf $Dst)\"
  $result = 'copied'
  if (Test-Path -LiteralPath $Dst) {
    $diff = @(Compare-SiteDir $Package.SiteDir $Dst "package $($Package.Name)" $label)
    if ($diff.Count -eq 0) {
      Write-SiteRecord $Dst $Package.Name
      return 'unchanged'
    }
    $rec = Read-SiteRecord $Dst
    if ($null -ne $rec -and $rec.Package -ceq $Package.Name -and $rec.Fingerprint -ceq (Get-SiteFingerprint $Dst)) {
      Remove-Item -LiteralPath $Dst -Recurse -Force
      $result = 'updated'
    } else {
      if (-not $Replace) {
        $why = if ($null -eq $rec) { "$label was not copied there by the easy install." }
          elseif ($rec.Package -cne $Package.Name) { "$label is a copy of the package '$($rec.Package)'." }
          else { "$label was changed since the easy install copied it." }
        Die "$Dst holds other site settings than the package '$($Package.Name)'" ($diff + @(
            $why,
            'Keep yours: stop here. Replace them by the package (yours are deleted):',
            "  powershell -ExecutionPolicy Bypass -File $(Join-Path $script:WindowsDir 'easy-install.ps1') $($Package.Name) -Force"))
      }
      Remove-Item -LiteralPath $Dst -Recurse -Force
      $result = 'replaced'
    }
  }
  Copy-Item -LiteralPath $Package.SiteDir -Destination $Dst -Recurse
  Write-SiteRecord $Dst $Package.Name
  return $result
}

# The double-clickable starter of site package $Name (ASCII, LF, no labels: cmd.exe reads
# labels unreliably in files with LF line endings)
function Get-ShimText([string] $Name) {
  return ("@echo off`n" +
    "rem Easy install of ccd2 with the site package $Name (lib\windows\easy-install.ps1, docs\windows.md).`n" +
    "rem Double-click it, or run it from a normal terminal (not as administrator).`n" +
    "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0lib\windows\easy-install.ps1`" $Name %*`n" +
    "pause`n")
}

function Get-ShimName([string] $Name) { return $Name.ToLowerInvariant() + $script:ShimSuffix }

# -NewSite: <Root>\<Name>\site\ from site.examples\<From>\ (without TEMPLATE) and the starter
# <name>_easyinstall.cmd. Returns @{ Dir; SiteDir; Shim; Hints (the TEMPLATE text) }.
function Initialize-SitePackage([string] $Root, [string] $Name, [string] $From) {
  Assert-PackageName $Name 'NewSite'
  $dir = Join-Path $Root $Name
  if (Test-Path -LiteralPath $dir) { Die "$dir exists already" }
  if (Test-Path -LiteralPath (Join-Path (Join-Path $Root $script:ExamplesDir) $Name)) {
    Die "'$Name' is the name of an example in $($script:ExamplesDir)\: choose another one"
  }
  Assert-PackageName $From 'From'
  $src = Join-Path (Join-Path $Root $script:ExamplesDir) $From
  if (-not (Test-Path -LiteralPath (Join-Path $src 'site.conf') -PathType Leaf)) {
    $examples = @(Get-ChildItem -LiteralPath (Join-Path $Root $script:ExamplesDir) -Directory | Sort-Object Name | ForEach-Object { $_.Name })
    Die "no example '$From' in $($script:ExamplesDir)\" @("Examples: $($examples -join ' ')")
  }
  $shim = Join-Path $Root (Get-ShimName $Name)
  if (Test-Path -LiteralPath $shim) { Die "$shim exists already" }

  $siteDir = Join-Path $dir 'site'
  New-Item -ItemType Directory -Path $dir | Out-Null
  Copy-Item -LiteralPath $src -Destination $siteDir -Recurse
  $hints = @()
  $marker = Join-Path $siteDir $script:TemplateMarker
  if (Test-Path -LiteralPath $marker -PathType Leaf) {
    # Its '#' lines are about the template itself
    $hints = @([System.IO.File]::ReadAllLines($marker, $script:Utf8NoBom) | Where-Object { -not $_.StartsWith('#') })
    Remove-Item -LiteralPath $marker
  }
  [System.IO.File]::WriteAllText($shim, (Get-ShimText $Name), $script:Utf8NoBom)
  return [pscustomobject]@{ Dir = $dir; SiteDir = $siteDir; Shim = $shim; Hints = $hints }
}

# Paths of $Paths (relative to $Root) that git would track: site values must never be committed.
# None if git or the repository is missing.
function Get-UnignoredPath([string] $Root, [string[]] $Paths) {
  if (-not (Test-Path -LiteralPath (Join-Path $Root '.git'))) { return @() }
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return @() }
  $out = @()
  foreach ($p in $Paths) {
    & git -C $Root check-ignore -q -- $p 2>$null
    if ($LASTEXITCODE -eq 1) { $out += $p }
  }
  return $out
}

function Invoke-NewSite([string] $Name, [string] $FromName) {
  $root = $script:InstalledDir
  $pkg = Initialize-SitePackage $root $Name $FromName
  Write-Host "Created $($pkg.SiteDir) (from $($script:ExamplesDir)\$FromName) and $($pkg.Shim)."
  $unignored = @(Get-UnignoredPath $root @("$Name/", (Get-ShimName $Name)))
  if ($unignored.Count -gt 0) {
    Write-Host ''
    Write-Host 'WARNING: git would track these; site values must never be committed. Add to .gitignore:' -ForegroundColor Yellow
    foreach ($u in $unignored) { Write-Host "  /$u" -ForegroundColor Yellow }
  }
  Write-Host ''
  Write-Host 'Next:'
  Write-Host "  1. Fill in $(Join-Path $pkg.SiteDir 'site.conf') and the profiles in $(Join-Path $pkg.SiteDir 'firewall')"
  Write-Host '     (keys: docs\admin\site-package.md and docs\admin\firewall-profiles.md).'
  foreach ($h in $pkg.Hints) { Write-Host "     $h" }
  Write-Host "  2. Test it: double-click $(Split-Path -Leaf $pkg.Shim) (or run it from a terminal)."
  Write-Host "  3. Hand it out: the ccd2 directory with $Name\ and $(Split-Path -Leaf $pkg.Shim), e.g. as a zip."
}

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------

function Test-Elevated {
  $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# $true if $Path is $Dir or below it (case-insensitive, as Windows paths)
function Test-Below([string] $Path, [string] $Dir) {
  if (-not $Dir) { return $false }
  $sep = [System.IO.Path]::DirectorySeparatorChar
  $p = [System.IO.Path]::GetFullPath($Path).TrimEnd('\', '/') + $sep
  $d = [System.IO.Path]::GetFullPath($Dir).TrimEnd('\', '/') + $sep
  return $p.StartsWith($d, [StringComparison]::OrdinalIgnoreCase)
}

function Assert-InstallHost {
  if ($env:OS -ne 'Windows_NT') { Die 'easy-install.ps1 is for Windows; on Linux and macOS see README.md' }
  if (Test-Elevated) {
    Die 'this terminal runs as administrator' @(
      'The podman machine would belong to this account, which may not be yours. Start the easy',
      'install from a normal terminal or by a double-click; it asks for administrator rights itself.')
  }
  $dir = $script:InstalledDir
  if (Test-Below $dir ([System.IO.Path]::GetTempPath())) {
    Die "ccd2 runs from a temporary folder ($dir)" @(
      'Probably opened inside a zip: unpack the zip to a local folder (e.g. C:\tools\ccd2), then start it there.')
  }
  foreach ($od in @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer)) {
    if (Test-Below $dir $od) {
      Die "ccd2 is in a OneDrive folder ($dir)" @(
        'podman cannot read files OneDrive keeps online only. Move ccd2 to a local folder (e.g. C:\tools\ccd2).')
    }
  }
}

# PATH of this process from the registry: winget changes it for new processes only
function Sync-SessionPath {
  $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
  $user = [Environment]::GetEnvironmentVariable('Path', 'User')
  $env:Path = (@($machine, $user) | Where-Object { $_ }) -join ';'
}

# Runs a ccd2 PowerShell script in its own process (it may end with exit); its output goes to the
# console and the log. Returns its exit code.
function Invoke-Script([string] $Script, [string[]] $Arguments) {
  $exe = (Get-Process -Id $PID).Path
  $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $script:WindowsDir $Script)) + $Arguments
  & $exe @argv 2>&1 | ForEach-Object { "$_" } | Out-Host
  return $LASTEXITCODE
}

function Show-InstallSummary([object] $Package, [string[]] $SiteLines, [string[]] $Profiles, [bool] $Built, [string] $Log) {
  Write-Step 'Done'
  $fw = Get-ConfValue $SiteLines 'firewall'
  Write-Host "Site package : $($Package.Name) ($($Package.SiteDir) -> $($script:SiteDir))"
  Write-Host "Profiles     : $($Profiles -join ' ')$(if ($Built) { ' (built)' } else { ' (not built: -NoBuild)' })"
  Write-Host "Firewall     : $(if ($fw) { $fw } else { 'none selected' })"
  Write-Host "Log          : $Log"
  Write-Host ''
  Write-Host 'Next: open a new terminal (ccd is on your PATH there), then:'
  Write-Host "  ccd init C:\work\myapp      (creates C:\work\myapp\ccd2.conf and C:\work\myapp\myapp\)"
  Write-Host '  ccd C:\work\myapp'
  # The first of $Profiles is the default profile of ccd
  $start = if ((Get-ProfileCmd $Profiles[0]) -clike 'claude*') { 'Claude Code starts in the container' } else { 'Run claude in the container' }
  $envValues = @($SiteLines | Where-Object { (Get-ConfKey $_) -ceq 'env' } | ForEach-Object { Get-ConfRaw $_ })
  if ((Get-EnvValue $envValues 'ANTHROPIC_BASE_URL') -ne '') {
    $tokenEnv = Get-ConfValue $SiteLines 'token-env'
    if (-not $tokenEnv) { $tokenEnv = 'ANTHROPIC_AUTH_TOKEN' }
    Write-Host "$start."
    Write-Host "ccd asks for your API token at the start unless `$env:$tokenEnv holds it;"
    Write-Host 'never store it in a file (docs\windows.md, "API Token").'
  } else {
    Write-Host "$start; log in there the first time."
  }
  Write-Host 'Other profiles (Python, web, ...): ccd profiles'
  Write-Host 'Run this again after unpacking a newer ccd2: it updates what changed.'
}

function Invoke-EasyInstall([string] $Name, [bool] $Replace, [bool] $Build) {
  Assert-InstallHost
  $log = Join-Path $script:DataRoot 'easy-install.log'
  [void][System.IO.Directory]::CreateDirectory($script:DataRoot)
  Start-Transcript -LiteralPath $log -Append | Out-Null
  try {
    Write-Step "Site package $Name"
    $pkg = Resolve-SitePackage $script:InstalledDir $Name
    $lines = @(Test-SitePackage $pkg)
    $profiles = @(Get-SiteProfileName $lines)
    Write-Host "$($pkg.SiteDir): ok (profiles: $($profiles -join ' '))"

    Write-Step 'ccd2 files'
    Assert-NoCr @($script:ContractDir, $script:CoresDir, $script:KitsDir, $script:ProfilesDir) 'lib\'
    # Files of a downloaded zip carry the "from the internet" mark (Mark of the Web)
    Get-ChildItem -LiteralPath $script:InstalledDir -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
    Write-Host "$($script:InstalledDir): ok (ccd2 $(Get-Ccd2Version))"

    Write-Step 'Site settings'
    switch (Install-SiteDir $pkg $script:SiteDir $Replace) {
      'unchanged' { Write-Host "$($script:SiteDir) is up to date." }
      'updated' { Write-Host "Updated $($script:SiteDir) from $($pkg.SiteDir)." }
      default { Write-Host "Copied $($pkg.SiteDir) to $($script:SiteDir)." }
    }

    Write-Step 'PATH'
    Install-UserPath

    Write-Step 'WSL and podman (install-podman.ps1)'
    $rc = Invoke-Script 'install-podman.ps1' @()
    if ($rc -eq $script:RestartExitCode) {
      $shim = Join-Path $script:InstalledDir (Get-ShimName $Name)
      $again = if (Test-Path -LiteralPath $shim -PathType Leaf) { "double-click $shim again" } else { 'start this script again' }
      Write-Host ''
      Write-Host "Restart Windows, then $again to finish." -ForegroundColor Green
      return
    }
    if ($rc -ne 0) { Die "install-podman.ps1 failed (exit code $rc); see its messages above and $log" }
    Sync-SessionPath

    Write-Step 'Offline preparation (prepare-offline.ps1)'
    $rc = Invoke-Script 'prepare-offline.ps1' @()
    if ($rc -ne 0) {
      Die "prepare-offline.ps1 failed (exit code $rc); see its messages above and $log" @(
        'Fix the cause (e.g. connect to the company network or VPN), then start the easy install again.')
    }

    if ($Build) {
      Write-Step "Images ($($profiles -join ' '); the first build takes a while)"
      $rc = Invoke-Script 'ccd.ps1' (@('build') + $profiles)
      if ($rc -ne 0) {
        Die "ccd build failed (exit code $rc); see its messages above and $log" @(
          "What builds can download: $(Join-Path $script:WindowsDir 'test-build-network.ps1')",
          '(docs\admin\company-network.md, "Checking the Network"). Then start the easy install again: finished steps are skipped.')
      }
    }
    Show-InstallSummary $pkg $lines $profiles $Build $log
  } finally {
    Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
  }
}

# Only run when executed, not when dot-sourced (tests)
if ($MyInvocation.InvocationName -ne '.') {
  if ($PSCmdlet.ParameterSetName -eq 'NewSite') {
    Invoke-NewSite $NewSite $From
  } else {
    Invoke-EasyInstall $Site $Force.IsPresent (-not $NoBuild.IsPresent)
  }
  exit 0
}
