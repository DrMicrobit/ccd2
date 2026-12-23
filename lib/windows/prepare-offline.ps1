<#
.SYNOPSIS
  Fill the ccd2 cache on a Windows host with what containers and image builds
  cannot download themselves (no internet access in the podman machine, a
  TLS-inspecting proxy). See docs\windows.md.

.DESCRIPTION
  Writes to the cache root (CCD2_CACHE, default %LOCALAPPDATA%\ccd2\cache):
    claude-code\claude-code-linux-<arch>-<version>.tgz
        Claude Code release (npm package, sha512-checked). The claude kit's start
        hook installs it into the shared volume ccd2-claude-install; a newer file
        here updates Claude Code for all projects at their next start.
    ca\<host>-<n>.crt, ca\extra-ca.pem
        The CA certificates of the TLS chain that -CaHost presents on this host,
        one file each, saved only if Windows trusts that chain (else the old
        files are kept); -CaHost must be a host the proxy inspects (a public
        chain only adds public CAs). extra-ca.pem holds all *.crt of ca\ (also
        ones you add, in PEM format); containers started by ccd.ps1 trust them
        besides the system CAs. An extra-ca.pem made by hand, without any *.crt
        beside it, is never changed.
    kits\<kit>\<file>
        The pinned downloads (downloads.conf, sha256-checked) of the profiles'
        kits that have one. ccd.ps1 mounts kits\<kit>\ into that kit's build,
        which takes its files from there instead of downloading them.
    images\*.tar   (only with -SaveImages)
        The base images of the profiles, for hosts that cannot pull them.
  It also pulls those base images (podman pull), unless -NoPull.

  Downloads go direct first, then through -Proxy with Windows sign-on
  (curl.exe --proxy-negotiate). Defaults for -Proxy, -CaHost and -Profiles come
  from proxy=, ca-host= and profiles= in site\site.conf.

  Run it again to update; files already there and verified are kept.

.PARAMETER Version     Claude Code version (default: latest)
.PARAMETER Arch        x64 (default) or arm64: must match the podman machine (uname -m)
.PARAMETER Proxy       Proxy URL for downloads (default: proxy= of site\site.conf)
.PARAMETER CaHost      Host to read the CA chain from (default: ca-host= of site\site.conf)
.PARAMETER Profiles    Profiles whose base images to pull and kit downloads to fetch,
                       separated by commas
                       (default: profiles= of site\site.conf, else the default profile)
.PARAMETER Keep        Claude Code versions to keep in the cache (default: 2)
.PARAMETER SaveImages  Also save the base images to images\*.tar
.PARAMETER Import      Directory laid out like the cache (e.g. a copy from another
                       machine): copies claude-code\, ca\ and kits\ files, loads images\*.tar
.PARAMETER NoClaude    Skip Claude Code
.PARAMETER NoCa        Skip the CA certificates
.PARAMETER NoKits      Skip the kit downloads
.PARAMETER NoPull      Skip pulling base images

.EXAMPLE
  .\lib\windows\prepare-offline.ps1
.EXAMPLE
  .\lib\windows\prepare-offline.ps1 -Profiles claude-minimal,web -SaveImages
.EXAMPLE
  .\lib\windows\prepare-offline.ps1 -Profiles claude-minimal,web
.EXAMPLE
  .\lib\windows\prepare-offline.ps1 -Import E:\ccd2-cache
#>
[CmdletBinding()]
param(
  [string] $Version = 'latest',
  [ValidateSet('x64', 'arm64')] [string] $Arch = 'x64',
  [string] $Proxy,
  [string] $CaHost,
  [string[]] $Profiles,
  [int] $Keep = 2,
  [switch] $SaveImages,
  [string] $Import,
  [switch] $NoClaude,
  [switch] $NoCa,
  [switch] $NoKits,
  [switch] $NoPull
)

# ccd.ps1 is dot-sourced for its config, profile and site helpers (it does not
# run its main then)
. (Join-Path $PSScriptRoot 'ccd.ps1')

$site = @(Read-Site)
if (-not $Proxy) { $Proxy = Get-ConfValue $site 'proxy' }
if (-not $CaHost) { $CaHost = Get-ConfValue $site 'ca-host' }
# powershell -File passes a,b as one string, not as an array
$Profiles = @($Profiles | ForEach-Object { $_ -split '[,\s]+' } | Where-Object { $_ })
if ($Profiles.Count -eq 0) { $Profiles = @(Get-ConfWords $site 'profiles') }
if ($Profiles.Count -eq 0) { $Profiles = @($script:DefaultProfile) }
foreach ($p in $Profiles) { Assert-Named 'profile' $p }

