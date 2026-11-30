param(
    # Start the title with the saved settings, without the window (the F1 menu's SAVE AND RESTART).
    [switch]$Play,
    # With -Play: `victory preload` first (the F1 menu's PRELOAD SHADERS).
    [switch]$Preload,
    # Show the switches the saved settings give, and exit.
    [switch]$DryRun,
    # Build the window without showing it, say what it found, and exit (for checks).
    [switch]$Check
)
# Project Vice: a launcher for VIctory ports, first of them VIctory-NVIDIA-8GB (a fork of
# trustno1-coder/VIctory-NVIDIA with settings for PCs with an 8 GB RTX card): a library of the ports
# you connect, their news and updates, your playtime and one window of settings, kept in
# settings.json and stats.json beside this file (not committed). ProjectVice.cmd starts it.
# Plain ASCII: Windows PowerShell 5.1 reads scripts without a BOM as ANSI.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$settingsFile = Join-Path $root 'settings.json'
$statsFile = Join-Path $root 'stats.json'
# Ports connected by their GitHub address are cloned here (git-ignored).
$portsDir = Join-Path $root 'ports'
$launcherCmd = Join-Path $root 'ProjectVice.cmd'
$victoryUrl = 'https://github.com/Hardrocksnail/VIctory-NVIDIA-8GB'
$projectUrl = 'https://github.com/Hardrocksnail/Project-Vice'
$logDir = Join-Path $env:LOCALAPPDATA 'ProjectVice\logs'
$log = Join-Path $logDir 'game.err.log'
$outLog = Join-Path $logDir 'game.out.log'
# Where VIctory-NVIDIA-8GB is (STORAGE): its build, NVIDIA's files and the F1 menu's saved file.
function Set-Paths($dir) {
    $script:repo = $dir
    $script:victory = Join-Path $dir 'target\release\victory.exe'
    $script:menuFile = Join-Path $dir 'victory-settings.txt'
    $script:streamline = Join-Path $dir 'nvidia-sdk\Streamline\bin\x64'
}

# ---- Settings ----------------------------------------------------------------------------
$defaults = [ordered]@{
    Game = ''; Preset = 'balanced'; Console = 'series-s'; Output = 'default'; FrameGen = 2
    Fix8GB = $false; BrightShadows = $true; Fullscreen = $false
    WarmUsed = $true; WarmAll = $false; LaunchArgs = ''; Switches = ''; Storage = ''
    InstallDir = (Join-Path $PSScriptRoot 'VIctory-NVIDIA-8GB'); ArtDir = ''; ArtCredits = ''
    # The library: Name, Url (GitHub), Dir and Cover (a picture of your own) of each port.
    # InstallDir is the chosen port's Dir. IntroSeen: the introduction was shown.
    Ports = @(); IntroSeen = $false
    # Animations: auto (as Windows' animation effects), on or off.
    Motion = 'auto'
}
function Read-Settings {
    $s = [ordered]@{}
    foreach ($k in $defaults.Keys) { $s[$k] = $defaults[$k] }
    if (Test-Path -LiteralPath $settingsFile) {
        try {
            $saved = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
            foreach ($p in $saved.PSObject.Properties) { if ($s.Contains($p.Name)) { $s[$p.Name] = $p.Value } }
        } catch { }
    }
    $s.Ports = @(foreach ($p in @($s.Ports)) {
        if ($p -and $p.Dir) { [pscustomobject]@{ Name = [string]$p.Name; Url = [string]$p.Url; Dir = [string]$p.Dir; Cover = [string]$p.Cover } }
    })
    # Settings from before the library: the one folder becomes its first port.
    if (-not $s.Ports.Count) { $s.Ports = @([pscustomobject]@{ Name = 'VIctory-NVIDIA-8GB'; Url = $victoryUrl; Dir = [string]$s.InstallDir; Cover = '' }) }
    $s
}
function Write-Settings($s) {
    ([pscustomobject]$s | ConvertTo-Json -Depth 4) | Set-Content -LiteralPath $settingsFile -Encoding UTF8
}

# ---- Playtime ----------------------------------------------------------------------------
# stats.json: for each port's folder the seconds played, the sessions, when it was last played and
# the fps of its last session in the game world.
function Get-Stats {
    if (-not (Test-Path -LiteralPath $statsFile)) { return }
    try { $all = Get-Content -LiteralPath $statsFile -Raw | ConvertFrom-Json; $all } catch { }
}
function Get-PortStats($dir) { @(Get-Stats) | Where-Object { $_.Dir -eq $dir } | Select-Object -First 1 }
# The average fps in the game's log while it drew the world (500 or more draws a frame), or $null.
function Get-LogFps {
    if (-not (Test-Path -LiteralPath $log)) { return $null }
    $v = @(Select-String -LiteralPath $log -Pattern '([\d.]+) fps, .*?, (\d+) draws/frame' | ForEach-Object {
        if ([int]$_.Matches[0].Groups[2].Value -ge 500) { [double]$_.Matches[0].Groups[1].Value } })
    if ($v.Count) { [Math]::Round(($v | Measure-Object -Average).Average, 1) } else { $null }
}
function Add-Session($dir, $start) {
    try {
        $secs = [int]((Get-Date) - $start).TotalSeconds
        if ($secs -lt 30) { return }   # a start that ended at once is no playtime
        $old = Get-PortStats $dir
        $fps = Get-LogFps
        $e = [pscustomobject]@{ Dir = $dir; Seconds = $secs + [int]$old.Seconds; Sessions = 1 + [int]$old.Sessions
            Last = (Get-Date).ToString('s'); Fps = $(if ($null -ne $fps) { $fps } else { $old.Fps }) }
        $all = @(@(Get-Stats) | Where-Object { $_.Dir -ne $dir }) + $e
        ConvertTo-Json -InputObject $all | Set-Content -LiteralPath $statsFile -Encoding UTF8
    } catch { }
}
function Format-Time($secs) {
    $h = [int][Math]::Floor($secs / 3600); $m = [int][Math]::Floor(($secs % 3600) / 60)
    if ($h) { "$h h $m min" } else { "$m min" }
}

# ---- What this PC has -------------------------------------------------------------------
function Test-Cargo {
    [bool](Get-Command cargo -ErrorAction SilentlyContinue) -or (Test-Path (Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'))
}
function Get-Cargo {
    $c = Get-Command cargo -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'
}
function Test-Msvc {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) { return $false }
    $path = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    [bool]$path
}
function Test-Hags {
    $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction SilentlyContinue).HwSchMode
    $v -eq 2
}
# git's output, or nothing; never an error. Windows PowerShell 5.1 makes what git writes to stderr
# (such as "not a git repository" in a folder from a ZIP) an error that stops this script, even
# with 2>$null, while $ErrorActionPreference is Stop.
function Get-Git {
    $ErrorActionPreference = 'SilentlyContinue'
    if (-not (Get-Command git)) { return }
    try { & git @args 2>$null } catch { }
}
function Test-Dlss { Test-Path (Join-Path $streamline 'sl.interposer.dll') }
function Get-TomlStorage {
    $toml = Join-Path $repo 'victory.toml'
    if (-not (Test-Path $toml)) { return $null }
    $line = Get-Content -LiteralPath $toml -Encoding UTF8 | Where-Object { $_ -match "^\s*cache_dir\s*=\s*'([^']*)'" } | Select-Object -First 1
    if ($line -and $line -match "'([^']*)'") { return "victory.toml: $($Matches[1])" }
    'victory.toml'
}

# ---- The switches -----------------------------------------------------------------------
$outputs = [ordered]@{ 'default' = 'Game default'; '720' = '720p'; '936' = '936p'; '1080' = '1080p'; '1440' = '1440p'; '2160' = '2160p (4K)' }
$sizes = @{ '720' = '1280x720'; '936' = '1664x936'; '1080' = '1920x1080'; '1440' = '2560x1440'; '2160' = '3840x2160' }
$modes = @{ fast = 'performance'; balanced = 'quality'; best = 'dlaa' }

# The switches for settings $s, in order: the fork's play settings, the window's choices, the
# F1 menu's saved choices (victory-settings.txt), then the window's own switch lines.
function Get-Switches($s) {
    $v = [ordered]@{
        VICTORY_THIN = '1'; VICTORY_JOIN_PARTS = '8'; VICTORY_RELAY = '2'; VICTORY_RELAY_COPY = '1'; VICTORY_WIDE_BACK = '1'
        VICTORY_CARD_REHASH_RUNS = '1'; VICTORY_JOIN_COPIES = '1'; VICTORY_CARD_STEPS = '2'
        # As PLAY_8GB.cmd since VIctory-NVIDIA-8GB 20d8f7b4, measured on an RTX 4060 Laptop (Series S, DLSS
        # Quality): with small textures at the default 4 KiB placements, 17.0 -> 18.6 fps and more free RAM.
        VICTORY_CARD_AWAKE = '0'; VICTORY_PLACED_ORDER = '1'; VICTORY_HEAP_RECHECK = '0'
        VICTORY_CARD_BUFFERS_MIN_KB = '64'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_INDIRECT_BATCH = '2'
        VICTORY_UPLOAD_AHEAD = '1'; VICTORY_SHOW_AFTER = '1'; VICTORY_MAP_THREADS = '1'
        VICTORY_WC_NO_BACK = '1'; VICTORY_WC_NO_BACK_MIN_KB = '1024'; VICTORY_SOFT_VIEWS = 'copies'
        VICTORY_TEXTURE_POOL = '1'; VICTORY_RIPE_BLOCKS = '0'; VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_TEXTURE_CATCHUP = '0'
        VICTORY_TEXTURE_STAGE_MS = '16'; VICTORY_LEVELS_ON_DEMAND = '0'; VICTORY_PRELUDE_UPLOADS = '1'
        VICTORY_SHOW_NEW_LATER = '1'; VICTORY_TABLED_REREAD = '1'; VICTORY_QUEUE_HOST_TEXTURES = '0'
        VICTORY_HEAP_SYNC_FIRST = '1'; VICTORY_SYNC_IN_PLACE = '1'; VICTORY_SPANS_QUICK = '1'; VICTORY_SYNC_FINE = '1'
        VICTORY_HEAP_SYNC_AT_SUBMIT = '1'; VICTORY_AMBIENT = '0.8'; VICTORY_AMBIENT_AIR = '1.5'; VICTORY_AMBIENT_SPECULAR = '1'
        # Reflections that miss take the light estimate along the scene's depth, which the light's stand-in copies
        # (VIctory-NVIDIA-8GB 8f276fbc; the title's reflection rays bind no depth on these PCs). Other ports ignore it.
        VICTORY_AMBIENT_SPECULAR_DEPTH = 'copy'
        # Every ray misses and the passes that only serve rays are left out (VI-BR-PORT, in VIctory-NVIDIA-8GB since
        # 325d0ff9): no black faces from shadow rays that hit leftovers. A translation switch: the next run translates.
        VICTORY_RT_MISS = '1'
        VICTORY_EARLY_DEPTH = '1'; VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'; VICTORY_PIPELINE_BOOK = '1'
        # As PLAY_8GB.cmd since VIctory-NVIDIA-8GB d6952d60, measured on an RTX 4060 Laptop (Series S, DLSS Quality,
        # 2x frame generation): the same fps, some 0.6 GB less at the peak. Render targets keep 1600 MB of the card,
        # not 3072, which in the Series S profile kept 1831 MB from the textures; the other four give memory back.
        VICTORY_CARD_ROOM_FOR_TARGETS_MB = '1600'; VICTORY_RECYCLE_COMPARE_SLOTS = '1'
        VICTORY_SLOT_EVICT = '1'; VICTORY_ALLOCATOR_TRIM = '1'; VICTORY_BUDGET_PACK = '1'
        # Big card copies compared only where written lately (trustno1-coder/VIctory-NVIDIA's lazy compare, in
        # VIctory-NVIDIA-8GB's PLAY_8GB since 6e1d4d2b): on an RTX 4060 Laptop (Series S, DLSS Quality, 2x frame
        # generation) 17.5 -> 20.2-21.0 fps rendered, the same picture. Ports without it ignore it.
        VICTORY_LAZY_COMPARE_MB = '64'
    }
    $dlss = 'off'
    if (Test-Dlss) {
        # Best quality (DLAA) is Series X only: with the Series S profile, the four starts with it on
        # 2026-11-28 stopped in the title's own start (Game Init). Settings that ask for it there get Balanced.
        $preset = if ($s.Console -ne 'series-x' -and [string]$s.Preset -eq 'best') { 'balanced' } else { [string]$s.Preset }
        $dlss = $modes[$preset]
        $v.VICTORY_DLSS = '1'; $v.VICTORY_DLSS_MODE = $dlss; $v.VICTORY_STREAMLINE_DIR = $streamline
        if ((Test-Hags) -and [int]$s.FrameGen -gt 0) {
            $v.VICTORY_FRAMEGEN = '1'; $v.VICTORY_FRAMEGEN_X = [string][int]$s.FrameGen; $v.VICTORY_TEXTURE_ROOM_PERCENT = '80'
            # Reflex's low latency mode off (VIctory-NVIDIA-8GB's default since 2026-11-29): the port never calls
            # Reflex's sleep, so the mode only made each present wait for the card. Measured on an RTX 4060 Laptop
            # (Series S, DLSS Quality, 2x frame generation): 17.1 -> 19.3 fps rendered, the same picture. Other ports ignore it.
            $v.VICTORY_REFLEX_MODE = '0'
        }
    }
    if ($s.Output -ne 'default') { $v.VICTORY_DISPLAY_MODE = $sizes[[string]$s.Output] }
    if ($s.Console -eq 'series-x' -and ($s.Output -eq 'default' -or $s.Output -eq '1440')) { $v.VICTORY_NATIVE_1440P = '1' }
    if ($s.Fix8GB) { $v.VICTORY_LEVELS_ON_DEMAND = '1'; $v.VICTORY_TEXTURE_ROOM_PERCENT = '80' }
    if ($s.BrightShadows) { $v.VICTORY_AMBIENT = '1' }
    if ($s.Fullscreen) { $v.VICTORY_FULLSCREEN = '1' }
    if ($s.Storage) { $v.VICTORY_CACHE_DIR = Join-Path $s.Storage 'cache'; $v.VICTORY_DATA_DIR = Join-Path $s.Storage 'data' }
    foreach ($line in (Get-MenuLines)) {
        if ($line -match '^\s*(VICTORY_[A-Z0-9_]+)\s*=(.*)$' -and $Matches[1] -notlike 'VICTORY_MENU_*') {
            if ($Matches[2].Trim()) { $v[$Matches[1]] = $Matches[2].Trim() } else { $v.Remove($Matches[1]) }
        }
    }
    foreach ($line in ([string]$s.Switches -split "`r?`n")) {
        if ($line -match '^\s*(VICTORY_[A-Z0-9_]+)\s*=(.*)$') {
            if ($Matches[2].Trim()) { $v[$Matches[1]] = $Matches[2].Trim() } else { $v.Remove($Matches[1]) }
        }
    }
    # For the F1 menu: where it saves, how it starts the title again, what it shows as chosen.
    $v.VICTORY_MENU_FILE = $menuFile; $v.VICTORY_MENU_PLAY = $launcherCmd; $v.VICTORY_MENU_ARGS = '-Play'
    $v.VICTORY_MENU_CONSOLE = [string]$s.Console; $v.VICTORY_MENU_RES = '1440'; $v.VICTORY_MENU_DLSS = $dlss
    $v.VICTORY_MENU_FRAMEGEN = if ($v.VICTORY_FRAMEGEN) { $v.VICTORY_FRAMEGEN_X } else { '0' }
    $v.VICTORY_MENU_FG_TYPE = 'dlss'; $v.VICTORY_MENU_FPS = '30'
    $v
}
function Get-MenuLines { if (Test-Path -LiteralPath $menuFile) { Get-Content -LiteralPath $menuFile | Where-Object { $_ -match '^\s*VICTORY_' } } }

