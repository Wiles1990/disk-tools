<#
  Drive Formatter - wipe a whole drive or format single partitions.
  Start it with "Drive Formatter.cmd". It asks Windows for administrator rights.
  Safety: the Windows drive, EFI/system, reserved and recovery partitions and the
  drive holding the page file are locked. Every erase needs ERASE typed to confirm.
  -SelfTest builds the window, fills it, saves a screenshot and exits without changing anything.
#>
param([switch]$SelfTest, [string]$ShotPath, [string]$IconPath)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not $SelfTest -and -not (Test-Admin)) {
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList @(
            '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath))
    } catch {
        [System.Windows.MessageBox]::Show('Drive Formatter needs administrator rights to format drives.',
            'Drive Formatter', 'OK', 'Warning') | Out-Null
    }
    exit
}

# ---------- data ----------
function Format-Size([double]$b) {
    if ($b -ge 1TB) { '{0:N2} TB' -f ($b / 1TB) }
    elseif ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) }
    elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) }
    elseif ($b -gt 0) { '{0:N0} KB' -f ($b / 1KB) }
    else { '-' }
}

function Get-PageFileLetters {
    try { @(Get-CimInstance Win32_PageFileUsage -ErrorAction Stop | ForEach-Object { $_.Name.Substring(0, 1).ToUpper() }) }
    catch { @() }
}

function Get-DiskRows {
    $sys = $env:SystemDrive.Substring(0, 1).ToUpper()
    $pf = Get-PageFileLetters
    Get-Disk | Sort-Object Number | ForEach-Object {
        $d = $_
        $letters = @(Get-Partition -DiskNumber $d.Number -ErrorAction SilentlyContinue |
            Where-Object { [int]$_.DriveLetter -ne 0 } | ForEach-Object { [string]$_.DriveLetter })
        $why = ''
        if ($d.IsSystem -or $d.IsBoot -or ($letters -contains $sys)) { $why = 'Windows drive' }
        elseif (@($letters | Where-Object { $pf -contains $_ }).Count) { $why = 'Holds the page file' }
        elseif ($d.Size -le 0) { $why = 'No media' }
        [pscustomobject]@{
            Number   = $d.Number
            Name     = $d.FriendlyName
            Bus      = [string]$d.BusType
            Size     = Format-Size $d.Size
            Style    = [string]$d.PartitionStyle
            Letters  = ($letters | ForEach-Object { "$($_):" }) -join ' '
            Status   = $(if ($why) { "Locked - $why" } elseif ($d.IsOffline) { 'Offline' } else { 'Can wipe' })
            Locked   = [bool]$why
            UniqueId = [string]$d.UniqueId
            Bytes    = [uint64]$d.Size
        }
    }
}

function Get-PartRows($diskNumber) {
    $sys = $env:SystemDrive.Substring(0, 1).ToUpper()
    $pf = Get-PageFileLetters
    Get-Partition -DiskNumber $diskNumber -ErrorAction SilentlyContinue | Sort-Object PartitionNumber | ForEach-Object {
        $p = $_
        $v = $null
        try { $v = $p | Get-Volume -ErrorAction Stop } catch { }
        $letter = $(if ([int]$p.DriveLetter -ne 0) { [string]$p.DriveLetter } else { '' })
        $type = [string]$p.Type
        $why = ''
        if ($letter -and $letter -eq $sys) { $why = 'Windows' }
        elseif ($p.IsSystem -or $type -eq 'System') { $why = 'EFI/system' }
        elseif ($p.IsBoot) { $why = 'Boot' }
        elseif ($type -eq 'Reserved') { $why = 'Reserved' }
        elseif ($type -eq 'Recovery') { $why = 'Recovery' }
        elseif ($letter -and ($pf -contains $letter)) { $why = 'Page file' }
        $used = '-'
        if ($v -and $v.Size -gt 0) { $used = Format-Size ($v.Size - $v.SizeRemaining) }
        [pscustomobject]@{
            Number = $p.PartitionNumber
            Letter = $(if ($letter) { "$($letter):" } else { '' })
            Label  = $(if ($v) { $v.FileSystemLabel } else { '' })
            FS     = $(if ($v -and $v.FileSystem) { $v.FileSystem } else { 'RAW' })
            Size   = Format-Size $p.Size
            Used   = $used
            Type   = $type
            Status = $(if ($why) { "Locked - $why" } else { 'Can format' })
            Locked = [bool]$why
            Disk   = $diskNumber
            Offset = [uint64]$p.Offset
            Bytes  = [uint64]$p.Size
        }
    }
}

