# Tests of ccd.ps1 functions that need no podman. Run in Windows PowerShell 5.1:
# powershell -NoProfile -ExecutionPolicy Bypass -File lib\tests\ccd_ps1_test.ps1
# (lib/tests/ccd_test.sh also runs it with pwsh, if that is installed)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
# ccd.ps1 normally receives this from Windows. Set a disposable value so this
# parser test can also run under PowerShell Core on a development host.
if (-not $env:LOCALAPPDATA) { $env:LOCALAPPDATA = [IO.Path]::GetTempPath() }
. (Join-Path $Root 'lib\windows\ccd.ps1')

$script:Failed = 0
function Assert-Eq([string] $Name, [string] $Expected, [string] $Actual) {
    if ($Expected -ceq $Actual) {
        Write-Host "PASS: $Name"
    } else {
        Write-Host "FAIL: $Name"
        Write-Host "      expected: '$Expected'"
        Write-Host "      actual:   '$Actual'"
        $script:Failed++
    }
}

$Temp = Join-Path ([IO.Path]::GetTempPath()) ('ccd2-ps1-test-' + [Guid]::NewGuid())
New-Item -ItemType Directory -Path $Temp | Out-Null
try {
    $Profile = Join-Path $Temp 'profile.conf'
    [IO.File]::WriteAllText($Profile, @'
# ignored source comment
# ccd2-firewall-display-begin
# First detail
#
# Second detail
# ccd2-firewall-display-end

description=Example policy
allow=example.com
'@, $script:Utf8NoBom)

    $parsed = Read-FirewallProfile $Profile
    Assert-Eq 'firewall profile: policy lines' 'description=Example policy|allow=example.com' ($parsed.Lines -join '|')
    Assert-Eq 'firewall profile: display lines' 'First detail||Second detail' ($parsed.DisplayLines -join '|')
    # The home example of site.examples\ (there is no profile built into the kit)
    $homeFw = Read-FirewallProfile (Join-Path $Root 'site.examples\home\firewall\home.conf')
    Assert-Eq 'firewall home template: description' 'description=home: Anthropic, npm, GitHub, VS Code, SSH' $homeFw.Lines[0]
    Assert-Eq 'firewall home template: SSH to any host' 'allow=0.0.0.0/0:22|allow=[::/0]:22' (@($homeFw.Lines | Where-Object { $_ -like 'allow=*:22' }) -join '|')

    # Format-Wrapped and Write-Entry (wrap_text, print_entry in ccd)
    $w76 = '0' * 76
    Assert-Eq 'wrap: fits one line' 'ab: x y' ((Format-Wrapped 4 'ab: ' 'x y') -join '|')
    Assert-Eq 'wrap: spaces collapse' 'ab: x y' ((Format-Wrapped 4 'ab: ' '  x   y ') -join '|')
    Assert-Eq 'wrap: empty text' 'ab: ' ((Format-Wrapped 4 'ab: ' '') -join '|')
    Assert-Eq 'wrap: exact fit' "ab: $w76" ((Format-Wrapped 4 'ab: ' $w76) -join '|')
    Assert-Eq 'wrap: hanging indent' "ab: $w76|    x" ((Format-Wrapped 4 'ab: ' "$w76 x") -join '|')
    Assert-Eq 'wrap: long word kept' "ab: x|    ${w76}12" ((Format-Wrapped 4 'ab: ' "x ${w76}12") -join '|')

    # Claude home: seeded with the shared status line, existing files kept
    $claudeHome = Join-Path $Temp 'claude'
    Initialize-ClaudeHome $claudeHome 6>$null
    $seeded = Join-Path $claudeHome 'statusline.sh'
    $settings = Join-Path $claudeHome 'settings.json'
    Assert-Eq 'claude home: statusline.sh' ([IO.File]::ReadAllText((Join-Path $Root 'lib\claude\statusline.sh'))) ([IO.File]::ReadAllText($seeded))
    Assert-Eq 'claude home: statusLine' 'bash /home/node/.claude/statusline.sh' (Get-Content -Raw $settings | ConvertFrom-Json).statusLine.command
    [IO.File]::WriteAllText($seeded, 'mine')
    [IO.File]::WriteAllText($settings, '{"statusLine": 1}')
    Initialize-ClaudeHome $claudeHome 6>$null
    Assert-Eq 'claude home: existing files kept' 'mine|{"statusLine": 1}' "$([IO.File]::ReadAllText($seeded))|$([IO.File]::ReadAllText($settings))"

    # memory= (the highest wins) and Format-Gib (format_gib in ccd)
    Assert-Eq 'format_gib: whole' '4.0 GiB' (Format-Gib 4096)
    Assert-Eq 'format_gib: rounds down' '1.8 GiB' (Format-Gib 1945)
    Reset-Conf
    Apply-Conf @('memory=512m') 'one'
    Assert-Eq 'memory: m' '512|one' "$($script:Cfg.MemoryMib)|$($script:Cfg.MemoryOrigin)"
    Apply-Conf @('memory=4g') 'two'
    Assert-Eq 'memory: g, higher wins' '4096|two' "$($script:Cfg.MemoryMib)|$($script:Cfg.MemoryOrigin)"
    Apply-Conf @('memory=1g') 'three'
    Assert-Eq 'memory: lower does not win' '4096|two' "$($script:Cfg.MemoryMib)|$($script:Cfg.MemoryOrigin)"

    # banner= (appended in build order; apply_conf in ccd)
    Reset-Conf
    Apply-Conf @('banner=Tool: run x') 'one'
    Apply-Conf @('banner=Seventeen chars a:   y z') 'two'
    Assert-Eq 'banner: appended in order' 'Tool: run x|Seventeen chars a:   y z' ($script:Cfg.Banners -join '|')
    $exe = (Get-Process -Id $PID).Path
    foreach ($bad in @('run x', 'Eighteen chars abc: x', 'Tool:', 'Tool:x')) {
        $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; Reset-Conf; Apply-Conf @('banner=$bad') 'src'; 'passed'"
        $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
        Assert-Eq "banner: refused '$bad'" "Error: src: banner expects <label>: <text> (label at most 17 characters), got '$bad'" ($out -join ' ')
    }

    # ccd install: which PATH entries are ccd2 copies (Test-LauncherDir); the
    # entry of another copy is replaced in place (Get-UpdatedPath)
    $cur = Join-Path $Temp 'cur'
    $other = Join-Path $Temp 'other'
    foreach ($c in @($cur, $other)) {
        New-Item -ItemType Directory -Path (Join-Path $c 'bin'), (Join-Path $c 'lib\windows') | Out-Null
        New-Item -ItemType File -Path (Join-Path $c 'bin\ccd.cmd'), (Join-Path $c 'lib\windows\ccd.ps1') | Out-Null
    }
    $noLib = Join-Path $Temp 'nolib'
    New-Item -ItemType Directory -Path (Join-Path $noLib 'bin') | Out-Null
    New-Item -ItemType File -Path (Join-Path $noLib 'bin\ccd.cmd') | Out-Null
    $launcherCases = @(
        @((Join-Path $cur 'bin'), $true),
        @((Join-Path $noLib 'bin'), $false),
        @((Join-Path $cur 'lib\windows'), $false),
        @((Join-Path $Temp 'gone\bin'), $false),
        @('', $false))
    foreach ($case in $launcherCases) {
        Assert-Eq "launcher dir: '$($case[0])'" ([string]$case[1]) ([string](Test-LauncherDir $case[0]))
    }
    $u = Get-UpdatedPath "A;$(Join-Path $other 'bin');B" (Join-Path $cur 'bin')
    Assert-Eq 'PATH: other copy replaced in place' "A;$(Join-Path $cur 'bin');B" $u.Path
    Assert-Eq 'PATH: other copy reported' (Join-Path $other 'bin') ($u.Removed -join ';')

    # ccd prune: keep set, filter, and Invoke-Prune against a podman stub (a
    # function shadows podman.exe)
    $keep = Get-KeptImages
    $psdevSteps = @(Get-Steps (Get-ProfileChain 'psdev'))
    Add-StepImages $psdevSteps
    Assert-Eq 'prune: keeps profile alias' 'True' $keep.Contains((Get-ProfileImage 'psdev'))
    Assert-Eq 'prune: keeps core step' 'True' $keep.Contains($psdevSteps[0].Image)
    Assert-Eq 'prune: keeps last step' 'True' $keep.Contains($psdevSteps[-1].Image)
    $listed = @($psdevSteps[-1].Image, (Get-ProfileImage 'psdev'), 'localhost/ccd2-kit-git:123',
        'localhost/ccd2-profile-gone:latest', 'localhost/other:1', 'docker.io/library/node:24-trixie',
        '<none>:<none>', 'localhost/ccd2-kit-zsh:456')
    Assert-Eq 'prune: unused selected' 'localhost/ccd2-kit-git:123|localhost/ccd2-profile-gone:latest|localhost/ccd2-kit-zsh:456' `
        ((Select-UnusedImages $listed $keep) -join '|')
    Assert-Eq 'prune: none unused' '' ((Select-UnusedImages @($psdevSteps[0].Image) $keep) -join '|')

    $script:StubImages = $listed
    $script:StubRmi = New-Object System.Collections.Generic.List[string]
    function podman {
        $global:LASTEXITCODE = 0
        if ($args[0] -ceq 'images') { return $script:StubImages }
        if ($args[0] -ceq 'rmi') {
            $script:StubRmi.Add($args[1])
            if ($args[1] -ceq 'localhost/ccd2-kit-zsh:456') { $global:LASTEXITCODE = 1 }
        }
    }
    $out = @(Invoke-Prune $false $false 6>&1 | ForEach-Object { "$_" })
    Assert-Eq 'prune: rmi of unused only' 'localhost/ccd2-kit-git:123|localhost/ccd2-profile-gone:latest|localhost/ccd2-kit-zsh:456' ($script:StubRmi -join '|')
    Assert-Eq 'prune: output' ('Removed localhost/ccd2-kit-git:123|Removed localhost/ccd2-profile-gone:latest|' +
        'Kept localhost/ccd2-kit-zsh:456 (podman rmi failed; in use by a container?)|' +
        'Untagged layers left behind are removed by: podman image prune') ($out -join '|')
    $script:StubRmi.Clear()
    $out = @(Invoke-Prune $true $false 6>&1 | ForEach-Object { "$_" })
    Assert-Eq 'prune --dry-run: no rmi' '' ($script:StubRmi -join '|')
    Assert-Eq 'prune --dry-run: lists' 'Would remove localhost/ccd2-kit-git:123|Would remove localhost/ccd2-profile-gone:latest|Would remove localhost/ccd2-kit-zsh:456' ($out -join '|')
    $script:StubImages = @($psdevSteps[0].Image)
    $out = @(Invoke-Prune $false $false 6>&1 | ForEach-Object { "$_" })
    Assert-Eq 'prune: nothing to do' 'No unused ccd images.' ($out -join '|')
    Remove-Item Function:\podman

    Assert-Eq 'prune: parse' 'prune|False' "$((Parse-Args @('prune')).Command)|$((Parse-Args @('prune')).DryRun)"
    Assert-Eq 'prune --dry-run: parse' 'True' "$((Parse-Args @('prune', '--dry-run')).DryRun)"
    $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; Parse-Args @('prune', '--x'); 'passed'"
    $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
    Assert-Eq 'prune: unknown flag' 'yes' $(if (($out -join ' ') -match "'ccd prune' only takes --dry-run, got '--x'") { 'yes' } else { $out -join ' ' })
    $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; Parse-Args @('prune', '--dry-run', 'x'); 'passed'"
    $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
    Assert-Eq 'prune: extra argument' 'yes' $(if (($out -join ' ') -match "'ccd prune' takes at most --dry-run") { 'yes' } else { $out -join ' ' })

    # ccd fetch (fetch_kit in ccd): parsing, helpers, and Invoke-Fetch against a
    # podman stub
    $o = Parse-Args @('fetch', 'playwright')
    Assert-Eq 'fetch: parse' 'fetch|playwright|0|' "$($o.Command)|$($o.FetchKit)|$(@($o.FetchArgs).Count)|$($o.Profile)"
    $o = Parse-Args @('fetch', '--profile', 'web', '--cache', 'C:\c', '--rebuild', '--verbose', '--', 'playwright', '1.58.2', '--only-shell', 'a b')
    Assert-Eq 'fetch: parse options' 'web|C:\c|True|True|playwright' "$($o.Profile)|$($o.Cache)|$($o.Rebuild)|$($o.Verbose)|$($o.FetchKit)"
    Assert-Eq 'fetch: args as they are' '1.58.2|--only-shell|a b' ($o.FetchArgs -join '|')
    $o = Parse-Args @('fetch', 'playwright', '--profile', 'x')
    Assert-Eq 'fetch: options end at the kit' '|--profile x' "$($o.Profile)|$($o.FetchArgs -join ' ')"
    foreach ($case in @(@("@('fetch')", 'Usage: ccd fetch'), @("@('fetch', '--ports', '1', 'playwright')", "'ccd fetch' only takes --profile, --cache, --rebuild and --verbose before the kit, got '--ports'"))) {
        $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; Parse-Args $($case[0]); 'passed'"
        $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
        Assert-Eq "fetch: parse refused $($case[0])" 'yes' $(if (($out -join ' ').Contains($case[1])) { 'yes' } else { $out -join ' ' })
    }
    # --ports: only this computer, unless :lan (parse_ports, port_args in ccd)
    foreach ($case in @(@('8000', '8000-8009', '127.0.0.1:8000-8009:8000-8009'), @('08000-8100', '8000-8100', '127.0.0.1:8000-8100:8000-8100'),
            @('8000:lan', '8000-8009:lan', '8000-8009:8000-8009'), @('8000-8100:lan', '8000-8100:lan', '8000-8100:8000-8100'))) {
        $ports = Get-PortRange $case[0]
        Assert-Eq "ports: $($case[0])" "$($case[1])|$($case[2])" "$ports|$(Get-PublishSpec $ports)"
    }
    foreach ($case in @(@('8000:LAN', 'expects'), @('8000:', 'expects'), @('8000:foo', 'expects'), @('127.0.0.1:8000', 'expects'), @('65530:lan', 'invalid port range 65530-65539'))) {
        $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; Get-PortRange '$($case[0])'; 'passed'"
        $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" }) -join ' '
        Assert-Eq "ports: refused $($case[0])" 'yes' $(if ($out.Contains($case[1]) -and -not $out.Contains('passed')) { 'yes' } else { $out })
    }
    # Default profile: first of the site's profiles=, else $script:DefaultProfile
    $savedSiteConf = $script:SiteConf
    $script:SiteConf = Join-Path $Temp 'default-site.conf'
    Assert-Eq 'default profile: no site' 'claude-minimal' (Get-DefaultProfile)
    [IO.File]::WriteAllText($script:SiteConf, "firewall=home`n", $script:Utf8NoBom)
    Assert-Eq 'default profile: site without profiles=' 'claude-minimal' (Get-DefaultProfile)
    [IO.File]::WriteAllText($script:SiteConf, "profiles=python web`n", $script:Utf8NoBom)
    Assert-Eq 'default profile: first of the site' 'python' (Get-DefaultProfile)
    $listed = @(Show-Profiles 6>&1 | ForEach-Object { "$_" })
    Assert-Eq 'default profile: marked once' '1' "$(@($listed | Where-Object { $_ -like '*(default)*' }).Count)"
    Assert-Eq 'default profile: marked' 'yes' $(if (($listed -join "`n") -match '(?m)^  python .*\(default\)$') { 'yes' } else { $listed -join ' ' })
    [IO.File]::WriteAllText($script:SiteConf, "profiles=nope`n", $script:Utf8NoBom)
    Assert-Eq 'default profile: unchecked for listings' 'nope' (Get-DefaultProfile -Unchecked)
    $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; `$script:SiteConf = '$($script:SiteConf)'; Get-DefaultProfile; 'passed'"
    $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" }) -join ' '
    Assert-Eq 'default profile: unknown name refused' 'yes' $(if ($out.Contains("default-site.conf: profiles=: unknown profile 'nope'") -and -not $out.Contains('passed')) { 'yes' } else { $out })
    $script:SiteConf = $savedSiteConf

    Assert-Eq 'fetch: profiles with a kit' 'bach-current web' ((Get-ProfilesWithKit 'playwright') -join ' ')
    Assert-Eq 'fetch: profiles with no such kit' '0' "$((Get-ProfilesWithKit 'nope').Count)"
    Assert-Eq 'fetch: psdev has no playwright' 'False' (Test-StepsHaveKit $psdevSteps 'playwright')
    Assert-Eq 'fetch: psdev has powershell' 'True' (Test-StepsHaveKit $psdevSteps 'powershell')
    Assert-Eq 'fetch: kit args' '-v|ccd2-playwright:/ms-playwright|-v|ccd2-x:/x|-e|A=1' `
        ((Get-FetchKitArgs @('features=playwright', 'volume={project}-v:/v', 'volume=ccd2-x:/x', 'env=A=1')) -join '|')
    Assert-Eq 'fetch: no kit args' '0' "$((Get-FetchKitArgs @('description=x')).Count)"

    $script:StubRuns = New-Object System.Collections.Generic.List[string]
    function podman {
        $global:LASTEXITCODE = 0
        if ($args[0] -ceq 'image' -and $args[1] -ceq 'inspect') {
            if ("$($args[3])" -like '*Config.User*') { return 'node|/workspace' }
            return 'ccd2.src-hash ccd2.provides.playwright '
        }
        if ($args[0] -ceq 'run') { $script:StubRuns.Add(($args -join ' ')); $global:LASTEXITCODE = 4 }
    }
    $savedCacheFlag = $script:CacheFlag
    $script:CacheFlag = Join-Path $Temp 'fetch-cache'
    $out = @(Invoke-Fetch 'playwright' 'web' @('1.58.2', '--only-shell', 'chromium') $false $false 6>&1 | ForEach-Object { "$_" })
    $webSteps = @(Get-Steps (Get-ProfileChain 'web'))
    Add-StepImages $webSteps
    $run = $script:StubRuns -join "`n"
    Assert-Eq 'fetch: one run' '1' "$($script:StubRuns.Count)"
    Assert-Eq 'fetch: run args' ("run --rm -v ccd2-playwright:/ms-playwright -i --name ccd2-fetch-playwright-$PID " +
        "--userns=keep-id:uid=1000,gid=1000 --security-opt label=disable --entrypoint /usr/local/bin/ccd2-playwright-fetch " +
        "$($webSteps[-1].Image) 1.58.2 --only-shell chromium") ($run -replace ' -it ', ' -i ')
    Assert-Eq 'fetch: exit status of the run' '4' "$($script:ExitCode)"
    Assert-Eq 'fetch: banner' 'Fetch            : kit playwright (/usr/local/bin/ccd2-playwright-fetch 1.58.2 --only-shell chromium)' $out[0]
    Assert-Eq 'fetch: banner network' 'Network          : open - no firewall, no project, no Claude home, no agent' $out[2]
    New-Item -ItemType Directory -Force -Path (Join-Path $Temp 'fetch-cache\ca') | Out-Null
    [IO.File]::WriteAllText((Join-Path $Temp 'fetch-cache\ca\extra-ca.pem'), "-----BEGIN CERTIFICATE-----`nMIIB`n-----END CERTIFICATE-----`n", $script:Utf8NoBom)
    $script:StubRuns.Clear()
    $out = @(Invoke-Fetch 'playwright' 'web' @() $false $true 6>&1 | ForEach-Object { "$_" })
    Assert-Eq 'fetch: CA dir as for builds' 'yes' $(if ($script:StubRuns[0].Contains("-v $(Join-Path $Temp 'fetch-cache\ca'):/opt/ccd2/cache/ca:ro")) { 'yes' } else { $script:StubRuns[0] })
    Assert-Eq 'fetch: no args' 'yes' $(if ($script:StubRuns[0].EndsWith('/usr/local/bin/ccd2-playwright-fetch ' + $webSteps[-1].Image)) { 'yes' } else { $script:StubRuns[0] })
    Assert-Eq 'fetch: verbose mount' 'Mount            : ccd2-playwright:/ms-playwright' (@($out | Where-Object { $_ -like 'Mount*' })[0])
    $script:CacheFlag = $savedCacheFlag
    $script:ExitCode = 0
    Remove-Item Function:\podman
    foreach ($case in @(@("Invoke-Fetch 'git' '' @() `$false `$false", "kit 'git' has no fetch command (fetch= in its kit.conf) Kits with one: playwright"),
            @("Invoke-Fetch 'playwright' '' @() `$false `$false", "the default profile 'claude-minimal' has no kit 'playwright'; choose a profile with --profile Profiles with it: bach-current web"),
            @("Invoke-Fetch 'playwright' 'python' @() `$false `$false", "profile 'python' has no kit 'playwright' Profiles with it: bach-current web"))) {
        $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; $($case[0]); 'passed'"
        $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
        Assert-Eq "fetch: refused: $($case[0])" 'yes' $(if (($out -join ' ').Contains($case[1])) { 'yes' } else { $out -join ' ' })
    }

    # --mount / mount= (split_mount_spec, mount_args in ccd)
    $m = Split-MountSpec 'a b' 'x'
    Assert-Eq 'mount spec: default ro' 'a b|ro' "$($m.Path)|$($m.Mode)"
    $m = Split-MountSpec 'C:\work\lib:rw' 'x'
    Assert-Eq 'mount spec: drive, rw' 'C:\work\lib|rw' "$($m.Path)|$($m.Mode)"
    $m = Split-MountSpec 'C:\work\lib:ro' 'x'
    Assert-Eq 'mount spec: drive, ro' 'C:\work\lib|ro' "$($m.Path)|$($m.Mode)"
    foreach ($case in @(@('ab:x', "Error: src: mount path 'ab:x' contains ':'"), @('C:\a:b:rw', "Error: src: mount path 'C:\a:b' contains ':'"),
            @(':rw', "Error: src: mount expects <dir>[:ro|:rw], got ':rw'"))) {
        $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; Split-MountSpec '$($case[0])' 'src'; 'passed'"
        $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
        Assert-Eq "mount spec: refused '$($case[0])'" 'yes' $(if (($out -join ' ').StartsWith($case[1])) { 'yes' } else { $out -join ' ' })
    }
    $o = Parse-Args @('--mount', 'a b', '--mount', 'c:rw', 'proj')
    Assert-Eq 'args: --mount repeatable' 'a b|c:rw' ($o.Mounts -join '|')

    Assert-Eq 'conf path: relative' (Join-Path 'base' 'x') (Expand-ConfPath 'x' 'base')
    Assert-Eq 'conf path: ~' (Join-Path $HOME 'x') (Expand-ConfPath '~/x' 'base')
    $absX = Join-Path $Temp 'x'
    Assert-Eq 'conf path: absolute' $absX (Expand-ConfPath $absX 'base')

    $mHome = Join-Path $Temp 'mh'
    New-Item -ItemType Directory -Path (Join-Path $mHome 'app'), (Join-Path $Temp 'lib'), (Join-Path $Temp 'data'),
        (Join-Path $Temp 'dup\lib'), (Join-Path $Temp 'other\app') | Out-Null
    $tempAbs = Get-AbsDir $Temp
    Reset-Conf
    Apply-Conf @('mount=../lib', 'mount=../data:rw') 'home.conf' $mHome
    $r = Get-MountArgs 'app' $mHome
    Assert-Eq 'mount: args' ("-v|$(Join-Path $tempAbs 'lib'):/workspace/lib:ro|-v|$(Join-Path $tempAbs 'data'):/workspace/data") ($r.Args -join '|')
    Assert-Eq 'mount: banner lines' ("$(Join-Path $tempAbs 'lib') (at /workspace/lib, read-only)|$(Join-Path $tempAbs 'data') (at /workspace/data, writable)") ($r.Lines -join '|')
    Reset-Conf
    Apply-Conf @("mount=$Temp") 'home.conf' $mHome
    $r = Get-MountArgs 'app' $mHome
    Assert-Eq 'mount: ro ancestor of home ok' 'yes' $(if (($r.Args -join '|') -match ':ro$') { 'yes' } else { $r.Args -join '|' })
    foreach ($case in @(@("mount=$Temp" + ':rw', 'writable: it holds the project home'), @("mount=$mHome" + ':rw', 'writable: it holds the project home'),
            @('mount=../other/app', 'that is the project directory'), @("mount=../lib`', 'mount=../dup/lib", 'another mount is there'),
            @('mount=../missing', 'is not a directory'))) {
        $probe = ". '$(Join-Path $Root 'lib\windows\ccd.ps1')'; Reset-Conf; Apply-Conf @('$($case[0])') 'home.conf' '$mHome'; Get-MountArgs 'app' '$mHome' | Out-Null; 'passed'"
        $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
        Assert-Eq "mount: refused $($case[0])" 'yes' $(if (($out -join ' ') -match [regex]::Escape($case[1])) { 'yes' } else { $out -join ' ' })
    }

    # easy-install.ps1: site packages (resolve, check, copy, -NewSite) in a fake ccd2 directory
    $easy = Join-Path $Root 'lib\windows\easy-install.ps1'
    . $easy
    # A probe runs code after dot-sourcing easy-install.ps1; 'yes' if its output matches $Pattern
    function Test-EasyDies([string] $Name, [string] $Code, [string] $Pattern) {
        $probe = ". '$easy'; $Code; 'passed'"
        $out = @(& $exe -NoProfile -Command $probe 2>&1 | ForEach-Object { "$_" })
        Assert-Eq $Name 'yes' $(if (($out -join ' ') -match $Pattern) { 'yes' } else { $out -join ' ' })
    }
    $er = Join-Path $Temp 'easy'
    $exDir = Join-Path $er 'site.examples'
    New-Item -ItemType Directory -Path $exDir, (Join-Path $er 'bin'), (Join-Path $er 'ACME') | Out-Null
    Copy-Item -LiteralPath (Join-Path $Root 'site.examples\home') -Destination (Join-Path $exDir 'home') -Recurse
    Copy-Item -LiteralPath (Join-Path $Root 'site.examples\company') -Destination (Join-Path $exDir 'company') -Recurse
    $acmeSite = Join-Path $er 'ACME\site'
    Copy-Item -LiteralPath (Join-Path $Root 'site.examples\home') -Destination $acmeSite -Recurse
    $acmeConf = Join-Path $acmeSite 'site.conf'

    $p = Resolve-SitePackage $er 'home'
    Assert-Eq 'easy: example resolved' "example|$(Join-Path $exDir 'home')" "$($p.Kind)|$($p.SiteDir)"
    $p = Resolve-SitePackage $er 'ACME'
    Assert-Eq 'easy: package resolved' "package|$acmeSite" "$($p.Kind)|$($p.SiteDir)"
    Assert-Eq 'easy: packages listed' 'ACME|company (template)|home' ((Get-SitePackageName $er) -join '|')
    Test-EasyDies 'easy: unknown package' "Resolve-SitePackage '$er' 'nope'" "no site package 'nope'.*Site packages: ACME, company \(template\), home"
    Test-EasyDies 'easy: reserved name' "Resolve-SitePackage '$er' 'bin'" "'bin' is a directory of ccd2 itself"
    Test-EasyDies 'easy: path as name' "Resolve-SitePackage '$er' '..'" "expects a name of letters"
    Test-EasyDies 'easy: name with a dot' "Resolve-SitePackage '$er' 'site.examples'" "expects a name of letters"
    New-Item -ItemType Directory -Path (Join-Path $er 'NOSITE') | Out-Null
    Test-EasyDies 'easy: package without site\' "Resolve-SitePackage '$er' 'NOSITE'" 'has no site. directory'
    New-Item -ItemType Directory -Path (Join-Path $exDir 'NOSITE') | Out-Null
    Test-EasyDies 'easy: ambiguous name' "Resolve-SitePackage '$er' 'NOSITE'" 'is ambiguous'

    $lines = @(Test-SitePackage (Resolve-SitePackage $er 'ACME'))
    Assert-Eq 'easy: package checked' 'firewall=home' ($lines -join '|')
    Assert-Eq 'easy: default profiles' 'claude-minimal' ((Get-SiteProfileName $lines) -join ' ')
    Assert-Eq 'easy: profiles=' 'psdev minimal' ((Get-SiteProfileName @('profiles=psdev minimal')) -join ' ')
    Test-EasyDies 'easy: template refused' "Test-SitePackage (Resolve-SitePackage '$er' 'company')" "is a template.*-NewSite <NAME> -From company"
    $acmeSiteCheck = "Test-SitePackage (Resolve-SitePackage '$er' 'ACME')"
    foreach ($case in @(
            @('firewall=nope', 'firewall=nope names no profile'),
            @('profiles=psdev nope', "unknown profile 'nope'"),
            @('nokey=1', "unknown key 'nokey'"),
            @('env=ANTHROPIC_BASE_URL=https://gw.example.com', 'placeholder host example.com'))) {
        [IO.File]::WriteAllText($acmeConf, "$($case[0])`n", $script:Utf8NoBom)
        Test-EasyDies "easy: refused $($case[0])" $acmeSiteCheck ([regex]::Escape($case[1]))
    }
    [IO.File]::WriteAllText($acmeConf, "env=A=1`r`n", $script:Utf8NoBom)
    Test-EasyDies 'easy: CR refused' $acmeSiteCheck 'Windows line endings'
    $gwProfile = Join-Path $acmeSite 'firewall\gw.conf'
    [IO.File]::WriteAllText($gwProfile, "allow-gateway=yes`n", $script:Utf8NoBom)
    [IO.File]::WriteAllText($acmeConf, "firewall=gw`n", $script:Utf8NoBom)
    Test-EasyDies 'easy: gateway profile without base URL' $acmeSiteCheck 'allow-gateway=yes.*no env=ANTHROPIC_BASE_URL'
    [IO.File]::WriteAllText($acmeConf, "firewall=gw`nenv=ANTHROPIC_BASE_URL=https://gw.corp.test`n", $script:Utf8NoBom)
    Assert-Eq 'easy: gateway profile with base URL' 'firewall=gw|env=ANTHROPIC_BASE_URL=https://gw.corp.test' ((Test-SitePackage (Resolve-SitePackage $er 'ACME')) -join '|')
    Remove-Item -LiteralPath $gwProfile
    [IO.File]::WriteAllText($acmeConf, '', $script:Utf8NoBom)

    # site\: copied, unchanged, different (refused, or replaced with a backup)
    $acme = Resolve-SitePackage $er 'ACME'
    $dst = Join-Path $er 'site'
    Assert-Eq 'easy: site copied' 'copied' (Install-SiteDir $acme $dst $false)
    Assert-Eq 'easy: site copy complete' '' ((Compare-SiteDir $acme.SiteDir $dst 'a' 'b') -join '|')
    Assert-Eq 'easy: site unchanged' 'unchanged' (Install-SiteDir $acme $dst $false)
    [IO.File]::WriteAllText((Join-Path $dst 'site.conf'), "env=A=1`n", $script:Utf8NoBom)
    [IO.File]::WriteAllText((Join-Path $dst 'firewall\mine.conf'), '', $script:Utf8NoBom)
    Remove-Item -LiteralPath (Join-Path $dst 'firewall\home.conf')
    Assert-Eq 'easy: site differences' ("only in a: $(Join-Path 'firewall' 'home.conf')|differs: site.conf|only in b: $(Join-Path 'firewall' 'mine.conf')") `
        ((Compare-SiteDir $acme.SiteDir $dst 'a' 'b') -join '|')
    Test-EasyDies 'easy: changed site refused' "Install-SiteDir (Resolve-SitePackage '$er' 'ACME') '$dst' `$false" 'holds other site settings.*differs: site.conf.*was changed since the easy install copied it.*-Force'
    Assert-Eq 'easy: site replaced' 'replaced' (Install-SiteDir $acme $dst $true 6>$null)
    Assert-Eq 'easy: replaced site complete' '' ((Compare-SiteDir $acme.SiteDir $dst 'a' 'b') -join '|')

    # The record in site\: an untouched copy of an older version of the package is updated
    $rec = Read-SiteRecord $dst
    Assert-Eq 'easy: record of the copy' "ACME|$(Get-SiteFingerprint $acme.SiteDir)" "$($rec.Package)|$($rec.Fingerprint)"
    Assert-Eq 'easy: record names the ccd2 version' (Get-Ccd2Version) $rec.Version
    Assert-Eq 'easy: record not compared' '' ((Compare-SiteDir $acme.SiteDir $dst 'a' 'b') -join '|')
    Assert-Eq 'easy: fingerprint changes with content' 'False' ([string]((Get-SiteFingerprint $acme.SiteDir) -ceq (Get-SiteFingerprint (Join-Path $exDir 'company'))))
    [IO.File]::WriteAllText($acmeConf, "env=B=2`n", $script:Utf8NoBom)
    Assert-Eq 'easy: untouched old copy updated' 'updated' (Install-SiteDir $acme $dst $false)
    Assert-Eq 'easy: updated site complete' 'env=B=2' ((Get-Content -LiteralPath (Join-Path $dst 'site.conf')) -join '|')
    Assert-Eq 'easy: record follows the update' (Get-SiteFingerprint $acme.SiteDir) (Read-SiteRecord $dst).Fingerprint
    $recFile = Join-Path $dst $script:SiteRecord
    [IO.File]::WriteAllText($recFile, ([IO.File]::ReadAllText($recFile) -replace 'package=ACME', 'package=OTHER'), $script:Utf8NoBom)
    [IO.File]::WriteAllText($acmeConf, '', $script:Utf8NoBom)
    Test-EasyDies 'easy: copy of another package refused' "Install-SiteDir (Resolve-SitePackage '$er' 'ACME') '$dst' `$false" "is a copy of the package 'OTHER'"
    Remove-Item -LiteralPath $recFile -Force
    Test-EasyDies 'easy: site without record refused' "Install-SiteDir (Resolve-SitePackage '$er' 'ACME') '$dst' `$false" 'was not copied there by the easy install'
    [IO.File]::WriteAllText($recFile, "package=ACME`nfingerprint=xyz`n", $script:Utf8NoBom)
    Assert-Eq 'easy: unreadable record ignored' '' ([string](Read-SiteRecord $dst))
    [IO.File]::WriteAllText($acmeConf, "env=B=2`n", $script:Utf8NoBom)
    Assert-Eq 'easy: same files, record rewritten' 'unchanged|ACME' "$(Install-SiteDir $acme $dst $false)|$((Read-SiteRecord $dst).Package)"
    $fresh = Join-Path $Temp 'fresh'
    Assert-Eq 'easy: fresh copy recorded' 'copied|ACME' "$(Install-SiteDir $acme $fresh $false)|$((Read-SiteRecord $fresh).Package)"
    [IO.File]::WriteAllText($acmeConf, '', $script:Utf8NoBom)

    # The version of a ccd2 directory (`ccd`: ccd2_version)
    $vz = Join-Path $Temp 'vzip'
    New-Item -ItemType Directory -Path (Join-Path $vz 'lib') | Out-Null
    Assert-Eq 'version: none' 'unknown' (Get-Ccd2Version $vz)
    [IO.File]::WriteAllText((Join-Path $vz 'lib\VERSION'), "0.2.0`n", $script:Utf8NoBom)
    Assert-Eq 'version: lib\VERSION of a zip' '0.2.0' (Get-Ccd2Version $vz)
    [IO.File]::WriteAllText((Join-Path $vz 'lib\VERSION'), "v0.2.0-3-gabc1234`n", $script:Utf8NoBom)
    Assert-Eq 'version: without the v' '0.2.0-3-gabc1234' (Get-Ccd2Version $vz)

    # -NewSite
    $n = Initialize-SitePackage $er 'Corp_1' 'company'
    Assert-Eq 'NewSite: site copied' 'True' ([string](Test-Path -LiteralPath (Join-Path $er 'Corp_1\site\site.conf') -PathType Leaf))
    Assert-Eq 'NewSite: TEMPLATE left out' 'False' ([string](Test-Path -LiteralPath (Join-Path $er "Corp_1\site\$($script:TemplateMarker)")))
    Assert-Eq 'NewSite: hints from TEMPLATE, without its comments' 'Fill in:|' ("$($n.Hints[0])|" + (@($n.Hints | Where-Object { $_.StartsWith('#') }) -join '|'))
    Assert-Eq 'NewSite: starter' (Join-Path $er 'corp_1_easyinstall.cmd') $n.Shim
    $shim = [IO.File]::ReadAllText($n.Shim)
    Assert-Eq 'NewSite: starter runs the package' 'True' ([string]$shim.Contains('"%~dp0lib\windows\easy-install.ps1" Corp_1 %*'))
    Assert-Eq 'NewSite: starter has no CR, labels or non-ASCII' 'True' ([string]($shim -cnotmatch "[\r]|(?m)^:|[^\x09\x0A\x20-\x7E]"))
    Test-EasyDies 'NewSite: existing package' "Initialize-SitePackage '$er' 'Corp_1' 'company'" 'exists already'
    Test-EasyDies 'NewSite: name of an example' "Initialize-SitePackage '$er' 'home' 'company'" 'name of an example'
    Test-EasyDies 'NewSite: unknown example' "Initialize-SitePackage '$er' 'X2' 'nope'" "no example 'nope'.*Examples: company home NOSITE"
    $n = Initialize-SitePackage $er 'HomeTeam' 'home'
    Assert-Eq 'NewSite: from home installs as it is' 'firewall=home' ((Test-SitePackage (Resolve-SitePackage $er 'HomeTeam')) -join '|')

    Assert-Eq 'easy: below dir' 'True|False|False' ("$(Test-Below (Join-Path $Temp 'a\b') $Temp)|$(Test-Below "$Temp-x" $Temp)|$(Test-Below $Temp '')")

    # prepare-offline.ps1 (rules of lib/prepare-offline.sh), as a child process without network: a
    # copy in a fake ccd2 directory, so without the site\ of this one, and with caches of its own
    $po = Join-Path $Temp 'prep'
    $poLib = Join-Path $po 'lib'
    New-Item -ItemType Directory -Path $poLib | Out-Null
    foreach ($d in @('windows', 'cores', 'kits', 'profiles')) {
        Copy-Item -LiteralPath (Join-Path (Join-Path $Root 'lib') $d) -Destination (Join-Path $poLib $d) -Recurse
    }
    $prepare = Join-Path $poLib 'windows\prepare-offline.ps1'
    $savedCache = $env:CCD2_CACHE
    $savedPath = $env:PATH
    if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
        # Only looked for, never run here
        [IO.File]::WriteAllText((Join-Path $po 'curl.exe'), "#!/bin/sh`nexit 1`n", $script:Utf8NoBom)
        & chmod +x (Join-Path $po 'curl.exe')
        $env:PATH = $po + [IO.Path]::PathSeparator + $env:PATH
    }
    # Runs it on the cache $Cache; its output in one line, with the exit status at the end
    function Invoke-Prepare([string] $Cache, [string[]] $Arguments) {
        $env:CCD2_CACHE = $Cache
        $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $prepare) + $Arguments
        $out = @(& $exe @argv 2>&1 | ForEach-Object { "$_" })
        return (($out -join ' ') + " rc=$LASTEXITCODE")
    }
    function Assert-Match([string] $Name, [string] $Pattern, [string] $Actual) {
        Assert-Eq $Name 'yes' $(if ($Actual -match $Pattern) { 'yes' } else { $Actual })
    }
    # A cache or import directory $Name with the files $Files (name in ca\ = content)
    function New-CaDir([string] $Name, [hashtable] $Files) {
        $ca = Join-Path (Join-Path $po $Name) 'ca'
        New-Item -ItemType Directory -Path $ca | Out-Null
        foreach ($f in $Files.Keys) { [IO.File]::WriteAllText((Join-Path $ca $f), $Files[$f], $script:Utf8NoBom) }
        return (Join-Path $po $Name)
    }
    function Get-Pem([string] $Dir) {
        $f = Join-Path $Dir 'ca\extra-ca.pem'
        if (-not (Test-Path -LiteralPath $f)) { return 'none' }
        return [IO.File]::ReadAllText($f)
    }
    function Get-TestCert([string] $Text) { return "-----BEGIN CERTIFICATE-----`n$Text`n-----END CERTIFICATE-----`n" }
    $caOnly = @('-NoClaude', '-NoKits', '-NoPull')
    $own = Get-TestCert 'OWN'
    $a = Get-TestCert 'AAA'
    $b = Get-TestCert 'BBB'

    try {
        # An extra-ca.pem made by hand (no .crt beside it)
        $c = New-CaDir 'c1' @{ 'extra-ca.pem' = $own }
        Assert-Match 'prepare: own extra-ca.pem, no host: no failure' ' rc=0$' (Invoke-Prepare $c $caOnly)
        Assert-Eq 'prepare: own extra-ca.pem, no host: unchanged' $own (Get-Pem $c)
        # The host does not exist: asking it would fail
        $out = Invoke-Prepare $c ($caOnly + @('-CaHost', 'ccd2-test.invalid'))
        Assert-Match 'prepare: own extra-ca.pem, -CaHost: kept, says so' 'was not made by this script.* rc=0$' $out
        Assert-Eq 'prepare: own extra-ca.pem, -CaHost: unchanged' $own (Get-Pem $c)

        # The bundle: all .crt with a PEM certificate
        $c = New-CaDir 'c2' @{ 'a.crt' = $a.Replace("`n", "`r`n"); 'b.crt' = $b; 'extra-ca.pem' = $own }
        Assert-Match 'prepare: bundle of all .crt' 'extra-ca.pem: 2 certificate file\(s\).* rc=0$' (Invoke-Prepare $c $caOnly)
        Assert-Eq 'prepare: bundle, no CR' ($a + $b) (Get-Pem $c)
        [IO.File]::WriteAllText((Join-Path $c 'ca\bad.crt'), "rubbish`n", $script:Utf8NoBom)
        Assert-Match 'prepare: a .crt without PEM: left out' 'bad.crt is no PEM certificate' (Invoke-Prepare $c $caOnly)
        Assert-Eq 'prepare: a .crt without PEM: others still there' ($a + $b) (Get-Pem $c)
        $c = New-CaDir 'c3' @{ 'bad.crt' = 'rubbish'; 'extra-ca.pem' = $own }
        [void](Invoke-Prepare $c $caOnly)
        Assert-Eq 'prepare: only a .crt without PEM: extra-ca.pem unchanged' $own (Get-Pem $c)
        $c = New-CaDir 'c4' @{ }
        Assert-Match 'prepare: no certificates: no failure' ' rc=0$' (Invoke-Prepare $c $caOnly)
        Assert-Eq 'prepare: no certificates: no extra-ca.pem' 'none' (Get-Pem $c)

        # -Import
        $src = New-CaDir 'i1' @{ 'extra-ca.pem' = $own }
        $c = Join-Path $po 'c5'
        Assert-Match 'prepare: import own extra-ca.pem' ' rc=0$' (Invoke-Prepare $c @('-Import', $src))
        Assert-Eq 'prepare: import own extra-ca.pem: copied' $own (Get-Pem $c)
        $c = New-CaDir 'c6' @{ 'extra-ca.pem' = $b }
        Assert-Match 'prepare: import, existing one kept' 'was not copied.* rc=1$' (Invoke-Prepare $c @('-Import', $src))
        Assert-Eq 'prepare: import, existing one unchanged' $b (Get-Pem $c)
        $src = New-CaDir 'i2' @{ 'a.crt' = $a; 'extra-ca.pem' = $a }
        $c = New-CaDir 'c7' @{ 'b.crt' = $b; 'extra-ca.pem' = $b }
        Assert-Match 'prepare: import .crt' ' rc=0$' (Invoke-Prepare $c @('-Import', $src))
        Assert-Eq 'prepare: import .crt: bundle of both' ($a + $b) (Get-Pem $c)

        New-Item -ItemType Directory -Path (Join-Path $po 'i3') | Out-Null
        [IO.File]::Delete((Join-Path $c 'ca\extra-ca.pem'))
        Assert-Match 'prepare: import without ca\' ' rc=0$' (Invoke-Prepare $c @('-Import', (Join-Path $po 'i3')))
        Assert-Eq 'prepare: import without ca\: bundle rebuilt' ($a + $b) (Get-Pem $c)

        # -Profiles: a list in one argument (powershell -File), or an array (within PowerShell)
        $none = @('-NoClaude', '-NoCa', '-NoKits', '-NoPull')
        $c = Join-Path $po 'c8'
        foreach ($list in @('claude-minimal,web', 'claude-minimal web')) {
            Assert-Match "prepare: -Profiles '$list'" 'Done\..* rc=0$' (Invoke-Prepare $c ($none + @('-Profiles', $list)))
        }
        Assert-Match 'prepare: -Profiles, unknown one' "unknown profile 'nope'.* rc=1$" (Invoke-Prepare $c ($none + @('-Profiles', 'claude-minimal,nope')))
        $out = @(& $exe -NoProfile -Command "& '$prepare' $($none -join ' ') -Profiles claude-minimal,nope" 2>&1 | ForEach-Object { "$_" }) -join ' '
        Assert-Match 'prepare: -Profiles, array' "unknown profile 'nope'" $out
        # The kits of all of them, not only of the first (each file here fails to download)
        if ($env:PATH -cne $savedPath) {
            $out = Invoke-Prepare $c @('-NoClaude', '-NoCa', '-NoPull', '-Profiles', 'claude-minimal,psdev')
            Assert-Match 'prepare: -Profiles, kits of the second' 'Kit powershell:.* rc=1$' $out
        }
    } finally {
        $env:CCD2_CACHE = $savedCache
        $env:PATH = $savedPath
    }

    # --help-all and a new ccd2.conf show every key (the optional ones as comments)
    $help = @(Show-UsageAll 6>&1 | ForEach-Object { "$_" -split "`r?`n" })
    # Only the keys of ccd2.conf: site.conf has some of the same names
    $from = [Array]::IndexOf($help, @($help | Where-Object { $_.StartsWith("$($script:HomeConf) keys ") })[0])
    $to = [Array]::IndexOf($help, @($help | Where-Object { $_.StartsWith('Site settings ') })[0])
    $homeHelp = @($help[$from..$to])
    $newHome = Join-Path $Temp 'newhome'
    Initialize-Home $newHome 'psdev' '' 6>$null
    $newConf = @([IO.File]::ReadAllLines((Join-Path $newHome $script:HomeConf)))
    foreach ($k in $script:HomeKeys) {
        Assert-Eq "--help-all has key $k=" '1' "$(@($homeHelp | Where-Object { $_.StartsWith("  $k=") }).Count)"
        Assert-Eq "init: conf shows key $k=" '1' "$(@($newConf | Where-Object { $_ -cmatch "^#?$k=" }).Count)"
    }
    Assert-Eq 'init: conf only sets profile' 'profile=psdev' ((Read-Conf (Join-Path $newHome $script:HomeConf) $script:HomeKeys) -join '|')

    # Resolve-Firewall (resolve_firewall in ccd): firewall-allow= of ccd2.conf
    # needs a selected profile; the site's does not
    $script:FirewallSiteDir = Join-Path $Temp 'firewall'
    New-Item -ItemType Directory -Path $script:FirewallSiteDir | Out-Null
    [IO.File]::WriteAllText((Join-Path $script:FirewallSiteDir 'corp.conf'), "allow=example.com`n", $script:Utf8NoBom)
    # The result as one line, or the message of Die (here an exception, not an exit)
    function Get-Resolved([string] $Flag, [string[]] $Site, [string[]] $Project) {
        function Die([string] $Message, [string[]] $More = @()) { throw $Message }
        try {
            $r = Resolve-Firewall $Flag $Site $Project 'ccd2.conf' ''
            return "$($r.Name)|$($r.Auto)|$($r.Lines -join ' ')"
        } catch { return $_.Exception.Message }
    }
    $none = 'ccd2.conf: firewall-allow needs a firewall profile, but none is selected'
    $allow = 'firewall-allow=a.example'
    Assert-Eq 'resolve: firewall-allow, no profile' $none (Get-Resolved '' @() @($allow))
    Assert-Eq 'resolve: firewall-allow, firewall=off' $none (Get-Resolved '' @('firewall=corp') @('firewall=off', $allow))
    Assert-Eq 'resolve: firewall-allow, --firewall off, no profile' $none (Get-Resolved 'off' @() @($allow))
    Assert-Eq "resolve: firewall-allow, --firewall off keeps the site's" 'corp|False|description=corp allow=example.com allow=a.example' (Get-Resolved 'off' @('firewall=corp') @($allow))
    Assert-Eq "resolve: site's firewall-allow, firewall=off" '|False|' (Get-Resolved '' @('firewall=corp', $allow) @('firewall=off'))

    # Listings and help fit 80 columns
    foreach ($f in @('Show-Usage', 'Show-UsageAll', 'Show-UsagePrune', 'Show-UsageFetch', 'Show-Profiles', 'Show-ProfileDetails')) {
        $wide = @(& $f 6>&1 | ForEach-Object { "$_" -split "`n" } | Where-Object { $_.Length -gt $script:WrapWidth })
        Assert-Eq "$f fits $($script:WrapWidth) columns" '' ($wide -join '|')
    }
} finally {
    Remove-Item -LiteralPath $Temp -Recurse -Force -ErrorAction SilentlyContinue
}
if ($script:Failed -gt 0) {
    Write-Host "failed: $($script:Failed)"
    exit 1
}
Write-Host 'all passed'