# The process's VICTORY_ switches become $v's; where your files are stays unless $v sets it.
function Set-Switches($v) {
    $keep = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR', 'VICTORY_FIDELITYFX_DIR'
    Get-ChildItem Env:VICTORY_* | Where-Object { $keep -notcontains $_.Name } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
    foreach ($k in $v.Keys) { [Environment]::SetEnvironmentVariable($k, [string]$v[$k], 'Process') }
}
function Get-RunArgs($s) {
    $a = "run `"$($s.Game)`" --console $($s.Console) --execute"
    if ([string]$s.LaunchArgs) { $a += ' ' + [string]$s.LaunchArgs }
    $a
}

# ---- Without the window: -Play and -DryRun ------------------------------------------------
if ($Play -or $DryRun) {
    $s = Read-Settings
    Set-Paths $s.InstallDir
    if (-not $s.Game -or -not (Test-Path -LiteralPath $s.Game)) { Write-Host 'No game file chosen: start ProjectVice.cmd and choose it.'; if ($Play) { pause }; exit 1 }
    $v = Get-Switches $s
    if ($DryRun) { $v.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }; "victory.exe $(Get-RunArgs $s)"; exit 0 }
    if (-not (Test-Path $victory)) { Write-Host "No $victory. Build it first (ProjectVice.cmd, SETUP, Build)."; pause; exit 1 }
    Set-Switches $v
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    if ($Preload -or $env:VICTORY_PRELOAD -eq '1') {
        Write-Host 'Building every shader and pipeline ahead (victory preload): a long while; stopped, it goes on where it was the next time.'
        & $victory preload (Split-Path -LiteralPath $s.Game)
    } elseif ($s.WarmAll) {
        Write-Host 'Building every GPU pipeline the title knows (victory warm): long; stopped, it goes on where it was the next time.'
        & $victory warm
    } elseif ($s.WarmUsed) {
        Write-Host 'Warming up: the shaders and pipelines earlier runs drew with (victory warm --used).'
        & $victory warm --used
    }
    Write-Host "Starting the title. Log: $log"
    $start = Get-Date
    $p = Start-Process -FilePath $victory -ArgumentList (Get-RunArgs $s) -WorkingDirectory $repo -NoNewWindow -PassThru `
        -RedirectStandardError $log -RedirectStandardOutput $outLog
    $p.WaitForExit()
    Add-Session $repo $start
    exit 0
}