# ---------- UI ----------
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Drive Formatter" Width="980" Height="780" MinWidth="820" MinHeight="560"
        WindowStartupLocation="CenterScreen" Background="#1C1C1E" Foreground="#F2F2F7"
        FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="#2C2C2E"/>
      <Setter Property="RowBackground" Value="#2C2C2E"/>
      <Setter Property="AlternatingRowBackground" Value="#323236"/>
      <Setter Property="Foreground" Value="#F2F2F7"/>
      <Setter Property="BorderBrush" Value="#3A3A3C"/>
      <Setter Property="GridLinesVisibility" Value="None"/>
      <Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="SelectionMode" Value="Single"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="AutoGenerateColumns" Value="False"/>
      <Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="RowHeight" Value="30"/>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#1C1C1E"/>
      <Setter Property="Foreground" Value="#8E8E93"/>
      <Setter Property="Padding" Value="8,6"/>
      <Setter Property="BorderThickness" Value="0"/>
    </Style>
    <Style TargetType="DataGridCell">
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="8,0"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Style.Triggers>
        <Trigger Property="IsSelected" Value="True">
          <Setter Property="Background" Value="#0A84FF"/>
          <Setter Property="Foreground" Value="White"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Background" Value="#3A3A3C"/>
      <Setter Property="Padding" Value="16,8"/>
      <Setter Property="Margin" Value="8,0,0,0"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="9" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.35"/></Trigger>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="TextBlock" x:Key="Head">
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,0,0,6"/>
    </Style>
  </Window.Resources>
  <Grid Background="#1C1C1E">
  <Grid Margin="18">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="1.15*"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="110"/>
    </Grid.RowDefinitions>

    <DockPanel Grid.Row="0" Margin="0,0,0,12">
      <Button x:Name="BtnRefresh" DockPanel.Dock="Right" Content="Refresh"/>
      <StackPanel>
        <TextBlock Text="Drive Formatter" FontSize="22" FontWeight="SemiBold"/>
        <TextBlock Text="Pick a drive to wipe it completely, or pick one of its partitions to format just that part." Foreground="#8E8E93"/>
      </StackPanel>
    </DockPanel>

    <DockPanel Grid.Row="1" Margin="0,0,0,12">
      <TextBlock DockPanel.Dock="Top" Style="{StaticResource Head}" Text="Drives"/>
      <DataGrid x:Name="Disks">
        <DataGrid.Columns>
          <DataGridTextColumn Header="Disk" Binding="{Binding Number}" Width="50"/>
          <DataGridTextColumn Header="Name" Binding="{Binding Name}" Width="2*"/>
          <DataGridTextColumn Header="Connection" Binding="{Binding Bus}" Width="90"/>
          <DataGridTextColumn Header="Size" Binding="{Binding Size}" Width="90"/>
          <DataGridTextColumn Header="Layout" Binding="{Binding Style}" Width="70"/>
          <DataGridTextColumn Header="Letters" Binding="{Binding Letters}" Width="90"/>
          <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="1.4*"/>
        </DataGrid.Columns>
      </DataGrid>
    </DockPanel>

    <DockPanel Grid.Row="2" Margin="0,0,0,12">
      <TextBlock x:Name="PartHead" DockPanel.Dock="Top" Style="{StaticResource Head}" Text="Partitions"/>
      <DataGrid x:Name="Parts">
        <DataGrid.Columns>
          <DataGridTextColumn Header="#" Binding="{Binding Number}" Width="40"/>
          <DataGridTextColumn Header="Letter" Binding="{Binding Letter}" Width="60"/>
          <DataGridTextColumn Header="Label" Binding="{Binding Label}" Width="1.3*"/>
          <DataGridTextColumn Header="File system" Binding="{Binding FS}" Width="90"/>
          <DataGridTextColumn Header="Size" Binding="{Binding Size}" Width="90"/>
          <DataGridTextColumn Header="Used" Binding="{Binding Used}" Width="90"/>
          <DataGridTextColumn Header="Type" Binding="{Binding Type}" Width="90"/>
          <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="1.3*"/>
        </DataGrid.Columns>
      </DataGrid>
    </DockPanel>

    <Border Grid.Row="3" Background="#2C2C2E" CornerRadius="12" Padding="14" Margin="0,0,0,12">
      <DockPanel LastChildFill="False">
        <StackPanel Orientation="Horizontal" DockPanel.Dock="Bottom" HorizontalAlignment="Right" Margin="0,12,0,0">
          <Button x:Name="BtnPart" Content="Format selected partition" Background="#0A84FF"/>
          <Button x:Name="BtnDisk" Content="Wipe whole drive" Background="#FF453A"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" DockPanel.Dock="Left" VerticalAlignment="Center">
          <TextBlock Text="File system" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="#8E8E93"/>
          <ComboBox x:Name="FsBox" Width="90" SelectedIndex="0">
            <ComboBoxItem Content="NTFS"/><ComboBoxItem Content="exFAT"/><ComboBoxItem Content="FAT32"/>
          </ComboBox>
          <TextBlock Text="Name" VerticalAlignment="Center" Margin="16,0,8,0" Foreground="#8E8E93"/>
          <TextBox x:Name="LabelBox" Width="150" Padding="4,3" Text="New Volume"/>
          <CheckBox x:Name="QuickBox" Content="Quick format" IsChecked="True" Foreground="#F2F2F7"
                    VerticalAlignment="Center" Margin="16,0,0,0"/>
          <TextBlock Text="Whole-drive layout" VerticalAlignment="Center" Margin="16,0,8,0" Foreground="#8E8E93"/>
          <ComboBox x:Name="StyleBox" Width="70" SelectedIndex="0">
            <ComboBoxItem Content="GPT"/><ComboBoxItem Content="MBR"/>
          </ComboBox>
        </StackPanel>
      </DockPanel>
    </Border>

    <DockPanel Grid.Row="4">
      <ProgressBar x:Name="Busy" DockPanel.Dock="Top" Height="4" IsIndeterminate="True" Visibility="Hidden"
                   Margin="0,0,0,6" Foreground="#0A84FF" Background="#2C2C2E" BorderThickness="0"/>
      <TextBox x:Name="Log" IsReadOnly="True" Background="#000000" Foreground="#A1E3A1" BorderBrush="#3A3A3C"
               FontFamily="Consolas" FontSize="12" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap"/>
    </DockPanel>
  </Grid>
  </Grid>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