$cache = Get-CacheRoot
$claudeDir = Join-Path $cache 'claude-code'
$caDir = Join-Path $cache 'ca'
$kitCacheDir = Join-Path $cache 'kits'
$imagesDir = Join-Path $cache 'images'
New-Item -ItemType Directory -Force -Path $cache | Out-Null
$cache = (Resolve-Path -LiteralPath $cache).ProviderPath
Write-Host "Cache: $cache"
$failed = $false

# Download $Url to $OutFile: direct, then through the proxy with Windows sign-on
function Invoke-Download([string] $Url, [string] $OutFile) {
  $attempts = @(, @('-fsSL', '-m', '900', '--ssl-no-revoke'))
  if ($Proxy) {
    $attempts += , @('-fsSL', '-m', '900', '--ssl-no-revoke', '-x', $Proxy, '--proxy-negotiate', '-U', ':')
  }
  foreach ($a in $attempts) {
    & curl.exe @a -o $OutFile $Url 2>$null
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $OutFile) -and (Get-Item -LiteralPath $OutFile).Length -gt 0) {
      return $true
    }
  }
  Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue
  return $false
}

function Test-Sha512([string] $File, [string] $Integrity) {
  if ($Integrity -notmatch '^sha512-(.+)$') { return $false }
  $expected = $Matches[1]
  $sha = [System.Security.Cryptography.SHA512]::Create()
  $fs = [System.IO.File]::OpenRead($File)
  try { $actual = [Convert]::ToBase64String($sha.ComputeHash($fs)) } finally { $fs.Dispose(); $sha.Dispose() }
  return ($actual -eq $expected)
}

# Version of a cache file name claude-code-linux-<arch>-<version>.tgz, as a
# sortable [version] (0.0 if it is none)
function Get-TgzVersion([string] $FileName) {
  $v = $FileName -replace '^claude-code-linux-[a-z0-9]+-', '' -replace '\.tgz$', ''
  $parsed = $null
  if ([version]::TryParse($v, [ref]$parsed)) { return $parsed }
  return [version]'0.0'
}

# Keep the newest $Keep Claude Code versions of $Arch
function Remove-OldClaude {
  $files = @(Get-ChildItem -LiteralPath $claudeDir -Filter "claude-code-linux-$Arch-*.tgz" -File -ErrorAction SilentlyContinue |
    Sort-Object { Get-TgzVersion $_.Name } -Descending)
  if ($files.Count -gt $Keep) {
    foreach ($f in $files[$Keep..($files.Count - 1)]) {
      Remove-Item -LiteralPath $f.FullName -Force
      Write-Host "  removed old $($f.Name)"
    }
  }
}

# $true if directory $Dir holds an extra-ca.pem that was made by hand: no *.crt beside it
function Test-OwnCaBundle([string] $Dir) {
  return ((Test-Path -LiteralPath (Join-Path $Dir 'extra-ca.pem') -PathType Leaf) -and
    @(Get-ChildItem -LiteralPath $Dir -Filter '*.crt' -File).Count -eq 0)
}