# ---- The window ---------------------------------------------------------------------------
# A taskbar button of its own, with the window's icon: without an ID of its own the window goes
# under powershell.exe's button, with PowerShell's icon. Set before there is a window.
Add-Type -Namespace ProjectVice -Name Shell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
$null = [ProjectVice.Shell]::SetCurrentProcessExplicitAppUserModelID('Hardrocksnail.ProjectVice')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Project Vice" Width="1280" Height="760" MinWidth="980" MinHeight="600"
        WindowStartupLocation="CenterScreen" WindowStyle="None" ResizeMode="CanResize"
        Background="#000000" FontFamily="Segoe UI" FontSize="13">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="64" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Window.Resources>
    <SolidColorBrush x:Key="Gold" Color="#FCAF17"/>
    <SolidColorBrush x:Key="NavText" Color="#3B3348"/>
    <SolidColorBrush x:Key="NavActive" Color="#0A0A0A"/>
    <SolidColorBrush x:Key="WinText" Color="#1A1A1A"/>
    <Style x:Key="Head" TargetType="TextBlock">
      <Setter Property="Foreground" Value="White"/><Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="Bold"/><Setter Property="Margin" Value="0,16,0,6"/>
    </Style>
    <Style x:Key="Label" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#F2F2F2"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="FontSize" Value="14"/>
    </Style>
    <Style x:Key="Hint" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#9A9A9A"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="0,3,14,0"/>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#141414"/><Setter Property="CornerRadius" Value="3"/>
      <Setter Property="Padding" Value="18,4"/><Setter Property="Margin" Value="0,0,0,8"/>
    </Style>
    <Style x:Key="Line" TargetType="Border">
      <Setter Property="BorderBrush" Value="#262626"/><Setter Property="BorderThickness" Value="0,0,0,1"/><Setter Property="Padding" Value="0,12"/>
    </Style>
    <Style x:Key="TopNav" TargetType="RadioButton">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="{DynamicResource NavText}"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FontSize" Value="17"/>
      <Setter Property="Margin" Value="0,0,34,0"/><Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="RadioButton">
          <Border Background="Transparent" Padding="0,8"><ContentPresenter VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="{DynamicResource NavActive}"/></Trigger>
            <Trigger Property="IsChecked" Value="True"><Setter Property="Foreground" Value="{DynamicResource NavActive}"/><Setter Property="FontWeight" Value="Bold"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="WinBtn" TargetType="Button">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="{DynamicResource WinText}"/><Setter Property="FontSize" Value="15"/><Setter Property="Width" Value="42"/><Setter Property="Height" Value="34"/>
      <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="B" Background="Transparent"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#33FFFFFF"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="PlayStyle" TargetType="Button">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="#141414"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="B" CornerRadius="7" BorderBrush="#7A7A7A" BorderThickness="1">
            <Border.Background>
              <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                <GradientStop x:Name="G1" Color="#FBFBFB" Offset="0"/><GradientStop Color="#D2D2D2" Offset="1"/>
              </LinearGradientBrush>
            </Border.Background>
            <Border.Effect><DropShadowEffect BlurRadius="10" ShadowDepth="3" Opacity="0.45"/></Border.Effect>
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#FFFFFF"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.85"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.55"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Cursor" Value="Hand"/><Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="CheckBox">
          <Grid Width="44" Height="22">
            <Border x:Name="Track" CornerRadius="11" Background="#3A3A3A"/>
            <Ellipse x:Name="Knob" Width="16" Height="16" Fill="#D0D0D0" HorizontalAlignment="Left" Margin="3,0,0,0"/>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="Track" Property="Background" Value="#FCAF17"/>
              <Setter TargetName="Knob" Property="Fill" Value="#0D0D0D"/>
              <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
              <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="#D6D6D6"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="RadioButton">
          <Border x:Name="B" Background="#242424" BorderBrush="#242424" BorderThickness="1" Padding="12,6" Margin="0,0,4,0" CornerRadius="3">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#5A5A5A"/></Trigger>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="B" Property="Background" Value="#FCAF17"/><Setter TargetName="B" Property="BorderBrush" Value="#FCAF17"/>
              <Setter Property="Foreground" Value="#0D0D0D"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.35"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="White"/><Setter Property="Background" Value="#2A2A2A"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="B" Background="{TemplateBinding Background}" CornerRadius="3" Padding="14,7" BorderThickness="1" BorderBrush="Transparent">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.85"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#FCAF17"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.35"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Link" TargetType="Button">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="#9A9A9A"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FontSize" Value="13"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="B" Background="Transparent" Padding="4,3" BorderThickness="0,0,0,1" BorderBrush="Transparent"><ContentPresenter/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="White"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#FCAF17"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <!-- A port in the library: its cover, name and state; gold when it is the chosen one. -->
    <Style x:Key="PortCard" TargetType="Border">
      <Setter Property="Width" Value="264"/><Setter Property="Margin" Value="0,0,16,16"/><Setter Property="Background" Value="#141414"/>
      <Setter Property="BorderBrush" Value="#262626"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="3"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Style.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter Property="BorderBrush" Value="#6A6A6A"/></Trigger></Style.Triggers>
    </Style>
    <Style x:Key="IntroHead" TargetType="TextBlock">
      <Setter Property="Foreground" Value="White"/><Setter Property="FontSize" Value="34"/><Setter Property="FontWeight" Value="Black"/>
      <Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="0,0,0,16"/>
    </Style>
    <Style x:Key="IntroText" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#C4C4C4"/><Setter Property="FontSize" Value="15"/><Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="LineHeight" Value="23"/><Setter Property="Margin" Value="0,0,0,12"/>
    </Style>
    <Style x:Key="Node" TargetType="Border">
      <Setter Property="Width" Value="236"/><Setter Property="Height" Value="62"/><Setter Property="Background" Value="#171717"/>
      <Setter Property="BorderBrush" Value="#333333"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="6"/>
      <Setter Property="Padding" Value="14,0"/><Setter Property="Opacity" Value="0"/>
    </Style>
    <Style x:Key="Arrow" TargetType="Button">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="White"/><Setter Property="FontSize" Value="30"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Width" Value="34"/><Setter Property="Height" Value="48"/><Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="B" Background="#99000000"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,-6,0,0"/></Border>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#DD000000"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Box" TargetType="TextBox">
      <Setter Property="Background" Value="#0A0A0A"/><Setter Property="Foreground" Value="#E6E6E6"/>
      <Setter Property="BorderBrush" Value="#333333"/><Setter Property="CaretBrush" Value="White"/>
      <Setter Property="Padding" Value="6,5"/><Setter Property="FontFamily" Value="Consolas"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="265"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

    <!-- The library: black, as the sidebar of the launchers people know. -->
    <DockPanel Grid.Column="0" Background="#000000">
      <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="24,40,0,52">
        <Border x:Name="LogoMark" Width="40" Height="40" Background="#1E1E1E" CornerRadius="7">
          <TextBlock Text="VI" Foreground="White" FontSize="21" FontWeight="Black" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <TextBlock Text="PROJECT VICE" Foreground="White" FontSize="15" FontWeight="Black" VerticalAlignment="Center" Margin="12,0,0,0"/>
      </StackPanel>
      <TextBlock DockPanel.Dock="Bottom" Margin="26,0,22,20" Foreground="#5E5E5E" FontSize="11" TextWrapping="Wrap"
                 Text="Project Vice starts the VIctory ports you connect. Not affiliated with Rockstar Games or NVIDIA. No game files included."/>
      <!-- Downloads and builds while they run, each with a moving bar. -->
      <StackPanel x:Name="JobsBox" DockPanel.Dock="Bottom" Margin="26,0,22,24" Visibility="Collapsed">
        <TextBlock Text="Downloads" Foreground="White" FontSize="15" FontWeight="Bold" Margin="0,0,0,10"/>
        <StackPanel x:Name="JobList"/>
      </StackPanel>
      <StackPanel Margin="26,0,10,0">
        <TextBlock Text="My library" Foreground="White" FontSize="15" FontWeight="Bold" Margin="0,0,0,10"/>
        <StackPanel x:Name="LibList"/>
        <Button x:Name="SideConnect" Style="{StaticResource Link}" Foreground="#FCAF17" Content="+ Connect a port" HorizontalAlignment="Left" Margin="-4,8,0,0"/>
      </StackPanel>
    </DockPanel>

    <Grid x:Name="Main" Grid.Column="1">
      <!-- The backdrop: a dusk sky and a skyline of plain shapes (no game art). -->
      <Grid.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
          <GradientStop Color="#9C8FB8" Offset="0"/><GradientStop Color="#C3A3C3" Offset="0.45"/>
          <GradientStop Color="#E3B3B8" Offset="0.8"/><GradientStop Color="#E9C0A8" Offset="1"/>
        </LinearGradientBrush>
      </Grid.Background>
      <Image x:Name="BackA" Stretch="UniformToFill" Opacity="0"/>
      <Image x:Name="BackB" Stretch="UniformToFill" Opacity="0"/>
      <Path x:Name="Sky1" VerticalAlignment="Bottom" Height="330" Stretch="Fill" Fill="#7D6C98" Opacity="0.55"
            Data="M0,100 L0,52 L22,52 L22,30 L40,30 L40,58 L61,58 L61,18 L74,18 L74,8 L80,8 L80,18 L92,18 L92,46 L118,46 L118,26 L134,26 L134,60 L156,60 L156,14 L170,14 L170,40 L196,40 L196,22 L214,22 L214,55 L240,55 L240,34 L262,34 L262,64 L286,64 L286,28 L300,28 L300,100 Z"/>
      <Path x:Name="Sky2" VerticalAlignment="Bottom" Height="190" Stretch="Fill" Fill="#5B4C74" Opacity="0.8"
            Data="M0,100 L0,62 L30,62 L30,40 L52,40 L52,70 L80,70 L80,48 L104,48 L104,30 L122,30 L122,66 L150,66 L150,44 L176,44 L176,72 L204,72 L204,36 L224,36 L224,58 L252,58 L252,46 L276,46 L276,68 L300,68 L300,100 Z"/>
      <Grid x:Name="Shade" Visibility="Collapsed" IsHitTestVisible="False">
        <Border>
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
              <GradientStop Color="#A0000000" Offset="0"/><GradientStop Color="#38000000" Offset="0.5"/><GradientStop Color="#08000000" Offset="1"/>
            </LinearGradientBrush>
          </Border.Background>
        </Border>
        <Border Height="120" VerticalAlignment="Top">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
              <GradientStop Color="#90000000" Offset="0"/><GradientStop Color="#00000000" Offset="1"/>
            </LinearGradientBrush>
          </Border.Background>
        </Border>
      </Grid>

      <DockPanel>
        <!-- The top bar: the sections and the window's own buttons. -->
        <DockPanel DockPanel.Dock="Top" Height="64" Margin="0,0,8,0">
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Top" Margin="0,6,0,0">
            <Button x:Name="MinBtn" Style="{StaticResource WinBtn}" Content="&#x2014;"/>
            <Button x:Name="MaxBtn" Style="{StaticResource WinBtn}" Content="&#x25A1;"/>
            <Button x:Name="CloseBtn" Style="{StaticResource WinBtn}" Content="&#x2715;"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,30,4">
            <RadioButton x:Name="NavGame" GroupName="Nav" Style="{StaticResource TopNav}" Content="GAME" IsChecked="True"/>
            <RadioButton x:Name="NavLibrary" GroupName="Nav" Style="{StaticResource TopNav}" Content="LIBRARY"/>
            <RadioButton x:Name="NavGraphics" GroupName="Nav" Style="{StaticResource TopNav}" Content="GRAPHICS"/>
            <RadioButton x:Name="NavLaunch" GroupName="Nav" Style="{StaticResource TopNav}" Content="LAUNCH"/>
            <RadioButton x:Name="NavStorage" GroupName="Nav" Style="{StaticResource TopNav}" Content="SETUP"/>
            <RadioButton x:Name="NavAbout" GroupName="Nav" Style="{StaticResource TopNav}" Content="ABOUT"/>
          </StackPanel>
        </DockPanel>

        <Grid>
          <!-- GAME: the title and PLAY, and a card of pictures with a link. -->
          <Grid x:Name="PanelGame" Margin="60,20,40,30">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="440"/></Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0" VerticalAlignment="Center" Margin="0,0,30,40">
              <!-- The chosen port's name: its first word large, the rest below. -->
              <Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left" MaxWidth="460">
                <TextBlock x:Name="TitleBig" Text="VICTORY" Foreground="White" FontSize="76" FontWeight="Black">
                  <TextBlock.Effect><DropShadowEffect BlurRadius="0" ShadowDepth="4" Direction="315" Color="#1A1A1A" Opacity="1"/></TextBlock.Effect>
                </TextBlock>
              </Viewbox>
              <TextBlock x:Name="TitleSmall" Text="NVIDIA  8GB" Foreground="White" FontSize="22" FontWeight="Black" Margin="4,-6,0,0">
                <TextBlock.Effect><DropShadowEffect BlurRadius="0" ShadowDepth="2" Direction="315" Color="#1A1A1A" Opacity="1"/></TextBlock.Effect>
              </TextBlock>
              <TextBlock x:Name="PlayStats" Foreground="#F2F2F2" FontSize="13" TextWrapping="Wrap" MaxWidth="440" HorizontalAlignment="Left" Margin="4,10,0,24">
                <TextBlock.Effect><DropShadowEffect BlurRadius="6" ShadowDepth="0" Opacity="0.9"/></TextBlock.Effect>
              </TextBlock>
              <Button x:Name="PlayBtn" Style="{StaticResource PlayStyle}" Width="260" Height="62" HorizontalAlignment="Left">
                <TextBlock Text="PLAY" FontSize="21" FontWeight="Bold" Foreground="#141414"/>
              </Button>
              <StackPanel Orientation="Horizontal" Margin="2,14,0,0">
                <Button x:Name="StopBtn" Style="{StaticResource Btn}" Content="STOP" Background="#CC000000" Margin="0,0,8,0" IsEnabled="False"/>
                <Button x:Name="LogBtn" Style="{StaticResource Btn}" Content="LOG" Background="#CC000000"/>
              </StackPanel>
              <Border Background="#B3000000" CornerRadius="3" Padding="12,8" Margin="0,14,0,0" HorizontalAlignment="Left" MaxWidth="460">
                <TextBlock x:Name="Status" Foreground="#E6E6E6" TextWrapping="Wrap"/>
              </Border>
            </StackPanel>
            <Border Grid.Column="1" Background="#000000" VerticalAlignment="Center">
              <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="4" Opacity="0.5"/></Border.Effect>
              <StackPanel>
                <TextBlock Text="PROJECT VICE" Foreground="#FCAF17" FontWeight="Bold" FontSize="13" HorizontalAlignment="Center" Margin="0,12,0,10"/>
                <Grid Margin="16,0,16,0" Height="180" ClipToBounds="True" Background="#111111">
                  <Image x:Name="CardImg" Stretch="UniformToFill"/>
                  <Button x:Name="CardPrev" Style="{StaticResource Arrow}" HorizontalAlignment="Left" Content="&#x2039;"/>
                  <Button x:Name="CardNext" Style="{StaticResource Arrow}" HorizontalAlignment="Right" Content="&#x203A;"/>
                </Grid>
                <!-- News: the newest commits of the connected ports; an update when the chosen one has new ones. -->
                <StackPanel Margin="16,14,16,0">
                  <DockPanel>
                    <Button x:Name="NewsCheck" DockPanel.Dock="Right" Style="{StaticResource Link}" Content="Check now" FontSize="12"/>
                    <TextBlock Text="News and updates" Foreground="White" FontWeight="Bold" FontSize="14" VerticalAlignment="Center"/>
                  </DockPanel>
                  <TextBlock x:Name="NewsInfo" Style="{StaticResource Hint}" Margin="0,4,0,0"/>
                  <StackPanel x:Name="NewsList" Margin="0,8,0,0"/>
                  <Button x:Name="NewsUpdate" Style="{StaticResource Btn}" Background="#FCAF17" Foreground="#0D0D0D" HorizontalAlignment="Left" Margin="0,2,0,0" Visibility="Collapsed"/>
                </StackPanel>
                <TextBlock x:Name="GitHubLink" Text="Find out more on GitHub" Foreground="White" FontWeight="Bold" Margin="16,12,16,16" Cursor="Hand"/>
              </StackPanel>
            </Border>
          </Grid>

          <!-- The settings pages: a dark sheet over the backdrop. -->
          <Border x:Name="Sheet" Background="#F00B0B0B" Margin="40,10,40,30" CornerRadius="4" Visibility="Collapsed">
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <Grid Margin="30,10,30,24">
                <StackPanel x:Name="PanelLibrary" Visibility="Collapsed">
                  <DockPanel Margin="0,16,16,14">
                    <Grid DockPanel.Dock="Right" Width="250" VerticalAlignment="Center">
                      <TextBox x:Name="SearchBox" Style="{StaticResource Box}" FontFamily="Segoe UI"/>
                      <TextBlock x:Name="SearchHint" Text="Search your ports" Foreground="#6A6A6A" Margin="9,6,0,0" IsHitTestVisible="False"/>
                    </Grid>
                    <TextBlock Style="{StaticResource Head}" Text="LIBRARY" Margin="0" VerticalAlignment="Center"/>
                  </DockPanel>
                  <!-- Connecting a port: its GitHub address, or a folder where you have it. -->
                  <Border x:Name="ConnectDrawer" Style="{StaticResource Card}" Padding="18,14" Margin="0,0,16,16" Visibility="Collapsed">
                    <Border.RenderTransform><TranslateTransform x:Name="DrawerMove"/></Border.RenderTransform>
                    <StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Connect a port"/>
                      <TextBlock Style="{StaticResource Hint}" Text="Paste the port's GitHub address. Project Vice downloads it into the ports folder beside it and builds it, in a window of its own."/>
                      <TextBox x:Name="UrlBox" Style="{StaticResource Box}" Margin="0,10,0,0"/>
                      <TextBlock Style="{StaticResource Hint}" Foreground="#FCAF17" Text="A port is code that runs on your PC: connect only ports whose source you trust."/>
                      <TextBlock x:Name="ConnectInfo" Style="{StaticResource Hint}" Foreground="White"/>
                      <StackPanel Orientation="Horizontal" Margin="0,12,0,0">
                        <Button x:Name="ConnectBtn" Style="{StaticResource Btn}" Content="Download and build" Background="#FCAF17" Foreground="#0D0D0D" Margin="0,0,8,0"/>
                        <Button x:Name="FolderBtn" Style="{StaticResource Btn}" Content="Use a folder I have..." Margin="0,0,8,0"/>
                        <Button x:Name="ConnectCancel" Style="{StaticResource Btn}" Content="Cancel"/>
                      </StackPanel>
                    </StackPanel>
                  </Border>
                  <WrapPanel x:Name="LibGrid"/>
                  <TextBlock x:Name="LibEmpty" Style="{StaticResource Hint}" Visibility="Collapsed" Text="No port matches the search."/>
                </StackPanel>

                <StackPanel x:Name="PanelGraphics" Visibility="Collapsed">
                  <TextBlock Style="{StaticResource Head}" Text="QUALITY"/>
                  <TextBlock Style="{StaticResource Hint}" Text="If the game won't start or looks wrong, choose Balanced and turn the fixes below off." Margin="0,0,0,8"/>
                  <Border Style="{StaticResource Card}"><StackPanel>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <RadioButton x:Name="PFast" GroupName="P" Style="{StaticResource Seg}" Content="Fast"/>
                        <RadioButton x:Name="PBal" GroupName="P" Style="{StaticResource Seg}" Content="Balanced"/>
                        <RadioButton x:Name="PBest" GroupName="P" Style="{StaticResource Seg}" Content="Best quality"/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Preset"/><TextBlock x:Name="PresetHint" Style="{StaticResource Hint}"/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <RadioButton x:Name="CS" GroupName="C" Style="{StaticResource Seg}" Content="Series S"/>
                        <RadioButton x:Name="CX" GroupName="C" Style="{StaticResource Seg}" Content="Series X"/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Console profile"/>
                        <TextBlock Style="{StaticResource Hint}" Text="Series S renders at the scale above and upscales. Series X ran out of RAM with 31 GB and an 8 GB card."/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Output resolution"/>
                      <TextBlock Style="{StaticResource Hint}" Text="The display mode the console reports to the title (Series X 1440p: the fork's 1440p output). Needs support in the title's profile."/>
                      <WrapPanel x:Name="OutPanel" Margin="0,10,0,0"/>
                    </StackPanel></Border>
                    <Border Style="{StaticResource Line}" BorderThickness="0"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <RadioButton x:Name="F0" GroupName="F" Style="{StaticResource Seg}" Content="Off"/>
                        <RadioButton x:Name="F2" GroupName="F" Style="{StaticResource Seg}" Content="2x"/>
                        <RadioButton x:Name="F3" GroupName="F" Style="{StaticResource Seg}" Content="3x"/>
                        <RadioButton x:Name="F4" GroupName="F" Style="{StaticResource Seg}" Content="4x"/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Frame generation"/>
                        <TextBlock Style="{StaticResource Hint}" Text="DLSS frame generation: an RTX 40 (2x) or RTX 50 (up to 6x) card, NVIDIA's files and hardware-accelerated GPU scheduling."/></StackPanel>
                    </DockPanel></Border>
                  </StackPanel></Border>
                  <TextBlock Style="{StaticResource Head}" Text="FIXES AND DISPLAY"/>
                  <Border Style="{StaticResource Card}"><StackPanel>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <CheckBox x:Name="Fix8" DockPanel.Dock="Right" Style="{StaticResource Switch}"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="8 GB graphics card fix"/>
                        <TextBlock Style="{StaticResource Hint}" Text="Texture memory only for the levels the title streams in, and more room left on the card."/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <CheckBox x:Name="Bright" DockPanel.Dock="Right" Style="{StaticResource Switch}"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Brighter shadows"/>
                        <TextBlock Style="{StaticResource Hint}" Text="The light estimate at full strength where ray tracing doesn't run (1 instead of 0.8): lighter rooms."/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}" BorderThickness="0"><DockPanel>
                      <CheckBox x:Name="Full" DockPanel.Dock="Right" Style="{StaticResource Switch}"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Borderless fullscreen"/>
                        <TextBlock Style="{StaticResource Hint}" Text="The game's window covers its whole monitor, with no frame."/></StackPanel>
                    </DockPanel></Border>
                  </StackPanel></Border>
                </StackPanel>

                <StackPanel x:Name="PanelLaunch" Visibility="Collapsed">
                  <TextBlock Style="{StaticResource Head}" Text="SHADERS AND LAUNCH"/>
                  <TextBlock Style="{StaticResource Hint}" Margin="0,0,0,8" Text="The title's shaders are translated and the driver builds pipelines from them; done before you play, the game doesn't stop to do it on the way."/>
                  <Border Style="{StaticResource Card}"><StackPanel>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <CheckBox x:Name="WarmUsed" DockPanel.Dock="Right" Style="{StaticResource Switch}"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Warm up shaders before playing"/>
                        <TextBlock Style="{StaticResource Hint}" Text="Runs each time you press Play: what earlier runs drew with (victory warm --used). A few minutes the first time, seconds after."/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <CheckBox x:Name="WarmAll" DockPanel.Dock="Right" Style="{StaticResource Switch}"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Also build every GPU pipeline"/>
                        <TextBlock Style="{StaticResource Hint}" Text="Slow: all of the some 88,000 the title knows (victory warm), an hour or more; stopped, it goes on where it was. No stutter on first visits after it."/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Default launch arguments"/>
                      <TextBlock Style="{StaticResource Hint}" Text="Added to victory run, for example --strict. Arguments for the game go after --."/>
                      <TextBox x:Name="ArgsBox" Style="{StaticResource Box}" Margin="0,8,0,0"/>
                    </StackPanel></Border>
                    <Border Style="{StaticResource Line}" BorderThickness="0"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Default launch switches"/>
                      <TextBlock Style="{StaticResource Hint}" Text="One VICTORY_NAME=value per line; they go over everything above."/>
                      <TextBox x:Name="SwitchBox" Style="{StaticResource Box}" Margin="0,8,0,0" AcceptsReturn="True" Height="80" VerticalScrollBarVisibility="Auto"/>
                      <DockPanel x:Name="MenuRow" Margin="0,10,0,0">
                        <Button x:Name="MenuClear" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Clear"/>
                        <TextBlock x:Name="MenuInfo" Style="{StaticResource Hint}"/>
                      </DockPanel>
                    </StackPanel></Border>
                  </StackPanel></Border>
                </StackPanel>

                <StackPanel x:Name="PanelStorage" Visibility="Collapsed">
                  <TextBlock Style="{StaticResource Head}" Text="SETUP"/>
                  <Border Style="{StaticResource Card}"><StackPanel>
                    <Border Style="{StaticResource Line}"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Your copy"/>
                      <TextBlock Style="{StaticResource Hint}" Text="game_scarlett_master.exe of your own dump of the title's Xbox Series build 1.0.2.1."/>
                      <DockPanel Margin="0,8,0,0">
                        <Button x:Name="BrowseBtn" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Choose..." Margin="8,0,0,0"/>
                        <TextBox x:Name="GameBox" Style="{StaticResource Box}"/>
                      </DockPanel>
                    </StackPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <Button x:Name="BuildBtn" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Build" VerticalAlignment="Center"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Build"/>
                        <TextBlock Style="{StaticResource Hint}" Text="The layer is built with Rust and the C++ build tools, once, on this PC."/>
                        <TextBlock x:Name="BuildInfo" Style="{StaticResource Hint}"/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <Button x:Name="DlssBtn" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Get NVIDIA files" VerticalAlignment="Center"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="DLSS and frame generation"/><TextBlock x:Name="DlssInfo" Style="{StaticResource Hint}"/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="InstallBtn" Style="{StaticResource Btn}" Content="Download" Margin="0,0,8,0"/>
                        <Button x:Name="UpdateBtn" Style="{StaticResource Btn}" Content="Update" Margin="0,0,8,0"/>
                        <Button x:Name="DirBtn" Style="{StaticResource Btn}" Content="Change..."/>
                      </StackPanel>
                      <StackPanel><TextBlock x:Name="PortLabel" Style="{StaticResource Label}" Text="Port folder"/>
                        <TextBlock Style="{StaticResource Hint}" Text="The port Project Vice starts, chosen in the library. Download fetches it from its GitHub address; Update fetches the newest and builds it."/>
                        <TextBlock x:Name="DirInfo" Style="{StaticResource Hint}"/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="CoverReset" Style="{StaticResource Btn}" Content="Default" Margin="0,0,8,0"/>
                        <Button x:Name="CoverBtn" Style="{StaticResource Btn}" Content="Cover..." Margin="0,0,8,0"/>
                        <Button x:Name="RemoveBtn" Style="{StaticResource Btn}" Content="Remove from library"/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="In the library"/>
                        <TextBlock Style="{StaticResource Hint}" Text="The port's cover: a picture of your own, else one of the pictures below. Remove takes it out of the library and leaves its folder as it is."/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}" BorderThickness="0"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="StoreReset" Style="{StaticResource Btn}" Content="Default" Margin="0,0,8,0"/>
                        <Button x:Name="StoreBtn" Style="{StaticResource Btn}" Content="Change..."/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Caches and saves"/><TextBlock x:Name="StoreInfo" Style="{StaticResource Hint}"/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}" BorderThickness="0"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="ArtReset" Style="{StaticResource Btn}" Content="Default" Margin="0,0,8,0"/>
                        <Button x:Name="ArtBtn" Style="{StaticResource Btn}" Content="Change..."/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Pictures"/>
                        <TextBlock Style="{StaticResource Hint}" Text="Behind the GAME page and on its card: a folder of your own pictures (shown on this PC only), else art beside ProjectVice.cmd, else assets\art."/>
                        <TextBlock x:Name="ArtInfo" Style="{StaticResource Hint}"/></StackPanel>
                    </DockPanel></Border>
                  </StackPanel></Border>
                </StackPanel>

                <StackPanel x:Name="PanelAbout" Visibility="Collapsed">
                  <TextBlock Style="{StaticResource Head}" Text="ABOUT"/>
                  <Border Style="{StaticResource Card}"><StackPanel>
                    <Border Style="{StaticResource Line}"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Project Vice"/>
                      <TextBlock x:Name="AboutVersion" Style="{StaticResource Hint}"/>
                      <TextBlock x:Name="AboutProject" Text="github.com/Hardrocksnail/Project-Vice" Foreground="#FCAF17" Cursor="Hand" Margin="0,4,0,0"/>
                    </StackPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <Button x:Name="IntroAgain" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Show the introduction" VerticalAlignment="Center"/>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Introduction"/>
                        <TextBlock Style="{StaticResource Hint}" Text="How Project Vice works and how to connect a port, as on the first start."/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><DockPanel>
                      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                        <RadioButton x:Name="MAuto" GroupName="M" Style="{StaticResource Seg}" Content="Like Windows"/>
                        <RadioButton x:Name="MOn" GroupName="M" Style="{StaticResource Seg}" Content="On"/>
                        <RadioButton x:Name="MOff" GroupName="M" Style="{StaticResource Seg}" Content="Off"/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="Animations"/>
                        <TextBlock x:Name="MotionInfo" Style="{StaticResource Hint}"/></StackPanel>
                    </DockPanel></Border>
                    <Border Style="{StaticResource Line}"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Built on"/>
                      <TextBlock Style="{StaticResource Hint}" Text="VIctory by Marvisak and its contributors, fxceless/victory-fork, codec-d/cool_fox, readmet3xt-lab/foxhound, trustno1-coder/VIctory-NVIDIA and VIctory-NVIDIA-8GB: GPL-3.0, as Project Vice."/>
                      <TextBlock x:Name="AboutFork" Text="github.com/Hardrocksnail/VIctory-NVIDIA-8GB" Foreground="#FCAF17" Cursor="Hand" Margin="0,4,0,0"/>
                    </StackPanel></Border>
                    <Border Style="{StaticResource Line}"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="NVIDIA DLSS and frame generation"/>
                      <TextBlock Style="{StaticResource Hint}" Text="NVIDIA's files, fetched from NVIDIA's own GitHub (Streamline) under NVIDIA's licences; never part of this repository."/>
                    </StackPanel></Border>
                    <Border Style="{StaticResource Line}"><StackPanel>
                      <TextBlock Style="{StaticResource Label}" Text="Pictures"/>
                      <TextBlock Style="{StaticResource Hint}" Text="The pictures in assets\art were made with AI for Project Vice."/>
                      <TextBlock Style="{StaticResource Hint}" Text="Credits for your own pictures (kept on this PC, in settings.json):" Margin="0,8,0,0"/>
                      <TextBox x:Name="ArtCreditsBox" Style="{StaticResource Box}" Margin="0,6,0,0" AcceptsReturn="True" Height="56" TextWrapping="Wrap"/>
                    </StackPanel></Border>
                    <Border Style="{StaticResource Line}" BorderThickness="0">
                      <TextBlock Style="{StaticResource Hint}" Text="Not affiliated with Rockstar Games, Take-Two Interactive or NVIDIA. No game files, code or assets are included: you need your own copy of the title. The title's names and pictures belong to their owners."/>
                    </Border>
                  </StackPanel></Border>
                </StackPanel>
              </Grid>
            </ScrollViewer>
          </Border>
        </Grid>
      </DockPanel>
    </Grid>

    <!-- The introduction: on the first start, and from ABOUT. Each step has a picture on the left
         that moves when the step opens, and its words on the right. -->
    <Grid x:Name="Intro" Grid.ColumnSpan="2" Visibility="Collapsed" Background="#000000">
      <Image x:Name="IntroArt" Stretch="UniformToFill" Opacity="0.45">
        <Image.Effect><BlurEffect Radius="36"/></Image.Effect>
      </Image>
      <Border>
        <Border.Background>
          <RadialGradientBrush RadiusX="0.8" RadiusY="0.8">
            <GradientStop Color="#55000000" Offset="0"/><GradientStop Color="#EE000000" Offset="1"/>
          </RadialGradientBrush>
        </Border.Background>
      </Border>
      <Border x:Name="IntroCard" Width="860" Height="520" Background="#F5121212" CornerRadius="6" BorderBrush="#2E2E2E" BorderThickness="1" RenderTransformOrigin="0.5,0.5">
        <Border.RenderTransform>
          <TransformGroup><ScaleTransform x:Name="IntroScale"/><TranslateTransform x:Name="IntroLift"/></TransformGroup>
        </Border.RenderTransform>
        <Border.Effect><DropShadowEffect BlurRadius="48" ShadowDepth="0" Opacity="0.8"/></Border.Effect>
        <Grid Margin="44,24,44,28">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <DockPanel>
            <Button x:Name="IntroSkip" DockPanel.Dock="Right" Style="{StaticResource Link}" Content="Skip" VerticalAlignment="Center" WindowChrome.IsHitTestVisibleInChrome="True"/>
            <StackPanel Orientation="Horizontal">
              <Border x:Name="IntroMark" Width="26" Height="26" Background="#1E1E1E" CornerRadius="5">
                <TextBlock Text="VI" Foreground="White" FontSize="12" FontWeight="Black" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <TextBlock Text="Project Vice" Foreground="#9A9A9A" FontWeight="SemiBold" VerticalAlignment="Center" Margin="10,0,0,0"/>
            </StackPanel>
          </DockPanel>

          <Grid Grid.Row="1" Margin="0,20,0,16">
            <!-- 1: what Project Vice is. -->
            <Grid x:Name="Step1">
              <Grid.ColumnDefinitions><ColumnDefinition Width="335"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid Width="260" Height="260">
                <Ellipse x:Name="Ring1" Width="150" Height="150" Stroke="#FCAF17" StrokeThickness="2" Opacity="0" RenderTransformOrigin="0.5,0.5">
                  <Ellipse.RenderTransform><ScaleTransform x:Name="Ring1S"/></Ellipse.RenderTransform>
                </Ellipse>
                <Ellipse x:Name="Ring2" Width="150" Height="150" Stroke="#FCAF17" StrokeThickness="2" Opacity="0" RenderTransformOrigin="0.5,0.5">
                  <Ellipse.RenderTransform><ScaleTransform x:Name="Ring2S"/></Ellipse.RenderTransform>
                </Ellipse>
                <Border x:Name="IntroLogo" Width="132" Height="132" Background="#1E1E1E" CornerRadius="22" RenderTransformOrigin="0.5,0.5">
                  <Border.RenderTransform><ScaleTransform x:Name="LogoS"/></Border.RenderTransform>
                  <Border.Effect><DropShadowEffect BlurRadius="34" ShadowDepth="0" Color="#FCAF17" Opacity="0.3"/></Border.Effect>
                  <TextBlock Text="VI" Foreground="White" FontSize="60" FontWeight="Black" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
              </Grid>
              <StackPanel Grid.Column="1" VerticalAlignment="Center">
                <TextBlock Style="{StaticResource IntroHead}" Text="Welcome to Project Vice"/>
                <TextBlock Style="{StaticResource IntroText}" Text="Project Vice starts VIctory ports: programs that run your own copy of an Xbox Series title on this PC."/>
                <TextBlock Style="{StaticResource IntroText}" Text="It builds each port from its source code, starts it with your settings and keeps it up to date. You need your own copy of the title: Project Vice comes with no game files."/>
              </StackPanel>
            </Grid>

            <!-- 2: how a port works, the one moving diagram: your copy, the port, your graphics card. -->
            <Grid x:Name="Step2" Visibility="Collapsed">
              <Grid.ColumnDefinitions><ColumnDefinition Width="335"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Canvas Width="280" Height="300" VerticalAlignment="Center">
                <Rectangle x:Name="Line1" Canvas.Left="139" Canvas.Top="62" Width="2" Height="57" Fill="#3A3A3A" RenderTransformOrigin="0.5,0">
                  <Rectangle.RenderTransform><ScaleTransform x:Name="Line1S" ScaleY="0"/></Rectangle.RenderTransform>
                </Rectangle>
                <Rectangle x:Name="Line2" Canvas.Left="139" Canvas.Top="181" Width="2" Height="57" Fill="#3A3A3A" RenderTransformOrigin="0.5,0">
                  <Rectangle.RenderTransform><ScaleTransform x:Name="Line2S" ScaleY="0"/></Rectangle.RenderTransform>
                </Rectangle>
                <Border x:Name="Node1" Style="{StaticResource Node}" Canvas.Left="22" Canvas.Top="0">
                  <Border.RenderTransform><TranslateTransform x:Name="Node1Y"/></Border.RenderTransform>
                  <DockPanel>
                    <Grid Width="30" Height="30" Margin="0,0,14,0" VerticalAlignment="Center">
                      <Ellipse Stroke="#9A9A9A" StrokeThickness="2"/><Ellipse Width="8" Height="8" Fill="#9A9A9A"/>
                    </Grid>
                    <StackPanel VerticalAlignment="Center">
                      <TextBlock Text="Your copy" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
                      <TextBlock Text="game_scarlett_master.exe" Foreground="#8A8A8A" FontSize="12"/>
                    </StackPanel>
                  </DockPanel>
                </Border>
                <Border x:Name="Node2" Style="{StaticResource Node}" Canvas.Left="22" Canvas.Top="119" BorderBrush="#FCAF17">
                  <Border.RenderTransform><TranslateTransform x:Name="Node2Y"/></Border.RenderTransform>
                  <DockPanel>
                    <Canvas Width="30" Height="30" Margin="0,0,14,0" VerticalAlignment="Center">
                      <Rectangle Canvas.Left="0" Canvas.Top="12" Width="18" Height="16" RadiusX="2" RadiusY="2" Stroke="#FCAF17" StrokeThickness="2"/>
                      <Rectangle Canvas.Left="5" Canvas.Top="7" Width="18" Height="16" RadiusX="2" RadiusY="2" Fill="#171717" Stroke="#FCAF17" StrokeThickness="2"/>
                      <Rectangle Canvas.Left="10" Canvas.Top="2" Width="18" Height="16" RadiusX="2" RadiusY="2" Fill="#171717" Stroke="#FCAF17" StrokeThickness="2"/>
                    </Canvas>
                    <StackPanel VerticalAlignment="Center">
                      <TextBlock Text="The port" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
                      <TextBlock Text="built on this PC" Foreground="#8A8A8A" FontSize="12"/>
                    </StackPanel>
                  </DockPanel>
                </Border>
                <Border x:Name="Node3" Style="{StaticResource Node}" Canvas.Left="22" Canvas.Top="238">
                  <Border.RenderTransform><TranslateTransform x:Name="Node3Y"/></Border.RenderTransform>
                  <DockPanel>
                    <Canvas Width="30" Height="30" Margin="0,0,14,0" VerticalAlignment="Center">
                      <Rectangle Canvas.Left="6" Canvas.Top="6" Width="18" Height="18" RadiusX="2" RadiusY="2" Stroke="#9A9A9A" StrokeThickness="2"/>
                      <Path Data="M10,1 L10,6 M15,1 L15,6 M20,1 L20,6 M10,24 L10,29 M15,24 L15,29 M20,24 L20,29 M1,10 L6,10 M1,15 L6,15 M1,20 L6,20 M24,10 L29,10 M24,15 L29,15 M24,20 L29,20" Stroke="#9A9A9A" StrokeThickness="2"/>
                    </Canvas>
                    <StackPanel VerticalAlignment="Center">
                      <TextBlock Text="Your graphics card" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
                      <TextBlock Text="Direct3D 12, DLSS on NVIDIA" Foreground="#8A8A8A" FontSize="12"/>
                    </StackPanel>
                  </DockPanel>
                </Border>
                <Ellipse x:Name="Pulse" Canvas.Left="135" Canvas.Top="58" Width="10" Height="10" Fill="#FCAF17" Opacity="0">
                  <Ellipse.Effect><DropShadowEffect BlurRadius="12" ShadowDepth="0" Color="#FCAF17" Opacity="0.9"/></Ellipse.Effect>
                  <Ellipse.RenderTransform><TranslateTransform x:Name="PulseY"/></Ellipse.RenderTransform>
                </Ellipse>
              </Canvas>
              <StackPanel Grid.Column="1" VerticalAlignment="Center">
                <TextBlock Style="{StaticResource IntroHead}" Text="How a port works"/>
                <TextBlock Style="{StaticResource IntroText}" Text="Your copy stays as it is. The port loads it and turns what the console would do into work for Windows and Direct3D 12."/>
                <TextBlock Style="{StaticResource IntroText}" Text="Your graphics card draws the result. On an NVIDIA RTX card, DLSS sharpens the picture and frame generation adds frames."/>
              </StackPanel>
            </Grid>

            <!-- 3: connecting a port; the address types itself and the port arrives. -->
            <Grid x:Name="Step3" Visibility="Collapsed">
              <Grid.ColumnDefinitions><ColumnDefinition Width="335"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <StackPanel Width="295" VerticalAlignment="Center" HorizontalAlignment="Left">
                <TextBlock Text="GitHub address" Foreground="#9A9A9A" FontSize="12" Margin="0,0,0,6"/>
                <Border Height="40" Background="#0A0A0A" BorderBrush="#3A3A3A" BorderThickness="1" CornerRadius="4" Padding="10,0">
                  <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock x:Name="TypeText" FontFamily="Consolas" FontSize="11" Foreground="#E6E6E6" VerticalAlignment="Center"/>
                    <Rectangle x:Name="Caret" Width="2" Height="16" Fill="#FCAF17" Margin="1,0,0,0"/>
                  </StackPanel>
                </Border>
                <Border x:Name="MockCard" Margin="0,18,0,0" Background="#141414" BorderBrush="#FCAF17" BorderThickness="1" CornerRadius="3" Opacity="0">
                  <Border.RenderTransform><TranslateTransform x:Name="MockY"/></Border.RenderTransform>
                  <StackPanel>
                    <Grid Height="104">
                      <Grid.Background>
                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                          <GradientStop Color="#3B2E5A" Offset="0"/><GradientStop Color="#9C6A86" Offset="0.6"/><GradientStop Color="#E3A27A" Offset="1"/>
                        </LinearGradientBrush>
                      </Grid.Background>
                      <TextBlock Text="VIctory-NVIDIA-8GB" Foreground="White" FontWeight="Bold" FontSize="15" VerticalAlignment="Bottom" Margin="12,0,0,10"/>
                    </Grid>
                    <StackPanel Margin="12,10,12,12">
                      <TextBlock Text="Downloading and building" Foreground="#9A9A9A" FontSize="12"/>
                      <Grid Height="3" Margin="0,8,0,0" Background="#262626" ClipToBounds="True">
                        <Border x:Name="MockBar" Width="70" HorizontalAlignment="Left" Background="#FCAF17">
                          <Border.RenderTransform><TranslateTransform x:Name="MockBarX"/></Border.RenderTransform>
                        </Border>
                      </Grid>
                    </StackPanel>
                  </StackPanel>
                </Border>
              </StackPanel>
              <StackPanel Grid.Column="1" VerticalAlignment="Center">
                <TextBlock Style="{StaticResource IntroHead}" Text="Connect a port"/>
                <TextBlock Style="{StaticResource IntroText}" Text="1.  Open Library and choose Connect a port."/>
                <TextBlock Style="{StaticResource IntroText}" Text="2.  Paste the port's GitHub address, or use a folder where you have it already."/>
                <TextBlock Style="{StaticResource IntroText}" Text="3.  Download and build fetches the code and builds it in a window of its own. Downloads, in the sidebar, shows it while it runs."/>
                <TextBlock Style="{StaticResource IntroText}" Foreground="#FCAF17" Text="A port is code that runs on your PC: connect only ports whose source you trust."/>
              </StackPanel>
            </Grid>

            <!-- 4: setting up once; the three things tick off one after another. -->
            <Grid x:Name="Step4" Visibility="Collapsed">
              <Grid.ColumnDefinitions><ColumnDefinition Width="335"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <StackPanel Width="270" VerticalAlignment="Center" HorizontalAlignment="Left">
                <DockPanel Margin="0,0,0,22">
                  <Grid Width="30" Height="30" Margin="0,0,14,0">
                    <Ellipse Stroke="#3A3A3A" StrokeThickness="2"/>
                    <Ellipse Fill="#FCAF17" RenderTransformOrigin="0.5,0.5"><Ellipse.RenderTransform><ScaleTransform x:Name="Fill1S" ScaleX="0" ScaleY="0"/></Ellipse.RenderTransform></Ellipse>
                    <Path x:Name="Tick1" Data="M9,15.5 L13.5,20 L21.5,11" Stroke="#0D0D0D" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Opacity="0"/>
                  </Grid>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Text="Build the port" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
                    <TextBlock Text="Rust and the C++ build tools" Foreground="#8A8A8A" FontSize="12"/>
                  </StackPanel>
                </DockPanel>
                <DockPanel Margin="0,0,0,22">
                  <Grid Width="30" Height="30" Margin="0,0,14,0">
                    <Ellipse Stroke="#3A3A3A" StrokeThickness="2"/>
                    <Ellipse Fill="#FCAF17" RenderTransformOrigin="0.5,0.5"><Ellipse.RenderTransform><ScaleTransform x:Name="Fill2S" ScaleX="0" ScaleY="0"/></Ellipse.RenderTransform></Ellipse>
                    <Path x:Name="Tick2" Data="M9,15.5 L13.5,20 L21.5,11" Stroke="#0D0D0D" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Opacity="0"/>
                  </Grid>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Text="Choose your copy" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
                    <TextBlock Text="game_scarlett_master.exe" Foreground="#8A8A8A" FontSize="12"/>
                  </StackPanel>
                </DockPanel>
                <DockPanel>
                  <Grid Width="30" Height="30" Margin="0,0,14,0">
                    <Ellipse Stroke="#3A3A3A" StrokeThickness="2"/>
                    <Ellipse Fill="#FCAF17" RenderTransformOrigin="0.5,0.5"><Ellipse.RenderTransform><ScaleTransform x:Name="Fill3S" ScaleX="0" ScaleY="0"/></Ellipse.RenderTransform></Ellipse>
                    <Path x:Name="Tick3" Data="M9,15.5 L13.5,20 L21.5,11" Stroke="#0D0D0D" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Opacity="0"/>
                  </Grid>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Text="Get NVIDIA's files" Foreground="White" FontWeight="SemiBold" FontSize="14"/>
                    <TextBlock Text="DLSS and frame generation" Foreground="#8A8A8A" FontSize="12"/>
                  </StackPanel>
                </DockPanel>
              </StackPanel>
              <StackPanel Grid.Column="1" VerticalAlignment="Center">
                <TextBlock Style="{StaticResource IntroHead}" Text="Set up once, in Setup"/>
                <TextBlock Style="{StaticResource IntroText}" Text="Build turns the port's code into a program, in a few minutes. It needs Rust and the C++ build tools: Setup says if one is missing."/>
                <TextBlock Style="{StaticResource IntroText}" Text="Choose your copy: game_scarlett_master.exe from your own dump of the title."/>
                <TextBlock Style="{StaticResource IntroText}" Text="Get NVIDIA files adds DLSS and frame generation on RTX cards. You can play without them."/>
              </StackPanel>
            </Grid>

            <!-- 5: playing. -->
            <Grid x:Name="Step5" Visibility="Collapsed">
              <Grid.ColumnDefinitions><ColumnDefinition Width="335"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <StackPanel VerticalAlignment="Center" HorizontalAlignment="Left" Width="270">
                <Border Width="230" Height="60" CornerRadius="7" BorderBrush="#7A7A7A" BorderThickness="1" HorizontalAlignment="Left" ClipToBounds="True">
                  <Border.Background>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#FBFBFB" Offset="0"/><GradientStop Color="#D2D2D2" Offset="1"/></LinearGradientBrush>
                  </Border.Background>
                  <Grid>
                    <TextBlock Text="PLAY" FontSize="21" FontWeight="Bold" Foreground="#141414" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    <Rectangle x:Name="Shine" Width="80" HorizontalAlignment="Left">
                      <Rectangle.Fill>
                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                          <GradientStop Color="#00FCAF17" Offset="0"/><GradientStop Color="#88FCAF17" Offset="0.5"/><GradientStop Color="#00FCAF17" Offset="1"/>
                        </LinearGradientBrush>
                      </Rectangle.Fill>
                      <Rectangle.RenderTransform><TranslateTransform x:Name="ShineX" X="-90"/></Rectangle.RenderTransform>
                    </Rectangle>
                  </Grid>
                </Border>
                <StackPanel Orientation="Horizontal" Margin="0,30,0,0">
                  <Border Width="54" Height="54" CornerRadius="6" Background="#1E1E1E" BorderBrush="#4A4A4A" BorderThickness="1,1,1,4">
                    <Border.RenderTransform><TranslateTransform x:Name="KeyY"/></Border.RenderTransform>
                    <TextBlock Text="F1" Foreground="White" FontWeight="Bold" FontSize="16" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="the settings menu, in the game" Foreground="#9A9A9A" FontSize="13" VerticalAlignment="Center" Margin="14,0,0,0"/>
                </StackPanel>
              </StackPanel>
              <StackPanel Grid.Column="1" VerticalAlignment="Center">
                <TextBlock Style="{StaticResource IntroHead}" Text="Play"/>
                <TextBlock Style="{StaticResource IntroText}" Text="Press Play. Project Vice warms up the shaders, then starts the title with your settings."/>
                <TextBlock Style="{StaticResource IntroText}" Text="In the game, F1 opens its settings menu: Save and restart applies what you change. Stop, in Project Vice, ends the game."/>
                <TextBlock Style="{StaticResource IntroText}" Text="The start page shows news and updates for your ports, and Project Vice counts your playtime in each."/>
              </StackPanel>
            </Grid>
          </Grid>

          <DockPanel Grid.Row="2">
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
              <Button x:Name="IntroPrev" Style="{StaticResource Btn}" Content="Back" Margin="0,0,10,0"/>
              <Button x:Name="IntroNext" Style="{StaticResource Btn}" Content="Next" Background="#FCAF17" Foreground="#0D0D0D" MinWidth="110"/>
            </StackPanel>
            <StackPanel x:Name="IntroDots" Orientation="Horizontal" VerticalAlignment="Center"/>
          </DockPanel>
        </Grid>
      </Border>
    </Grid>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Parse($xaml)
