#
# ccd.ps1 - Windows launcher of ccd2: run AI agents (currently Claude Code) in a
#           podman container for a project home, like the bash script
#           bin/ccd. Same command line, project homes (docs/adr/0009), image,
#           container and volume names (docs/adr/0010, 0011), so both launchers
#           can share images and volumes. Not every option of `ccd` is here yet;
#           what is missing is refused, never silently ignored (docs/adr/0012,
#           docs/windows.md).
#
# Start it through bin\ccd.cmd (`bin\ccd.cmd install` puts bin\ on the user
# PATH): `ccd .`
# The arguments are parsed by hand from $args, like `ccd` parses "$@", so the
# flags are the same (--profile, not -Profile).
#
# Must run on Windows PowerShell 5.1 (preinstalled): no Add-Type, no modules,
# ASCII only (5.1 reads a script without BOM in the ANSI code page).
#
# Windows-only parts (docs/windows.md):
# - Claude home: %LOCALAPPDATA%\ccd2\claude, not %USERPROFILE%\.claude (that
#   holds Windows-native Claude config, shared with IDE extensions)
# - Cache root CCD2_CACHE (default %LOCALAPPDATA%\ccd2\cache), filled by
#   lib\windows\prepare-offline.ps1: claude-code\ (offline Claude Code for the
#   claude kit's start hook), ca\extra-ca.pem (extra CA certificates, see
#   extra_ca_file in `ccd`),
#   kits\<kit>\ (a kit's pinned downloads, mounted into its build)
# - Site settings: site\site.conf (git-ignored, shared with `ccd`; env=,
#   token-env=, ...)
# - API token passed by name only (-e NAME), with a hidden prompt and a
#   fast key check against the gateway
# - podman unreachable: starts the podman machine podman-machine-default if it
#   is stopped (never stops or restarts it)
# - Firewall profiles (as `ccd`): --firewall / firewall= choose one of
#   site\firewall\ (git-ignored; examples in site.examples\*\firewall\); merged with
#   firewall-allow= into %LOCALAPPDATA%\ccd2\firewall\<container>.conf, mounted
#   read-only for the firewall kit's start hook
#

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

# ---------------------------------------------------------------------------
# Constants (keep in step with `ccd`)
# ---------------------------------------------------------------------------

# The ccd2 directory: this script is its lib\windows\ccd.ps1. Normalized:
# bin\ccd.cmd starts it as bin\..\lib\windows\ccd.ps1
$script:InstalledDir = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
# What the images are built from (`ccd`: LIB_DIR), kept out of the top level so
# that a new user sees only what they need there
$script:LibDir = Join-Path $script:InstalledDir 'lib'
$script:ProfilesDir = Join-Path $script:LibDir 'profiles'
$script:CoresDir = Join-Path $script:LibDir 'cores'
$script:KitsDir = Join-Path $script:LibDir 'kits'
$script:ContractDir = Join-Path $script:LibDir 'contract'
# This script and its helper scripts
$script:WindowsDir = $PSScriptRoot
# What goes on PATH (ccd install): ccd.cmd. Not this script's directory: there
# PowerShell would run ccd.ps1 for 'ccd' (a .ps1 comes before a .cmd of the
# same name), without the -ExecutionPolicy Bypass of ccd.cmd
$script:BinDir = Join-Path $script:InstalledDir 'bin'
# Site settings and site firewall profiles, git-ignored, shared with `ccd`
# (SITE_DIR); examples to copy: site.examples\<site>\
$script:SiteDir = Join-Path $script:InstalledDir 'site'
$script:SiteConf = Join-Path $script:SiteDir 'site.conf'

# The version of a ccd2 zip, written by lib/make-dist.sh (a clone has none:
# git describe gives it); outside the fingerprinted directories, so a new
# version rebuilds no image (`ccd`: VERSION_FILE, RELEASE_TAG_GLOB)
$script:VersionFile = 'lib\VERSION'
$script:ReleaseTagGlob = 'v[0-9]*.[0-9]*.[0-9]*'

# Profile used when neither --profile, ccd2.conf nor profiles= of the site
# settings names one (Get-DefaultProfile). The same in `ccd`.
$script:DefaultProfile = 'claude-minimal'
# The podman machine lib\windows\install-podman.ps1 creates; ccd starts it when it is stopped
$script:PodmanMachine = 'podman-machine-default'
$script:KnownFeatures = @('uv', 'venv', 'playwright', 'firewall', 'podman', 'claude')
$script:CoreKeys = @('description', 'from', 'cmd')
$script:KitKeys = @('description', 'requires', 'features', 'env', 'volume', 'memory', 'banner', 'fetch')
# fetch= of a kit: the command `ccd fetch <kit>` runs in the image (FETCH_CMD_RE in `ccd`)
$script:FetchCmdRe = '^/[A-Za-z0-9_./-]+$'
$script:ProfileKeys = @('description', 'core', 'base', 'kits', 'cmd', 'features', 'requires', 'volume', 'env', 'memory', 'banner')
$script:HomeConf = 'ccd2.conf'
$script:HomeKeys = @('profile', 'dir', 'name', 'cmd', 'features', 'volume', 'env', 'ports', 'mount', 'firewall', 'firewall-allow')
$script:SiteKeys = @('env', 'token-env', 'proxy', 'ca-host', 'firewall', 'firewall-allow', 'profiles')
# Firewall profiles (firewall kit): only site ones, in a git-ignored directory
# (examples in site.examples\<site>\firewall\); the chosen one is merged and mounted
# read-only for the kit's init-firewall.sh, which reads all keys but
# allow-gateway
$script:FirewallKeys = @('description', 'allow', 'allow-gateway', 'allow-github-meta', 'dns')
$script:FirewallSiteDir = Join-Path $script:SiteDir 'firewall'
$script:FirewallMount = '/etc/ccd2/firewall.conf'
# A separate, empty read-only file tells the required hook to apply the mounted
# profile automatically. Its absence means --firewall off: preserve the profile
# for manual sudo use, but leave networking open at startup.
$script:FirewallAutoMount = '/etc/ccd2/firewall-auto'
$script:ProvidesLabel = 'ccd2.provides.'
$script:MaxProfileDepth = 10
$script:DefaultPortCount = 10
# Output (help, listings, banner) fits this many columns; text from conf files
# is wrapped to it by Format-Wrapped (WRAP_WIDTH in `ccd`)
$script:WrapWidth = 80
# Extra CA certificates (`ccd`: EXTRA_CA_FILE, EXTRA_CA_MOUNT, EXTRA_CA_ENV)
$script:ExtraCaFile = 'ca\extra-ca.pem'
$script:ExtraCaMount = '/etc/ccd2/extra-ca.pem'
# Kit and profile builds get the directory of ExtraCaFile read-only here
# (BUILD_CA_DIR in `ccd`), where the contract's ccd2-with-ca reads it
$script:BuildCaDir = '/opt/ccd2/cache/ca'
$script:ExtraCaEnv = @('NODE_EXTRA_CA_CERTS=/etc/ccd2/extra-ca.pem', 'SSL_CERT_FILE=/etc/ccd2/ca/bundle.pem', 'CURL_CA_BUNDLE=/etc/ccd2/ca/bundle.pem', 'GIT_SSL_CAINFO=/etc/ccd2/ca/bundle.pem', 'REQUESTS_CA_BUNDLE=/etc/ccd2/ca/bundle.pem', 'WGETRC=/etc/ccd2/ca/wgetrc')

# Windows host directories
$script:DataRoot = Join-Path $env:LOCALAPPDATA 'ccd2'
$script:ClaudeHome = Join-Path $script:DataRoot 'claude'
# --cache of this run ('' = not given), set by Invoke-Main
$script:CacheFlag = ''

$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
# bash [:space:]
$script:SpaceChars = [char[]]@(32, 9, 10, 11, 12, 13)

# ---------------------------------------------------------------------------
# Generic helpers
# ---------------------------------------------------------------------------

# Print "Error: <Message>" and the lines of $More to stderr, exit 1
function Die {
    param([string] $Message, [string[]] $More = @())
    [Console]::Error.WriteLine("Error: $Message")
    foreach ($l in $More) { [Console]::Error.WriteLine($l) }
    exit 1
}

function Warn([string] $Message) {
    [Console]::Error.WriteLine("Warning: $Message")
}

function Trim-Space([string] $s) {
    return $s.Trim($script:SpaceChars)
}

# Turn a directory name into a valid image/container/volume name part ([a-z0-9_-]).
# Must stay identical to sanitize_name in `ccd` (which works on bytes, so every
# non-ASCII character becomes '-' there as well): names already made of those
# chars are kept; otherwise A-Z is lowercased, every other char becomes '-',
# '-' runs collapse, '-'/'_' are trimmed at both ends; empty -> 'project'.
function Get-SanitizedName([string] $Name) {
    if ($Name -cmatch '^[a-z0-9_-]+$') { return $Name }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Name.ToCharArray()) {
        $c = [int]$ch
        if ($c -ge 65 -and $c -le 90) {
            [void]$sb.Append([char]($c + 32))
        } elseif (($c -ge 97 -and $c -le 122) -or ($c -ge 48 -and $c -le 57) -or $c -eq 95 -or $c -eq 45) {
            [void]$sb.Append($ch)
        } else {
            [void]$sb.Append('-')
        }
    }
    $s = $sb.ToString() -replace '-+', '-'
    $s = $s -replace '^[-_]*', '' -replace '[-_]*$', ''
    if ($s -eq '') { return 'project' }
    return $s
}

function Format-Duration([int] $Seconds) {
    if ($Seconds -ge 60) { return ('{0}m {1}s' -f [int][Math]::Floor($Seconds / 60), ($Seconds % 60)) }
    return "${Seconds}s"
}

# The prefix $Prefix followed by the words of $Text, wrapped at WrapWidth
# columns; lines after the first are indented by $Indent spaces. A word longer
# than a line is not split. Returns the lines (wrap_text in `ccd`).
function Format-Wrapped([int] $Indent, [string] $Prefix, [string] $Text) {
    $out = New-Object System.Collections.Generic.List[string]
    $pad = ' ' * $Indent
    $line = $Prefix
    $first = $true
    foreach ($word in ($Text -split '\s+')) {
        if ($word -eq '') { continue }
        if ($first) {
            $line += $word
            $first = $false
        } elseif ($line.Length + 1 + $word.Length -gt $script:WrapWidth) {
            $out.Add($line)
            $line = $pad + $word
        } else {
            $line += ' ' + $word
        }
    }
    $out.Add($line)
    return $out.ToArray()
}

# A listing entry: name $Name in a 21-column field, then $Text wrapped below it
# (print_entry in `ccd`)
function Write-Entry([string] $Name, [string] $Text) {
    foreach ($l in (Format-Wrapped 21 ('  {0,-18} ' -f $Name) $Text)) { Write-Host $l }
}

# MiB as GiB with one decimal, rounded down: "3.8 GiB" (format_gib in `ccd`)
function Format-Gib([long] $Mib) {
    $tenths = [long][Math]::Floor($Mib * 10 / 1024)
    return ('{0}.{1} GiB' -f [long][Math]::Floor($tenths / 10), ($tenths % 10))
}

# Quote one argument for a Windows command line (CommandLineToArgvW rules), for
# Start-Process, which joins its -ArgumentList unquoted
function ConvertTo-CommandLineArg([string] $Arg) {
    if ($Arg -ne '' -and $Arg -notmatch '[\s"]') { return $Arg }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $backslashes = 0
    foreach ($ch in $Arg.ToCharArray()) {
        if ($ch -eq [char]92) {
            $backslashes++
            continue
        }
        if ($ch -eq [char]34) {
            [void]$sb.Append([char]92, [int](2 * $backslashes + 1))
            [void]$sb.Append([char]34)
        } else {
            if ($backslashes -gt 0) { [void]$sb.Append([char]92, [int]$backslashes) }
            [void]$sb.Append($ch)
        }
        $backslashes = 0
    }
    if ($backslashes -gt 0) { [void]$sb.Append([char]92, [int](2 * $backslashes)) }
    [void]$sb.Append('"')
    return $sb.ToString()
}

# ---------------------------------------------------------------------------
# POSIX cksum (CRC-32, polynomial 0x04C11DB7, length appended), as `ccd` uses
# for the step fingerprints: same files, same tags on every host
# ---------------------------------------------------------------------------

$script:CrcMask = [long]4294967295
$script:CrcTable = New-Object 'long[]' 256
# In a script block, so its variables stay local: prepare-offline.ps1 dot-sources
# this file, and a script-scope [long]$c would refuse any other value there
& {
    for ($i = 0; $i -lt 256; $i++) {
        [long]$c = ([long]$i) -shl 24
        for ($k = 0; $k -lt 8; $k++) {
            if (($c -band [long]2147483648) -ne 0) {
                $c = (($c -shl 1) -bxor [long]79764919) -band $script:CrcMask
            } else {
                $c = ($c -shl 1) -band $script:CrcMask
            }
        }
        $script:CrcTable[$i] = $c
    }
}

function Get-Cksum([byte[]] $Data) {
    $t = $script:CrcTable
    $mask = $script:CrcMask
    [long]$crc = 0
    foreach ($b in $Data) {
        $crc = (($crc -shl 8) -band $mask) -bxor $t[[int]((($crc -shr 24) -bxor $b) -band 255)]
    }
    [long]$len = $Data.Length
    while ($len -gt 0) {
        $crc = (($crc -shl 8) -band $mask) -bxor $t[[int]((($crc -shr 24) -bxor ($len -band 255)) -band 255)]
        $len = $len -shr 8
    }
    return ((-bnot $crc) -band $mask).ToString([System.Globalization.CultureInfo]::InvariantCulture)
}