if (-not $IconPath) { $IconPath = Join-Path $PSScriptRoot 'DriveFormatter.ico' }
if (Test-Path $IconPath) {
    try { $win.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]((Resolve-Path $IconPath).Path)) } catch { }
}
$ui = @{}
foreach ($n in 'BtnRefresh', 'Disks', 'Parts', 'PartHead', 'FsBox', 'LabelBox', 'QuickBox', 'StyleBox', 'BtnPart', 'BtnDisk', 'Busy', 'Log') {
    $ui[$n] = $win.FindName($n)
}

function Write-Log([string]$msg) {
    $ui.Log.AppendText(('[{0:HH:mm:ss}] {1}' -f (Get-Date), $msg) + [Environment]::NewLine)
    $ui.Log.ScrollToEnd()
}

$script:working = $false
function Update-Buttons {
    $d = $ui.Disks.SelectedItem
    $p = $ui.Parts.SelectedItem
    $ui.BtnDisk.IsEnabled = (-not $script:working) -and $d -and -not $d.Locked
    $ui.BtnPart.IsEnabled = (-not $script:working) -and $p -and -not $p.Locked
    $ui.BtnRefresh.IsEnabled = -not $script:working
}

function Show-Parts {
    $d = $ui.Disks.SelectedItem
    if ($d) {
        $ui.PartHead.Text = "Partitions on Disk $($d.Number) - $($d.Name)"
        $ui.Parts.ItemsSource = @(Get-PartRows $d.Number)
    } else {
        $ui.PartHead.Text = 'Partitions'
        $ui.Parts.ItemsSource = $null
    }
    Update-Buttons
}

function Update-Disks {
    $keep = $null
    if ($ui.Disks.SelectedItem) { $keep = $ui.Disks.SelectedItem.Number }
    $rows = @(Get-DiskRows)
    $ui.Disks.ItemsSource = $rows
    $sel = $rows | Where-Object { $_.Number -eq $keep } | Select-Object -First 1
    # Start on an external USB drive, never on an internal one with data on it.
    if (-not $sel) { $sel = $rows | Where-Object { -not $_.Locked -and $_.Bus -eq 'USB' } | Select-Object -First 1 }
    $ui.Disks.SelectedItem = $sel
    Show-Parts
}

function Get-Options {
    $fs = $ui.FsBox.Text
    $label = $ui.LabelBox.Text.Trim()
    $max = @{ NTFS = 32; exFAT = 15; FAT32 = 11 }[$fs]
    if ($label.Length -gt $max) { throw "A $fs name can be at most $max characters." }
    if ($label -match '[\\/:*?"<>|]') { throw 'The name cannot contain \ / : * ? " < > |' }
    [pscustomobject]@{ FS = $fs; Label = $label; Quick = [bool]$ui.QuickBox.IsChecked; Style = $ui.StyleBox.Text }
}