function Find($name) { $win.FindName($name) }
# An error in a button or a timer shows on the status line instead of closing the window.
$win.Dispatcher.Add_UnhandledException({
    param($sender, $e)
    (Find 'Status').Text = "Something went wrong: $($e.Exception.Message)"
    $e.Handled = $true
})

# Pictures: logo.png for the corner, the library and the window, and background.jpg (or .png)
# behind the pages, beside ProjectVice.cmd (your own, git-ignored) or else in assets\.
function Get-Picture($path, $width) {
    $b = New-Object Windows.Media.Imaging.BitmapImage
    $b.BeginInit(); $b.UriSource = [Uri]$path; $b.CacheOption = 'OnLoad'; $b.DecodePixelWidth = $width; $b.EndInit(); $b
}
$logo = @('logo.png', 'assets\logo.png') | ForEach-Object { Join-Path $root $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($logo) {
    try {
        foreach ($n in 'LogoMark', 'IntroMark', 'IntroLogo') {
            $brush = New-Object Windows.Media.ImageBrush (Get-Picture $logo 128)
            (Find $n).Background = $brush; (Find $n).Child = $null
        }
        $win.Icon = Get-Picture $logo 64
    } catch { }
}
if (-not $win.Icon) {
    # No logo.png: an icon drawn like the corner mark (VI on dark grey), for the taskbar and Alt+Tab.
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen()
    $dc.DrawRoundedRectangle([Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromRgb(0x1E, 0x1E, 0x1E)), $null, [Windows.Rect]::new(0, 0, 64, 64), 11, 11)
    $face = [Windows.Media.Typeface]::new([Windows.Media.FontFamily]::new('Segoe UI'), [Windows.FontStyles]::Normal, [Windows.FontWeights]::Black, [Windows.FontStretches]::Normal)
    $text = [Windows.Media.FormattedText]::new('VI', [Globalization.CultureInfo]::InvariantCulture, [Windows.FlowDirection]::LeftToRight, $face, 34, [Windows.Media.Brushes]::White)
    $dc.DrawText($text, [Windows.Point]::new((64 - $text.Width) / 2, (64 - $text.Height) / 2)); $dc.Close()
    $icon = [Windows.Media.Imaging.RenderTargetBitmap]::new(64, 64, 96, 96, [Windows.Media.PixelFormats]::Pbgra32); $icon.Render($dv)
    $win.Icon = $icon
}
# The pictures behind the GAME page and on its card (SETUP, Pictures): your own folder, else art\
# beside ProjectVice.cmd (git-ignored), else assets\art; wide ones only (not a square logo).
function Get-ArtFiles {
    $dirs = @()
    if ($s.ArtDir) { $dirs += [string]$s.ArtDir }
    $dirs += (Join-Path $root 'art'), (Join-Path $root 'assets\art')
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $files = @(Get-ChildItem -LiteralPath $d -File | Where-Object { $_.Extension -match '^\.(jpg|jpeg|png|webp)$' } |
            Sort-Object Name | ForEach-Object { $_.FullName })
        if ($files.Count) { return , @($d, $files) }
    }
    , @($null, @())
}
$script:art = @(); $script:artDir = $null; $script:artIndex = 0; $script:front = 'BackA'
function Show-Art($i) {
    if (-not $script:art.Count) { return }
    $script:artIndex = (($i % $script:art.Count) + $script:art.Count) % $script:art.Count
    $next = if ($script:front -eq 'BackA') { 'BackB' } else { 'BackA' }
    (Find $next).Source = $script:art[$script:artIndex]
    $time = [Windows.Duration]([TimeSpan]::FromSeconds(1.2))
    (Find $next).BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation -ArgumentList 1.0, $time))
    (Find $script:front).BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation -ArgumentList 0.0, $time))
    $script:front = $next
    (Find 'CardImg').Source = $script:art[($script:artIndex + 1) % $script:art.Count]
}
# A colour of the top bar, as a resource the styles read. [Brush]::new, not New-Object: a value
# New-Object made goes into the resources wrapped in a PSObject, and the window then fails to
# show ("PSObject to Brush").
function Set-Brush($key, $r, $g, $b) {
    $win.Resources[$key] = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromRgb($r, $g, $b))
}
function Read-Art {
    $found = Get-ArtFiles
    $script:artDir = $found[0]
    $script:art = @(foreach ($f in $found[1]) {
        try { $b = Get-Picture $f 1920; if ($b.PixelWidth -gt 1.3 * $b.PixelHeight) { $b } } catch { }
    })
    $on = $script:art.Count -gt 0
    foreach ($n in 'Sky1', 'Sky2') { (Find $n).Visibility = if ($on) { 'Collapsed' } else { 'Visible' } }
    (Find 'Shade').Visibility = if ($on) { 'Visible' } else { 'Collapsed' }
    if ($on) {
        Set-Brush 'NavText' 0xDD 0xD5 0xEE; Set-Brush 'NavActive' 0xFF 0xFF 0xFF; Set-Brush 'WinText' 0xFF 0xFF 0xFF
        Show-Art 0
    } else {
        foreach ($n in 'BackA', 'BackB') { (Find $n).BeginAnimation([Windows.UIElement]::OpacityProperty, $null); (Find $n).Opacity = 0 }
        (Find 'CardImg').Source = $null
        Set-Brush 'NavText' 0x3B 0x33 0x48; Set-Brush 'NavActive' 0x0A 0x0A 0x0A; Set-Brush 'WinText' 0x1A 0x1A 0x1A
    }
}
$s = Read-Settings
# The chosen port: the one in InstallDir, else the first.
$script:cur = [Math]::Max(0, [array]::IndexOf([string[]]@($s.Ports | ForEach-Object { $_.Dir }), [string]$s.InstallDir))
$s.InstallDir = $s.Ports[$script:cur].Dir
Set-Paths $s.InstallDir
Read-Art
$artTimer = New-Object Windows.Threading.DispatcherTimer
$artTimer.Interval = [TimeSpan]::FromSeconds(9)
$artTimer.Add_Tick({ Show-Art ($script:artIndex + 1) })
$artTimer.Start()