# The version of the ccd2 directory $Dir (default: this one), without the v of
# the tag: lib\VERSION of a zip, else git describe of a clone (-dirty with
# uncommitted changes), else unknown (`ccd`: ccd2_version)
function Get-Ccd2Version([string] $Dir = $script:InstalledDir) {
    $v = ''
    $file = Join-Path $Dir $script:VersionFile
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        $lines = @([System.IO.File]::ReadAllLines($file))
        if ($lines.Count -gt 0) { $v = $lines[0] }
    } elseif ((Test-Path -LiteralPath (Join-Path $Dir '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) {
        $out = @(& git -C $Dir describe --tags --match $script:ReleaseTagGlob --always --dirty 2>$null)
        if ($LASTEXITCODE -eq 0 -and $out.Count -gt 0) { $v = [string]$out[0] }
    }
    if ($v.StartsWith('v')) { $v = $v.Substring(1) }
    if ($v -eq '') { return 'unknown' }
    return $v
}

# ---------------------------------------------------------------------------
# Usage
# ---------------------------------------------------------------------------

function Show-Usage {
    Write-Host @"
Usage: ccd [options] <project-home>        Start a container for a project
       ccd init [options] <dir>            Create a project home
       ccd profiles [--details]            List the profiles (container setups)
       ccd build [options] <profile>...    Build images, start no container
       ccd prune [--dry-run]               Remove images no profile uses
       ccd fetch [options] <kit> [<args>]  Run a kit's download step, e.g.
                                           Playwright's browsers
       ccd install                         Put ccd on your PATH (Windows)

Run AI agents (currently Claude Code) in a podman container (Windows launcher
ccd.ps1). A project home holds $($script:HomeConf) (settings) and the project
itself, e.g. myapp\$($script:HomeConf) and myapp\myapp\.

Common options:
  --profile <name>         Profile to use; remembered for this project
  --ports <start>[-<end>]  Forward host ports (8000 forwards 8000-$(8000 + $script:DefaultPortCount - 1));
                           8000:lan opens them to your network too
  --mount <dir>[:rw]       Mount a host directory at /workspace/<dirname>,
                           read-only unless :rw; repeatable
  --rebuild                Rebuild the images from scratch
  --verbose                Show startup details and the full build output
  --no-key-check           Do not check the API token against the gateway

Examples:
  ccd init C:\work\myapp                 # Create a project home
  ccd C:\work\myapp                      # Start a container for it
  ccd .                                  # ... from inside the home

Help for one command: ccd <command> --help
All options and settings: ccd --help-all
"@
}

function Show-UsageInit {
    Write-Host @"
Usage: ccd init [--profile <name>] [--dir <name>] <dir>

Create a project home: <dir>\$($script:HomeConf) and the project directory
<dir>\<name of dir>\. <dir> may be missing or hold only <name of dir>\.

  --profile <name>  Profile to use, saved as profile= in $($script:HomeConf)
                    (default: the first of profiles= in site\site.conf, else
                    $($script:DefaultProfile))
  --dir <name>      Use <dir>\<name>\ instead of <dir>\<name of dir>\ (saved as
                    dir= in $($script:HomeConf)); <dir> may then hold other files and
                    directories, which are not mounted
"@
}

function Show-UsageProfiles {
    Write-Host @"
Usage: ccd profiles [--details]

List the profiles (container setups) for --profile and for profile= in
$($script:HomeConf).

  --details  Also list the cores and kits, and what each profile is made of
"@
}

function Show-UsageBuild {
    Write-Host @"
Usage: ccd build [--rebuild] [--verbose] (<profile>... | --all)

Build the images of profiles without starting a container (no project home
needed).

  --all      Every profile
  --rebuild  Build without cache
  --verbose  Show the full podman build output
"@
}

function Show-UsagePrune {
    Write-Host @"
Usage: ccd prune [--dry-run]

Remove localhost/ccd2-* images no current profile uses (older fingerprints,
removed profiles). Images in use by a container are kept.

  --dry-run  Only list them
"@
}

function Show-UsageFetch {
    Write-Host @"
Usage: ccd fetch [--profile <name>] [--cache <dir>] [--rebuild] [--verbose]
                 <kit> [<args>...]

Run the download step of a kit (fetch= in its kit.conf) in a throwaway
container, e.g. Playwright's browsers into the shared volume ccd2-playwright.
The container has an open network (no firewall), but no project, no Claude
home, no API token and no agent; it only gets the kit's shared volumes, the
site's and the kit's env= and the extra CA certificates. <args> go to the
kit's command as they are.

  --profile <name>  Profile whose image to use (default: as for ccd init, if it
                    has the kit; for playwright e.g. web)
  --cache <dir>     Root of the host caches (extra CA certificates, uv)
  --rebuild         Rebuild the profile's images without cache first
  --verbose         Show the image and mounts, and the full build output

Examples:
  ccd fetch --profile web playwright          # Chromium, newest stable
  ccd fetch --profile web playwright 1.58.2   # ... of Playwright 1.58.2
  ccd fetch --profile web playwright --list   # Installed versions and sizes
  ccd fetch --profile web playwright --remove 1.58.2   # Remove a version
"@
}

function Show-UsageInstall {
    Write-Host @"
Usage: ccd install

Put the bin\ directory of this ccd2 copy (ccd.cmd) on your user PATH, so
'ccd' runs it in new terminals. An entry of another ccd2 copy is replaced; the
other entries are kept. First time: <ccd2>\bin\ccd.cmd install
"@
}

function Show-UsageAll {
    Write-Host @"
Usage: ccd [--profile <name>] [--rebuild] [--verbose]
           [--ports <start>[-<end>][:lan]] [--mount <dir>[:ro|:rw]]...
           [--firewall <name>|off] [--no-key-check]
           [--cache <dir>] [--cache-uv <dir>] <project-home>
       ccd init | profiles | build | prune | fetch | install (see the end of
       this text)

Windows launcher (ccd.ps1) of ccd2; see docs\windows.md. Not supported here yet:
--update-claude.

Arguments:
  project-home  The project home (absolute or relative), or its project
                directory.

Options:
  -h, --help     Show the short help
  --help-all     Show this help
  --version      Show the version of ccd2 (e.g. for a bug report)
  --profile <name>  Container profile (lib\profiles\<name>\ in the ccd2
                 directory). Saved as profile= in $($script:HomeConf).
                 Without it: $($script:HomeConf), else the first of profiles= in
                 site\site.conf, else $($script:DefaultProfile)
  --rebuild      Force a full rebuild of the profile's images without cache
  --verbose      Show startup details and the full podman build output
  --ports <start>[-<end>][:lan]  Forward host ports to the same container ports.
                 Without <end>, forwards $($script:DefaultPortCount) ports (e.g. 8000 -> 8000-8009).
                 Only this computer can open them (127.0.0.1); with :lan,
                 others on your network can too (WSL may need more, see
                 docs\windows.md).
  --mount <dir>[:ro|:rw]  Mount a host directory at /workspace/<dirname>,
                 next to the project directory: read-only, or writable with
                 :rw. Repeatable; added to mount= in $($script:HomeConf). Refused: a
                 <dirname> of the project directory or of another mount, and
                 :rw of the project home or a directory containing it
  --firewall <name>|off  Firewall profile applied at start (needs the firewall
                 kit): site\firewall\<name>.conf (examples:
                 site.examples\*\firewall\). off defers the project/site
                 profile for manual activation. Wins over firewall= in
                 $($script:HomeConf) and the site settings
  --no-key-check Skip the API token check (also: CCD2_SKIP_KEY_CHECK=1)
  --cache <dir>  Host directory for the caches shared by all projects, one
                 subdirectory per cache: uv, claude-code, ca, kits
  --cache-uv <dir>  Host directory for the uv cache itself, instead of
                 <cache>\uv

$($script:HomeConf) keys (key=value; comments are lines starting with #; relative
paths are relative to the home):
  profile=python        profile to use (written by --profile)
  features=playwright   added to the profile's features (possible:
                        $($script:KnownFeatures -join ' '))
  cmd=claude            container command (default from the profile)
  env=KEY=value         extra environment variable; repeatable
  dir=myapp             name of the project directory in the home and of its
                        mount /workspace/<dir> (default: home dir name)
  name=myapp            project name for container/volume names (default:
                        dir=, else home dir name)
  ports=8000[-8100][:lan]  like --ports (the flag wins)
  firewall=home         firewall profile applied at start (default: the site's);
                        off: open network, even if the site names a profile
  firewall-allow=host[:port]  extra target the firewall allows (port 443 if
                        omitted); repeatable; an error without a selected
                        firewall profile
  mount=..\shared-lib[:rw]  like --mount; repeatable (--mount adds more)
  volume={project}-data:/data   extra named volume ({project} = ccd2-<name>);
                        repeatable

Site settings (site\site.conf, git-ignored; examples: site.examples\home\,
site.examples\company\, each copied whole to site\):
  env=KEY=value         environment variable for every container (e.g. the
                        gateway URL)
  token-env=NAME        host environment variable holding the API token
                        (default ANTHROPIC_AUTH_TOKEN; passed as
                        ANTHROPIC_AUTH_TOKEN)
  firewall=<name>       default firewall profile of every project
  firewall-allow=host[:port]  extra allowed target for every project;
                        repeatable
  profiles=<name> ...   the first is the default profile; the easy install
                        builds them all
  proxy=, ca-host=      defaults for lib\windows\prepare-offline.ps1

Firewall profiles (site\firewall\<name>.conf, git-ignored, key=value; examples
in site.examples\home\firewall\ and site.examples\company\firewall\):
  allow=<host|IPv4[/len]|[IPv6[/len]]>[:port]  allowed TCP target, port 443 if
                        omitted
  allow-gateway=yes     host and port of ANTHROPIC_BASE_URL
  allow-github-meta=yes GitHub's published ranges (ports 443 and 22)
  dns=resolver|any      DNS only to the container's resolvers (default), or to
                        any

Environment variables:
  CCD2_CACHE           Cache root (default %LOCALAPPDATA%\ccd2\cache): uv\,
                       claude-code\, ca\, kits\
  CCD2_CACHE_UV        Host directory for the uv cache, if not in
                       %CCD2_CACHE%\uv
  CCD2_VERBOSE         Set to 1 (or true) for the same as --verbose
  CCD2_SKIP_KEY_CHECK  Set to 1 to skip the API token check

The uv cache directory is the first of: --cache-uv, uv\ in --cache,
CCD2_CACHE_UV, uv\ in CCD2_CACHE, %LOCALAPPDATA%\ccd2\cache\uv. Empty values
count as not set.

Host directories:
  %LOCALAPPDATA%\ccd2\claude   Claude Code settings, sessions and memory
                               (/home/node/.claude)

"@
    Show-UsageInit
    Write-Host ''
    Show-UsageProfiles
    Write-Host ''
    Show-UsageBuild
    Write-Host ''
    Show-UsagePrune
    Write-Host ''
    Show-UsageFetch
    Write-Host ''
    Show-UsageInstall
}

# ---------------------------------------------------------------------------
# Option parsing (like parse_args in `ccd`; flags precede <project-home>)
# ---------------------------------------------------------------------------

function Get-NotSupportedMessage([string] $What) {
    return "$What is not supported by ccd.ps1 yet (use the bash ccd, or see docs\windows.md)"
}

function Parse-Args([string[]] $A) {
    $o = @{
        Command = 'run'; Rebuild = $false; Verbose = $false; Profile = ''; Ports = '';
        Dir = ''; Project = ''; All = $false; BuildProfiles = @(); NoKeyCheck = $false;
        Details = $false; Cache = ''; CacheUv = ''; Firewall = ''; DryRun = $false;
        Mounts = New-Object System.Collections.Generic.List[string]
        FetchKit = ''; FetchArgs = @()
    }
    # (if/elseif, not switch: break and continue inside a switch act on the switch)
    $n = $A.Count
    $first = ''
    if ($n -gt 0) { $first = $A[0] }

    if ($first -ceq 'profiles') {
        $o.Command = 'profiles'
        if ($n -gt 1) {
            if ($A[1] -ceq '-h' -or $A[1] -ceq '--help') { Show-UsageProfiles; exit 0 }
            if ($A[1] -cne '--details') { Die "'ccd profiles' only takes --details, got '$($A[1])'" }
            $o.Details = $true
        }
        if ($n -gt 2) { Die "'ccd profiles' takes at most --details" }
        return $o
    }
    if ($first -ceq 'install') {
        $o.Command = 'install'
        if ($n -gt 1) {
            if ($A[1] -ceq '-h' -or $A[1] -ceq '--help') { Show-UsageInstall; exit 0 }
            Die "'ccd install' takes no arguments, got '$($A[1])'"
        }
        return $o
    }
    if ($first -ceq 'prune') {
        $o.Command = 'prune'
        if ($n -gt 1) {
            if ($A[1] -ceq '-h' -or $A[1] -ceq '--help') { Show-UsagePrune; exit 0 }
            if ($A[1] -cne '--dry-run') { Die "'ccd prune' only takes --dry-run, got '$($A[1])'" }
            $o.DryRun = $true
        }
        if ($n -gt 2) { Die "'ccd prune' takes at most --dry-run" }
        return $o
    }

    if ($first -ceq 'init') {
        $o.Command = 'init'
        $i = 1
        while ($i -lt $n -and $A[$i].StartsWith('-')) {
            $arg = $A[$i]
            if ($arg -ceq '--') { $i++; break }
            if ($arg -ceq '-h' -or $arg -ceq '--help') { Show-UsageInit; exit 0 }
            elseif ($arg -ceq '--profile') {
                if ($i + 1 -ge $n) { Die '--profile requires a profile name argument' }
                $o.Profile = $A[$i + 1]; $i++
            } elseif ($arg -ceq '--dir') {
                if ($i + 1 -ge $n) { Die '--dir requires a directory name argument' }
                $o.Dir = $A[$i + 1]; $i++
            } else {
                Die "'ccd init' only takes --profile and --dir, got '$arg'"
            }
            $i++
        }
        if ($n - $i -ne 1) { Die 'Usage: ccd init [--profile <name>] [--dir <name>] <dir>' }
        $o.Project = $A[$i]
        return $o
    }

    if ($first -ceq 'fetch') {
        # Options end at the kit; what follows goes to the kit's command as it is
        $o.Command = 'fetch'
        $i = 1
        while ($i -lt $n -and $A[$i].StartsWith('-')) {
            $arg = $A[$i]
            if ($arg -ceq '--') { $i++; break }
            if ($arg -ceq '-h' -or $arg -ceq '--help') { Show-UsageFetch; exit 0 }
            elseif ($arg -ceq '--profile') {
                if ($i + 1 -ge $n) { Die '--profile requires a profile name argument' }
                $o.Profile = $A[$i + 1]; $i++
            } elseif ($arg -ceq '--cache') {
                if ($i + 1 -ge $n) { Die '--cache requires a directory argument' }
                $o.Cache = $A[$i + 1]; $i++
            } elseif ($arg -ceq '--rebuild') { $o.Rebuild = $true }
            elseif ($arg -ceq '--verbose') { $o.Verbose = $true }
            else { Die "'ccd fetch' only takes --profile, --cache, --rebuild and --verbose before the kit, got '$arg'" }
            $i++
        }
        if ($i -ge $n) { Die 'Usage: ccd fetch [options] <kit> [<args>...]' @("Run 'ccd fetch --help' for more information.") }
        $o.FetchKit = $A[$i]
        if ($i + 1 -lt $n) { $o.FetchArgs = @($A[($i + 1)..($n - 1)]) }
        return $o
    }

    if ($first -ceq 'build') {
        $o.Command = 'build'
        $i = 1
        while ($i -lt $n -and $A[$i].StartsWith('-')) {
            $arg = $A[$i]
            if ($arg -ceq '--') { $i++; break }
            if ($arg -ceq '-h' -or $arg -ceq '--help') { Show-UsageBuild; exit 0 }
            elseif ($arg -ceq '--rebuild') { $o.Rebuild = $true }
            elseif ($arg -ceq '--verbose') { $o.Verbose = $true }
            elseif ($arg -ceq '--all') { $o.All = $true }
            else { Die "'ccd build' only takes --rebuild, --verbose and --all, got '$arg'" }
            $i++
        }
        $rest = @()
        if ($i -lt $n) { $rest = @($A[$i..($n - 1)]) }
        if ($o.All -and $rest.Count -gt 0) { Die "'ccd build' takes profile names or --all, not both" }
        if (-not $o.All -and $rest.Count -eq 0) { Die 'Usage: ccd build [--rebuild] [--verbose] (<profile>... | --all)' }
        foreach ($p in $rest) { Assert-Named 'profile' $p }
        $o.BuildProfiles = $rest
        return $o
    }

    if ($n -eq 0) {
        Show-Usage
        exit 1
    }
    $i = 0
    while ($i -lt $n -and $A[$i].StartsWith('-')) {
        $arg = $A[$i]
        if ($arg -ceq '--') { $i++; break }
        if ($arg -ceq '-h' -or $arg -ceq '--help') { Show-Usage; exit 0 }
        elseif ($arg -ceq '--help-all') { Show-UsageAll; exit 0 }
        elseif ($arg -ceq '--version') { Write-Host "ccd2 $(Get-Ccd2Version)"; exit 0 }
        elseif ($arg -ceq '--profile') {
            if ($i + 1 -ge $n) { Die '--profile requires a profile name argument' }
            $o.Profile = $A[$i + 1]; $i++
        } elseif ($arg -ceq '--ports') {
            if ($i + 1 -ge $n) { Die '--ports requires a port argument' }
            $o.Ports = $A[$i + 1]; $i++
        } elseif ($arg -ceq '--firewall') {
            if ($i + 1 -ge $n) { Die '--firewall requires a firewall profile name (or off)' }
            $o.Firewall = $A[$i + 1]; $i++
        } elseif ($arg -ceq '--rebuild') { $o.Rebuild = $true }
        elseif ($arg -ceq '--verbose') { $o.Verbose = $true }
        elseif ($arg -ceq '--no-key-check') { $o.NoKeyCheck = $true }
        elseif ($arg -ceq '--cache') {
            if ($i + 1 -ge $n) { Die '--cache requires a directory argument' }
            $o.Cache = $A[$i + 1]; $i++
        } elseif ($arg -ceq '--cache-uv') {
            if ($i + 1 -ge $n) { Die '--cache-uv requires a directory argument' }
            $o.CacheUv = $A[$i + 1]; $i++
        } elseif ($arg -ceq '--mount') {
            if ($i + 1 -ge $n) { Die '--mount requires a directory argument' }
            $o.Mounts.Add($A[$i + 1]); $i++
        } elseif ($arg -ceq '--update-claude') {
            Die (Get-NotSupportedMessage "option '$arg'")
        } else {
            Die "unknown option '$arg'" @("Run 'ccd --help-all' for all options.")
        }
        $i++
    }
    if ($n - $i -eq 0) {
        Die 'project-home is required' @('Usage: ccd [options] <project-home>', "Run 'ccd --help' for more information.")
    } elseif ($n - $i -gt 1) {
        Die 'too many arguments' @('Usage: ccd [options] <project-home>')
    }
    $o.Project = $A[$i]
    return $o
}

# Port range "<start>-<end>", with :lan if given, for a --ports spec
# (parse_ports in `ccd`)
function Get-PortRange([string] $Spec) {
    if ($Spec -cnotmatch '^([0-9]+)(-([0-9]+))?(:lan)?$') {
        Die "--ports expects <start>[-<end>][:lan], got '$Spec'"
    }
    $start = [long]$Matches[1]
    $end = if ($Matches[3]) { [long]$Matches[3] } else { $start + $script:DefaultPortCount - 1 }
    if ($start -lt 1 -or $end -gt 65535 -or $start -gt $end) {
        Die "invalid port range $start-$end (need 1 <= start <= end <= 65535)"
    }
    return "$start-$end$($Matches[4])"
}

# Value of podman's -p for the ports $Ports (from Get-PortRange). podman listens
# on all network interfaces unless told otherwise, so others on the network
# could open servers in the container: only with :lan. (port_args in `ccd`)
function Get-PublishSpec([string] $Ports) {
    $range = $Ports -creplace ':lan$', ''
    if ($range -cne $Ports) { return "${range}:${range}" }
    return "127.0.0.1:${range}:${range}"
}

# ---------------------------------------------------------------------------
# Config files (conf_read & co. in `ccd`): "key=value" lines, blank and "#"
# lines ignored, key and value trimmed, values literal. A config is kept as an
# array of normalized "key=value" strings.
# ---------------------------------------------------------------------------

function Read-Conf([string] $File, [string[]] $Allowed) {
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { Die "config file '$File' not found" }
    # UTF-8, a BOM (old Notepad) is dropped
    $lines = [System.IO.File]::ReadAllLines($File, $script:Utf8NoBom)
    $out = New-Object System.Collections.Generic.List[string]
    $n = 0
    foreach ($raw in $lines) {
        $n++
        $line = Trim-Space $raw
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 0) { Die "${File}:${n}: expected key=value, got '$line'" }
        $key = Trim-Space $line.Substring(0, $eq)
        if ($Allowed -cnotcontains $key) {
            if ($key -ceq 'cache' -or $key.StartsWith('cache-')) {
                Die "${File}:${n}: unknown key '$key'" @('Caches belong to the machine, not to a project: set CCD2_CACHE.')
            }
            Die "${File}:${n}: unknown key '$key'" @("Allowed keys: $($Allowed -join ' ')")
        }
        $out.Add($key + '=' + (Trim-Space $line.Substring($eq + 1)))
    }
    return $out.ToArray()
}