function Confirm-Erase([string]$message) {
    [xml]$cx = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        Title="Confirm erase" Width="470" SizeToContent="Height" ResizeMode="NoResize"
        WindowStartupLocation="CenterOwner" Background="#2C2C2E" Foreground="#F2F2F7" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="20">
    <TextBlock Text="This cannot be undone" FontSize="17" FontWeight="SemiBold" Foreground="#FF453A" Margin="0,0,0,8"/>
    <TextBlock x:Name="Msg" TextWrapping="Wrap" Margin="0,0,0,14" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"/>
    <TextBlock Text="Type ERASE to continue:" Foreground="#8E8E93" Margin="0,0,0,4"/>
    <TextBox x:Name="Box" Padding="4,3" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
      <Button x:Name="No" Content="Cancel" Padding="14,6" Margin="0,0,8,0" IsCancel="True" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"/>
      <Button x:Name="Yes" Content="Erase" Padding="14,6" IsEnabled="False" Background="#FF453A" Foreground="White" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
    $cw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $cx))
    $cw.Owner = $win
    $cw.FindName('Msg').Text = $message
    $box = $cw.FindName('Box'); $yes = $cw.FindName('Yes')
    $box.Add_TextChanged({ $yes.IsEnabled = ($box.Text -ceq 'ERASE') })
    $yes.Add_Click({ $cw.DialogResult = $true })
    $box.Focus() | Out-Null
    return [bool]$cw.ShowDialog()
}

# Runs the formatting work off the UI thread so the window stays responsive.
function Start-Work([string]$what, [string]$script, [object[]]$argsList) {
    $script:working = $true; Update-Buttons
    $ui.Busy.Visibility = 'Visible'
    Write-Log "$what ..."
    $ps = [powershell]::Create()
    [void]$ps.AddScript($script)
    foreach ($a in $argsList) { [void]$ps.AddArgument($a) }
    $handle = $ps.BeginInvoke()
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(400)
    $timer.Add_Tick({
        if (-not $handle.IsCompleted) { return }
        $timer.Stop()
        try {
            $out = $ps.EndInvoke($handle)
            foreach ($o in $out) { Write-Log ([string]$o) }
            foreach ($e in $ps.Streams.Error) { Write-Log ("ERROR: " + $e.Exception.Message) }
        } catch {
            Write-Log ("ERROR: " + $_.Exception.InnerException.Message + $_.Exception.Message)
        } finally {
            $ps.Dispose()
            $script:working = $false
            $ui.Busy.Visibility = 'Hidden'
            Update-Disks
        }
    }.GetNewClosure())
    $timer.Start()
}

$wipeScript = @'
param($number, $uniqueId, $bytes, $fs, $label, $quick, $style)
$ErrorActionPreference = 'Stop'
$d = Get-Disk -Number $number
if ([uint64]$d.Size -ne [uint64]$bytes -or ([string]$d.UniqueId) -ne $uniqueId) { throw 'The drive list changed (was a drive plugged in or removed?). Nothing was changed - press Refresh.' }
if ($d.IsSystem -or $d.IsBoot) { throw 'Refusing to wipe the Windows drive.' }
if ($d.IsOffline) { $d | Set-Disk -IsOffline $false }
if ($d.IsReadOnly) { $d | Set-Disk -IsReadOnly $false }
if ([string]$d.PartitionStyle -ne 'RAW') { $d | Clear-Disk -RemoveData -RemoveOEM -Confirm:$false }
Initialize-Disk -Number $number -PartitionStyle $style
$p = New-Partition -DiskNumber $number -UseMaximumSize -AssignDriveLetter
$v = $p | Format-Volume -FileSystem $fs -NewFileSystemLabel $label -Full:(-not $quick) -Confirm:$false
$p = Get-Partition -DiskNumber $number -PartitionNumber $p.PartitionNumber
'Done: Disk {0} is now one {1} partition "{2}" on {3}: ({4:N1} GB free).' -f $number, $v.FileSystem, $v.FileSystemLabel, $p.DriveLetter, ($v.SizeRemaining / 1GB)
'@

