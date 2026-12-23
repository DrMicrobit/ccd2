<#
.SYNOPSIS
  One-off probe: which package sources can podman builds and containers reach
  on this Windows host, do build-time mounts of Windows paths work, and can
  the host itself download them. Decides how the agent-essentials and
  powershell kits get their files offline.

.DESCRIPTION
  Writes one line per test to -OutFile (and the console). The file may contain
  internal host names: keep it out of Git.

  Tests:
    context    podman version, user-mode networking, proxy variable names
    container  curl inside a container of -Image, system CA store and, for
               HTTPS, also with the cache's ca\extra-ca.pem added
    build      podman build -v <Windows dir>: mount readable? network?
    host       curl.exe direct and through proxy= of site\site.conf

.PARAMETER OutFile  Result file (default .\ccd2-network-test.txt)
.PARAMETER Image    Image to probe from (default: the core-dev image)
.PARAMETER Proxy    Proxy for the host test (default: proxy= of site\site.conf)

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File lib\windows\test-build-network.ps1
#>
[CmdletBinding()]
param(
  [string] $OutFile = '.\ccd2-network-test.txt',
  [string] $Image = 'docker.io/library/node:24-trixie',
  [string] $Proxy
)

# ccd.ps1 is dot-sourced for its site, cache and podman helpers (it does not
# run its main then)
. (Join-Path $PSScriptRoot 'ccd.ps1')

# .NET resolves relative paths against the process directory, not the PowerShell location
$OutFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
$script:Results = New-Object System.Collections.Generic.List[string]
function Out-Line([string] $s) {
  Write-Host $s
  $script:Results.Add($s)
}

function Get-Short([string] $s) {
  $s = ($s -replace '\s+', ' ').Trim()
  if ($s.Length -gt 120) { $s = $s.Substring(0, 120) }
  return $s
}

# label, URL: what the offline kits would download
$urls = @(
  @('debian-http', 'http://deb.debian.org/debian/dists/trixie/InRelease'),
  @('debsec-http', 'http://deb.debian.org/debian-security/dists/trixie-security/InRelease'),
  @('debian-https', 'https://deb.debian.org/debian/dists/trixie/InRelease'),
  @('github-asset', 'https://github.com/jqlang/jq/releases/download/jq-1.8.1/jq-linux-amd64'),
  @('psgallery', 'https://www.powershellgallery.com/api/v2/package/Pester'),
  @('ms-packages', 'https://packages.microsoft.com/config/debian/12/packages-microsoft-prod.deb')
)