function Get-ConfKey([string] $Line) { return $Line.Substring(0, $Line.IndexOf('=')) }
function Get-ConfRaw([string] $Line) { return $Line.Substring($Line.IndexOf('=') + 1) }

# Last value of key $Key ('' if absent)
function Get-ConfValue([string[]] $Lines, [string] $Key) {
    $v = ''
    foreach ($l in $Lines) { if ((Get-ConfKey $l) -ceq $Key) { $v = Get-ConfRaw $l } }
    return $v
}

# All values of list key $Key, split into words
function Get-ConfWords([string[]] $Lines, [string] $Key) {
    $words = New-Object System.Collections.Generic.List[string]
    foreach ($l in $Lines) {
        if ((Get-ConfKey $l) -ceq $Key) {
            foreach ($w in ((Get-ConfRaw $l) -split '\s+')) { if ($w -ne '') { $words.Add($w) } }
        }
    }
    return $words.ToArray()
}

# The merged configuration (reset_conf/apply_conf in `ccd`)
function Reset-Conf {
    $script:Cfg = @{
        Cmd = ''; Name = ''; Ports = ''; MemoryMib = 0; MemoryOrigin = '';
        Features = New-Object System.Collections.Generic.List[string]
        Requires = New-Object System.Collections.Generic.List[string]
        Volumes = New-Object System.Collections.Generic.List[string]
        Envs = New-Object System.Collections.Generic.List[string]
        # mount=: @{ Path; Mode }, Path not yet checked
        Mounts = New-Object System.Collections.Generic.List[object]
        Banners = New-Object System.Collections.Generic.List[string]
    }
}

function Test-Feature([string] $F) { return $script:Cfg.Features.Contains($F) }

$script:VolumeRe = '^[A-Za-z0-9{][A-Za-z0-9_.{}-]*:/.*$'
$script:EnvRe = '^[A-Za-z_][A-Za-z0-9_]*='
# banner=<label>: <text>, the label fits the banner's 17-column label field
$script:BannerRe = '^[^:]{1,17}: +[^ ]'

# $BaseDir: what relative paths (mount=) are relative to
function Apply-Conf([string[]] $Lines, [string] $Origin, [string] $BaseDir = '') {
    foreach ($l in $Lines) {
        $key = Get-ConfKey $l
        $value = Get-ConfRaw $l
        switch -CaseSensitive ($key) {
            'cmd' { $script:Cfg.Cmd = $value }
            'features' {
                foreach ($f in ($value -split '\s+')) {
                    if ($f -eq '') { continue }
                    if ($script:KnownFeatures -cnotcontains $f) {
                        Die "${Origin}: unknown feature '$f'" @("Known features: $($script:KnownFeatures -join ' ')")
                    }
                    if (-not (Test-Feature $f)) { $script:Cfg.Features.Add($f) }
                }
            }
            'requires' {
                foreach ($f in ($value -split '\s+')) {
                    if ($f -eq '') { continue }
                    if ($f -cnotmatch '^[a-z0-9_-]+$') {
                        Die "${Origin}: requires expects capability names ([a-z0-9_-]), got '$f'"
                    }
                    if (-not $script:Cfg.Requires.Contains($f)) { $script:Cfg.Requires.Add($f) }
                }
            }
            'volume' {
                if ($value -cnotmatch $script:VolumeRe) {
                    Die "${Origin}: volume expects <volume-name>:/<container-path>, got '$value'"
                }
                $script:Cfg.Volumes.Add($value)
            }
            'env' {
                if ($value -cnotmatch $script:EnvRe) { Die "${Origin}: env expects KEY=value, got '$value'" }
                $script:Cfg.Envs.Add($value)
            }
            'memory' {
                if ($value -cnotmatch '^([1-9][0-9]{0,6})([gm])$') {
                    Die "${Origin}: memory expects <n>g or <n>m (e.g. 4g), got '$value'"
                }
                $mib = [long]$Matches[1]
                if ($Matches[2] -ceq 'g') { $mib = $mib * 1024 }
                # Of memory=, the highest wins
                if ($mib -gt $script:Cfg.MemoryMib) {
                    $script:Cfg.MemoryMib = $mib
                    $script:Cfg.MemoryOrigin = $Origin
                }
            }
            'banner' {
                if ($value -cnotmatch $script:BannerRe) {
                    Die "${Origin}: banner expects <label>: <text> (label at most 17 characters), got '$value'"
                }
                $script:Cfg.Banners.Add($value)
            }
            'name' { $script:Cfg.Name = $value }
            'ports' { $script:Cfg.Ports = $value }
            'mount' {
                $m = Split-MountSpec $value $Origin
                $m.Path = Expand-ConfPath $m.Path $BaseDir
                $script:Cfg.Mounts.Add($m)
            }
            'fetch' {
                # Only checked here: `ccd fetch` reads it from the kit's own kit.conf
                if ($value -cnotmatch $script:FetchCmdRe) {
                    Die "${Origin}: fetch expects the absolute path of a command in the image, got '$value'"
                }
            }
        }
    }
}

# ---------------------------------------------------------------------------
# Cores, kits, profiles
# ---------------------------------------------------------------------------

function Get-KindDir([string] $Kind) {
    switch ($Kind) {
        'core' { return $script:CoresDir }
        'kit' { return $script:KitsDir }
        default { return $script:ProfilesDir }
    }
}

# Names of all entries of kind core|kit|profile: <kind dir>\<name>\<kind>.conf
function Get-Names([string] $Kind) {
    $base = Get-KindDir $Kind
    $names = @(Get-ChildItem -LiteralPath $base -Directory |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "$Kind.conf") -PathType Leaf } |
        ForEach-Object { $_.Name })
    [string[]]$arr = $names
    [Array]::Sort($arr, [StringComparer]::Ordinal)
    return $arr
}

function Assert-Named([string] $Kind, [string] $Name) {
    if ($Name -cnotmatch '^[a-z0-9_-]+$' -or
        -not (Test-Path -LiteralPath (Join-Path (Join-Path (Get-KindDir $Kind) $Name) "$Kind.conf") -PathType Leaf)) {
        Die "unknown $Kind '$Name'" @("Available ${Kind}s: $((Get-Names $Kind) -join ' ')")
    }
}

function Get-ConfOf([string] $Kind, [string] $Name) {
    $keys = switch ($Kind) { 'core' { $script:CoreKeys } 'kit' { $script:KitKeys } default { $script:ProfileKeys } }
    return @(Read-Conf (Join-Path (Join-Path (Get-KindDir $Kind) $Name) "$Kind.conf") $keys)
}

function Assert-Core([string] $Name, [string[]] $Lines) {
    $from = Get-ConfValue $Lines 'from'
    if ($from -eq '') { Die "core '$Name' has no from=" @('Example: from=docker.io/library/debian:trixie-slim') }
    if (Test-Path -LiteralPath (Join-Path (Join-Path $script:CoresDir $Name) 'Dockerfile')) {
        Die "core '$Name' has a Dockerfile" @('A core is only an alias for its from= image; put build steps into a kit (lib\kits\<name>\)')
    }
    $imageRe = '^(localhost|[a-z0-9-]+(\.[a-z0-9-]+)+)(:[0-9]+)?/[a-z0-9._/-]+(:[A-Za-z0-9._-]+|@sha256:[0-9a-f]{64}|:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64})$'
    if ($from -cnotmatch $imageRe) {
        Die "core '$Name': from= expects a fully qualified image with tag or digest, got '$from'"
    }
}

function Assert-Profile([string] $Name, [string[]] $Lines) {
    $base = Get-ConfValue $Lines 'base'
    $core = Get-ConfValue $Lines 'core'
    if ($core -ne '' -and $base -ne '') { Die "profile '$Name': core= and base= exclude each other" }
    if ($core -eq '' -and $base -eq '') { Die "profile '$Name' has neither core= nor base=" }
    if ($core -ne '') {
        Assert-Named 'core' $core
        Assert-Core $core (Get-ConfOf 'core' $core)
    }
    foreach ($k in (Get-ConfWords $Lines 'kits')) {
        Assert-Named 'kit' $k
        if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $script:KitsDir $k) 'Dockerfile') -PathType Leaf)) {
            Die "kit '$k' has no Dockerfile"
        }
    }
}

# The base= chain of profile $Name, root first; every profile in it validated
function Get-ProfileChain([string] $Name) {
    $chain = New-Object System.Collections.Generic.List[string]
    $p = $Name
    $depth = 0
    while ($p -ne '') {
        $depth++
        if ($depth -gt $script:MaxProfileDepth) {
            Die "profile '$Name': base= chain longer than $($script:MaxProfileDepth) (a cycle?)"
        }
        Assert-Named 'profile' $p
        $lines = Get-ConfOf 'profile' $p
        Assert-Profile $p $lines
        $chain.Insert(0, $p)
        $p = Get-ConfValue $lines 'base'
    }
    return $chain.ToArray()
}

# Build steps of a chain (expand_steps in `ccd`): the root's core, then per
# profile its kits and its own Dockerfile. Each step: Kind, Name, Kits.
function Get-Steps([string[]] $Chain) {
    $steps = New-Object System.Collections.Generic.List[object]
    $kits = New-Object System.Collections.Generic.List[string]
    $provided = New-Object System.Collections.Generic.List[string]
    foreach ($p in $Chain) {
        $lines = Get-ConfOf 'profile' $p
        $core = Get-ConfValue $lines 'core'
        if ($core -ne '') {
            $steps.Add([pscustomobject]@{ Kind = 'core'; Name = $core; Kits = '' })
        }
        foreach ($k in (Get-ConfWords $lines 'kits')) {
            if ($kits.Contains($k)) {
                Die "profile '$p': kit '$k' is already in the chain ($($kits -join ' '))"
            }
            $kitLines = Get-ConfOf 'kit' $k
            foreach ($cap in (Get-ConfWords $kitLines 'requires')) {
                if (-not $provided.Contains($cap)) {
                    Die "kit '$k' requires '$cap', which no kit before it provides (profile '$p')"
                }
            }
            $kits.Add($k)
            $provided.Add($k)
            foreach ($f in (Get-ConfWords $kitLines 'features')) { $provided.Add($f) }
            $steps.Add([pscustomobject]@{ Kind = 'kit'; Name = $k; Kits = ($kits -join ' ') })
        }
        if (Test-Path -LiteralPath (Join-Path (Join-Path $script:ProfilesDir $p) 'Dockerfile') -PathType Leaf) {
            $steps.Add([pscustomobject]@{ Kind = 'profile'; Name = $p; Kits = ($kits -join ' ') })
        }
    }
    return $steps.ToArray()
}

# Merge the chain's configuration: the root's core.conf, then per profile its
# kits' kit.conf and its profile.conf
function Import-ProfileChain([string[]] $Chain) {
    foreach ($p in $Chain) {
        $lines = Get-ConfOf 'profile' $p
        $core = Get-ConfValue $lines 'core'
        if ($core -ne '') { Apply-Conf (Get-ConfOf 'core' $core) (Join-Path $script:CoresDir "$core\core.conf") }
        foreach ($k in (Get-ConfWords $lines 'kits')) {
            Apply-Conf (Get-ConfOf 'kit' $k) (Join-Path $script:KitsDir "$k\kit.conf")
        }
        Apply-Conf $lines (Join-Path $script:ProfilesDir "$p\profile.conf")
    }
}

# What a profile starts, for people (/bin/zsh -> zsh)
function Get-ProfileCmd([string] $Name) {
    $chain = Get-ProfileChain $Name
    Reset-Conf
    Import-ProfileChain $chain
    $cmd = if ($script:Cfg.Cmd -ne '') { $script:Cfg.Cmd } else { '/bin/bash' }
    $words = @($cmd -split '\s+' | Where-Object { $_ -ne '' })
    $prog = $words[0].Substring($words[0].LastIndexOf('/') + 1)
    if ($words.Count -gt 1) { return $prog + ' ' + ($words[1..($words.Count - 1)] -join ' ') }
    return $prog
}

# What a profile is made of (profile_stack in `ccd`):
# "<core>, kits: <kits>|(none)[, Dockerfile: <profiles>]"
function Get-ProfileStack([string] $Name) {
    $core = ''
    $kits = New-Object System.Collections.Generic.List[string]
    $own = New-Object System.Collections.Generic.List[string]
    foreach ($s in (Get-Steps (Get-ProfileChain $Name))) {
        switch ($s.Kind) {
            'core' { $core = $s.Name }
            'kit' { $kits.Add($s.Name) }
            'profile' { $own.Add($s.Name) }
        }
    }
    $kitText = if ($kits.Count -gt 0) { $kits -join ' ' } else { '(none)' }
    $ownText = if ($own.Count -gt 0) { ", Dockerfile: $($own -join ' ')" } else { '' }
    return "$core, kits: $kitText$ownText"
}