# Rebuild ca\extra-ca.pem from all ca\*.crt (PEM, LF). One made by hand (there are no *.crt) is
# left alone (update_ca_bundle in lib/prepare-offline.sh).
function Update-CaBundle {
  $text = ''
  $n = 0
  foreach ($f in @(Get-ChildItem -LiteralPath $caDir -Filter '*.crt' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
    $cert = [System.IO.File]::ReadAllText($f.FullName) -replace "`r`n", "`n"
    if (-not $cert.Contains('-----BEGIN CERTIFICATE-----')) {
      Warn "$($f.FullName) is no PEM certificate, left out"
      continue
    }
    $text += $cert.TrimEnd("`n") + "`n"
    $n++
  }
  if ($n -eq 0) { return }
  [System.IO.File]::WriteAllText((Join-Path $caDir 'extra-ca.pem'), $text, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host "  ca\extra-ca.pem: $n certificate file(s)"
}

# The fully qualified base images (from= of the root core) of profiles $Names
function Get-BaseImages([string[]] $Names) {
  $images = New-Object System.Collections.Generic.List[string]
  foreach ($p in $Names) {
    $chain = @(Get-ProfileChain $p)   # @(): one profile would be a string
    $core = Get-ConfValue (Get-ConfOf 'profile' $chain[0]) 'core'
    $from = Get-ConfValue (Get-ConfOf 'core' $core) 'from'
    if (-not $images.Contains($from)) { $images.Add($from) }
  }
  return $images.ToArray()
}

# The kits of profiles $Names that have pinned downloads (downloads.conf)
function Get-DownloadKits([string[]] $Names) {
  $kits = New-Object System.Collections.Generic.List[string]
  foreach ($p in $Names) {
    foreach ($s in @(Get-Steps @(Get-ProfileChain $p))) {
      if ($s.Kind -ne 'kit' -or $kits.Contains($s.Name)) { continue }
      if (Test-Path -LiteralPath (Join-Path (Join-Path $script:KitsDir $s.Name) 'downloads.conf') -PathType Leaf) {
        $kits.Add($s.Name)
      }
    }
  }
  return $kits.ToArray()
}

function Test-Sha256([string] $File, [string] $Expected) {
  return ((Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -eq $Expected)
}

function Get-ImageTarName([string] $Image) {
  return (($Image -replace '[^A-Za-z0-9._-]', '_') + '.tar')
}

# The CA certificates (leaf left out, root last) of the TLS chain $TargetHost
# presents, as Windows built it from the handshake and its certificate stores.
# Throws unless Windows trusts the chain for that name: containers trust what is
# saved, so a chain from another network (a man-in-the-middle) must not be.
function Get-TrustedCaChain([string] $TargetHost) {
  $state = @{ Errors = 'RemoteCertificateNotAvailable'; Certs = @(); Status = @() }
  # Records Windows' verdict and returns true, so the handshake ends and the
  # reasons can be reported. The chain is reset after the callback: copy it.
  $check = {
    param($s, $certificate, $chain, $sslPolicyErrors)
    $state.Errors = [string]$sslPolicyErrors
    if ($chain) {
      $state.Certs = @($chain.ChainElements | ForEach-Object {
          New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 -ArgumentList (, $_.Certificate.RawData) })
      $state.Status = @($chain.ChainStatus | ForEach-Object { $_.StatusInformation.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    }
    return $true
  }.GetNewClosure()
  $tcp = $null
  $ssl = $null
  try {
    $tcp = New-Object System.Net.Sockets.TcpClient($TargetHost, 443)
    $ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false,
      ($check -as [System.Net.Security.RemoteCertificateValidationCallback]))
    $ssl.AuthenticateAsClient($TargetHost)
  } finally {
    if ($ssl) { $ssl.Dispose() }
    if ($tcp) { $tcp.Dispose() }
  }
  if ($state.Errors -ne 'None') {
    $why = $state.Errors
    if ($state.Status.Count -gt 0) { $why += ': ' + ($state.Status -join '; ') }
    $presented = ($state.Certs | ForEach-Object { $_.Subject }) -join ' <- '
    throw "Windows does not trust the TLS chain of $TargetHost ($why). Presented: $presented"
  }
  return @($state.Certs | Select-Object -Skip 1)
}

# ---- import from a directory -------------------------------------------------
if ($Import) {
  if (-not (Test-Path -LiteralPath $Import -PathType Container)) { Die "'$Import' is not a directory" }
  Write-Host "Importing from $Import ..."
  $subs = New-Object System.Collections.Generic.List[string]
  $subs.Add('claude-code')
  $srcKits = Join-Path $Import 'kits'
  if (Test-Path -LiteralPath $srcKits -PathType Container) {
    foreach ($d in @(Get-ChildItem -LiteralPath $srcKits -Directory)) { $subs.Add('kits\' + $d.Name) }
  }
  foreach ($sub in $subs) {
    $src = Join-Path $Import $sub
    if (Test-Path -LiteralPath $src -PathType Container) {
      $dst = Join-Path $cache $sub
      New-Item -ItemType Directory -Force -Path $dst | Out-Null
      Get-ChildItem -LiteralPath $src -File | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
        Write-Host "  $sub\$($_.Name)"
      }
    }
  }
  $srcCa = Join-Path $Import 'ca'
  if (Test-Path -LiteralPath $srcCa -PathType Container) { New-Item -ItemType Directory -Force -Path $caDir | Out-Null }
  if (Test-OwnCaBundle $srcCa) {
    # Made by hand there: only if there are no certificates here
    $pem = Join-Path $caDir 'extra-ca.pem'
    if (Test-Path -LiteralPath $pem) {
      Warn "$pem exists, the one of $Import was not copied"
      $failed = $true
    } else {
      Copy-Item -LiteralPath (Join-Path $srcCa 'extra-ca.pem') -Destination $pem
      Write-Host '  ca\extra-ca.pem'
    }
  } else {
    Get-ChildItem -LiteralPath $srcCa -Filter '*.crt' -File -ErrorAction SilentlyContinue | ForEach-Object {
      Copy-Item -LiteralPath $_.FullName -Destination $caDir -Force
      Write-Host "  ca\$($_.Name)"
    }
    Update-CaBundle
  }
  $srcImages = Join-Path $Import 'images'
  if (Test-Path -LiteralPath $srcImages -PathType Container) {
    Get-ChildItem -LiteralPath $srcImages -Filter '*.tar' -File | ForEach-Object {
      Write-Host "  podman load $($_.Name)"
      & podman load -i $_.FullName
      if ($LASTEXITCODE -ne 0) { Warn "podman load of $($_.Name) failed"; $failed = $true }
    }
  }
  Write-Host 'Import done.'
  if ($failed) { exit 1 }
  exit 0
}

if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
  Die 'curl.exe not found (it ships with Windows 10/11)'
}

# ---- 1. Claude Code ------------------------------------------------------------
if (-not $NoClaude) {
  New-Item -ItemType Directory -Force -Path $claudeDir | Out-Null
  $pkg = "claude-code-linux-$Arch"
  Write-Host "Claude Code: resolving @anthropic-ai/$pkg@$Version ..."
  $metaFile = Join-Path ([System.IO.Path]::GetTempPath()) "ccd2-$pkg-meta.json"
  if (-not (Invoke-Download "https://registry.npmjs.org/@anthropic-ai/$pkg/$Version" $metaFile)) {
    Warn "cannot reach the npm registry (direct$(if ($Proxy) { " or via $Proxy" })); Claude Code not updated"
    $failed = $true
  } else {
    $meta = Get-Content -LiteralPath $metaFile -Raw | ConvertFrom-Json
    Remove-Item -LiteralPath $metaFile -Force -ErrorAction SilentlyContinue
    $tgz = Join-Path $claudeDir "$pkg-$($meta.version).tgz"
    if ((Test-Path -LiteralPath $tgz) -and (Test-Sha512 $tgz $meta.dist.integrity)) {
      Write-Host "  already there and verified: $(Split-Path -Leaf $tgz)"
    } else {
      Write-Host "  downloading $($meta.version) (~200 MB) ..."
      $part = "$tgz.part"
      if (-not (Invoke-Download $meta.dist.tarball $part)) {
        Warn 'Claude Code download failed'
        $failed = $true
      } elseif (-not (Test-Sha512 $part $meta.dist.integrity)) {
        Remove-Item -LiteralPath $part -Force
        Warn 'Claude Code integrity check FAILED, file removed; try again'
        $failed = $true
      } else {
        Move-Item -LiteralPath $part -Destination $tgz -Force
        Write-Host "  downloaded and verified: $(Split-Path -Leaf $tgz)"
      }
    }
    Remove-OldClaude
  }
}

# ---- 2. CA certificates ----------------------------------------------------------
if (-not $NoCa) {
  New-Item -ItemType Directory -Force -Path $caDir | Out-Null
  if (-not $CaHost) {
    Write-Host 'CA certificates: no -CaHost (or ca-host= in site\site.conf)'
  } elseif (Test-OwnCaBundle $caDir) {
    Warn ("$(Join-Path $caDir 'extra-ca.pem') was not made by this script (no .crt files beside it): kept as it is`n" +
      "  To replace it by the certificates of $CaHost, remove it and run this again.")
  } else {
    Write-Host "CA certificates: reading the TLS chain of $CaHost ..."
    try {
      $cas = @(Get-TrustedCaChain $CaHost)
      $prefix = ($CaHost -replace '[^A-Za-z0-9.-]', '_')
      # Old files only go once the new chain is trusted.
      # One file per certificate: update-ca-certificates only reads the first of a file
      Get-ChildItem -LiteralPath $caDir -Filter "$prefix-*.crt" -File | Remove-Item -Force
      $n = 0
      foreach ($cert in $cas) {
        $n++
        $body = "-----BEGIN CERTIFICATE-----`n" +
          ([Convert]::ToBase64String($cert.RawData, [Base64FormattingOptions]::InsertLineBreaks) -replace "`r`n", "`n") +
          "`n-----END CERTIFICATE-----`n"
        $out = Join-Path $caDir ('{0}-{1}.crt' -f $prefix, $n)
        [System.IO.File]::WriteAllText($out, $body, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host ('  {0}: {1}' -f (Split-Path -Leaf $out), $cert.Subject)
      }
      if ($n -eq 0) {
        Write-Host '  no CA certificate in the chain'
      } else {
        # To compare with certmgr.msc (Trusted Root Certification Authorities)
        Write-Host "  trusted by Windows; root thumbprint $($cas[-1].Thumbprint)"
      }
    } catch {
      Warn ("CA certificates of $CaHost not saved, the existing ca\ files are kept: $($_.Exception.Message)`n" +
        '  Run it on the network of the TLS-inspecting proxy, with its CA in the Windows certificate store,' +
        "`n  and with -CaHost a host the proxy inspects.")
      $failed = $true
    }
  }
  Update-CaBundle
}

# ---- 3. Kit downloads ------------------------------------------------------------
if (-not $NoKits) {
  $debArch = if ($Arch -eq 'arm64') { 'arm64' } else { 'amd64' }   # dpkg names
  foreach ($kit in @(Get-DownloadKits $Profiles)) {
    $conf = Join-Path (Join-Path $script:KitsDir $kit) 'downloads.conf'
    $dst = Join-Path $kitCacheDir $kit
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    Write-Host "Kit ${kit}:"
    $listed = New-Object System.Collections.Generic.List[string]
    foreach ($l in @(Read-Conf $conf @('download'))) {
      # <name> <arch> <file> <sha256> <url>
      $w = @((Get-ConfRaw $l).Split([char[]]@(32, 9), [System.StringSplitOptions]::RemoveEmptyEntries))
      if ($w.Count -ne 5) { Die "${conf}: expected download=<name> <arch> <file> <sha256> <url>, got '$l'" }
      $listed.Add($w[2])
      if ($w[1] -ne 'all' -and $w[1] -ne $debArch) { continue }
      $file = Join-Path $dst $w[2]
      if ((Test-Path -LiteralPath $file) -and (Test-Sha256 $file $w[3])) {
        Write-Host "  already there and verified: $($w[2])"
        continue
      }
      $part = "$file.part"
      if (-not (Invoke-Download $w[4] $part)) {
        Warn "download of $($w[2]) failed ($($w[4]))"
        $failed = $true
      } elseif (-not (Test-Sha256 $part $w[3])) {
        Remove-Item -LiteralPath $part -Force
        Warn "$($w[2]): sha256 does not match downloads.conf, file removed"
        $failed = $true
      } else {
        Move-Item -LiteralPath $part -Destination $file -Force
        Write-Host "  downloaded and verified: $($w[2])"
      }
    }
    # Files the kit no longer lists (older versions)
    foreach ($f in @(Get-ChildItem -LiteralPath $dst -File)) {
      if (-not $listed.Contains($f.Name)) {
        Remove-Item -LiteralPath $f.FullName -Force
        Write-Host "  removed old $($f.Name)"
      }
    }
  }
}

# ---- 4. Base images ------------------------------------------------------------------
if (-not $NoPull -or $SaveImages) {
  Assert-Podman
  foreach ($img in (Get-BaseImages $Profiles)) {
    if (-not $NoPull) {
      Write-Host "Base image: podman pull $img"
      & podman pull $img
      if ($LASTEXITCODE -ne 0) { Warn "podman pull $img failed"; $failed = $true; continue }
    }
    if ($SaveImages) {
      New-Item -ItemType Directory -Force -Path $imagesDir | Out-Null
      $tar = Join-Path $imagesDir (Get-ImageTarName $img)
      Write-Host "  podman save -> images\$(Split-Path -Leaf $tar)"
      Remove-Item -LiteralPath $tar -Force -ErrorAction SilentlyContinue
      & podman save -o $tar $img
      if ($LASTEXITCODE -ne 0) { Warn "podman save $img failed"; $failed = $true }
    }
  }
}

Write-Host ''
if ($failed) {
  Write-Host 'Done, with warnings (see above).'
  exit 1
}
Write-Host 'Done. Next: ccd init <dir>, then ccd <dir>   (see docs\windows.md)'
exit 0