# Output resolution buttons, made here from $outputs.
$outButtons = @{}
foreach ($k in $outputs.Keys) {
    $rb = New-Object Windows.Controls.RadioButton
    $rb.GroupName = 'O'; $rb.Content = $outputs[$k]; $rb.Style = $win.FindResource('Seg'); $rb.Margin = '0,0,0,4'; $rb.Tag = $k
    (Find 'OutPanel').Children.Add($rb) | Out-Null
    $outButtons[$k] = $rb
}

function Show-Status {
    $built = if (Test-Path $victory) { "victory.exe built $((Get-Item $victory).LastWriteTime.ToString('yyyy-MM-dd HH:mm'))" } else { 'victory.exe not built yet' }
    $tools = @()
    $tools += if (Test-Cargo) { 'Rust: ready' } else { 'Rust: missing (rustup.rs)' }
    $tools += if (Test-Msvc) { 'C++ build tools: ready' } else { 'C++ build tools: missing (Visual Studio Build Tools, Desktop development with C++)' }
    (Find 'BuildInfo').Text = "$($tools -join '.  ').  $built."
    $d = if (Test-Dlss) { "NVIDIA's files: there" } else { "NVIDIA's files: not there (about 70 MB from NVIDIA's own GitHub)" }
    $h = if (Test-Hags) { 'hardware-accelerated GPU scheduling: on' } else { 'hardware-accelerated GPU scheduling: off (Settings, System, Display, Graphics; then restart)' }
    $getter = Test-Path -LiteralPath (Join-Path $repo 'Get-NVIDIA-DLSS.cmd')
    if (-not $getter -and -not (Test-Dlss)) { $d = "NVIDIA's files: this port has no Get-NVIDIA-DLSS.cmd to fetch them" }
    (Find 'DlssInfo').Text = "$d.  $h."
    (Find 'DlssBtn').IsEnabled = $getter -and -not (Test-Dlss)
    $lines = @(Get-MenuLines)
    (Find 'MenuRow').Visibility = if ($lines.Count) { 'Visible' } else { 'Collapsed' }
    (Find 'MenuInfo').Text = "The F1 menu's saved choices go over these settings: $($lines -join ', ')"
    $port = $s.Ports[$script:cur]
    $info = if (Test-Path -LiteralPath (Join-Path $repo 'Cargo.toml')) {
        $commit = Get-Git -C $repo log -1 --format='%h %cs'
        $b = if (Test-Path $victory) { 'built' } else { 'not built yet (Build, above)' }
        "$repo  -  downloaded $commit, $b."
    } elseif ($port.Url) { "$repo  -  not downloaded: Download fetches it from $($port.Url)." }
    else { "$repo  -  no port here: Change... picks the folder where you have it." }
    (Find 'PortLabel').Text = "$($port.Name) folder"
    (Find 'DirInfo').Text = $info
    $idle = -not (Test-Busy $port)
    (Find 'UpdateBtn').IsEnabled = $idle -and (Test-Path -LiteralPath (Join-Path $repo '.git'))
    (Find 'InstallBtn').IsEnabled = $idle -and [bool]$port.Url -and -not (Test-Path -LiteralPath (Join-Path $repo 'Cargo.toml'))
    (Find 'BuildBtn').IsEnabled = $idle
    (Find 'RemoveBtn').IsEnabled = $s.Ports.Count -gt 1
    (Find 'ArtInfo').Text = if ($script:artDir) { "$($script:artDir)  -  $($script:art.Count) pictures." } else { 'No pictures found: the drawn dusk.' }
    $commit = Get-Git -C $root log -1 --format='%h, %cs'
    (Find 'AboutVersion').Text = "A launcher for VIctory ports.$(if ($commit) { " This copy: $commit." })"
    $toml = Get-TomlStorage
    (Find 'StoreInfo').Text = if ($s.Storage) { "$($s.Storage) (cache and data folders in it)" } elseif ($toml) { "From $toml" } else { "$env:LOCALAPPDATA\victory (the layer's default)" }
}
function Show-PresetHint {
    $t = @{ fast = 'DLSS Performance: the scene at half the output size, scaled up.'; balanced = 'DLSS Quality: the scene at two thirds, scaled up (720p to 1080p in Series S).'; best = 'DLAA: the scene at the full output size, DLSS only smooths it (slowest).' }
    $p = if ((Find 'PFast').IsChecked) { 'fast' } elseif ((Find 'PBest').IsChecked) { 'best' } else { 'balanced' }
    (Find 'PresetHint').Text = $t[$p] + $(if (-not (Test-Dlss)) { ' Without NVIDIA''s files: the title''s own upscaling for every preset.' } else { '' }) +
        $(if (-not (Find 'CX').IsChecked) { ' Best quality is for Series X: with the Series S profile the game stopped as it started.' } else { '' })
}
# Best quality (DLAA) only with the Series X profile (Get-Switches): with Series S it is greyed out, and
# chosen before, it becomes Balanced.
function Set-PresetForConsole {
    $seriesS = -not (Find 'CX').IsChecked
    if ($seriesS -and (Find 'PBest').IsChecked) { (Find 'PBal').IsChecked = $true }
    (Find 'PBest').IsEnabled = -not $seriesS
}

# Settings into the window.
(Find 'GameBox').Text = [string]$s.Game
if ($s.Console -ne 'series-x' -and [string]$s.Preset -eq 'best') { $s.Preset = 'balanced' }   # Set-PresetForConsole
switch ([string]$s.Preset) { 'fast' { (Find 'PFast').IsChecked = $true } 'best' { (Find 'PBest').IsChecked = $true } default { (Find 'PBal').IsChecked = $true } }
if ($s.Console -eq 'series-x') { (Find 'CX').IsChecked = $true } else { (Find 'CS').IsChecked = $true }
Set-PresetForConsole
$o = [string]$s.Output; if (-not $outButtons.ContainsKey($o)) { $o = 'default' }; $outButtons[$o].IsChecked = $true
switch ([int]$s.FrameGen) { 0 { (Find 'F0').IsChecked = $true } 3 { (Find 'F3').IsChecked = $true } 4 { (Find 'F4').IsChecked = $true } default { (Find 'F2').IsChecked = $true } }
(Find 'Fix8').IsChecked = [bool]$s.Fix8GB; (Find 'Bright').IsChecked = [bool]$s.BrightShadows; (Find 'Full').IsChecked = [bool]$s.Fullscreen
(Find 'WarmUsed').IsChecked = [bool]$s.WarmUsed; (Find 'WarmAll').IsChecked = [bool]$s.WarmAll
(Find 'ArgsBox').Text = [string]$s.LaunchArgs; (Find 'SwitchBox').Text = [string]$s.Switches
(Find 'ArtCreditsBox').Text = [string]$s.ArtCredits