# First line of profile $Name in a listing (print_profile_line in `ccd`)
function Write-ProfileLine([string] $Name, [string] $Desc, [string] $Default) {
    if ($Desc -eq '') { $Desc = '(no description)' }
    $marker = if ($Name -ceq $Default) { ' (default)' } else { '' }
    Write-Entry $Name "$Desc$marker"
}

# `ccd profiles` (print_profiles in `ccd`; an invalid profile stops the
# listing here, Die exits)
function Show-Profiles {
    $default = Get-DefaultProfile -Unchecked
    Write-Host "Profiles (--profile or profile= in $($script:HomeConf)):"
    foreach ($name in (Get-Names 'profile')) {
        Write-ProfileLine $name (Get-ConfValue (Get-ConfOf 'profile' $name) 'description') $default
        Write-Entry '' "starts: $(Get-ProfileCmd $name)"
    }
    Write-Host ''
    Write-Host 'More (cores, kits, what profiles are made of): ccd profiles --details'
}

# `ccd profiles --details` (print_profile_details in `ccd`): the cores, the
# kits and the profiles; for a profile also what it builds on and is made of
function Show-ProfileDetails {
    $default = Get-DefaultProfile -Unchecked
    Write-Host 'Cores (an upstream image plus the ccd contract; core= in a profile):'
    foreach ($name in (Get-Names 'core')) {
        $lines = Get-ConfOf 'core' $name
        Write-Entry $name (Get-ConfValue $lines 'description')
        Write-Entry '' "from: $(Get-ConfValue $lines 'from')"
    }
    Write-Host ''
    Write-Host 'Kits (kits= in a profile, built in the order the profile lists them):'
    foreach ($name in (Get-Names 'kit')) {
        $lines = Get-ConfOf 'kit' $name
        $desc = Get-ConfValue $lines 'description'
        if ($desc -eq '') { $desc = '(no description)' }
        Write-Entry $name $desc
        $parts = @()
        $features = @(Get-ConfWords $lines 'features')
        $requires = @(Get-ConfWords $lines 'requires')
        $memory = Get-ConfValue $lines 'memory'
        if ($features.Count -gt 0) { $parts += "features: $($features -join ' ')" }
        if ($requires.Count -gt 0) { $parts += "requires: $($requires -join ' ')" }
        if ($memory -ne '') { $parts += "memory: $memory" }
        if ($parts.Count -gt 0) { Write-Entry '' ($parts -join ', ') }
    }
    Write-Host ''
    Write-Host "Profiles (--profile or profile= in $($script:HomeConf)):"
    foreach ($name in (Get-Names 'profile')) {
        $lines = Get-ConfOf 'profile' $name
        Write-ProfileLine $name (Get-ConfValue $lines 'description') $default
        $base = Get-ConfValue $lines 'base'
        if ($base -ne '') { Write-Entry '' "based on: $base" }
        $memory = Get-ConfValue $lines 'memory'
        if ($memory -ne '') { Write-Entry '' "memory: $memory" }
        Write-Entry '' (Get-ProfileStack $name)
    }
}

# ---------------------------------------------------------------------------
# Project homes (docs/adr/0009)
# ---------------------------------------------------------------------------