$formatScript = @'
param($disk, $part, $offset, $bytes, $fs, $label, $quick)
$ErrorActionPreference = 'Stop'
$p = Get-Partition -DiskNumber $disk -PartitionNumber $part
if ([uint64]$p.Offset -ne [uint64]$offset -or [uint64]$p.Size -ne [uint64]$bytes) { throw 'The partition layout changed. Nothing was changed - press Refresh.' }
if ($p.IsSystem -or $p.IsBoot) { throw 'Refusing to format a system or boot partition.' }
$v = $p | Format-Volume -FileSystem $fs -NewFileSystemLabel $label -Full:(-not $quick) -Confirm:$false
$p = Get-Partition -DiskNumber $disk -PartitionNumber $part
if ([int]$p.DriveLetter -eq 0) { $p | Add-PartitionAccessPath -AssignDriveLetter; $p = Get-Partition -DiskNumber $disk -PartitionNumber $part }
'Done: partition {0} on Disk {1} is now {2} "{3}" on {4}: ({5:N1} GB free).' -f $part, $disk, $v.FileSystem, $v.FileSystemLabel, $p.DriveLetter, ($v.SizeRemaining / 1GB)
'@

$ui.Disks.Add_SelectionChanged({ Show-Parts })
$ui.Parts.Add_SelectionChanged({ Update-Buttons })
$ui.BtnRefresh.Add_Click({ Update-Disks; Write-Log 'Drive list refreshed.' })

$ui.BtnDisk.Add_Click({
    $d = $ui.Disks.SelectedItem
    if (-not $d -or $d.Locked) { return }
    try { $o = Get-Options } catch { Write-Log "ERROR: $($_.Exception.Message)"; return }
    if ($o.FS -eq 'FAT32' -and $d.Bytes -gt 32GB) { Write-Log 'ERROR: Windows can only make FAT32 up to 32 GB. Choose exFAT or NTFS.'; return }
    if ($o.Style -eq 'MBR' -and $d.Bytes -gt 2TB) { Write-Log 'ERROR: MBR layout only supports drives up to 2 TB. Choose GPT.'; return }
    $letters = $(if ($d.Letters) { " including $($d.Letters)" } else { '' })
    $msg = "Everything on Disk $($d.Number) ($($d.Name), $($d.Size))$letters will be erased. It becomes one $($o.FS) partition called `"$($o.Label)`"."
    if (-not (Confirm-Erase $msg)) { Write-Log 'Cancelled.'; return }
    Start-Work "Wiping Disk $($d.Number)" $wipeScript @($d.Number, $d.UniqueId, $d.Bytes, $o.FS, $o.Label, $o.Quick, $o.Style)
})

$ui.BtnPart.Add_Click({
    $p = $ui.Parts.SelectedItem
    if (-not $p -or $p.Locked) { return }
    try { $o = Get-Options } catch { Write-Log "ERROR: $($_.Exception.Message)"; return }
    if ($o.FS -eq 'FAT32' -and $p.Bytes -gt 32GB) { Write-Log 'ERROR: Windows can only make FAT32 up to 32 GB. Choose exFAT or NTFS.'; return }
    $name = $(if ($p.Letter) { "$($p.Letter) " } else { '' }) + $(if ($p.Label) { "`"$($p.Label)`" " } else { '' })
    $msg = "Partition $($p.Number) $name($($p.Size)) on Disk $($p.Disk) will be erased and formatted as $($o.FS) called `"$($o.Label)`". Other partitions are not touched."
    if (-not (Confirm-Erase $msg)) { Write-Log 'Cancelled.'; return }
    Start-Work "Formatting partition $($p.Number) on Disk $($p.Disk)" $formatScript @($p.Disk, $p.Number, $p.Offset, $p.Bytes, $o.FS, $o.Label, $o.Quick)
})

Update-Disks
Write-Log 'Ready. Locked items cannot be changed: the Windows drive, system, reserved and recovery partitions.'

if ($SelfTest) {
    # Render the filled window to a PNG and exit; nothing is formatted.
    $win.Left = -3000; $win.ShowActivated = $false
    $win.Show()
    $win.Dispatcher.Invoke([Action] {}, [System.Windows.Threading.DispatcherPriority]::Background)
    if ($ShotPath) {
        $w = [int]$win.ActualWidth; $h = [int]$win.ActualHeight
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $w, $h, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($win.Content)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fsOut = [IO.File]::Create($ShotPath); $enc.Save($fsOut); $fsOut.Close()
    }
    "disks=$(@($ui.Disks.ItemsSource).Count) selected=$($ui.Disks.SelectedItem.Number) parts=$(@($ui.Parts.ItemsSource).Count) wipeEnabled=$($ui.BtnDisk.IsEnabled) formatEnabled=$($ui.BtnPart.IsEnabled)"
    @($ui.Disks.ItemsSource) | Format-Table Number, Name, Size, Status -AutoSize | Out-String
    $win.Close()
    exit
}

[void]$win.ShowDialog()