Assert-Podman
$site = @(Read-Site)
if (-not $Proxy) { $Proxy = Get-ConfValue $site 'proxy' }
$caPem = Join-Path (Get-CacheRoot) 'ca\extra-ca.pem'
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('ccd2-netprobe-' + [System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

try {
  # ---- context ----------------------------------------------------------------
  Out-Line '== context'
  Out-Line ('powershell        ' + $PSVersionTable.PSVersion)
  $v = (& podman version --format '{{.Client.Version}}/{{.Server.Version}}' 2>&1 | ForEach-Object { "$_" }) -join ' '
  Out-Line ('podman client/srv ' + (Get-Short $v))
  $umn = 'unknown'
  try {
    $m = @((& podman machine inspect 2>$null) -join "`n" | ConvertFrom-Json)
    if ($m.Count -gt 0 -and $m[0].PSObject.Properties['UserModeNetworking']) { $umn = [string]$m[0].UserModeNetworking }
  } catch { }
  Out-Line ('user-mode network ' + $umn)
  $hostProxyVars = @(Get-ChildItem Env: | Where-Object { $_.Name -match '_proxy$' } | ForEach-Object { $_.Name })
  Out-Line ('host proxy vars   ' + $(if ($hostProxyVars.Count) { $hostProxyVars -join ' ' } else { 'none' }))
  Out-Line ('site proxy=       ' + $(if ($Proxy) { 'set' } else { 'not set' }))
  Out-Line ('extra-ca.pem      ' + $(if (Test-Path -LiteralPath $caPem -PathType Leaf) { 'present' } else { "missing ($caPem)" }))

  # ---- container ------------------------------------------------------------
  Out-Line ''
  Out-Line "== container ($Image)"
  $probe = @'
#!/bin/sh
names=$(env | grep -i '_proxy=' | cut -d= -f1 | tr '\n' ' ')
echo "proxy vars     ${names:-none}"
all=""
if [ -f /probe/extra-ca.pem ]; then
    cat /etc/ssl/certs/ca-certificates.crt /probe/extra-ca.pem > /tmp/all.pem && all=/tmp/all.pem
fi
probe() {
    code=$(curl -sS -L -r 0-0 -o /dev/null --connect-timeout 10 -m 20 -w '%{http_code}' "$@" 2>/tmp/err)
    rc=$?
    printf 'http=%s curl_exit=%s %s\n' "$code" "$rc" "$(head -c 120 /tmp/err | tr '\n' ' ')"
}
while read -r label url; do
    printf '%-14s system-ca  ' "$label"; probe "$url"
    case "$url" in
        https:*) if [ -n "$all" ]; then printf '%-14s +extra-ca  ' "$label"; probe --cacert "$all" "$url"; fi ;;
    esac
done < /probe/urls.txt
'@
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText((Join-Path $tmp 'probe.sh'), ($probe -replace "`r`n", "`n"), $utf8)
  $urlText = ($urls | ForEach-Object { $_[0] + ' ' + $_[1] }) -join "`n"
  [System.IO.File]::WriteAllText((Join-Path $tmp 'urls.txt'), $urlText + "`n", $utf8)
  if (Test-Path -LiteralPath $caPem -PathType Leaf) { Copy-Item -LiteralPath $caPem -Destination (Join-Path $tmp 'extra-ca.pem') }
  $out = & podman run --rm --security-opt label=disable -v "${tmp}:/probe:ro" --entrypoint /bin/sh $Image /probe/probe.sh 2>&1
  $runRc = $LASTEXITCODE
  foreach ($l in $out) { Out-Line ("$l".TrimEnd()) }
  if ($runRc -ne 0) { Out-Line "podman run exit code $runRc" }

  # ---- build ----------------------------------------------------------------
  Out-Line ''
  Out-Line '== build (podman build -v <Windows dir>)'
  $buildDir = Join-Path $tmp 'build'
  New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
  [System.IO.File]::WriteAllText((Join-Path $buildDir 'marker.txt'), "mounted`n", $utf8)
  $containerfile = "FROM $Image`n" +
    'RUN echo "build-mount    $(cat /ccd2-probe/marker.txt 2>/dev/null || echo MISSING)"; ' +
    'echo "build-network  debian-http http=$(curl -sS -r 0-0 -o /dev/null --connect-timeout 10 -m 20 -w ''%{http_code}'' http://deb.debian.org/debian/dists/trixie/InRelease 2>&1 | head -c 120)"' + "`n"
  [System.IO.File]::WriteAllText((Join-Path $buildDir 'Containerfile'), $containerfile, $utf8)
  $tag = 'localhost/ccd2-netprobe:tmp'
  $out = & podman build --no-cache -t $tag -v "${buildDir}:/ccd2-probe:ro" -f (Join-Path $buildDir 'Containerfile') $buildDir 2>&1
  $buildRc = $LASTEXITCODE
  $hits = @($out | ForEach-Object { "$_" } | Where-Object { $_ -match '^build-(mount|network)' })
  foreach ($l in $hits) { Out-Line $l.TrimEnd() }
  if ($buildRc -ne 0 -or $hits.Count -eq 0) {
    Out-Line "podman build exit code $buildRc; last lines:"
    $out | Select-Object -Last 8 | ForEach-Object { Out-Line ('  ' + (Get-Short "$_")) }
  }
  & podman rmi -f $tag *> $null

  # ---- host -----------------------------------------------------------------
  Out-Line ''
  Out-Line '== host (curl.exe --ssl-no-revoke, Windows certificate store)'
  $modes = @(, @('direct', @()))
  if ($Proxy) { $modes += , @('proxy', @('-x', $Proxy, '--proxy-negotiate', '-U', ':')) }
  foreach ($mode in $modes) {
    foreach ($u in $urls) {
      $a = @('-sS', '-L', '-r', '0-0', '-o', 'NUL', '--connect-timeout', '10', '-m', '20', '--ssl-no-revoke', '-w', '%{http_code}') + $mode[1] + @($u[1])
      $res = & curl.exe @a 2>&1
      $rc = $LASTEXITCODE
      $code = ($res | Where-Object { $_ -is [string] }) -join ''
      $err = ($res | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { $_.ToString() }) -join ' '
      Out-Line ('{0,-14} {1,-7} http={2} curl_exit={3} {4}' -f $u[0], $mode[0], $code, $rc, (Get-Short $err))
    }
  }
} finally {
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  [System.IO.File]::WriteAllText($OutFile, (($script:Results -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
  Write-Host ''
  Write-Host "Written: $OutFile (may contain internal host names: do not commit it)"
}