function Get-AbsDir([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { Die "'$Path' is not a directory" }
    $p = (Resolve-Path -LiteralPath $Path).ProviderPath
    # No trailing separator (except for a drive root)
    if ($p.Length -gt 3) { $p = $p.TrimEnd('\', '/') }
    return $p
}

function Assert-HomeName([string] $Path) {
    $name = Split-Path -Leaf $Path
    if ($name.Contains(':')) { Die "project home name '$name' contains ':', which podman cannot mount" }
}

function Assert-DirName([string] $Name, [string] $What) {
    if ($Name -eq '' -or $Name -eq '.' -or $Name -eq '..' -or $Name -match '[/\\:\n]' -or
        $Name -ne (Trim-Space $Name) -or $Name -ceq $script:HomeConf) {
        Die "${What}: '$Name' is not usable as the name of the project directory" @(
            "It must be a plain directory name: no '/', '\' or ':', not '.', '..' or '$($script:HomeConf)',",
            'no whitespace at the start or end.')
    }
}

# Split mount spec $Spec (<dir>[:ro|:rw], from --mount or mount=; $Origin says
# which) into @{ Path; Mode } (split_mount_spec in `ccd`). Only a trailing :ro
# or :rw is a mode (ro is the default); the path may hold no ':' but that of a
# drive (C:\...), as podman splits -v on it.
function Split-MountSpec([string] $Spec, [string] $Origin) {
    $path = $Spec
    $mode = 'ro'
    if ($Spec.EndsWith(':ro', [StringComparison]::Ordinal)) {
        $path = $Spec.Substring(0, $Spec.Length - 3)
    } elseif ($Spec.EndsWith(':rw', [StringComparison]::Ordinal)) {
        $path = $Spec.Substring(0, $Spec.Length - 3)
        $mode = 'rw'
    }
    if ($path -eq '') { Die "${Origin}: mount expects <dir>[:ro|:rw], got '$Spec'" }
    $rest = $path
    if ($rest -match '^[A-Za-z]:') { $rest = $rest.Substring(2) }
    if ($rest.Contains(':')) {
        Die "${Origin}: mount path '$path' contains ':', which podman cannot mount" @('The mode goes last, as :ro or :rw.')
    }
    return @{ Path = $path; Mode = $mode }
}

# Path $Path of a config file in directory $Base: ~ and ~\ (or ~/) are the
# user's home, a relative path is relative to $Base (expand_path in `ccd`)
function Expand-ConfPath([string] $Path, [string] $Base) {
    if ($Path -eq '~') { return $HOME }
    if ($Path.StartsWith('~\') -or $Path.StartsWith('~/')) { return Join-Path $HOME $Path.Substring(2) }
    if ($Base -eq '' -or [IO.Path]::IsPathRooted($Path)) { return $Path }
    return Join-Path $Base $Path
}

# podman -v arguments for $script:Cfg.Mounts (mount_args in `ccd`): each
# directly under /workspace, next to project directory $ProjectDir, so nothing
# is created in the project tree. Returns @{ Args; Lines } (Lines: one banner
# line each). Dies on a missing directory, on a <dirname> taken by the project
# directory or another mount, and on :rw of project home $HomeDir or a
# directory containing it: the container must not be able to change ccd2.conf.
# Paths are compared as given, ignoring case; links are not resolved.
function Get-MountArgs([string] $ProjectDir, [string] $HomeDir) {
    $result = @{
        Args = New-Object System.Collections.Generic.List[string]
        Lines = New-Object System.Collections.Generic.List[string]
    }
    $names = New-Object System.Collections.Generic.List[string]
    $homeAbs = Get-AbsDir $HomeDir
    $sep = [string][IO.Path]::DirectorySeparatorChar
    foreach ($m in $script:Cfg.Mounts) {
        $abs = Get-AbsDir $m.Path
        if ($null -eq [IO.Path]::GetDirectoryName($abs)) {
            Die "cannot mount '$abs': a mount needs a directory name (/workspace/<dirname>)"
        }
        if ($m.Mode -ceq 'rw') {
            $prefix = $abs.TrimEnd('\', '/') + $sep
            if ($homeAbs.Equals($abs, [StringComparison]::OrdinalIgnoreCase) -or
                $homeAbs.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                Die "cannot mount '$abs' writable: it holds the project home and its $($script:HomeConf)" @(
                    'Mount it read-only (without :rw), or a directory below it.')
            }
        }
        $name = [IO.Path]::GetFileName($abs)
        if ($name -ceq $ProjectDir) {
            Die "cannot mount '$abs' at /workspace/${name}: that is the project directory" @(
                'Mount a directory with another name (e.g. a link to it).')
        }
        if ($names -ccontains $name) {
            Die "cannot mount '$abs' at /workspace/${name}: another mount is there" @(
                'Mounts need different directory names (e.g. a link to one of them).')
        }
        $names.Add($name)
        if ($m.Mode -ceq 'rw') {
            $result.Args.AddRange([string[]]@('-v', "${abs}:/workspace/$name"))
            $result.Lines.Add("$abs (at /workspace/$name, writable)")
        } else {
            $result.Args.AddRange([string[]]@('-v', "${abs}:/workspace/${name}:ro"))
            $result.Lines.Add("$abs (at /workspace/$name, read-only)")
        }
    }
    return $result
}

# Name of the project directory of home $HomeDir: dir= in its ccd2.conf, else
# the home's own name
function Get-ProjectDirName([string] $HomeDir) {
    Assert-HomeName $HomeDir
    $name = ''
    $conf = Join-Path $HomeDir $script:HomeConf
    if (Test-Path -LiteralPath $conf -PathType Leaf) {
        $name = Get-ConfValue (Read-Conf $conf $script:HomeKeys) 'dir'
    }
    if ($name -ne '') {
        Assert-DirName $name "${conf}: dir"
    } else {
        $name = Split-Path -Leaf $HomeDir
    }
    return $name
}

# The absolute project home for argument $Arg: a directory holding ccd2.conf, or
# the project directory of one
function Resolve-Home([string] $Arg) {
    $abs = Get-AbsDir $Arg
    if (-not (Test-Path -LiteralPath (Join-Path $abs $script:HomeConf) -PathType Leaf)) {
        $parent = Split-Path -Parent $abs
        $parentDir = ''
        if ($parent -and (Test-Path -LiteralPath (Join-Path $parent $script:HomeConf) -PathType Leaf)) {
            $parentDir = Get-ProjectDirName $parent
        }
        if ($parentDir -ne '' -and (Split-Path -Leaf $abs) -eq $parentDir) {
            $abs = $parent
        } else {
            Die "'$Arg' is not a ccd project home (no $($script:HomeConf))" @(
                "New project: run 'ccd init <dir>', then put the project into <dir>\<name of dir>",
                "Existing project directory: run 'ccd init --help' for how to convert it")
        }
    }
    $dir = Get-ProjectDirName $abs
    if (-not (Test-Path -LiteralPath (Join-Path $abs $dir) -PathType Container)) {
        Die "project home '$abs' has no $dir\ directory" @(
            "Create it:  mkdir '$(Join-Path $abs $dir)'",
            "Or, if the project is in another subdirectory, set dir= in $(Join-Path $abs $script:HomeConf) to its name.")
    }
    return $abs
}

# Make config file $File select profile $ProfileName: replace the first profile=
# line or append one (set_conf_profile in `ccd`); written as UTF-8 without BOM
function Set-ConfProfile([string] $File, [string] $ProfileName) {
    $text = [System.IO.File]::ReadAllText($File, $script:Utf8NoBom)
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.AddRange([string[]]($text -split "`n"))
    if ($text.EndsWith("`n")) { $lines.RemoveAt($lines.Count - 1) }
    $done = $false
    for ($j = 0; $j -lt $lines.Count; $j++) {
        if (-not $done -and $lines[$j] -cmatch '^\s*profile\s*=') {
            $lines[$j] = "profile=$ProfileName"
            $done = $true
        }
    }
    if (-not $done) { $lines.Add("profile=$ProfileName") }
    [System.IO.File]::WriteAllText($File, (($lines -join "`n") + "`n"), $script:Utf8NoBom)
}

# `ccd init` (init_home in `ccd`)
function Initialize-Home([string] $Dir, [string] $ProfileName, [string] $OptName) {
    Assert-Named 'profile' $ProfileName
    $dirLine = '#dir=foo'
    if ($OptName -ne '') {
        $OptName = $OptName.TrimEnd('\', '/')
        Assert-DirName $OptName '--dir'
        $dirLine = "dir=$OptName"
    }
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $abs = Get-AbsDir $Dir
    Assert-HomeName $abs
    $name = if ($OptName -ne '') { $OptName } else { Split-Path -Leaf $abs }
    $conf = Join-Path $abs $script:HomeConf
    if (Test-Path -LiteralPath $conf) { Die "'$abs' already is a ccd project home ($($script:HomeConf) exists)" }
    if ($OptName -eq '') {
        $others = @(Get-ChildItem -LiteralPath $abs -Force | Where-Object { $_.Name -ne $name })
        if ($others.Count -gt 0) {
            Die "'$abs' holds more than $name\, so it may itself be a project" @(
                'If the project is (or will be) in a subdirectory, name it; other entries are then fine:',
                '  ccd init --dir <name of subdirectory> <home>',
                'To convert an existing project directory, move it to <home>\<name of home> first.')
        }
    }
    $existed = Test-Path -LiteralPath (Join-Path $abs $name) -PathType Container
    New-Item -ItemType Directory -Force -Path (Join-Path $abs $name) | Out-Null
    $text = @"
# ccd project home settings; 'ccd --help-all' lists all keys.
# This directory is never mounted, only $name/ is (at /workspace/$name).
# Comments must be on lines of their own.

# --- Tools and agent ---
# Profile: the tools in the container ('ccd profiles' lists them)
profile=$ProfileName
# Features added to the profile's
#features=playwright
# Container command instead of the profile's
#cmd=claude
# Extra environment variable, repeatable
#env=KEY=value

# --- Names ---
# Project directory and its mount (default: this directory's name)
$dirLine
# Project name for container/volume names (default: the project directory's name)
#name=myapp

# --- Network ---
# Forward host ports (like --ports); 8000:lan opens them to your network too
#ports=8000
# Firewall profile applied at start (like --firewall; default: the site's);
# off: open network, even if the site settings name a profile
#firewall=home
# Extra address the firewall allows (port 443 if omitted), repeatable; needs a
# firewall profile, from here or the site settings
#firewall-allow=pypi.org

# --- Files and data ---
# Host dir at /workspace/<dirname>, read-only (:rw: writable), repeatable (like --mount)
#mount=../shared-lib
# Extra named volume ({project} = ccd2-<name>), repeatable
#volume={project}-data:/data
"@
    [System.IO.File]::WriteAllText($conf, (($text -replace "`r`n", "`n") + "`n"), $script:Utf8NoBom)
    Write-Host "Created project home $abs (profile $ProfileName)."
    if ($existed) {
        Write-Host "Using the existing project directory $(Join-Path $abs $name), run: ccd $Dir"
    } else {
        Write-Host "Put the project into $(Join-Path $abs $name), then run: ccd $Dir"
    }
}

# ---------------------------------------------------------------------------
# Images
# ---------------------------------------------------------------------------

function Get-ProfileImage([string] $ProfileName) { return "localhost/ccd2-profile-${ProfileName}:latest" }
function Get-StepImage([string] $Kind, [string] $Name, [string] $Hash) { return "localhost/ccd2-$Kind-${Name}:$Hash" }

function Add-Bytes([System.IO.MemoryStream] $Ms, [string] $Text) {
    $b = $script:Utf8NoBom.GetBytes($Text)
    $Ms.Write($b, 0, $b.Length)
}

# Fingerprint of step $Kind/$Name chained with the previous step's $Parent:
# byte for byte the input `ccd` (step_hash) feeds to cksum: every file of the
# step's directory (for a core first contract\), dotfiles skipped, sorted in
# byte order, '/' as separator. A file with a CR (Windows line ending) is
# refused: it would break shell scripts in the image and give other tags than
# the same files with LF.
function Get-StepHash([string] $Kind, [string] $Name, [string] $Parent) {
    $dirs = @()
    if ($Kind -eq 'core') { $dirs += $script:ContractDir }
    $dirs += (Join-Path (Get-KindDir $Kind) $Name)
    $ms = New-Object System.IO.MemoryStream
    Add-Bytes $ms "parent=$Parent`n"
    Add-Bytes $ms "step=$Kind`n"
    foreach ($d in $dirs) {
        $full = (Resolve-Path -LiteralPath $d).ProviderPath.TrimEnd('\')
        Add-Bytes $ms ('dir=' + (Split-Path -Leaf $full) + "`n")
        $rel = @(Get-ChildItem -LiteralPath $full -Recurse -File -Force |
            Where-Object { -not $_.Name.StartsWith('.') } |
            ForEach-Object { $_.FullName.Substring($full.Length + 1).Replace('\', '/') })
        [string[]]$sorted = $rel
        [Array]::Sort($sorted, [StringComparer]::Ordinal)
        foreach ($r in $sorted) {
            Add-Bytes $ms "file=$r`n"
            $path = Join-Path $full ($r.Replace('/', '\'))
            $bytes = [System.IO.File]::ReadAllBytes($path)
            if ([Array]::IndexOf($bytes, [byte]13) -ge 0) {
                Die "'$path' has Windows line endings (CR)" @(
                    'Files of cores, kits, profiles and contract\ must have LF line endings: CR breaks',
                    'shell scripts in the image and changes the image tags. Convert the file to LF',
                    '(or remove it, e.g. a Thumbs.db), or take the ccd2 files from a copy without CRLF.')
            }
            $ms.Write($bytes, 0, $bytes.Length)
        }
    }
    return Get-Cksum $ms.ToArray()
}

# Fingerprints and images of the steps; Hash and Image are added to each step
function Add-StepImages([object[]] $Steps) {
    $hash = ''
    foreach ($s in $Steps) {
        $hash = Get-StepHash $s.Kind $s.Name $hash
        $s | Add-Member -NotePropertyName Hash -NotePropertyValue $hash -Force
        $s | Add-Member -NotePropertyName Image -NotePropertyValue (Get-StepImage $s.Kind $s.Name $hash) -Force
    }
}

# Every step image and alias of the current profiles (the keep set of
# prune_images in `ccd`). All profiles must be valid: an invalid one would
# lose its images.
function Get-KeptImages {
    $keep = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($p in (Get-Names 'profile')) {
        $steps = @(Get-Steps (Get-ProfileChain $p))
        Add-StepImages $steps
        foreach ($s in $steps) { [void]$keep.Add($s.Image) }
        [void]$keep.Add((Get-ProfileImage $p))
    }
    return , $keep
}

# The localhost/ccd2-* images of $Images not in $Keep
function Select-UnusedImages([string[]] $Images, [System.Collections.Generic.HashSet[string]] $Keep) {
    return @($Images | Where-Object { $_ -clike 'localhost/ccd2-*' -and -not $Keep.Contains($_) })
}

# `ccd prune` (prune_images in `ccd`): remove every localhost/ccd2-* image that
# is no step image or alias of a current profile (older fingerprints, renamed
# or removed profiles). Images podman cannot remove (e.g. in use) are kept and
# reported. -DryRun only lists them.
function Invoke-Prune([bool] $DryRun, [bool] $Verbose) {
    $keep = Get-KeptImages
    Assert-Podman $Verbose
    $images = @(& podman images --format '{{.Repository}}:{{.Tag}}')
    if ($LASTEXITCODE -ne 0) { Die 'cannot list images' }
    $unused = @(Select-UnusedImages $images $keep)
    foreach ($img in $unused) {
        if ($DryRun) {
            Write-Host "Would remove $img"
            continue
        }
        & podman rmi $img *> $null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "Removed $img"
        } else {
            Write-Host "Kept $img (podman rmi failed; in use by a container?)"
        }
    }
    if ($unused.Count -eq 0) {
        Write-Host 'No unused ccd images.'
    } elseif (-not $DryRun) {
        Write-Host 'Untagged layers left behind are removed by: podman image prune'
    }
}

function Test-ImageExists([string] $Image) {
    & podman image exists $Image 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
}

$script:BuiltImages = New-Object System.Collections.Generic.List[string]
$script:PreparedImages = New-Object System.Collections.Generic.List[string]

# Steps to build: those whose image is missing, all with -NoCache (plan_builds)
function Get-PlannedSteps([object[]] $Steps, [bool] $NoCache) {
    $planned = New-Object System.Collections.Generic.List[object]
    foreach ($s in $Steps) {
        if ($script:BuiltImages.Contains($s.Image)) { continue }
        if ($NoCache -or -not (Test-ImageExists $s.Image)) { $planned.Add($s) }
    }
    return $planned.ToArray()
}

function Get-HostUser {
    # Empty: the claude kit then makes no /home/<user>/.claude symlink. The
    # Claude home on Windows is ccd2's own, without host paths in it.
    return ''
}

# Build one step image (build_image in `ccd`)
function Build-Step([object] $Step, [string] $BaseImage, [bool] $NoCache, [bool] $Verbose) {
    $a = New-Object System.Collections.Generic.List[string]
    $a.AddRange([string[]]@('build', '-t', $Step.Image))
    if ($NoCache) { $a.Add('--no-cache') }
    if ($Step.Kind -eq 'core') {
        $lines = Get-ConfOf 'core' $Step.Name
        $tz = if ($env:TZ) { $env:TZ } else { 'Europe/Berlin' }
        $a.AddRange([string[]]@('--build-arg', ('CCD2_FROM=' + (Get-ConfValue $lines 'from')), '--build-arg', "TZ=$tz"))
        $context = $script:ContractDir
    } else {
        $a.AddRange([string[]]@('--build-arg', "CCD2_BASE_IMAGE=$BaseImage"))
        $context = Join-Path (Get-KindDir $Step.Kind) $Step.Name
        # Extra CA certificates for the downloads of the build (ccd2-with-ca);
        # mounted, so they are in no layer and not in the fingerprint
        $caPem = Get-ExtraCaFile
        if ($caPem -ne '') {
            $a.AddRange([string[]]@('-v', "$(Split-Path -Parent $caPem):$($script:BuildCaDir):ro"))
        }
    }
    if ($Step.Kind -eq 'kit') {
        $lines = Get-ConfOf 'kit' $Step.Name
        $a.AddRange([string[]]@('--label', "$($script:ProvidesLabel)$($Step.Name)=1"))
        foreach ($f in (Get-ConfWords $lines 'features')) {
            $a.AddRange([string[]]@('--label', "$($script:ProvidesLabel)$f=1"))
            if ($f -ceq 'claude') { $a.AddRange([string[]]@('--build-arg', ('HOST_USER=' + (Get-HostUser)))) }
        }
        $a.AddRange([string[]]@('--label', "ccd2.kits=$($Step.Kits)"))
        # The kit's pinned downloads from the cache (prepare-offline.ps1), if
        # there: a kit with a downloads.conf takes them from here before it
        # downloads. Not part of the fingerprint (the pins in the kit are).
        $kitCache = Join-Path (Get-CacheRoot) (Join-Path 'kits' $Step.Name)
        if (Test-Path -LiteralPath $kitCache -PathType Container) {
            $a.AddRange([string[]]@('-v', "${kitCache}:/opt/ccd2/cache/kits/$($Step.Name):ro"))
        }
    }
    $a.AddRange([string[]]@('--build-arg', "CCD2_SRC_HASH=$($Step.Hash)", $context))
    $argv = $a.ToArray()

    if ($Verbose) {
        & podman @argv | Out-Host
        if ($LASTEXITCODE -ne 0) { Die "image build for $($Step.Kind) '$($Step.Name)' failed" }
        $script:BuiltImages.Add($Step.Image)
        return
    }
    $base = Join-Path ([System.IO.Path]::GetTempPath()) ("ccd2-build-$($Step.Kind)-$($Step.Name)-" + [System.IO.Path]::GetRandomFileName())
    $log = "$base.log"
    $errLog = "$base.err.log"
    Write-Host -NoNewline "Building image $($Step.Image) ... "
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $cmdLine = ($argv | ForEach-Object { ConvertTo-CommandLineArg $_ }) -join ' '
    $podmanExe = (Get-Command podman -CommandType Application | Select-Object -First 1).Source
    $p = Start-Process -FilePath $podmanExe -ArgumentList $cmdLine -NoNewWindow -Wait -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError $errLog
    if ($p.ExitCode -eq 0) {
        Write-Host "done ($(Format-Duration ([int]$sw.Elapsed.TotalSeconds)))"
        Remove-Item -LiteralPath $log, $errLog -Force -ErrorAction SilentlyContinue
        $script:BuiltImages.Add($Step.Image)
        return
    }
    Write-Host 'failed'
    foreach ($f in @($log, $errLog)) {
        if (Test-Path -LiteralPath $f) { Get-Content -LiteralPath $f -Tail 40 | ForEach-Object { [Console]::Error.WriteLine($_) } }
    }
    Die "image build for $($Step.Kind) '$($Step.Name)' failed" @("Full log: $log and $errLog", 'Rerun with --verbose to see all output.')
}

# Die unless the image keeps the contract: user node, working dir /workspace
function Assert-Contract([string] $Image) {
    $got = (& podman image inspect --format '{{.Config.User}}|{{.Config.WorkingDir}}' $Image) -join ''
    if ($LASTEXITCODE -ne 0) { Die "cannot inspect image '$Image'" }
    if ($got -ne 'node|/workspace') {
        Die "image '$Image' breaks the ccd contract: user|working dir is '$got', expected 'node|/workspace'" @(
            'Every kit and profile Dockerfile must end with USER node and WORKDIR /workspace.')
    }
}

# Build the missing steps of profile $ProfileName, check the contract, tag :latest.
# Returns the image to run.
function Build-Profile([string] $ProfileName, [object[]] $Steps, [object[]] $Planned, [bool] $NoCache, [bool] $Verbose) {
    for ($j = 0; $j -lt $Steps.Count; $j++) {
        $s = $Steps[$j]
        if (@($Planned | Where-Object { $_.Image -eq $s.Image }).Count -eq 0) { continue }
        $baseImage = if ($j -gt 0) { $Steps[$j - 1].Image } else { '' }
        Build-Step $s $baseImage $NoCache $Verbose
    }
    $runImage = $Steps[$Steps.Count - 1].Image
    Assert-Contract $runImage
    & podman tag $runImage (Get-ProfileImage $ProfileName) | Out-Null
    if ($LASTEXITCODE -ne 0) { Die "cannot tag '$runImage' as $(Get-ProfileImage $ProfileName)" }
    Prepare-Image $runImage $Verbose
    return $runImage
}

# Let podman prepare image $Image for the user mapping of the run (prepare_image
# in `ccd`): the first container of an image with --userns=keep-id copies its
# layers with shifted owners (minutes, without output), kept for later
# containers. Done right after building, visibly, with a container that only
# runs /bin/true. Only images built in this run, each once. A failure only warns.
function Prepare-Image([string] $Image, [bool] $Verbose) {
    if (-not $script:BuiltImages.Contains($Image) -or $script:PreparedImages.Contains($Image)) { return }
    $script:PreparedImages.Add($Image)
    $argv = @('run', '--rm', '--userns=keep-id:uid=1000,gid=1000', '--security-opt', 'label=disable',
        '--entrypoint', '/bin/true', $Image)
    if ($Verbose) {
        Write-Host "Preparing image $Image for your user (once per image, can take minutes)"
        & podman @argv | Out-Host
        if ($LASTEXITCODE -ne 0) { Warn "preparing image $Image failed" }
        return
    }
    Write-Host -NoNewline "Preparing image $Image for your user (once per image, can take minutes) ... "
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $out = @(& podman @argv 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -eq 0) {
        Write-Host "done ($(Format-Duration ([int]$sw.Elapsed.TotalSeconds)))"
        return
    }
    Write-Host 'failed'
    $out | Select-Object -Last 5 | ForEach-Object { [Console]::Error.WriteLine($_) }
    Warn "preparing image $Image failed; the first start may take minutes"
}

# Die unless the image has ccd2.provides.<x> for every feature and requires=
function Assert-Requires([string] $Image, [string] $ProfileName) {
    if ($script:Cfg.Features.Count -eq 0 -and $script:Cfg.Requires.Count -eq 0) { return }
    $out = (& podman image inspect --format '{{ range $k, $v := .Config.Labels }}{{ $k }} {{ end }}' $Image) -join ' '
    if ($LASTEXITCODE -ne 0) { Die "cannot inspect image '$Image'" }
    $labels = @($out -split '\s+' | Where-Object { $_ -ne '' })
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($c in $script:Cfg.Features) {
        if ($labels -cnotcontains "$($script:ProvidesLabel)$c") { $missing.Add("  feature '$c' needs label $($script:ProvidesLabel)$c") }
    }
    foreach ($c in $script:Cfg.Requires) {
        if ($labels -cnotcontains "$($script:ProvidesLabel)$c") { $missing.Add("  requires=$c needs label $($script:ProvidesLabel)$c") }
    }
    if ($missing.Count -gt 0) {
        Die "the image of profile '$ProfileName' ($Image) lacks what the configuration needs:" (
            $missing.ToArray() + @("Use a profile whose image provides it, or drop the feature from $($script:HomeConf)."))
    }
}

# ---------------------------------------------------------------------------
# podman
# ---------------------------------------------------------------------------

function Assert-Podman([bool] $Verbose = $false) {
    if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
        Die 'podman not found in PATH (ccd needs podman >= 4.3)' @(
            'Install podman (https://podman.io), reopen the terminal, then run:',
            '  podman machine init --user-mode-networking   (once)',
            '  podman machine start')
    }
    & podman info *> $null
    if ($LASTEXITCODE -eq 0) { return }
    Start-PodmanMachine $Verbose
}

# State of the podman machine $script:PodmanMachine ('running', 'stopped', ...),
# '' if there is none. stdout only: a warning on stderr would break the JSON.
function Get-PodmanMachineState {
    $out = & podman machine inspect $script:PodmanMachine 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $out) { return '' }
    # Assigned first: Windows PowerShell passes a JSON array on as one object
    try {
        $parsed = ($out -join "`n") | ConvertFrom-Json
    } catch {
        return ''
    }
    $m = @($parsed)[0]
    if ($null -eq $m -or $null -eq $m.PSObject.Properties['State']) { return '' }
    return "$($m.State)"
}

# podman is not reachable: start the machine if it exists and is stopped, else
# Die. Never stops or restarts a running machine: that would end the containers
# of every other ccd session.
function Start-PodmanMachine([bool] $Verbose) {
    $name = $script:PodmanMachine
    $state = Get-PodmanMachineState
    if ($state -eq '') {
        Die "podman is not reachable and there is no podman machine '$name'" @(
            'Create it with lib\windows\install-podman.ps1 (see docs/windows.md).')
    }
    $restartHint = "Try: podman machine stop $name; podman machine start $name"
    if ($state -eq 'running') {
        Die "podman is not reachable, although the podman machine '$name' runs" @(
            '(e.g. after the VPN was switched or Windows slept; a restart ends all its containers)',
            $restartHint)
    }
    $out = @()
    if ($Verbose) {
        Write-Host "Starting podman machine $name"
        & podman machine start $name | Out-Host
    } else {
        Write-Host -NoNewline "Starting podman machine $name ... "
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $out = @(& podman machine start $name 2>&1 | ForEach-Object { "$_" })
        if ($LASTEXITCODE -eq 0) {
            Write-Host "done ($(Format-Duration ([int]$sw.Elapsed.TotalSeconds)))"
        } else {
            Write-Host 'failed'
        }
    }
    # Checked again even if the start failed: another ccd may have started it
    & podman info *> $null
    if ($LASTEXITCODE -eq 0) { return }
    $out | Select-Object -Last 5 | ForEach-Object { [Console]::Error.WriteLine($_) }
    Die "podman is not reachable after starting the podman machine '$name'" @($restartHint)
}

# ---------------------------------------------------------------------------
# Windows host: cache, site settings, Claude home, API token
# ---------------------------------------------------------------------------

# The extra CA certificates in the cache root (extra_ca_file in `ccd`), or ''.
# Never creates anything. Die if the file holds no PEM certificate: the
# containers would trust nothing extra, silently.
function Get-ExtraCaFile {
    $file = Join-Path (Get-CacheRoot) $script:ExtraCaFile
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return '' }
    if (-not (Select-String -LiteralPath $file -SimpleMatch -Quiet -Pattern '-----BEGIN CERTIFICATE-----')) {
        Die "no PEM certificate in '$file'" @(
            'It must hold the extra CA certificates in PEM format (Base-64, -----BEGIN CERTIFICATE-----),',
            'or be removed; lib\windows\prepare-offline.ps1 rebuilds it from ca\*.crt (see docs/windows.md).')
    }
    return $file
}

# Absolute path of $Path (relative to the current location), which need not exist
function Get-FullPath([string] $Path) {
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

# The root of all caches: --cache, else CCD2_CACHE, else the default (empty
# counts as not set)
function Get-CacheRoot {
    if ($script:CacheFlag) { return (Get-FullPath $script:CacheFlag) }
    if ($env:CCD2_CACHE) { return (Get-FullPath $env:CCD2_CACHE) }
    return (Join-Path $script:DataRoot 'cache')
}

# Host directory of cache $Kind (e.g. uv, also the name of the feature that
# needs it), created if needed (resolve_cache in `ccd`, docs/adr/0011): the
# first set of --cache-<kind> ($OwnFlag), <kind>\ in --cache,
# CCD2_CACHE_<KIND>, <kind>\ in CCD2_CACHE, <kind>\ in the default root (empty
# counts as not set). Returns Path and IsDefault; a notice on stderr when it
# creates the directory in the default root.
function Resolve-Cache([string] $Kind, [string] $OwnFlag) {
    $ownEnv = [Environment]::GetEnvironmentVariable("CCD2_CACHE_$($Kind.ToUpperInvariant())")
    $path = ''
    $isDefault = $false
    if ($OwnFlag) { $path = $OwnFlag }
    elseif ($script:CacheFlag) { $path = Join-Path $script:CacheFlag $Kind }
    elseif ($ownEnv) { $path = $ownEnv }
    elseif ($env:CCD2_CACHE) { $path = Join-Path $env:CCD2_CACHE $Kind }
    else {
        $path = Join-Path (Join-Path $script:DataRoot 'cache') $Kind
        $isDefault = $true
    }
    $abs = Get-FullPath $path
    $notice = $isDefault -and -not (Test-Path -LiteralPath $abs -PathType Container)
    try {
        [void][System.IO.Directory]::CreateDirectory($abs)
    } catch {
        Die "cannot create $Kind cache directory '$abs'" @($_.Exception.Message)
    }
    if ($notice) {
        [Console]::Error.WriteLine("Created cache directory $abs (shared by all projects, can grow to many GB).")
        [Console]::Error.WriteLine('To put it elsewhere, set CCD2_CACHE now; on size and backups see "Caches" in docs\guide.md.')
    }
    return [pscustomobject]@{ Path = $abs; IsDefault = $isDefault }
}

function Read-Site {
    if (Test-Path -LiteralPath $script:SiteConf -PathType Leaf) {
        return @(Read-Conf $script:SiteConf $script:SiteKeys)
    }
    return @()
}

# The profile used when neither --profile nor ccd2.conf names one: the first in
# profiles= of the site settings, else $script:DefaultProfile (default_profile in
# `ccd`). -Unchecked: also a name that does not exist, for listings
function Get-DefaultProfile([switch] $Unchecked) {
    $names = @(Get-ConfWords @(Read-Site) 'profiles')
    if ($names.Count -eq 0) { return $script:DefaultProfile }
    if (-not $Unchecked -and @(Get-Names 'profile') -cnotcontains $names[0]) {
        Die "$($script:SiteConf): profiles=: unknown profile '$($names[0])'" @('See: ccd profiles')
    }
    return $names[0]
}

# ---------------------------------------------------------------------------
# Firewall profiles (firewall kit; as in `ccd`)
# ---------------------------------------------------------------------------

# Names of the firewall profiles in $Dir (*.conf)
function Get-FirewallNames([string] $Dir) {
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return @() }
    return @(Get-ChildItem -LiteralPath $Dir -Filter '*.conf' -File |
        ForEach-Object { $_.BaseName } | Sort-Object)
}

# File of firewall profile $Name: there are only site profiles
function Get-FirewallFile([string] $Name, [string] $Origin) {
    if ($Name -cnotmatch '^[a-z0-9_-]+$') {
        Die "${Origin}: firewall expects a profile name ([a-z0-9_-]) or off, got '$Name'"
    }
    $site = Join-Path $script:FirewallSiteDir "$Name.conf"
    if (Test-Path -LiteralPath $site -PathType Leaf) { return $site }
    $known = @(Get-FirewallNames $script:FirewallSiteDir) + @('off')
    Die "${Origin}: unknown firewall profile '$Name'" @(
        "Known: $($known -join ' ')",
        "Site profiles go into $($script:FirewallSiteDir)\<name>.conf (examples: site.examples\home\firewall\, site.examples\company\firewall\).")
}

# Check an allow= / firewall-allow= value (init-firewall.sh checks it again):
# <host|IPv4[/len]|IPv6[/len]>[:port], IPv6 in brackets when a port follows
function Assert-FirewallAllow([string] $Value, [string] $Origin) {
    $target = $Value
    $port = '443'
    if ($Value -match '^\[([^\]]+)\](:([0-9]+))?$') {
        $target = $Matches[1]
        if ($Matches[3]) { $port = $Matches[3] }
    } elseif ($Value -match '^[^:]+:([0-9]+)$') {
        $target = $Value.Substring(0, $Value.LastIndexOf(':'))
        $port = $Matches[1]
    } elseif ($Value -notmatch ':.*:' -and $Value -match ':') {
        Die "${Origin}: expected <target>[:<port>], got '$Value'"
    }
    $ok = ($target -match '^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$') -or
        ($target -match '^[0-9A-Fa-f.]*:[0-9A-Fa-f:.]*(/[0-9]{1,3})?$') -or
        ($target -match '^[A-Za-z0-9_]([A-Za-z0-9_.-]*[A-Za-z0-9])?$')
    if (-not $ok) { Die "${Origin}: not a host name, IPv4 or IPv6 address: '$Value'" }
    if ($port.Length -gt 5 -or [int]$port -lt 1 -or [int]$port -gt 65535) {
        Die "${Origin}: port must be 1-65535, got '$Value'"
    }
}

# allow= target of ANTHROPIC_BASE_URL: host:port ([IPv6]:port)
# Read a firewall source profile. Unlike generic configs, a profile can carry one
# explicit comment block for operator-facing activation details. Arbitrary comments
# stay comments and never cross the launcher/container boundary.
function Read-FirewallProfile([string] $File) {
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { Die "config file '$File' not found" }
    $policy = New-Object System.Collections.Generic.List[string]
    $display = New-Object System.Collections.Generic.List[string]
    $inDisplay = $false
    $displaySeen = $false
    $policySeen = $false
    $n = 0
    foreach ($raw in [System.IO.File]::ReadAllLines($File, $script:Utf8NoBom)) {
        $n++
        $line = Trim-Space $raw
        if ($line -ceq '# ccd2-firewall-display-begin') {
            if ($inDisplay -or $displaySeen) { Die "${File}:${n}: duplicate firewall display block" }
            if ($policySeen) { Die "${File}:${n}: firewall display block must precede policy entries" }
            $inDisplay = $true
            $displaySeen = $true
            continue
        }
        if ($line -ceq '# ccd2-firewall-display-end') {
            if (-not $inDisplay) { Die "${File}:${n}: firewall display block ends without a begin marker" }
            $inDisplay = $false
            continue
        }
        if ($inDisplay) {
            if (-not $line.StartsWith('#')) {
                Die "${File}:${n}: firewall display block accepts only comment lines"
            }
            $text = $line.Substring(1)
            if ($text.StartsWith(' ')) { $text = $text.Substring(1) }
            if ($text -match '[\x00-\x1F\x7F]') {
                Die "${File}:${n}: firewall display text contains a control character"
            }
            $display.Add($text)
            continue
        }
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 0) { Die "${File}:${n}: expected key=value, got '$line'" }
        $key = Trim-Space $line.Substring(0, $eq)
        if ($script:FirewallKeys -cnotcontains $key) {
            Die "${File}:${n}: unknown key '$key'" @("Allowed keys: $($script:FirewallKeys -join ' ')")
        }
        $policy.Add($key + '=' + (Trim-Space $line.Substring($eq + 1)))
        $policySeen = $true
    }
    if ($inDisplay) { Die "${File}: firewall display block has no end marker" }
    return [pscustomobject]@{ Lines = $policy.ToArray(); DisplayLines = $display.ToArray() }
}

# allow= target of ANTHROPIC_BASE_URL: host:port ([IPv6]:port)
function Get-GatewayAllow([string] $BaseUrl, [string] $Origin) {
    if ($BaseUrl -eq '') {
        Die "${Origin}: allow-gateway=yes needs ANTHROPIC_BASE_URL" @(
            'Set env=ANTHROPIC_BASE_URL=<url> in site\site.conf or in ccd2.conf.')
    }
    $uri = $null
    if (-not [Uri]::TryCreate($BaseUrl, [UriKind]::Absolute, [ref]$uri) -or $uri.DnsSafeHost -eq '') {
        Die "ANTHROPIC_BASE_URL is no absolute URL: '$BaseUrl' (needed by allow-gateway=yes in $Origin)"
    }
    $h = $uri.DnsSafeHost
    if ($h.Contains(':')) { return "[$h]:$($uri.Port)" }
    return "${h}:$($uri.Port)"
}

# The firewall policy of this run. The named profile comes from ccd2.conf/site
# settings. --firewall=<name> replaces it; --firewall off only defers its
# activation, it does not discard it. With no named profile Lines is empty: an
# explicit manual sudo run is then deny-by-default (resolver DNS only).
# Returns Name, File, Description, Lines and Auto (start-hook activation).
function Resolve-Firewall([string] $Flag, [string[]] $SiteLines, [string[]] $HomeLines, [string] $HomeConf, [string] $BaseUrl) {
    $name = ''
    $origin = ''
    $auto = $true
    $siteName = Get-ConfValue $SiteLines 'firewall'
    $homeName = Get-ConfValue $HomeLines 'firewall'
    if ($Flag -ceq 'off') {
        $auto = $false
        if ($homeName -ne '') { $name = $homeName; $origin = $HomeConf }
        elseif ($siteName -ne '') { $name = $siteName; $origin = $script:SiteConf }
    } elseif ($Flag -ne '') { $name = $Flag; $origin = '--firewall' }
    elseif ($homeName -ne '') { $name = $homeName; $origin = $HomeConf }
    elseif ($siteName -ne '') { $name = $siteName; $origin = $script:SiteConf }
    # firewall=off chooses the empty deny-by-default manual policy. Unlike the
    # --firewall off flag, it intentionally does not preserve a lower setting.
    if ($name -ceq 'off') { $name = ''; $origin = ''; $auto = $false }
    if ($name -eq '') {
        # Of the site it is a default, which a project with firewall=off ignores
        if (@($HomeLines | Where-Object { $_ -clike 'firewall-allow=*' }).Count -gt 0) {
            Die "${HomeConf}: firewall-allow needs a firewall profile, but none is selected" @(
                "Set firewall=<name> there or in $($script:SiteConf), or use --firewall <name>;",
                'or remove firewall-allow=.')
        }
        return [pscustomobject]@{ Name = ''; File = ''; Description = 'deny by default'; Lines = @(); DisplayLines = @(); Auto = $false }
    }

    $file = Get-FirewallFile $name $origin
    $profile = Read-FirewallProfile $file
    $lines = @($profile.Lines)
    $out = New-Object System.Collections.Generic.List[string]
    $desc = Get-ConfValue $lines 'description'
    if ($desc -eq '') { $desc = $name }
    $out.Add("description=$desc")
    foreach ($l in $lines) {
        $key = Get-ConfKey $l
        $value = Get-ConfRaw $l
        switch -CaseSensitive ($key) {
            'allow' { Assert-FirewallAllow $value $file; $out.Add($l) }
            'allow-gateway' {
                if ($value -cne 'yes' -and $value -cne 'no') { Die "${file}: allow-gateway expects yes or no, got '$value'" }
                if ($value -ceq 'yes') { $out.Add('allow=' + (Get-GatewayAllow $BaseUrl $file)) }
            }
            'allow-github-meta' {
                if ($value -cne 'yes' -and $value -cne 'no') { Die "${file}: allow-github-meta expects yes or no, got '$value'" }
                $out.Add($l)
            }
            'dns' {
                if ($value -cne 'resolver' -and $value -cne 'any') { Die "${file}: dns expects resolver or any, got '$value'" }
                $out.Add($l)
            }
        }
    }
    foreach ($src in @(@{ Lines = $SiteLines; Origin = $script:SiteConf }, @{ Lines = $HomeLines; Origin = $HomeConf })) {
        foreach ($l in $src.Lines) {
            if ((Get-ConfKey $l) -cne 'firewall-allow') { continue }
            $value = Get-ConfRaw $l
            Assert-FirewallAllow $value "$($src.Origin): firewall-allow"
            $out.Add("allow=$value")
        }
    }
    return [pscustomobject]@{ Name = $name; File = $file; Description = $desc; Lines = $out.ToArray(); DisplayLines = @($profile.DisplayLines); Auto = $auto }
}

# Seed the Claude home, only what is missing (existing content is never
# changed): lib\claude\statusline.sh, a statusLine entry in settings.json, and
# .claude.json with the onboarding done. UTF-8 without BOM, LF.
function Initialize-ClaudeHome([string] $Dir) {
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $src = Join-Path $script:LibDir 'claude\statusline.sh'
    $dst = Join-Path $Dir 'statusline.sh'
    if ((Test-Path -LiteralPath $src) -and -not (Test-Path -LiteralPath $dst)) {
        $text = [System.IO.File]::ReadAllText($src) -replace "`r`n", "`n"
        [System.IO.File]::WriteAllText($dst, $text, $script:Utf8NoBom)
        Write-Host "Seeded statusline.sh in $Dir"
    }
    $onboarding = Join-Path $Dir '.claude.json'
    if (-not (Test-Path -LiteralPath $onboarding)) {
        [System.IO.File]::WriteAllText($onboarding, "{`"hasCompletedOnboarding`": true}`n", $script:Utf8NoBom)
    }
    $settings = Join-Path $Dir 'settings.json'
    $statusLine = [pscustomobject]@{ type = 'command'; command = 'bash /home/node/.claude/statusline.sh' }
    if (-not (Test-Path -LiteralPath $settings)) {
        $obj = [pscustomobject]@{ statusLine = $statusLine }
        [System.IO.File]::WriteAllText($settings, (($obj | ConvertTo-Json -Depth 20) + "`n"), $script:Utf8NoBom)
        Write-Host "Created settings.json with statusLine in $Dir"
        return
    }
    try {
        $raw = [System.IO.File]::ReadAllText($settings)
        $obj = if ($raw.Trim()) { $raw | ConvertFrom-Json } else { [pscustomobject]@{} }
        if ($obj -isnot [pscustomobject]) { throw 'not a JSON object' }
    } catch {
        Warn "$settings is not valid JSON, statusLine not added: $($_.Exception.Message)"
        return
    }
    if (-not $obj.PSObject.Properties['statusLine']) {
        $obj | Add-Member -NotePropertyName statusLine -NotePropertyValue $statusLine
        [System.IO.File]::WriteAllText($settings, (($obj | ConvertTo-Json -Depth 20) + "`n"), $script:Utf8NoBom)
        Write-Host "Added statusLine to $settings"
    }
}

# Last value of NAME in "NAME=value" lines ('' if absent)
function Get-EnvValue([string[]] $EnvLines, [string] $Name) {
    $v = ''
    foreach ($e in $EnvLines) { if ($e.StartsWith("$Name=")) { $v = $e.Substring($Name.Length + 1) } }
    return $v
}

# Fast check of the API token against the gateway: Claude Code itself retries a
# rejected token for minutes. Only 401/403 stop the start; no answer (network,
# proxy, TLS) only warns. curl.exe (Windows 10/11) uses the Windows certificate
# store; the token goes to it on stdin, never on the command line.
function Test-ApiToken([string] $BaseUrl, [string] $Token) {
    if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
        Write-Host 'Note: curl.exe not found, API token not checked.'
        return
    }
    $url = $BaseUrl.TrimEnd('/') + '/v1/models'
    $config = "header = `"Authorization: Bearer $Token`""
    $status = ($config | & curl.exe -sS -m 15 --connect-timeout 8 --ssl-no-revoke -o NUL -w '%{http_code}' `
        --config - -H 'anthropic-version: 2023-06-01' $url 2>$null) -join ''
    switch -Regex ($status) {
        '^(401|403)$' {
            Die "the gateway rejected the API token (HTTP $status)" @(
                'Create a new token, or check it for typos and surrounding spaces.',
                '(Claude Code would otherwise retry for minutes without telling you.)',
                'Skip this check with --no-key-check.')
        }
        '^[1-9][0-9][0-9]$' { return }
        default {
            Warn "could not check the API token at $url (no HTTP answer). Starting anyway."
        }
    }
}

# ---------------------------------------------------------------------------
# PATH (Windows only: ccd install puts bin\ on the user PATH)
# ---------------------------------------------------------------------------

# Expanded full path of a PATH entry without a trailing '\' (for comparisons,
# which -eq does case-insensitively), or '' if it is no valid path
function Get-PathKey([string] $Entry) {
    try {
        $p = [Environment]::ExpandEnvironmentVariables($Entry.Trim().Trim('"'))
        if ($p -eq '') { return '' }
        return [System.IO.Path]::GetFullPath($p).TrimEnd('\', '/')
    } catch {
        return ''
    }
}

# $true if a PATH entry is the bin\ directory of a ccd2 copy: ccd.cmd in it,
# lib\windows\ccd.ps1 in its parent
function Test-LauncherDir([string] $Entry) {
    $dir = Get-PathKey $Entry
    if ($dir -eq '') { return $false }
    try {
        $parent = Split-Path -Parent $dir
        if ($parent -eq '') { return $false }
        if (-not (Test-Path -LiteralPath (Join-Path $dir 'ccd.cmd') -PathType Leaf)) { return $false }
        return (Test-Path -LiteralPath (Join-Path $parent 'lib\windows\ccd.ps1') -PathType Leaf)
    } catch {
        return $false
    }
}

# The PATH value $Raw with $Target in it. If $Target is missing, the first entry
# of another ccd2 copy is replaced by it in place, else it is appended. Other
# ccd2 copies, duplicates of $Target and empty entries are removed; all other
# entries are kept as they are (unexpanded).
# Returns @{ Path; Changed; Added; Removed (entries of other ccd2 copies) }
function Get-UpdatedPath([string] $Raw, [string] $Target) {
    $targetKey = Get-PathKey $Target
    $entries = @($Raw.Split(';'))
    $hasTarget = $false
    foreach ($e in $entries) {
        if ((Get-PathKey $e) -eq $targetKey) { $hasTarget = $true }
    }
    $out = New-Object System.Collections.Generic.List[string]
    $removed = @()
    $placed = $false
    $changed = $false
    foreach ($e in $entries) {
        if ($e.Trim() -eq '') { continue }
        if ((Get-PathKey $e) -eq $targetKey) {
            if ($placed) { $changed = $true } else { $out.Add($e); $placed = $true }
        } elseif (Test-LauncherDir $e) {
            $removed += $e
            $changed = $true
            if (-not $hasTarget -and -not $placed) { $out.Add($Target); $placed = $true }
        } else {
            $out.Add($e)
        }
    }
    if (-not $placed) { $out.Add($Target); $changed = $true }
    return @{ Path = ($out -join ';'); Changed = $changed; Added = (-not $hasTarget); Removed = $removed }
}

# ccd install: put this copy's bin\ (ccd.cmd) on the user PATH, in place of
# another ccd2 copy's entry. The user Path is edited in the registry, keeping its
# value kind: [Environment]::SetEnvironmentVariable would store it as REG_SZ with
# %VARS% expanded.
function Install-UserPath {
    $target = $script:BinDir
    $targetKey = Get-PathKey $target
    if (-not (Test-LauncherDir $target)) { Die "no ccd.cmd in $target" }

    $machine = [string][Environment]::GetEnvironmentVariable('Path', 'Machine')
    foreach ($e in $machine.Split(';')) {
        if ((Get-PathKey $e) -eq $targetKey) {
            Write-Host "$target is already on the system PATH."
            return
        }
    }
    foreach ($e in $machine.Split(';')) {
        if (Test-LauncherDir $e) {
            Warn "the system PATH holds another ccd2 copy ($e). It comes before your PATH, so 'ccd' starts that copy; only an administrator can remove it."
        }
    }

    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    if ($null -eq $key) { Die 'cannot open HKEY_CURRENT_USER\Environment for writing' }
    try {
        $raw = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
        if ($null -ne $key.GetValue('Path')) { $kind = $key.GetValueKind('Path') }
        $u = Get-UpdatedPath $raw $target
        if (-not $u.Changed) {
            Write-Host "$target is already on your PATH."
            return
        }
        $key.SetValue('Path', $u.Path, $kind)
    } finally {
        $key.Close()
    }
    # Tell running programs (Explorer, so new terminals) that the environment
    # changed: .NET broadcasts WM_SETTINGCHANGE when it sets a user variable
    # (sending it directly would need Add-Type)
    [Environment]::SetEnvironmentVariable('CCD2_PATH_CHANGED', '1', 'User')
    [Environment]::SetEnvironmentVariable('CCD2_PATH_CHANGED', $null, 'User')

    foreach ($e in $u.Removed) { Write-Host "Removed from your PATH: $e (another ccd2 copy)" }
    if ($u.Added) { Write-Host "Added to your PATH: $target" }
    # For `.\ccd.ps1 install`, which runs in the calling PowerShell
    $inProcess = $false
    foreach ($e in ([string]$env:Path).Split(';')) {
        if ((Get-PathKey $e) -eq $targetKey) { $inProcess = $true }
    }
    if (-not $inProcess) { $env:Path = ([string]$env:Path).TrimEnd(';') + ";$target" }
    Write-Host "Open a new terminal window, then run 'ccd --help'."
}

# One line to stderr if no ccd2 copy is on PATH
function Show-PathHint {
    foreach ($e in ([string]$env:Path).Split(';')) {
        if (Test-LauncherDir $e) { return }
    }
    [Console]::Error.WriteLine("Hint: ccd is not on your PATH; run '$(Join-Path $script:BinDir 'ccd.cmd') install' to add it.")
}

# Warn (never die) when podman has less memory than memory= of the profile
# chain asks for (check_memory in `ccd`). MemTotal is the podman machine's
# memory. 10% slack: a VM given 4096 MiB reports a bit less. A profile cannot
# size the machine: it is shared by all containers and can only be resized
# while stopped. Nothing asked -> podman isn't called.
function Test-Memory([string] $ProfileName) {
    $want = [long]$script:Cfg.MemoryMib
    if ($want -le 0) { return }
    $total = ((& podman info --format '{{.Host.MemTotal}}' 2>$null) -join '').Trim()
    if ($LASTEXITCODE -ne 0 -or $total -notmatch '^[0-9]+$') { return }
    $have = [long][Math]::Floor([double]$total / 1048576)
    if ($have * 10 -ge $want * 9) { return }
    Warn "profile '$ProfileName' wants $(Format-Gib $want) of memory (memory= in $($script:Cfg.MemoryOrigin)), podman has $(Format-Gib $have)."
    [Console]::Error.WriteLine('To resize the podman machine (this stops all running containers):')
    [Console]::Error.WriteLine("  podman machine stop; podman machine set --memory $want; podman machine start")
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Fetch runs: a kit's download step (fetch_kit in `ccd`, docs/adr/0015)
# ---------------------------------------------------------------------------

function Test-StepsHaveKit([object[]] $Steps, [string] $Kit) {
    return (@($Steps | Where-Object { $_.Kind -eq 'kit' -and $_.Name -ceq $Kit }).Count -gt 0)
}

# Profiles whose base= chain lists kit $Kit, for an error message (profiles_with_kit
# in `ccd`). Reads only kits= and base=, without validating: Die would end the
# process, and `ccd` skips invalid profiles here, too.
function Get-ProfilesWithKit([string] $Kit) {
    $found = New-Object System.Collections.Generic.List[string]
    foreach ($p in (Get-Names 'profile')) {
        $name = $p
        $depth = 0
        while ($name -ne '' -and $depth -lt $script:MaxProfileDepth) {
            $depth++
            $file = Join-Path (Join-Path $script:ProfilesDir $name) 'profile.conf'
            if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { break }
            $base = ''
            $hit = $false
            foreach ($l in [System.IO.File]::ReadAllLines($file)) {
                if ($l -cmatch '^\s*kits\s*=(.*)$' -and @($Matches[1].Trim() -split '\s+') -ccontains $Kit) { $hit = $true }
                if ($l -cmatch '^\s*base\s*=(.*)$') { $base = $Matches[1].Trim() }
            }
            if ($hit) { $found.Add($p); break }
            $name = $base
        }
    }
    return , $found.ToArray()
}

# The podman run options of a fetch run of the kit with kit.conf lines $Lines
# (fetch_kit_args in `ccd`): the shared volumes of its features (playwright,
# uv), its own volume= lines without {project} and its env= lines
function Get-FetchKitArgs([string[]] $Lines) {
    $a = New-Object System.Collections.Generic.List[string]
    foreach ($f in (Get-ConfWords $Lines 'features')) {
        if ($f -ceq 'playwright') { $a.AddRange([string[]]@('-v', 'ccd2-playwright:/ms-playwright')) }
        elseif ($f -ceq 'uv') {
            $uvCache = Resolve-Cache 'uv' ''
            $a.AddRange([string[]]@('-e', 'UV_LINK_MODE=symlink', '-v', "$($uvCache.Path):/home/node/.cache/uv"))
        }
    }
    foreach ($l in $Lines) {
        $key = Get-ConfKey $l
        $v = Get-ConfRaw $l
        if ($key -ceq 'volume' -and -not $v.Contains('{project}')) { $a.AddRange([string[]]@('-v', $v)) }
    }
    foreach ($l in $Lines) {
        if ((Get-ConfKey $l) -ceq 'env') { $a.AddRange([string[]]@('-e', (Get-ConfRaw $l))) }
    }
    return , $a.ToArray()
}

# `ccd fetch` (fetch_kit in `ccd`): run the fetch= command of kit $Kit in a
# throwaway container of profile $ProfileName ('' = default), built first if
# needed. Open network, but no project, no Claude home, no token, no firewall
# files, no added capabilities; --entrypoint skips the contract's entrypoint
# and so the start hooks. Extra CA certificates are mounted as for builds.
# Sets $script:ExitCode.
function Invoke-Fetch([string] $Kit, [string] $ProfileName, [string[]] $FetchArgs, [bool] $NoCache, [bool] $Verbose) {
    Assert-Named 'kit' $Kit
    $kitLines = @(Get-ConfOf 'kit' $Kit)
    Reset-Conf
    Apply-Conf $kitLines (Join-Path $script:KitsDir "$Kit\kit.conf")
    $fetchCmd = Get-ConfValue $kitLines 'fetch'
    if ($fetchCmd -eq '') {
        $with = @(Get-Names 'kit' | Where-Object { (Get-ConfValue (Get-ConfOf 'kit' $_) 'fetch') -ne '' })
        $withText = if ($with.Count -gt 0) { $with -join ' ' } else { '(none)' }
        Die "kit '$Kit' has no fetch command (fetch= in its kit.conf)" @("Kits with one: $withText")
    }
    $profName = if ($ProfileName -ne '') { $ProfileName } else { Get-DefaultProfile }
    $steps = @(Get-Steps (Get-ProfileChain $profName))
    if (-not (Test-StepsHaveKit $steps $Kit)) {
        $with = Get-ProfilesWithKit $Kit
        $withText = if ($with.Count -gt 0) { $with -join ' ' } else { '(none)' }
        if ($ProfileName -eq '') {
            Die "the default profile '$profName' has no kit '$Kit'; choose a profile with --profile" @("Profiles with it: $withText")
        }
        Die "profile '$profName' has no kit '$Kit'" @("Profiles with it: $withText")
    }

    $runArgs = New-Object System.Collections.Generic.List[string]
    # Site env= first (e.g. proxy variables), then the kit's (the last -e wins)
    foreach ($l in @(Read-Site)) {
        if ((Get-ConfKey $l) -cne 'env') { continue }
        $v = Get-ConfRaw $l
        if ($v -cnotmatch $script:EnvRe) { Die "$($script:SiteConf): env expects KEY=value, got '$v'" }
        $runArgs.AddRange([string[]]@('-e', $v))
    }
    $kitArgs = Get-FetchKitArgs $kitLines
    if ($kitArgs.Count -gt 0) { $runArgs.AddRange([string[]]$kitArgs) }
    $caPem = Get-ExtraCaFile
    if ($caPem -ne '') {
        $runArgs.AddRange([string[]]@('-v', "$(Split-Path -Parent $caPem):$($script:BuildCaDir):ro"))
    }

    Assert-Podman $Verbose
    Add-StepImages $steps
    $planned = @(Get-PlannedSteps $steps $NoCache)
    $runImage = Build-Profile $profName $steps $planned $NoCache $Verbose
    $out = (& podman image inspect --format '{{ range $k, $v := .Config.Labels }}{{ $k }} {{ end }}' $runImage) -join ' '
    if ($LASTEXITCODE -ne 0) { Die "cannot inspect image '$runImage'" }
    if (@($out -split '\s+') -cnotcontains "$($script:ProvidesLabel)$Kit") {
        Die "the image of profile '$profName' ($runImage) lacks label $($script:ProvidesLabel)$Kit" @("Rebuild it: ccd build --rebuild $profName")
    }

    $shown = $fetchCmd
    if ($FetchArgs.Count -gt 0) { $shown = "$fetchCmd $($FetchArgs -join ' ')" }
    Write-Host "Fetch            : kit $Kit ($shown)"
    Write-Host "Profile          : $profName"
    Write-Host 'Network          : open - no firewall, no project, no Claude home, no agent'
    if ($Verbose) {
        Write-Host "Image            : $runImage"
        for ($j = 0; $j + 1 -lt $runArgs.Count; $j++) {
            if ($runArgs[$j] -ceq '-v') { Write-Host "Mount            : $($runArgs[$j + 1])" }
        }
    }
    if ($caPem -ne '') { Write-Host "Extra CA         : $caPem" }

    $tty = '-it'
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { $tty = '-i' }
    $argv = @('run', '--rm') + $runArgs.ToArray() + @(
        $tty,
        '--name', "ccd2-fetch-$Kit-$PID",
        '--userns=keep-id:uid=1000,gid=1000',
        '--security-opt', 'label=disable',
        '--entrypoint', $fetchCmd,
        $runImage) + $FetchArgs
    & podman @argv
    $script:ExitCode = $LASTEXITCODE
}

# Sets $script:ExitCode. Never returns values: its output is not captured, so
# podman run keeps the console (a captured native command gets no TTY).
$script:ExitCode = 0

function Invoke-Main([string[]] $CliArgs) {
    $o = Parse-Args $CliArgs
    $script:CacheFlag = $o.Cache
    $verbose = $o.Verbose -or ($env:CCD2_VERBOSE -eq '1') -or ($env:CCD2_VERBOSE -eq 'true')

    if ($o.Command -eq 'install') {
        Install-UserPath
        return
    }
    Show-PathHint
    if ($o.Command -eq 'profiles') {
        if ($o.Details) { Show-ProfileDetails } else { Show-Profiles }
        return
    }
    if ($o.Command -eq 'init') {
        $initProfile = if ($o.Profile -ne '') { $o.Profile } else { Get-DefaultProfile }
        Initialize-Home $o.Project $initProfile $o.Dir
        if ($o.Profile -eq '') {
            Write-Host "Other profiles (Python, web, ...): see ccd profiles, then ccd --profile <name> $($o.Project)"
        }
        return
    }
    if ($o.Command -eq 'build') {
        $names = @($o.BuildProfiles)
        if ($o.All) { $names = @(Get-Names 'profile') }
        # Validate all before the first build
        foreach ($p in $names) { [void](Get-Steps (Get-ProfileChain $p)) }
        Assert-Podman $verbose
        foreach ($p in $names) {
            $steps = @(Get-Steps (Get-ProfileChain $p))
            Add-StepImages $steps
            $planned = @(Get-PlannedSteps $steps $o.Rebuild)
            $runImage = Build-Profile $p $steps $planned $o.Rebuild $verbose
            Write-Host "Profile ${p}: $(Get-ProfileImage $p) ($runImage)"
        }
        return
    }
    if ($o.Command -eq 'prune') {
        Invoke-Prune $o.DryRun $verbose
        return
    }
    if ($o.Command -eq 'fetch') {
        Invoke-Fetch $o.FetchKit $o.Profile ([string[]]$o.FetchArgs) $o.Rebuild $verbose
        return
    }

    # ---- run ----
    $homeDir = Resolve-Home $o.Project
    $homeConf = Join-Path $homeDir $script:HomeConf
    $homeLines = @(Read-Conf $homeConf $script:HomeKeys)
    # --profile > ccd2.conf > site > $script:DefaultProfile
    $savedProfile = Get-ConfValue $homeLines 'profile'
    $profName = if ($o.Profile -ne '') { $o.Profile } elseif ($savedProfile -ne '') { $savedProfile } else { Get-DefaultProfile }
    $chain = Get-ProfileChain $profName
    $steps = @(Get-Steps $chain)
    Reset-Conf
    Import-ProfileChain $chain
    Apply-Conf $homeLines $homeConf $homeDir
    foreach ($spec in $o.Mounts) { $script:Cfg.Mounts.Add((Split-MountSpec $spec '--mount')) }

    $site = @(Read-Site)
    $siteEnvs = New-Object System.Collections.Generic.List[string]
    foreach ($l in $site) {
        if ((Get-ConfKey $l) -cne 'env') { continue }
        $v = Get-ConfRaw $l
        if ($v -cnotmatch $script:EnvRe) { Die "$($script:SiteConf): env expects KEY=value, got '$v'" }
        $siteEnvs.Add($v)
    }
    $tokenEnv = Get-ConfValue $site 'token-env'
    if ($tokenEnv -eq '') { $tokenEnv = 'ANTHROPIC_AUTH_TOKEN' }
    if ($tokenEnv -cnotmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        Die "$($script:SiteConf): token-env expects a variable name, got '$tokenEnv'"
    }

    Assert-Podman $verbose

    # Remember an explicitly chosen profile for the next run
    if ($o.Profile -ne '' -and $o.Profile -cne $savedProfile) { Set-ConfProfile $homeConf $o.Profile }

    $projectDir = Get-ProjectDirName $homeDir
    $nameSrc = $projectDir
    if ($script:Cfg.Name -ne '') { $nameSrc = $script:Cfg.Name }
    $projectName = 'ccd2-' + (Get-SanitizedName $nameSrc)
    $ctrDir = "/workspace/$projectDir"
    $cacheRoot = Get-CacheRoot

    # Optional podman run args (feature_args in `ccd`)
    $runArgs = New-Object System.Collections.Generic.List[string]
    # uv: host uv cache, symlinked into venvs
    $uvCache = $null
    if (Test-Feature 'uv') {
        $uvCache = Resolve-Cache 'uv' $o.CacheUv
        $runArgs.AddRange([string[]]@('-e', 'UV_LINK_MODE=symlink', '-v', "$($uvCache.Path):/home/node/.cache/uv"))
    }
    if (Test-Feature 'venv') { $runArgs.AddRange([string[]]@('-v', "${projectName}-venv:$ctrDir/.venv")) }
    if (Test-Feature 'playwright') { $runArgs.AddRange([string[]]@('-v', 'ccd2-playwright:/ms-playwright')) }
    if (Test-Feature 'firewall') { $runArgs.AddRange([string[]]@('--cap-add', 'NET_ADMIN', '--cap-add', 'NET_RAW')) }
    # podman inside the container: /proc and /sys unmasked, /dev/net/tun for pasta
    if (Test-Feature 'podman') { $runArgs.AddRange([string[]]@('--security-opt', 'unmask=ALL', '--device', '/dev/net/tun')) }

    # Extra CA certificates (TLS-inspecting proxy) from the cache (extra_ca_file /
    # extra_ca_args in `ccd`): the contract's entrypoint adds them to a bundle
    # the variables point at. Before env= of site and project, which then win.
    $caPem = Get-ExtraCaFile
    $hasCa = $caPem -ne ''
    if ($hasCa) {
        $runArgs.AddRange([string[]]@('-v', "${caPem}:$($script:ExtraCaMount):ro"))
        foreach ($v in $script:ExtraCaEnv) { $runArgs.AddRange([string[]]@('-e', $v)) }
    }

    $offlineDir = Join-Path $cacheRoot 'claude-code'
    if (Test-Feature 'claude') {
        Initialize-ClaudeHome $script:ClaudeHome
        $claudeHome = (Resolve-Path -LiteralPath $script:ClaudeHome).ProviderPath
        $runArgs.AddRange([string[]]@('-e', 'CLAUDE_CONFIG_DIR=/home/node/.claude',
            '-v', "${claudeHome}:/home/node/.claude",
            '-v', 'ccd2-claude-install:/home/node/.local/share/claude',
            '-v', 'ccd2-claude-state:/home/node/.local/state/claude'))
        # Offline Claude Code for the claude kit's start hook
        if (Test-Path -LiteralPath $offlineDir -PathType Container) {
            $runArgs.AddRange([string[]]@('-v', "${offlineDir}:/opt/ccd2/cache/claude-code:ro"))
        }
    }

    # Site env first, so a project's env= can override it (the last -e wins)
    foreach ($v in $siteEnvs) { $runArgs.AddRange([string[]]@('-e', $v)) }
    foreach ($v in $script:Cfg.Volumes) { $runArgs.AddRange([string[]]@('-v', $v.Replace('{project}', $projectName))) }
    foreach ($v in $script:Cfg.Envs) { $runArgs.AddRange([string[]]@('-e', $v)) }
    $mounts = Get-MountArgs $projectDir $homeDir
    if ($mounts.Args.Count -gt 0) { $runArgs.AddRange([string[]]$mounts.Args.ToArray()) }

    $portsSpec = $script:Cfg.Ports
    if ($o.Ports -ne '') { $portsSpec = $o.Ports }
    $ports = ''
    if ($portsSpec -ne '') {
        $ports = Get-PortRange $portsSpec
        $runArgs.AddRange([string[]]@('-p', (Get-PublishSpec $ports)))
    }

    $baseUrl = Get-EnvValue ($siteEnvs.ToArray() + $script:Cfg.Envs.ToArray()) 'ANTHROPIC_BASE_URL'

    # Firewall policy: every firewall-kit container receives an immutable
    # resolved file, including --firewall off and no firewall=. `Auto` alone
    # decides whether the required hook applies it before the command.
    $firewall = Resolve-Firewall $o.Firewall $site $homeLines $homeConf $baseUrl
    if ($firewall.Auto -and $firewall.Name -ne '' -and -not (Test-Feature 'firewall')) {
        Die "firewall profile '$($firewall.Name)' needs the firewall kit, which profile '$profName' does not have" @(
            'Use a profile with it (see: ccd profiles --details), or --firewall off.')
    }
    if (Test-Feature 'firewall') {
        # Make validation use the image's ccd2.provides.firewall label.
        $script:Cfg.Requires.Add('firewall')
    }
    $firewallFile = ''
    $firewallAutoFile = ''

    $tokenSetHere = $false
    try {
        if (Test-Feature 'firewall') {
            $firewallDir = Join-Path $script:DataRoot 'firewall'
            New-Item -ItemType Directory -Force -Path $firewallDir | Out-Null
            $firewallFile = Join-Path $firewallDir "$projectName-$PID.conf"
            # A genuinely empty file is the deny-by-default policy. Its parser
            # defaults dns=resolver and finds no allowed TCP target.
            $text = ''
            if ($firewall.Lines.Count -gt 0) {
                $parts = New-Object System.Collections.Generic.List[string]
                $parts.Add("# Firewall policy '$($firewall.Name)' of $projectName-$PID, written by ccd.ps1 from $($firewall.File)")
                if ($firewall.DisplayLines.Count -gt 0) {
                    $parts.Add('# ccd2-firewall-display-begin')
                    foreach ($displayLine in $firewall.DisplayLines) { $parts.Add("# $displayLine") }
                    $parts.Add('# ccd2-firewall-display-end')
                }
                foreach ($policyLine in $firewall.Lines) { $parts.Add($policyLine) }
                $text = ($parts -join "`n") + "`n"
            }
            [System.IO.File]::WriteAllText($firewallFile, $text, $script:Utf8NoBom)
            $runArgs.AddRange([string[]]@('-v', "${firewallFile}:$($script:FirewallMount):ro"))
            if ($firewall.Auto) {
                $firewallAutoFile = Join-Path $firewallDir "$projectName-$PID.auto"
                [System.IO.File]::WriteAllText($firewallAutoFile, '', $script:Utf8NoBom)
                $runArgs.AddRange([string[]]@('-v', "${firewallAutoFile}:$($script:FirewallAutoMount):ro"))
            }
        }

        # API token: passed by name (-e NAME, value from this process), so it is
        # never on a command line or on disk; removed again in finally
        if (Test-Feature 'claude') {
            $token = [Environment]::GetEnvironmentVariable($tokenEnv)
            if (-not $token -and $baseUrl -ne '') {
                $secure = Read-Host "API token for $baseUrl (input hidden; set `$env:$tokenEnv to skip this)" -AsSecureString
                $token = [System.Net.NetworkCredential]::new('', $secure).Password
            }
            if ($token) {
                if ([Environment]::GetEnvironmentVariable('ANTHROPIC_AUTH_TOKEN') -cne $token) {
                    $env:ANTHROPIC_AUTH_TOKEN = $token
                    $tokenSetHere = $true
                }
                $runArgs.AddRange([string[]]@('-e', 'ANTHROPIC_AUTH_TOKEN'))
                if ($baseUrl -ne '' -and -not $o.NoKeyCheck -and $env:CCD2_SKIP_KEY_CHECK -ne '1') {
                    Test-ApiToken $baseUrl $token
                }
            }
            $token = $null
        }

        Add-StepImages $steps
        $planned = @(Get-PlannedSteps $steps $o.Rebuild)
        $rebuildMsg = ''
        if ($o.Rebuild) {
            $rebuildMsg = '(full rebuild - no cache)'
        } elseif ($planned.Count -gt 0) {
            $rebuildMsg = '(rebuilding ' + (($planned | ForEach-Object { "$($_.Kind) $($_.Name)" }) -join ', ') + ' - source files changed)'
        }

        Write-Host 'Starting ccd podman container.'
        Write-Host "Project home     : $homeDir"
        Write-Host "Project dir      : $(Join-Path $homeDir $projectDir) (at $ctrDir)"
        Write-Host "Profile          : $profName"
        # The profile's description below its name, as in `ccd profiles`
        $profDesc = Get-ConfValue (Get-ConfOf 'profile' $profName) 'description'
        if ($profDesc -ne '') { foreach ($l in (Format-Wrapped 19 (' ' * 19) $profDesc)) { Write-Host $l } }
        if ($verbose) {
            Write-Host "ccd2 version     : $(Get-Ccd2Version)"
            Write-Host "Image            : $(Get-ProfileImage $profName) $rebuildMsg"
            if ($uvCache) {
                $uvNote = if ($uvCache.IsDefault) { ' (default)' } else { '' }
                Write-Host "UV cache         : $($uvCache.Path)$uvNote"
            }
            if (Test-Feature 'claude') {
                Write-Host "Claude home      : $($script:ClaudeHome)"
                $offlineNote = "none ($offlineDir missing)"
                if (Test-Path -LiteralPath $offlineDir) { $offlineNote = $offlineDir }
                Write-Host "Claude offline   : $offlineNote"
            }
            if (-not $hasCa) { Write-Host "Extra CA         : none ($(Join-Path $cacheRoot $script:ExtraCaFile) missing)" }
            if ($baseUrl -ne '') { Write-Host "Gateway          : $baseUrl" }
        }
        # Always shown when used: the container trusts more than the public CAs
        if ($hasCa) { Write-Host "Extra CA         : $caPem" }
        if ($ports.EndsWith(':lan')) {
            Write-Host "Ports            : $($ports -creplace ':lan$', '') (open to your network)"
        } elseif ($ports -ne '') {
            Write-Host "Ports            : $ports (only from this computer)"
        } elseif ($verbose) {
            Write-Host 'Ports            : none (use --ports to forward)'
        }
        if ($verbose) {
            Write-Host 'Persistent       : /persistent (volume ccd2-persistent, shared by all containers)'
        }
        foreach ($l in $mounts.Lines) { Write-Host "Mount            : $l" }
        # banner= of kits and profiles, in build order
        foreach ($b in $script:Cfg.Banners) {
            $i = $b.IndexOf(':')
            $label = $b.Substring(0, $i)
            foreach ($l in (Format-Wrapped 19 ('{0,-17}: ' -f $label) (Trim-Space $b.Substring($i + 1)))) { Write-Host $l }
        }
        # Always shown with the firewall kit: selection and activation differ.
        if (Test-Feature 'firewall') {
            if ($firewall.Auto) {
                Write-Host "Firewall         : $($firewall.Name) - $($firewall.Description)"
            } else {
                if ($firewall.Name -ne '') {
                    Write-Host "Firewall         : off (manual profile: $($firewall.Name) - $($firewall.Description))"
                    Write-Host 'Firewall reminder: sudo /usr/local/bin/init-firewall.sh'
                } else {
                    # No reminder: the deny-by-default policy would block Claude Code too
                    Write-Host 'Firewall         : off - network open, no profile selected'
                    Write-Host 'Firewall hint    : firewall=<name> in site\site.conf or ccd2.conf'
                }
            }
            if ($verbose) {
                if ($firewall.File -ne '') { Write-Host "Firewall profile : $($firewall.File)" }
                foreach ($l in $firewall.Lines) {
                    if ((Get-ConfKey $l) -cne 'description') { Write-Host "                   $l" }
                }
            }
        }
        Write-Host ''
        if ($ports -ne '') {
            Write-Host 'Servers inside the container must bind to 0.0.0.0 (not 127.0.0.1)'
            Write-Host 'to be reachable from the host on the forwarded ports.'
            Write-Host ''
        }
        Test-Memory $profName

        $runImage = Build-Profile $profName $steps $planned $o.Rebuild $verbose
        Assert-Requires $runImage $profName

        $cmd = '/bin/bash'
        if ($script:Cfg.Cmd -ne '') { $cmd = $script:Cfg.Cmd }
        $cmdWords = @($cmd -split '\s+' | Where-Object { $_ -ne '' })
        if ($cmdWords.Count -eq 0) { $cmdWords = @('/bin/bash') }

        # -t only with a real console; otherwise podman fails ("not a TTY")
        $tty = '-it'
        if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { $tty = '-i' }
        $projectSrc = Join-Path $homeDir $projectDir
        # Same options as run_container in `ccd` (see there for why)
        $argv = @('run', '--rm') + $runArgs.ToArray() + @(
            $tty,
            '--name', "$projectName-$PID",
            '--userns=keep-id:uid=1000,gid=1000',
            '--security-opt', 'label=disable',
            '--cap-add', 'AUDIT_WRITE',
            '-e', "CONTAINER_NAME=$projectName",
            '-e', "CCD2_PROJECT_DIR=$ctrDir",
            '-e', "CCD2_PROFILE=$profName",
            '-v', "${projectSrc}:$ctrDir",
            '-v', "${projectName}-commandhistory:/commandhistory",
            '-v', 'ccd2-persistent:/persistent',
            '-w', $ctrDir,
            $runImage) + $cmdWords
        & podman @argv
        $script:ExitCode = $LASTEXITCODE
    } finally {
        if ($tokenSetHere) { Remove-Item Env:ANTHROPIC_AUTH_TOKEN -ErrorAction SilentlyContinue }
        if ($firewallFile -ne '') { Remove-Item -LiteralPath $firewallFile -Force -ErrorAction SilentlyContinue }
        if ($firewallAutoFile -ne '') { Remove-Item -LiteralPath $firewallAutoFile -Force -ErrorAction SilentlyContinue }
    }
}

# Only run when executed, not when dot-sourced (tests)
if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Main ([string[]]$args)
    exit $script:ExitCode
}