# The window into the settings.
function Get-WindowSettings {
    $s.Game = (Find 'GameBox').Text.Trim().Trim('"')
    $s.Preset = if ((Find 'PFast').IsChecked) { 'fast' } elseif ((Find 'PBest').IsChecked) { 'best' } else { 'balanced' }
    $s.Console = if ((Find 'CX').IsChecked) { 'series-x' } else { 'series-s' }
    $s.Output = ($outButtons.GetEnumerator() | Where-Object { $_.Value.IsChecked } | Select-Object -First 1).Key
    $s.FrameGen = if ((Find 'F0').IsChecked) { 0 } elseif ((Find 'F3').IsChecked) { 3 } elseif ((Find 'F4').IsChecked) { 4 } else { 2 }
    $s.Fix8GB = [bool](Find 'Fix8').IsChecked; $s.BrightShadows = [bool](Find 'Bright').IsChecked; $s.Fullscreen = [bool](Find 'Full').IsChecked
    $s.WarmUsed = [bool](Find 'WarmUsed').IsChecked; $s.WarmAll = [bool](Find 'WarmAll').IsChecked
    $s.LaunchArgs = (Find 'ArgsBox').Text.Trim(); $s.Switches = (Find 'SwitchBox').Text
    $s.ArtCredits = (Find 'ArtCreditsBox').Text
    $s.Motion = if ((Find 'MOn').IsChecked) { 'on' } elseif ((Find 'MOff').IsChecked) { 'off' } else { 'auto' }
    $s
}

# ---- Motion -------------------------------------------------------------------------------
# Things move when you do something: the introduction, the drawer, a download running. With
# Animations on Like Windows, nothing moves while Windows' animation effects are off (Settings,
# Accessibility, Visual effects).
function Set-Motion {
    $script:motion = switch ([string]$s.Motion) { 'on' { $true } 'off' { $false } default { [Windows.SystemParameters]::ClientAreaAnimation } }
    $w = if ([Windows.SystemParameters]::ClientAreaAnimation) { 'on' } else { 'off' }
    (Find 'MotionInfo').Text = "In the introduction, the library and the downloads. Like Windows follows Windows' animation effects (Settings, Accessibility, Visual effects), on this PC $w."
}
switch ([string]$s.Motion) { 'on' { (Find 'MOn').IsChecked = $true } 'off' { (Find 'MOff').IsChecked = $true } default { (Find 'MAuto').IsChecked = $true } }
Set-Motion
foreach ($n in 'MAuto', 'MOn', 'MOff') { (Find $n).Add_Checked({ $null = Get-WindowSettings; Set-Motion }) }
$opacity = [Windows.UIElement]::OpacityProperty
$tx = [Windows.Media.TranslateTransform]::XProperty; $ty = [Windows.Media.TranslateTransform]::YProperty
$sx = [Windows.Media.ScaleTransform]::ScaleXProperty; $sy = [Windows.Media.ScaleTransform]::ScaleYProperty
function New-Anim($to, $ms, $delay = 0, $from = $null, [switch]$Forever, [switch]$Bounce, [string]$Ease = 'out') {
    $a = New-Object Windows.Media.Animation.DoubleAnimation
    $a.To = [double]$to
    if ($null -ne $from) { $a.From = [double]$from }
    $a.Duration = [Windows.Duration]::new([TimeSpan]::FromMilliseconds($ms))
    $a.BeginTime = [TimeSpan]::FromMilliseconds($delay)
    $e = switch ($Ease) {
        'out' { New-Object Windows.Media.Animation.CubicEase -Property @{ EasingMode = 'EaseOut' } }
        'inout' { New-Object Windows.Media.Animation.CubicEase -Property @{ EasingMode = 'EaseInOut' } }
        'back' { New-Object Windows.Media.Animation.BackEase -Property @{ EasingMode = 'EaseOut'; Amplitude = 0.5 } }
        default { $null }
    }
    if ($e) { $a.EasingFunction = $e }
    if ($Bounce) { $a.AutoReverse = $true }
    if ($Forever) { $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever }
    $a
}
# $target's $prop to $to in $ms milliseconds, after $delay; without motion at once (and not at all
# for what would repeat for ever).
function Move-To($target, $prop, $to, $ms, $delay = 0, $from = $null, [switch]$Forever, [switch]$Bounce, [string]$Ease = 'out') {
    if (-not $script:motion) {
        $target.BeginAnimation($prop, $null)
        if (-not $Forever) { $target.SetValue($prop, [double]$to) }
        return
    }
    $target.BeginAnimation($prop, (New-Anim $to $ms $delay $from -Forever:$Forever -Bounce:$Bounce -Ease $Ease))
}

