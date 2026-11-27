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
# Project Vice: a launcher for VIctory-NVIDIA-8GB (a fork of trustno1-coder/VIctory-NVIDIA with
# settings for PCs with an 8 GB RTX card): one window with its settings, kept in settings.json
# beside this file (not committed). ProjectVice.cmd starts it. Plain ASCII: Windows PowerShell 5.1
# reads scripts without a BOM as ANSI.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$settingsFile = Join-Path $root 'settings.json'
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
    $s
}
function Write-Settings($s) {
    ([pscustomobject]$s | ConvertTo-Json) | Set-Content -LiteralPath $settingsFile -Encoding UTF8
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
        VICTORY_CARD_REHASH_RUNS = '1'; VICTORY_JOIN_COPIES = '1'; VICTORY_CARD_STEPS = '2'; VICTORY_CARD_AWAKE = '1'
        VICTORY_CARD_BUFFERS_MIN_KB = '64'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_INDIRECT_BATCH = '2'
        VICTORY_UPLOAD_AHEAD = '1'; VICTORY_SHOW_AFTER = '1'; VICTORY_MAP_THREADS = '1'
        VICTORY_WC_NO_BACK = '1'; VICTORY_WC_NO_BACK_MIN_KB = '1024'; VICTORY_SOFT_VIEWS = 'copies'
        VICTORY_TEXTURE_POOL = '1'; VICTORY_RIPE_BLOCKS = '0'; VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_TEXTURE_CATCHUP = '0'
        VICTORY_TEXTURE_STAGE_MS = '16'; VICTORY_LEVELS_ON_DEMAND = '0'; VICTORY_PRELUDE_UPLOADS = '1'
        VICTORY_SHOW_NEW_LATER = '1'; VICTORY_POOL_SMALL = '0'; VICTORY_TABLED_REREAD = '1'; VICTORY_QUEUE_HOST_TEXTURES = '0'
        VICTORY_HEAP_SYNC_FIRST = '1'; VICTORY_SYNC_IN_PLACE = '1'; VICTORY_SPANS_QUICK = '1'; VICTORY_SYNC_FINE = '1'
        VICTORY_HEAP_SYNC_AT_SUBMIT = '1'; VICTORY_AMBIENT = '0.8'; VICTORY_AMBIENT_AIR = '1.5'; VICTORY_AMBIENT_SPECULAR = '1'
        VICTORY_EARLY_DEPTH = '1'; VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'; VICTORY_PIPELINE_BOOK = '1'
    }
    $dlss = 'off'
    if (Test-Dlss) {
        $dlss = $modes[[string]$s.Preset]
        $v.VICTORY_DLSS = '1'; $v.VICTORY_DLSS_MODE = $dlss; $v.VICTORY_STREAMLINE_DIR = $streamline
        if ((Test-Hags) -and [int]$s.FrameGen -gt 0) {
            $v.VICTORY_FRAMEGEN = '1'; $v.VICTORY_FRAMEGEN_X = [string][int]$s.FrameGen; $v.VICTORY_TEXTURE_ROOM_PERCENT = '80'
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
    $p = Start-Process -FilePath $victory -ArgumentList (Get-RunArgs $s) -WorkingDirectory $repo -NoNewWindow -PassThru `
        -RedirectStandardError $log -RedirectStandardOutput $outLog
    $p.WaitForExit()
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
      <Setter Property="Margin" Value="0,0,40,0"/><Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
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
          <Border x:Name="B" Background="{TemplateBinding Background}" CornerRadius="3" Padding="14,7">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.85"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.35"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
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
                 Text="Project Vice starts VIctory-NVIDIA-8GB, a fork of trustno1-coder/VIctory-NVIDIA. Not affiliated with Rockstar Games or NVIDIA. No game files included."/>
      <StackPanel Margin="26,0,10,0">
        <TextBlock Text="My library" Foreground="White" FontSize="15" FontWeight="Bold" Margin="0,0,0,14"/>
        <DockPanel>
          <Border x:Name="LibIcon" Width="30" Height="30" Background="#1E1E1E" CornerRadius="3" Margin="0,0,16,0">
            <TextBlock Text="VI" Foreground="#FCAF17" FontSize="13" FontWeight="Black" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="VIctory-NVIDIA-8GB" Foreground="White" FontSize="13"/>
            <TextBlock Text="Xbox Series title, your copy" Foreground="#8A8A8A" FontSize="11"/>
          </StackPanel>
        </DockPanel>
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
              <TextBlock Text="VICTORY" Foreground="White" FontSize="76" FontWeight="Black">
                <TextBlock.Effect><DropShadowEffect BlurRadius="0" ShadowDepth="4" Direction="315" Color="#1A1A1A" Opacity="1"/></TextBlock.Effect>
              </TextBlock>
              <TextBlock Text="NVIDIA  8 GB" Foreground="White" FontSize="22" FontWeight="Black" Margin="4,-6,0,26">
                <TextBlock.Effect><DropShadowEffect BlurRadius="0" ShadowDepth="2" Direction="315" Color="#1A1A1A" Opacity="1"/></TextBlock.Effect>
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
                <Grid Margin="16,0,16,0" Height="232" ClipToBounds="True" Background="#111111">
                  <Image x:Name="CardImg" Stretch="UniformToFill"/>
                  <Button x:Name="CardPrev" Style="{StaticResource Arrow}" HorizontalAlignment="Left" Content="&#x2039;"/>
                  <Button x:Name="CardNext" Style="{StaticResource Arrow}" HorizontalAlignment="Right" Content="&#x203A;"/>
                </Grid>
                <TextBlock x:Name="GitHubLink" Text="Find out more on GitHub" Foreground="White" FontWeight="Bold" Margin="16,12,16,16" Cursor="Hand"/>
              </StackPanel>
            </Border>
          </Grid>

          <!-- The settings pages: a dark sheet over the backdrop. -->
          <Border x:Name="Sheet" Background="#F00B0B0B" Margin="40,10,40,30" CornerRadius="4" Visibility="Collapsed">
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <Grid Margin="30,10,30,24">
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
                        <Button x:Name="InstallBtn" Style="{StaticResource Btn}" Content="Install" Margin="0,0,8,0"/>
                        <Button x:Name="UpdateBtn" Style="{StaticResource Btn}" Content="Update" Margin="0,0,8,0"/>
                        <Button x:Name="DirBtn" Style="{StaticResource Btn}" Content="Change..."/>
                      </StackPanel>
                      <StackPanel><TextBlock Style="{StaticResource Label}" Text="VIctory-NVIDIA-8GB folder"/>
                        <TextBlock Style="{StaticResource Hint}" Text="The layer Project Vice starts. Install clones it from GitHub (git), Update pulls the newest; then Build, above."/>
                        <TextBlock x:Name="DirInfo" Style="{StaticResource Hint}"/></StackPanel>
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
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Parse($xaml)
function Find($name) { $win.FindName($name) }

# Pictures: logo.png for the corner, the library and the window, and background.jpg (or .png)
# behind the pages, beside ProjectVice.cmd (your own, git-ignored) or else in assets\.
function Get-Picture($path, $width) {
    $b = New-Object Windows.Media.Imaging.BitmapImage
    $b.BeginInit(); $b.UriSource = [Uri]$path; $b.CacheOption = 'OnLoad'; $b.DecodePixelWidth = $width; $b.EndInit(); $b
}
$logo = @('logo.png', 'assets\logo.png') | ForEach-Object { Join-Path $root $_ } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if ($logo) {
    try {
        foreach ($n in 'LogoMark', 'LibIcon') {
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
    (Find 'DlssInfo').Text = "$d.  $h."
    (Find 'DlssBtn').IsEnabled = -not (Test-Dlss)
    $lines = @(Get-MenuLines)
    (Find 'MenuRow').Visibility = if ($lines.Count) { 'Visible' } else { 'Collapsed' }
    (Find 'MenuInfo').Text = "The F1 menu's saved choices go over these settings: $($lines -join ', ')"
    $info = if (Test-Path -LiteralPath (Join-Path $repo 'Cargo.toml')) {
        $commit = ''
        $commit = Get-Git -C $repo log -1 --format='%h %cs'
        $b = if (Test-Path $victory) { 'built' } else { 'not built yet (Build, above)' }
        "$repo  -  installed $commit, $b."
    } else { "$repo  -  not installed: Install clones it from $victoryUrl." }
    (Find 'DirInfo').Text = $info
    (Find 'UpdateBtn').IsEnabled = Test-Path -LiteralPath (Join-Path $repo '.git')
    (Find 'InstallBtn').IsEnabled = -not (Test-Path -LiteralPath (Join-Path $repo 'Cargo.toml'))
    (Find 'ArtInfo').Text = if ($script:artDir) { "$($script:artDir)  -  $($script:art.Count) pictures." } else { 'No pictures found: the drawn dusk.' }
    $commit = Get-Git -C $root log -1 --format='%h, %cs'
    (Find 'AboutVersion').Text = "A launcher for VIctory-NVIDIA-8GB.$(if ($commit) { " This copy: $commit." })"
    $toml = Get-TomlStorage
    (Find 'StoreInfo').Text = if ($s.Storage) { "$($s.Storage) (cache and data folders in it)" } elseif ($toml) { "From $toml" } else { "$env:LOCALAPPDATA\victory (the layer's default)" }
}
function Show-PresetHint {
    $t = @{ fast = 'DLSS Performance: the scene at half the output size, scaled up.'; balanced = 'DLSS Quality: the scene at two thirds, scaled up (720p to 1080p in Series S).'; best = 'DLAA: the scene at the full output size, DLSS only smooths it (slowest).' }
    $p = if ((Find 'PFast').IsChecked) { 'fast' } elseif ((Find 'PBest').IsChecked) { 'best' } else { 'balanced' }
    (Find 'PresetHint').Text = $t[$p] + $(if (-not (Test-Dlss)) { ' Without NVIDIA''s files: the title''s own upscaling for every preset.' } else { '' })
}

# Settings into the window.
(Find 'GameBox').Text = [string]$s.Game
switch ([string]$s.Preset) { 'fast' { (Find 'PFast').IsChecked = $true } 'best' { (Find 'PBest').IsChecked = $true } default { (Find 'PBal').IsChecked = $true } }
if ($s.Console -eq 'series-x') { (Find 'CX').IsChecked = $true } else { (Find 'CS').IsChecked = $true }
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
    $s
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
    (Find 'Status').Text = "Playing (process $($script:game.Id)). Closing the game's window may not end it: Stop does."
}
$timer.Add_Tick({
    if ($script:warm) {
        if ($script:warm.HasExited) { $script:warm = $null; Start-Game } else { (Find 'Status').Text = 'Warming up shaders and pipelines (its own window shows how far)...' }
    } elseif ($script:game) {
        if ($script:game.HasExited) {
            $code = try { $script:game.ExitCode } catch { $null }
            (Find 'Status').Text = if ($null -ne $code) { "The game ended (code $code). Log: $log" } else { "The game ended. Log: $log" }
            $script:game = $null; Set-Busy $false
        }
    } else {
        # A game this window did not start, such as the one the F1 menu's SAVE AND RESTART starts
        # again: shown as playing, so that Stop ends it too.
        $p = Get-Process victory -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $victory -and $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
        if ($p) {
            try { $null = $p.Handle } catch { }
            $script:game = $p; Set-Busy $true
            (Find 'Status').Text = "Playing (process $($p.Id), started again by the F1 menu or from outside this window). Stop ends it."
        }
    }
})

(Find 'PlayBtn').Add_Click({
    $s = Get-WindowSettings; Write-Settings $s
    if (-not $s.Game -or -not (Test-Path -LiteralPath $s.Game)) { (Find 'Status').Text = 'Choose your copy''s game_scarlett_master.exe first.'; return }
    if (-not (Test-Path $victory)) { (Find 'Status').Text = 'Build the layer first (Build, above).'; return }
    if (Get-Process victory -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $victory }) { (Find 'Status').Text = 'The game is running already.'; return }
    Set-Switches (Get-Switches $s)
    Set-Busy $true
    if ($s.WarmAll) { $script:warm = Start-Process -FilePath $victory -ArgumentList 'warm' -WorkingDirectory $repo -PassThru }
    elseif ($s.WarmUsed) { $script:warm = Start-Process -FilePath $victory -ArgumentList 'warm --used' -WorkingDirectory $repo -PassThru }
    else { Start-Game }
    $timer.Start()
})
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
(Find 'BuildBtn').Add_Click({
    if (-not (Test-Cargo)) { (Find 'Status').Text = 'Install Rust first: https://rustup.rs'; return }
    $cargo = Get-Cargo
    Start-Process -FilePath cmd.exe -ArgumentList "/c cd /d `"$repo`" && `"$cargo`" build --release --locked -p victory & pause" -WorkingDirectory $repo
    (Find 'Status').Text = 'Building in its own window (a few minutes). When it says Finished, close it: SETUP then shows the build.'
})
(Find 'DlssBtn').Add_Click({
    Start-Process -FilePath (Join-Path $repo 'Get-NVIDIA-DLSS.cmd') -WorkingDirectory $repo
    (Find 'Status').Text = "Fetching NVIDIA's files in their own window."
})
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
    if ($d.ShowDialog() -eq 'OK') { $s.ArtDir = $d.SelectedPath; Write-Settings $s; Read-Art; Show-Status }
})
(Find 'ArtReset').Add_Click({ $s.ArtDir = ''; Write-Settings $s; Read-Art; Show-Status })
(Find 'AboutProject').Add_MouseLeftButtonUp({ Start-Process $projectUrl })
(Find 'AboutFork').Add_MouseLeftButtonUp({ Start-Process $victoryUrl })
(Find 'DirBtn').Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'The VIctory-NVIDIA-8GB folder (with Cargo.toml), or an empty folder for Install.'
    $d.SelectedPath = $repo
    if ($d.ShowDialog() -eq 'OK') { $s.InstallDir = $d.SelectedPath; Set-Paths $s.InstallDir; Write-Settings $s; Show-Status }
})
(Find 'InstallBtn').Add_Click({
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { (Find 'Status').Text = 'Install Git first: https://git-scm.com'; return }
    Start-Process -FilePath cmd.exe -ArgumentList "/c git clone $victoryUrl `"$repo`" & pause"
    (Find 'Status').Text = 'Cloning in its own window; then Build, in SETUP.'
})
(Find 'UpdateBtn').Add_Click({
    Start-Process -FilePath cmd.exe -ArgumentList "/c git -C `"$repo`" pull --ff-only & pause"
    (Find 'Status').Text = 'Updating in its own window; then Build, in SETUP.'
})
foreach ($n in 'PFast', 'PBal', 'PBest') { (Find $n).Add_Checked({ Show-PresetHint }) }
$panels = @{ NavGraphics = 'PanelGraphics'; NavLaunch = 'PanelLaunch'; NavStorage = 'PanelStorage'; NavAbout = 'PanelAbout' }
foreach ($n in @('NavGame') + @($panels.Keys)) {
    (Find $n).Add_Checked({
        param($sender)
        $game = $sender.Name -eq 'NavGame'
        (Find 'PanelGame').Visibility = if ($game) { 'Visible' } else { 'Collapsed' }
        (Find 'Sheet').Visibility = if ($game) { 'Collapsed' } else { 'Visible' }
        foreach ($k in $panels.Keys) { (Find $panels[$k]).Visibility = if ($k -eq $sender.Name) { 'Visible' } else { 'Collapsed' } }
    })
}
# The window's own buttons (no system frame), and the link to the fork.
(Find 'MinBtn').Add_Click({ $win.WindowState = 'Minimized' })
(Find 'MaxBtn').Add_Click({ $win.WindowState = if ($win.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' } })
(Find 'CloseBtn').Add_Click({ $win.Close() })
(Find 'GitHubLink').Add_MouseLeftButtonUp({ Start-Process $projectUrl })
(Find 'GitHubLink').Add_MouseEnter({ (Find 'GitHubLink').TextDecorations = [Windows.TextDecorations]::Underline })
(Find 'GitHubLink').Add_MouseLeave({ (Find 'GitHubLink').TextDecorations = $null })
$win.Add_Activated({ Show-Status })
$win.Add_Closing({ Write-Settings (Get-WindowSettings) })
Show-Status; Show-PresetHint
$timer.Start()   # always on: it also finds a game started outside the window
(Find 'Status').Text = if (-not $s.Game -or -not (Test-Path -LiteralPath $s.Game)) { 'Choose your copy of the title in SETUP.' }
    elseif (-not (Test-Path $victory)) { 'Build the layer in SETUP (once).' }
    else {
        $c = if ($s.Console -eq 'series-x') { 'Series X' } else { 'Series S' }
        $d = if (Test-Dlss) { "DLSS $($modes[[string]$s.Preset])" } else { 'no DLSS' }
        $f = if ((Test-Dlss) -and (Test-Hags) -and [int]$s.FrameGen -gt 0) { "frame generation $([int]$s.FrameGen)x" } else { 'no frame generation' }
        "Ready: $c, $d, $f. F1 in the game is the settings menu."
    }
if ($Check) {
    "window: $($win.Title); pages: $((@('PanelGame', 'PanelGraphics', 'PanelLaunch', 'PanelStorage', 'PanelAbout') | Where-Object { Find $_ }).Count) of 5"
    "pictures: $($script:art.Count) from $($script:artDir)"
    "status: $((Find 'Status').Text)"
    "credits: $((Find 'ArtCreditsBox').Text)"
    "logo: $([bool]$logo); window icon: $([bool]$win.Icon)"
    exit 0
}
$null = $win.ShowDialog()