# ---- The library --------------------------------------------------------------------------
$script:jobs = @(); $script:covers = @{}
function Test-Busy($p) { [bool]@($script:jobs | Where-Object { $_.Port.Dir -eq $p.Dir }).Count }
function Get-PortState($p) {
    if (Test-Busy $p) { return 'busy' }
    if (-not (Test-Path -LiteralPath (Join-Path $p.Dir 'Cargo.toml'))) { return 'missing' }
    if (-not (Test-Path -LiteralPath (Join-Path $p.Dir 'target\release\victory.exe'))) { return 'unbuilt' }
    'ready'
}
# One line on a port: what it needs, or the time played.
function Get-PortLine($p, $state) {
    switch ($state) {
        'busy' { return "$(@($script:jobs | Where-Object { $_.Port.Dir -eq $p.Dir })[0].What)..." }
        'missing' { return 'Not downloaded' }
        'unbuilt' { return 'Downloaded, not built' }
    }
    $st = Get-PortStats $p.Dir
    if ($st -and [int]$st.Seconds) { "$(Format-Time ([int]$st.Seconds)) played" } else { 'Ready, not played yet' }
}
# A port's cover: its own picture, else one of the GAME page's pictures.
function Get-Cover($p, $i) {
    if ($p.Cover -and (Test-Path -LiteralPath $p.Cover)) {
        if (-not $script:covers.ContainsKey($p.Cover)) { $script:covers[$p.Cover] = try { Get-Picture $p.Cover 640 } catch { $null } }
        if ($script:covers[$p.Cover]) { return $script:covers[$p.Cover] }
    }
    if ($script:art.Count) { return $script:art[$i % $script:art.Count] }
    $null
}
function Format-Day($day) {
    try { $d = [datetime]::ParseExact([string]$day, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) } catch { return [string]$day }
    $today = (Get-Date).Date
    if ($d -eq $today) { 'today' } elseif ($d -eq $today.AddDays(-1)) { 'yesterday' } else { $d.ToString('d MMM yyyy', [Globalization.CultureInfo]::InvariantCulture) }
}
# The GAME page for the chosen port: its name and its playtime.
function Show-Port {
    $p = $s.Ports[$script:cur]
    $words = @(($p.Name -split '[-_ ]+') | Where-Object { $_ })
    (Find 'TitleBig').Text = if ($words.Count) { $words[0].ToUpper() } else { 'PORT' }
    (Find 'TitleSmall').Text = (@($words | Select-Object -Skip 1) | ForEach-Object { $_.ToUpper() }) -join '  '
    $st = Get-PortStats $p.Dir
    (Find 'PlayStats').Text = if ($st -and [int]$st.Sessions) {
        $n = [int]$st.Sessions
        $t = "$(Format-Time ([int]$st.Seconds)) played in $n $(if ($n -eq 1) { 'session' } else { 'sessions' }), last played $(Format-Day (([datetime]$st.Last).ToString('yyyy-MM-dd')))."
        if ($st.Fps) { $t += " The last session ran at $($st.Fps) fps in the game world." }
        $t
    } else { 'Not played yet.' }
    (Find 'GitHubLink').Text = if ($p.Url) { "$($p.Name) on GitHub" } else { 'Project Vice on GitHub' }
}
function New-Text($text, $color, $size, [switch]$Bold) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $text; $t.Foreground = $color; $t.FontSize = $size; $t.TextTrimming = 'CharacterEllipsis'
    if ($Bold) { $t.FontWeight = [Windows.FontWeights]::SemiBold }
    $t
}
function New-Badge($text, [switch]$Gold) {
    $b = New-Object Windows.Controls.Border
    $b.Background = if ($Gold) { $win.FindResource('Gold') } else { '#CC000000' }
    $b.CornerRadius = [Windows.CornerRadius]::new(3); $b.Padding = '7,2'; $b.Margin = '10'
    $b.HorizontalAlignment = 'Left'; $b.VerticalAlignment = 'Top'
    $b.Child = New-Text $text $(if ($Gold) { '#0D0D0D' } else { 'White' }) 11 -Bold
    $b
}
function New-PortCard($p, $i) {
    $state = Get-PortState $p
    $card = New-Object Windows.Controls.Border
    $card.Style = $win.FindResource('PortCard'); $card.Tag = $i
    if ($i -eq $script:cur) { $card.BorderBrush = $win.FindResource('Gold') }
    $stack = New-Object Windows.Controls.StackPanel
    $pic = New-Object Windows.Controls.Grid; $pic.Height = 148; $pic.ClipToBounds = $true
    $pic.Background = [Windows.Media.LinearGradientBrush]::new([Windows.Media.Color]::FromRgb(0x3B, 0x2E, 0x5A), [Windows.Media.Color]::FromRgb(0x10, 0x10, 0x10), 90.0)
    $cover = Get-Cover $p $i
    if ($cover) {
        $img = New-Object Windows.Controls.Image; $img.Source = $cover; $img.Stretch = 'UniformToFill'
        [void]$pic.Children.Add($img)
    }
    $fade = New-Object Windows.Controls.Border; $fade.Height = 64; $fade.VerticalAlignment = 'Bottom'
    $fade.Background = [Windows.Media.LinearGradientBrush]::new([Windows.Media.Color]::FromArgb(0, 0, 0, 0), [Windows.Media.Color]::FromArgb(0xCC, 0, 0, 0), 90.0)
    [void]$pic.Children.Add($fade)
    $info = $script:gitInfo[$p.Dir]
    if ($state -eq 'busy') { [void]$pic.Children.Add((New-Badge 'Working')) }
    elseif ($info -and $info.Updates -gt 0) { [void]$pic.Children.Add((New-Badge "$($info.Updates) new" -Gold)) }
    [void]$stack.Children.Add($pic)
    $row = New-Object Windows.Controls.DockPanel; $row.Margin = '14,10,12,12'
    $btn = New-Object Windows.Controls.Button; $btn.Style = $win.FindResource('Btn'); $btn.Tag = $i; $btn.VerticalAlignment = 'Center'; $btn.Margin = '8,0,0,0'
    switch ($state) {
        'ready' { $btn.Content = 'Play'; $btn.Background = '#F2F2F2'; $btn.Foreground = '#141414' }
        'unbuilt' { $btn.Content = 'Build' }
        'missing' { $btn.Content = if ($p.Url) { 'Download' } else { 'Choose folder' } }
        'busy' { $btn.Content = 'Working'; $btn.IsEnabled = $false }
    }
    $btn.Add_Click({ param($sender) Invoke-PortAction ([int]$sender.Tag) })
    [Windows.Controls.DockPanel]::SetDock($btn, 'Right'); [void]$row.Children.Add($btn)
    $texts = New-Object Windows.Controls.StackPanel; $texts.VerticalAlignment = 'Center'
    [void]$texts.Children.Add((New-Text $p.Name 'White' 14 -Bold))
    [void]$texts.Children.Add((New-Text (Get-PortLine $p $state) '#8A8A8A' 12))
    [void]$row.Children.Add($texts)
    [void]$stack.Children.Add($row)
    $card.Child = $stack
    $card.Add_MouseLeftButtonUp({ param($sender) Select-Port ([int]$sender.Tag) })
    $card
}
function New-ConnectTile {
    $b = New-Object Windows.Controls.Border
    $b.Style = $win.FindResource('PortCard'); $b.Background = 'Transparent'; $b.BorderThickness = [Windows.Thickness]::new(0)
    $g = New-Object Windows.Controls.Grid; $g.Height = 206
    $r = New-Object Windows.Shapes.Rectangle
    $r.Stroke = '#4A4A4A'; $r.StrokeThickness = 1.5; $r.RadiusX = 3; $r.RadiusY = 3; $r.StrokeDashArray = [Windows.Media.DoubleCollection]::Parse('5 4')
    [void]$g.Children.Add($r)
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'; $sp.HorizontalAlignment = 'Center'
    $plus = New-Text '+' $win.FindResource('Gold') 40; $plus.HorizontalAlignment = 'Center'; $plus.Margin = '0,-10,0,0'
    $name = New-Text 'Connect a port' 'White' 14 -Bold; $name.HorizontalAlignment = 'Center'
    $hint = New-Text 'from GitHub, or a folder you have' '#8A8A8A' 12; $hint.HorizontalAlignment = 'Center'; $hint.Margin = '0,4,0,0'
    [void]$sp.Children.Add($plus); [void]$sp.Children.Add($name); [void]$sp.Children.Add($hint)
    [void]$g.Children.Add($sp)
    $b.Child = $g
    $b.Add_MouseLeftButtonUp({ Open-Connect })
    $b
}
function Show-Library {
    $grid = Find 'LibGrid'; $grid.Children.Clear()
    $q = (Find 'SearchBox').Text.Trim()
    $shown = 0
    for ($i = 0; $i -lt $s.Ports.Count; $i++) {
        $p = $s.Ports[$i]
        if ($q -and $p.Name.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
        [void]$grid.Children.Add((New-PortCard $p $i)); $shown++
    }
    if (-not $q) { [void]$grid.Children.Add((New-ConnectTile)) }
    (Find 'LibEmpty').Visibility = if ($q -and -not $shown) { 'Visible' } else { 'Collapsed' }
}
# The sidebar's list: each port with its cover, name and line; the chosen one marked in gold.
function Show-Sidebar {
    $list = Find 'LibList'; $list.Children.Clear()
    for ($i = 0; $i -lt $s.Ports.Count; $i++) {
        $p = $s.Ports[$i]; $on = $i -eq $script:cur
        $row = New-Object Windows.Controls.DockPanel; $row.Tag = $i; $row.Cursor = 'Hand'; $row.Background = 'Transparent'; $row.Margin = '0,0,0,10'
        $bar = New-Object Windows.Controls.Border; $bar.Width = 3; $bar.Margin = '-26,2,23,2'
        $bar.Background = if ($on) { $win.FindResource('Gold') } else { 'Transparent' }
        [Windows.Controls.DockPanel]::SetDock($bar, 'Left'); [void]$row.Children.Add($bar)
        $thumb = New-Object Windows.Controls.Border; $thumb.Width = 30; $thumb.Height = 30; $thumb.Margin = '0,0,14,0'
        $thumb.CornerRadius = [Windows.CornerRadius]::new(3)
        $cover = Get-Cover $p $i
        if ($cover) { $ib = New-Object Windows.Media.ImageBrush $cover; $ib.Stretch = 'UniformToFill'; $thumb.Background = $ib }
        else {
            $thumb.Background = '#1E1E1E'
            $vi = New-Text 'VI' $win.FindResource('Gold') 13 -Bold; $vi.HorizontalAlignment = 'Center'; $vi.VerticalAlignment = 'Center'
            $thumb.Child = $vi
        }
        [Windows.Controls.DockPanel]::SetDock($thumb, 'Left'); [void]$row.Children.Add($thumb)
        $texts = New-Object Windows.Controls.StackPanel; $texts.VerticalAlignment = 'Center'
        [void]$texts.Children.Add((New-Text $p.Name $(if ($on) { 'White' } else { '#CFCFCF' }) 13))
        [void]$texts.Children.Add((New-Text (Get-PortLine $p (Get-PortState $p)) '#8A8A8A' 11))
        [void]$row.Children.Add($texts)
        $row.Add_MouseLeftButtonUp({ param($sender) Select-Port ([int]$sender.Tag) })
        [void]$list.Children.Add($row)
    }
}
function Select-Port($i) {
    if ($i -lt 0 -or $i -ge $s.Ports.Count) { return }
    $script:cur = $i; $s.InstallDir = $s.Ports[$i].Dir; Set-Paths $s.InstallDir
    Show-Port; Show-Library; Show-Sidebar; Show-News; Show-Status; Show-PresetHint
    try { Write-Settings (Get-WindowSettings) } catch { }
}
# A card's button: Play, Build or Download, as the port needs.
function Invoke-PortAction($i) {
    Select-Port $i
    $p = $s.Ports[$i]
    switch (Get-PortState $p) {
        'ready' { (Find 'NavGame').IsChecked = $true; Start-Play }
        'unbuilt' { Start-Build $p }
        'missing' {
            if ($p.Url) { Start-Download $p }
            else { (Find 'NavStorage').IsChecked = $true; (Find 'Status').Text = "Choose the folder of $($p.Name) in Setup (Change...)." }
        }
    }
}
function Open-Connect {
    (Find 'NavLibrary').IsChecked = $true
    $d = Find 'ConnectDrawer'; $d.Visibility = 'Visible'; (Find 'ConnectInfo').Text = ''
    Move-To $d $opacity 1 220 -from 0
    Move-To (Find 'DrawerMove') $ty 0 320 -from -14
    [void](Find 'UrlBox').Focus()
}
function Close-Connect { (Find 'ConnectDrawer').Visibility = 'Collapsed'; (Find 'UrlBox').Text = '' }
# Into the library (or the one there already with that folder), and chosen.
function Add-Port($name, $url, $dir) {
    $i = [array]::IndexOf([string[]]@($s.Ports | ForEach-Object { $_.Dir }), [string]$dir)
    if ($i -lt 0) {
        $s.Ports = @($s.Ports) + [pscustomobject]@{ Name = $name; Url = $url; Dir = $dir; Cover = '' }
        $i = $s.Ports.Count - 1
    }
    Select-Port $i
}

# ---- Downloads and builds: each in a window of its own, in the sidebar while it runs --------
# The window closes itself when all went well, and stays open on an error, to show it.
function Get-BuildCommand($dir) { "cd /d `"$dir`" && `"$(Get-Cargo)`" build --release --locked -p victory" }
function Start-Work($p, $what, $command) {
    $proc = Start-Process -FilePath cmd.exe -ArgumentList "/c $command" -PassThru
    $script:jobs += [pscustomobject]@{ Port = $p; What = $what; Proc = $proc; Start = Get-Date }
    (Find 'Status').Text = "$what $($p.Name) in a window of its own; Downloads, in the sidebar, shows it while it runs."
    Show-Jobs; Show-Library; Show-Sidebar; Show-Status
}
function Start-Download($p) {
    if ($p.Url -notmatch '^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { (Find 'Status').Text = "$($p.Name) has no GitHub address to download it from."; return }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { (Find 'Status').Text = 'Install Git first: https://git-scm.com'; return }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p.Dir) | Out-Null
    $clone = "git clone $($p.Url) `"$($p.Dir)`""
    if (Test-Cargo) { Start-Work $p 'Downloading and building' "$clone && $(Get-BuildCommand $p.Dir) || pause" }
    else { Start-Work $p 'Downloading' "$clone || pause" }
}
function Start-Build($p) {
    if (-not (Test-Cargo)) { (Find 'Status').Text = 'Install Rust first: https://rustup.rs'; return }
    Start-Work $p 'Building' "$(Get-BuildCommand $p.Dir) || pause"
}
function Start-Update($p) {
    $pull = "git -C `"$($p.Dir)`" pull --ff-only"
    if (Test-Cargo) { Start-Work $p 'Updating and building' "$pull && $(Get-BuildCommand $p.Dir) || pause" }
    else { Start-Work $p 'Updating' "$pull || pause" }
}
function Show-Jobs {
    $panel = Find 'JobList'; $panel.Children.Clear()
    (Find 'JobsBox').Visibility = if ($script:jobs.Count) { 'Visible' } else { 'Collapsed' }
    foreach ($j in $script:jobs) {
        $row = New-Object Windows.Controls.StackPanel; $row.Margin = '0,0,0,12'
        $track = New-Object Windows.Controls.Grid; $track.Height = 3; $track.Margin = '0,7,0,0'; $track.ClipToBounds = $true; $track.Background = '#262626'
        $bar = New-Object Windows.Controls.Border; $bar.Width = 60; $bar.HorizontalAlignment = 'Left'; $bar.Background = $win.FindResource('Gold')
        $move = New-Object Windows.Media.TranslateTransform; $bar.RenderTransform = $move
        [void]$track.Children.Add($bar)
        [void]$row.Children.Add((New-Text "$($j.What) $($j.Port.Name)" '#E6E6E6' 12)); [void]$row.Children.Add($track)
        [void]$panel.Children.Add($row)
        if ($script:motion) { $move.BeginAnimation($tx, (New-Anim 220 1500 0 -60 -Forever -Ease 'inout')) } else { $bar.Width = 110 }
    }
}
function Get-JobResult($j) {
    $p = $j.Port; $state = Get-PortState $p
    if ($j.What -like 'Downloading*') {
        if ($state -eq 'missing') { return "Downloading $($p.Name) did not finish: its window says why." }
        if ($state -eq 'ready') { return "$($p.Name) is downloaded and built. Press Play." }
        return "$($p.Name) is downloaded. Build it in Setup."
    }
    if ($j.What -eq 'Building') { if ($state -eq 'ready') { return "$($p.Name) is built. Press Play." } else { return "Building $($p.Name) did not finish: its window says why." } }
    if ($j.What -like 'Updating*') {
        $u = $script:gitInfo[$p.Dir]
        if ($u -and $u.Updates) { return "Updating $($p.Name) did not finish: its window says why." }
        return "$($p.Name) is up to date$(if ($state -eq 'ready') { ' and built' })."
    }
    "Getting NVIDIA's files for $($p.Name) ended; Setup shows whether they are there."
}

# ---- News and updates: the ports' own history on GitHub ---------------------------------------
$env:GIT_TERMINAL_PROMPT = '0'; $env:GCM_INTERACTIVE = 'never'   # never wait for a password
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$script:gitInfo = @{}; $script:fetches = @(); $script:fetchStart = Get-Date
# What this PC knows of a port's history: the newest commits, and how many are new upstream.
function Read-PortGit($p) {
    $r = [pscustomobject]@{ Updates = 0; News = @() }
    if (Test-Path -LiteralPath (Join-Path $p.Dir '.git')) {
        $ref = 'HEAD'
        if (Get-Git -C $p.Dir rev-parse --abbrev-ref '@{u}') { $ref = '@{u}'; $r.Updates = [int](Get-Git -C $p.Dir rev-list --count 'HEAD..@{u}') }
        $r.News = @(Get-Git -C $p.Dir log -n 4 --format='%cs|%s' $ref | ForEach-Object {
            $day, $text = ([string]$_) -split '\|', 2
            [pscustomobject]@{ Day = $day; Text = $text; Port = $p.Name } })
    }
    $script:gitInfo[$p.Dir] = $r
}
# git fetch for every port, hidden; the timer shows the news when they are done.
function Start-Fetch {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($script:fetches.Count -or -not $git) { return }
    $script:fetchStart = Get-Date
    $script:fetches = @(foreach ($p in $s.Ports) {
        if (Test-Path -LiteralPath (Join-Path $p.Dir '.git')) {
            Start-Process -FilePath $git.Source -ArgumentList "-C `"$($p.Dir)`" fetch --quiet" -WindowStyle Hidden -PassThru
        } })
    if ($script:fetches.Count) { (Find 'NewsInfo').Text = 'Checking for news...'; (Find 'NewsInfo').Visibility = 'Visible' }
}
function Show-News {
    $seen = @{}
    $items = @(@($script:gitInfo.Values | ForEach-Object { $_.News }) | Sort-Object Day -Descending | Where-Object {
        if ($seen.ContainsKey($_.Text)) { $false } else { $seen[$_.Text] = 1; $true } } | Select-Object -First 3)
    $list = Find 'NewsList'; $list.Children.Clear()
    foreach ($n in $items) {
        $sp = New-Object Windows.Controls.StackPanel; $sp.Margin = '0,0,0,10'
        [void]$sp.Children.Add((New-Text "$($n.Port), $(Format-Day $n.Day)" '#8A8A8A' 11))
        $t = New-Text $n.Text '#E6E6E6' 13; $t.TextWrapping = 'Wrap'; $t.MaxHeight = 38
        [void]$sp.Children.Add($t); [void]$list.Children.Add($sp)
    }
    if (-not $script:fetches.Count) { (Find 'NewsInfo').Text = if ($items.Count) { '' } else { "No news yet: it comes from the ports' history on GitHub." } }
    (Find 'NewsInfo').Visibility = if ((Find 'NewsInfo').Text) { 'Visible' } else { 'Collapsed' }
    $p = $s.Ports[$script:cur]; $u = $script:gitInfo[$p.Dir]; $btn = Find 'NewsUpdate'
    if ($u -and $u.Updates -gt 0 -and -not (Test-Busy $p)) { $btn.Content = "Update $($p.Name) ($($u.Updates) new)"; $btn.Visibility = 'Visible' }
    else { $btn.Visibility = 'Collapsed' }
}

# ---- The introduction ---------------------------------------------------------------------
$script:step = 0; $script:typedCount = 0
$typed = 'github.com/Hardrocksnail/VIctory-NVIDIA-8GB'
$typeTimer = New-Object Windows.Threading.DispatcherTimer
$typeTimer.Interval = [TimeSpan]::FromMilliseconds(45)
$typeTimer.Add_Tick({
    $script:typedCount++
    (Find 'TypeText').Text = $typed.Substring(0, [Math]::Min($script:typedCount, $typed.Length))
    if ($script:typedCount -ge $typed.Length) { $typeTimer.Stop(); Show-MockCard }
})
$grey = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromRgb(0x4A, 0x4A, 0x4A))
$dimGold = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromRgb(0x7A, 0x5A, 0x14))
for ($k = 0; $k -lt 5; $k++) {
    $d = New-Object Windows.Controls.Border
    $d.Height = 8; $d.Width = 8; $d.CornerRadius = [Windows.CornerRadius]::new(4); $d.Margin = '0,0,8,0'; $d.Background = $grey
    [void](Find 'IntroDots').Children.Add($d)
}
function Show-MockCard {
    Move-To (Find 'MockCard') $opacity 1 360 -from 0
    Move-To (Find 'MockY') $ty 0 420 -from 14
    Move-To (Find 'MockBarX') $tx 300 1500 400 -from -70 -Forever -Ease 'inout'
}
function Stop-StepMotion {
    $typeTimer.Stop()
    foreach ($pair in @(@('Ring1S', $sx), @('Ring1S', $sy), @('Ring2S', $sx), @('Ring2S', $sy), @('Ring1', $opacity), @('Ring2', $opacity),
            @('PulseY', $ty), @('Caret', $opacity), @('MockBarX', $tx), @('ShineX', $tx), @('KeyY', $ty))) {
        (Find $pair[0]).BeginAnimation($pair[1], $null)
    }
}
# What moves in step $i: the logo's rings; the diagram and its pulse; the address and the port
# arriving; the three ticks; the Play button's shine and the F1 key.
function Start-StepMotion($i) {
    switch ($i) {
        0 {
            Move-To (Find 'LogoS') $sx 1 600 -from 0.86 -Ease 'back'; Move-To (Find 'LogoS') $sy 1 600 -from 0.86 -Ease 'back'
            foreach ($r in @(@('Ring1', 300), @('Ring2', 1600))) {
                Move-To (Find ($r[0] + 'S')) $sx 1.75 2600 $r[1] -from 0.9 -Forever
                Move-To (Find ($r[0] + 'S')) $sy 1.75 2600 $r[1] -from 0.9 -Forever
                Move-To (Find $r[0]) $opacity 0 2600 $r[1] -from 0.75 -Forever
            }
        }
        1 {
            $k = 0
            foreach ($n in 'Node1', 'Node2', 'Node3') {
                Move-To (Find $n) $opacity 1 420 ($k * 260) -from 0
                Move-To (Find ($n + 'Y')) $ty 0 480 ($k * 260) -from 14
                $k++
            }
            Move-To (Find 'Line1S') $sy 1 260 300 -from 0
            Move-To (Find 'Line2S') $sy 1 260 560 -from 0
            if ($script:motion) {
                # The gold pulse: from your copy, through the port, to the graphics card, again and again.
                Move-To (Find 'Pulse') $opacity 1 200 900 -from 0
                Move-To (Find 'PulseY') $ty 182 1700 900 -from 0 -Forever -Ease 'inout'
            }
        }
        2 {
            $script:typedCount = 0; (Find 'TypeText').Text = ''
            (Find 'MockCard').BeginAnimation($opacity, $null); (Find 'MockCard').Opacity = 0
            Move-To (Find 'Caret') $opacity 0 480 -from 1 -Forever -Bounce -Ease 'none'
            if ($script:motion) { $typeTimer.Start() } else { (Find 'TypeText').Text = $typed; Show-MockCard }
        }
        3 {
            for ($k = 1; $k -le 3; $k++) {
                $at = 250 + ($k - 1) * 480
                Move-To (Find "Fill${k}S") $sx 1 340 $at -from 0 -Ease 'back'
                Move-To (Find "Fill${k}S") $sy 1 340 $at -from 0 -Ease 'back'
                Move-To (Find "Tick$k") $opacity 1 200 ($at + 180) -from 0
            }
        }
        4 {
            Move-To (Find 'ShineX') $tx 900 2600 400 -from -90 -Forever -Ease 'none'
            if ($script:motion) {
                $kf = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
                foreach ($f in @(@(0, 0), @(1400, 0), @(1490, 3), @(1600, 0), @(2200, 0))) {
                    [void]$kf.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new([double]$f[1], [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($f[0]))))
                }
                $kf.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
                (Find 'KeyY').BeginAnimation($ty, $kf)
            }
        }
    }
}
function Show-Step($i, $dir = 1) {
    Stop-StepMotion
    $script:step = $i
    for ($k = 0; $k -lt 5; $k++) { (Find "Step$($k + 1)").Visibility = if ($k -eq $i) { 'Visible' } else { 'Collapsed' } }
    $el = Find "Step$($i + 1)"
    $move = New-Object Windows.Media.TranslateTransform; $el.RenderTransform = $move
    Move-To $el $opacity 1 300 -from 0
    Move-To $move $tx 0 420 -from (40 * $dir)
    for ($k = 0; $k -lt 5; $k++) {
        $dot = (Find 'IntroDots').Children[$k]
        $dot.Background = if ($k -eq $i) { $win.FindResource('Gold') } elseif ($k -lt $i) { $dimGold } else { $grey }
        Move-To $dot ([Windows.FrameworkElement]::WidthProperty) $(if ($k -eq $i) { 28 } else { 8 }) 300
    }
    (Find 'IntroPrev').Visibility = if ($i -gt 0) { 'Visible' } else { 'Hidden' }
    (Find 'IntroNext').Content = if ($i -eq 4) { 'Open the library' } else { 'Next' }
    Start-StepMotion $i
}
function Show-Intro {
    (Find 'IntroArt').Source = if ($script:art.Count) { $script:art[$script:artIndex] } else { $null }
    $o = Find 'Intro'; $o.Visibility = 'Visible'
    Move-To $o $opacity 1 380 -from 0
    Move-To (Find 'IntroScale') $sx 1 520 -from 0.965; Move-To (Find 'IntroScale') $sy 1 520 -from 0.965
    Move-To (Find 'IntroLift') $ty 0 520 -from 22
    Show-Step 0 1
    [void](Find 'IntroNext').Focus()
}
function Hide-Intro($thenLibrary) {
    Stop-StepMotion
    $s.IntroSeen = $true; try { Write-Settings (Get-WindowSettings) } catch { }
    $o = Find 'Intro'
    if ($script:motion) {
        $a = New-Anim 0 260; $a.Add_Completed({ (Find 'Intro').Visibility = 'Collapsed' }); $o.BeginAnimation($opacity, $a)
    } else { $o.Visibility = 'Collapsed' }
    if ($thenLibrary) { (Find 'NavLibrary').IsChecked = $true }
}
function Step-Intro($d) {
    if ($d -gt 0) { if ($script:step -lt 4) { Show-Step ($script:step + 1) 1 } else { Hide-Intro $true } }
    elseif ($script:step -gt 0) { Show-Step ($script:step - 1) -1 }
}

$script:game = $null; $script:warm = $null
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(1)
function Set-Busy($busy) { (Find 'PlayBtn').IsEnabled = -not $busy; (Find 'StopBtn').IsEnabled = $busy }
function Start-Game {
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $script:game = Start-Process -FilePath $victory -ArgumentList (Get-RunArgs $s) -WorkingDirectory $repo -NoNewWindow -PassThru `
        -RedirectStandardError $log -RedirectStandardOutput $outLog
    $null = $script:game.Handle   # kept, so that the exit code can be read when it ends
    $script:gameStart = Get-Date; $script:gameDir = $repo; $script:adopted = $false
    (Find 'Status').Text = "Playing (process $($script:game.Id)). Closing the game's window may not end it: Stop does."
}
$timer.Add_Tick({
    # Downloads and builds that ended, and news that came in.
    $done = @($script:jobs | Where-Object { $_.Proc.HasExited })
    if ($done.Count) {
        $script:jobs = @($script:jobs | Where-Object { -not $_.Proc.HasExited })
        foreach ($j in $done) { Read-PortGit $j.Port; (Find 'Status').Text = Get-JobResult $j }
        Show-Jobs; Show-Status; Show-Library; Show-Sidebar; Show-News
    }
    if ($script:fetches.Count) {
        $late = ((Get-Date) - $script:fetchStart).TotalSeconds -gt 90
        if ($late -or -not @($script:fetches | Where-Object { -not $_.HasExited }).Count) {
            $script:fetches | Where-Object { -not $_.HasExited } | ForEach-Object { try { $_.Kill() } catch { } }
            $script:fetches = @(); foreach ($q in $s.Ports) { Read-PortGit $q }
            Show-News; Show-Library; Show-Sidebar
        }
    }
    if ($script:warm) {
        if ($script:warm.HasExited) { $script:warm = $null; Start-Game } else { (Find 'Status').Text = 'Warming up shaders and pipelines (its own window shows how far)...' }
    } elseif ($script:game) {
        if ($script:game.HasExited) {
            $code = try { $script:game.ExitCode } catch { $null }
            (Find 'Status').Text = if ($null -ne $code) { "The game ended (code $code). Log: $log" } else { "The game ended. Log: $log" }
            # Playtime: a game the F1 menu started again counts in its own -Play, not here.
            if (-not $script:adopted) { Add-Session $script:gameDir $script:gameStart }
            $script:game = $null; Set-Busy $false
            Show-Port; Show-Library; Show-Sidebar
        }
    } else {
        # A game this window did not start, such as the one the F1 menu's SAVE AND RESTART starts
        # again: shown as playing, so that Stop ends it too.
        $p = Get-Process victory -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $victory -and $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
        if ($p) {
            try { $null = $p.Handle } catch { }
            $script:game = $p; $script:adopted = $true; Set-Busy $true
            (Find 'Status').Text = "Playing (process $($p.Id), started again by the F1 menu or from outside this window). Stop ends it."
        }
    }
})

function Start-Play {
    $null = Get-WindowSettings; Write-Settings $s
    $port = $s.Ports[$script:cur]
    if (-not $s.Game -or -not (Test-Path -LiteralPath $s.Game)) { (Find 'Status').Text = 'Choose your copy''s game_scarlett_master.exe first, in Setup.'; return }
    if (Test-Busy $port) { (Find 'Status').Text = "$($port.Name) is being downloaded or built: Play when that is done."; return }
    if (-not (Test-Path $victory)) { (Find 'Status').Text = "Build $($port.Name) first, in Setup."; return }
    if (Get-Process victory -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $victory }) { (Find 'Status').Text = 'The game is running already.'; return }
    Set-Switches (Get-Switches $s)
    Set-Busy $true
    if ($s.WarmAll) { $script:warm = Start-Process -FilePath $victory -ArgumentList 'warm' -WorkingDirectory $repo -PassThru }
    elseif ($s.WarmUsed) { $script:warm = Start-Process -FilePath $victory -ArgumentList 'warm --used' -WorkingDirectory $repo -PassThru }
    else { Start-Game }
    $timer.Start()
}
(Find 'PlayBtn').Add_Click({ Start-Play })
(Find 'StopBtn').Add_Click({
    foreach ($p in @($script:warm, $script:game)) { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } }
    Get-Process victory -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $victory } | Stop-Process -Force -ErrorAction SilentlyContinue
    # Forgotten, so that the timer does not start the game when a stopped warm-up ends.
    $script:warm = $null; $script:game = $null; Set-Busy $false
    (Find 'Status').Text = 'Stopped.'
})
(Find 'LogBtn').Add_Click({ if (Test-Path $log) { Start-Process notepad.exe -ArgumentList "`"$log`"" } else { (Find 'Status').Text = 'No log yet.' } })
(Find 'BrowseBtn').Add_Click({
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Filter = 'game_scarlett_master.exe|game_scarlett_master.exe|Programs (*.exe)|*.exe'; $d.Title = 'Your copy of the title'
    if ($d.ShowDialog() -eq 'OK') { (Find 'GameBox').Text = $d.FileName }
})
(Find 'BuildBtn').Add_Click({ Start-Build $s.Ports[$script:cur] })
(Find 'DlssBtn').Add_Click({ $p = $s.Ports[$script:cur]; Start-Work $p 'Getting NVIDIA files for' "cd /d `"$($p.Dir)`" && call Get-NVIDIA-DLSS.cmd" })
(Find 'MenuClear').Add_Click({ Remove-Item -LiteralPath $menuFile -ErrorAction SilentlyContinue; Show-Status })
(Find 'StoreBtn').Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'A folder for the caches (shaders, pipelines) and the saves. A new folder starts with empty caches and no saves.'
    if ($d.ShowDialog() -eq 'OK') { $s.Storage = $d.SelectedPath; Show-Status }
})
(Find 'StoreReset').Add_Click({ $s.Storage = ''; Show-Status })
(Find 'CardPrev').Add_Click({ Show-Art ($script:artIndex - 1); $artTimer.Stop(); $artTimer.Start() })
(Find 'CardNext').Add_Click({ Show-Art ($script:artIndex + 1); $artTimer.Stop(); $artTimer.Start() })
(Find 'ArtBtn').Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'A folder of your own pictures for the GAME page (shown on this PC only).'
    if ($d.ShowDialog() -eq 'OK') { $s.ArtDir = $d.SelectedPath; Write-Settings $s; Read-Art; Show-Status; Show-Library; Show-Sidebar }
})
(Find 'ArtReset').Add_Click({ $s.ArtDir = ''; Write-Settings $s; Read-Art; Show-Status; Show-Library; Show-Sidebar })
(Find 'AboutProject').Add_MouseLeftButtonUp({ Start-Process $projectUrl })
(Find 'AboutFork').Add_MouseLeftButtonUp({ Start-Process $victoryUrl })
(Find 'DirBtn').Add_Click({
    $p = $s.Ports[$script:cur]
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = "The folder of $($p.Name) (with Cargo.toml), or an empty folder for Download."
    $d.SelectedPath = $repo
    if ($d.ShowDialog() -eq 'OK') { $p.Dir = $d.SelectedPath; Read-PortGit $p; Select-Port $script:cur }
})
(Find 'InstallBtn').Add_Click({ Start-Download $s.Ports[$script:cur] })
(Find 'UpdateBtn').Add_Click({ Start-Update $s.Ports[$script:cur] })
(Find 'NewsUpdate').Add_Click({ Start-Update $s.Ports[$script:cur] })
(Find 'NewsCheck').Add_Click({ Start-Fetch })
(Find 'CoverBtn').Add_Click({
    $d = New-Object Windows.Forms.OpenFileDialog
    $d.Filter = 'Pictures (*.jpg;*.jpeg;*.png)|*.jpg;*.jpeg;*.png'; $d.Title = "A cover for $($s.Ports[$script:cur].Name)"
    if ($d.ShowDialog() -eq 'OK') { $s.Ports[$script:cur].Cover = $d.FileName; Select-Port $script:cur }
})
(Find 'CoverReset').Add_Click({ $s.Ports[$script:cur].Cover = ''; Select-Port $script:cur })
(Find 'RemoveBtn').Add_Click({
    if ($s.Ports.Count -le 1) { return }
    $name = $s.Ports[$script:cur].Name
    $s.Ports = @(for ($k = 0; $k -lt $s.Ports.Count; $k++) { if ($k -ne $script:cur) { $s.Ports[$k] } })
    Select-Port 0
    (Find 'Status').Text = "$name is out of the library; its folder is as it was."
})

# Connecting a port: by its GitHub address (downloaded into ports\owner-name and built) or a folder.
(Find 'SideConnect').Add_Click({ Open-Connect })
(Find 'ConnectCancel').Add_Click({ Close-Connect })
(Find 'ConnectBtn').Add_Click({
    $u = (Find 'UrlBox').Text.Trim()
    if ($u -notmatch '^(?:https?://)?(?:www\.)?github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+?)(?:\.git)?/?$') {
        (Find 'ConnectInfo').Text = 'Paste a GitHub address, such as https://github.com/Hardrocksnail/VIctory-NVIDIA-8GB.'; return
    }
    $owner = $Matches[1]; $name = $Matches[2]
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { (Find 'ConnectInfo').Text = 'Install Git first: https://git-scm.com'; return }
    $url = "https://github.com/$owner/$name"
    $known = @($s.Ports | Where-Object { $_.Url -eq $url })
    if ($known.Count) {
        Close-Connect; Select-Port ([array]::IndexOf($s.Ports, $known[0]))
        (Find 'Status').Text = "$name is in your library already."; return
    }
    $dir = Join-Path $portsDir "$owner-$name"
    if ((Test-Path -LiteralPath $dir) -and -not (Test-Path -LiteralPath (Join-Path $dir 'Cargo.toml')) -and @(Get-ChildItem -LiteralPath $dir -Force).Count) {
        (Find 'ConnectInfo').Text = "$dir has other files in it: empty it, or use a folder you have."; return
    }
    Close-Connect
    Add-Port $name $url $dir
    if (Test-Path -LiteralPath (Join-Path $dir 'Cargo.toml')) { (Find 'Status').Text = "$name is in your library, from $dir." }
    else { Start-Download $s.Ports[$script:cur] }
})
(Find 'FolderBtn').Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'The folder of a VIctory port: the one with Cargo.toml in it.'
    if ($d.ShowDialog() -ne 'OK') { return }
    $dir = $d.SelectedPath
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'Cargo.toml'))) { (Find 'ConnectInfo').Text = "$dir has no Cargo.toml: choose the port's own folder."; return }
    $url = ''
    $remote = [string](Get-Git -C $dir remote get-url origin)
    if ($remote -match '^(?:https://github\.com/|git@github\.com:)([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+?)(?:\.git)?/?$') { $url = "https://github.com/$($Matches[1])/$($Matches[2])" }
    Close-Connect
    Add-Port (Split-Path -Leaf $dir) $url $dir
    Read-PortGit $s.Ports[$script:cur]; Show-News; Show-Library
    (Find 'Status').Text = "$(Split-Path -Leaf $dir) is in your library$(if ((Get-PortState $s.Ports[$script:cur]) -eq 'unbuilt') { ': build it in Setup' })."
})
(Find 'SearchBox').Add_TextChanged({
    (Find 'SearchHint').Visibility = if ((Find 'SearchBox').Text) { 'Collapsed' } else { 'Visible' }
    Show-Library
})

# The introduction's buttons and keys: arrows and Enter move on, Esc closes it.
(Find 'IntroNext').Add_Click({ Step-Intro 1 })
(Find 'IntroPrev').Add_Click({ Step-Intro -1 })
(Find 'IntroSkip').Add_Click({ Hide-Intro $false })
(Find 'IntroAgain').Add_Click({ Show-Intro })
$win.Add_PreviewKeyDown({
    param($sender, $e)
    if ((Find 'Intro').Visibility -ne 'Visible') { return }
    switch ([string]$e.Key) {
        'Right' { Step-Intro 1; $e.Handled = $true }
        'Return' { Step-Intro 1; $e.Handled = $true }
        'Left' { Step-Intro -1; $e.Handled = $true }
        'Escape' { Hide-Intro $false; $e.Handled = $true }
    }
})

foreach ($n in 'PFast', 'PBal', 'PBest') { (Find $n).Add_Checked({ Show-PresetHint }) }
foreach ($n in 'CS', 'CX') { (Find $n).Add_Checked({ Set-PresetForConsole; Show-PresetHint }) }
$panels = @{ NavLibrary = 'PanelLibrary'; NavGraphics = 'PanelGraphics'; NavLaunch = 'PanelLaunch'; NavStorage = 'PanelStorage'; NavAbout = 'PanelAbout' }
foreach ($n in @('NavGame') + @($panels.Keys)) {
    (Find $n).Add_Checked({
        param($sender)
        $game = $sender.Name -eq 'NavGame'
        (Find 'PanelGame').Visibility = if ($game) { 'Visible' } else { 'Collapsed' }
        (Find 'Sheet').Visibility = if ($game) { 'Collapsed' } else { 'Visible' }
        foreach ($k in $panels.Keys) { (Find $panels[$k]).Visibility = if ($k -eq $sender.Name) { 'Visible' } else { 'Collapsed' } }
        if ($sender.Name -eq 'NavLibrary') { Show-Library }
    })
}
# The window's own buttons (no system frame), and the link to the fork.
(Find 'MinBtn').Add_Click({ $win.WindowState = 'Minimized' })
(Find 'MaxBtn').Add_Click({ $win.WindowState = if ($win.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' } })
(Find 'CloseBtn').Add_Click({ $win.Close() })
(Find 'GitHubLink').Add_MouseLeftButtonUp({ Start-Process $(if ($s.Ports[$script:cur].Url) { $s.Ports[$script:cur].Url } else { $projectUrl }) })
(Find 'GitHubLink').Add_MouseEnter({ (Find 'GitHubLink').TextDecorations = [Windows.TextDecorations]::Underline })
(Find 'GitHubLink').Add_MouseLeave({ (Find 'GitHubLink').TextDecorations = $null })
$win.Add_Activated({ Show-Status; Show-Port })
$win.Add_Closing({ Write-Settings (Get-WindowSettings) })
# Once the window shows: news from GitHub, and on the first start the introduction.
$win.Add_ContentRendered({ Start-Fetch; if (-not $s.IntroSeen) { Show-Intro } })
foreach ($p in $s.Ports) { Read-PortGit $p }
Show-Port; Show-Sidebar; Show-Library; Show-News; Show-Jobs
Show-Status; Show-PresetHint
$timer.Start()   # always on: it also finds a game started outside the window
(Find 'Status').Text = if (-not $s.Game -or -not (Test-Path -LiteralPath $s.Game)) { 'Choose your copy of the title in SETUP.' }
    elseif (-not (Test-Path $victory)) { "Build $($s.Ports[$script:cur].Name) in SETUP (once)." }
    else {
        $c = if ($s.Console -eq 'series-x') { 'Series X' } else { 'Series S' }
        $d = if (Test-Dlss) { "DLSS $($modes[[string]$s.Preset])" } else { 'no DLSS' }
        $f = if ((Test-Dlss) -and (Test-Hags) -and [int]$s.FrameGen -gt 0) { "frame generation $([int]$s.FrameGen)x" } else { 'no frame generation' }
        "Ready: $c, $d, $f. F1 in the game is the settings menu."
    }
if ($Check) {
    "window: $($win.Title); pages: $((@('PanelGame', 'PanelLibrary', 'PanelGraphics', 'PanelLaunch', 'PanelStorage', 'PanelAbout') | Where-Object { Find $_ }).Count) of 6"
    "pictures: $($script:art.Count) from $($script:artDir)"
    "status: $((Find 'Status').Text)"
    "credits: $((Find 'ArtCreditsBox').Text)"
    "logo: $([bool]$logo); window icon: $([bool]$win.Icon)"
    "ports: $($s.Ports.Count); chosen: $($s.Ports[$script:cur].Name) ($(Get-PortState $s.Ports[$script:cur])), $($s.Ports[$script:cur].Dir)"
    "library: $((Find 'LibGrid').Children.Count) tiles; sidebar: $((Find 'LibList').Children.Count) ports"
    "title: $((Find 'TitleBig').Text) / $((Find 'TitleSmall').Text); playtime: $((Find 'PlayStats').Text)"
    "news: $((Find 'NewsList').Children.Count) items$(if ((Find 'NewsInfo').Text) { " ($((Find 'NewsInfo').Text))" })$(if ((Find 'NewsUpdate').Visibility -eq 'Visible') { "; $((Find 'NewsUpdate').Content)" })"
    "introduction: $(if ($s.IntroSeen) { 'seen' } else { 'shows at the next start' }); motion: $script:motion"
    exit 0
}
$null = $win.ShowDialog()
