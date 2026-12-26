# Game Media Processor Reforged
# Playnite Script Extension for batch processing game media using ImageMagick 7.
# Maintained by gOOvER (NiteForge) — originally created by azuravian.

function GetMainMenuItems
{
    param($getMainMenuItemsArgs)

    $menuItem = New-Object Playnite.SDK.Plugins.ScriptMainMenuItem
    $menuItem.Description = "Open Media Processor (Reforged)"
    $menuItem.FunctionName = "OpenMenu"
    $menuItem.MenuSection = "@Game Media Tools"
    return $menuItem
}

function GetGameMenuItems
{
    param($getGameMenuItemsArgs)

    $menuItem = New-Object Playnite.SDK.Plugins.ScriptGameMenuItem
    $menuItem.Description = "Process Game Media (Reforged)"
    $menuItem.FunctionName = "OpenMenu"
    $menuItem.MenuSection = "@Game Media Tools"
    return $menuItem
}

function Get-BackupStats
{
    $backupRoot = Join-Path $CurrentExtensionDataPath "ImagesBU"
    if (-not [System.IO.Directory]::Exists($backupRoot))
    {
        return [PSCustomObject]@{ Count = 0; SizeMB = 0.0; Root = $backupRoot }
    }

    $files = [System.IO.Directory]::GetFiles($backupRoot, "*", [System.IO.SearchOption]::AllDirectories)
    $totalBytes = 0L
    foreach ($f in $files)
    {
        try { $totalBytes += ([System.IO.FileInfo]::new($f)).Length } catch { }
    }

    return [PSCustomObject]@{
        Count  = $files.Length
        SizeMB = [math]::Round($totalBytes / 1MB, 2)
        Root   = $backupRoot
    }
}

function Resolve-MagickExecutable
{
    param([switch]$NoPrompt)

    # 1. Check user-configured path first (ConfigMagicPath.ini — strictly validate filename == magick.exe)
    $configPath = Join-Path $CurrentExtensionDataPath "ConfigMagicPath.ini"
    if ([System.IO.File]::Exists($configPath))
    {
        $saved = ([System.IO.File]::ReadAllLines($configPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
        if ($saved)
        {
            $saved = $saved.Trim()
            $fileName = [System.IO.Path]::GetFileName($saved)
            if ($fileName -ieq "magick.exe" -and [System.IO.File]::Exists($saved))
            {
                return $saved
            }
        }

        try { [System.IO.File]::Delete($configPath) } catch { }
        $__logger.Warn("Game Media Processor Reforged - Removed invalid or missing ConfigMagicPath.ini entry.")
    }

    # 2. Check Windows Registry (64-bit ImageMagick install)
    try
    {
        $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
            [Microsoft.Win32.RegistryHive]::LocalMachine,
            [Microsoft.Win32.RegistryView]::Registry64
        )
        try
        {
            $subKey = $baseKey.OpenSubKey("Software\ImageMagick\Current")
            if ($subKey)
            {
                try
                {
                    $binPath = $subKey.GetValue("BinPath")
                    if ($binPath)
                    {
                        $candidate = Join-Path $binPath "magick.exe"
                        if ([System.IO.File]::Exists($candidate))
                        {
                            $__logger.Info("Game Media Processor Reforged - Found magick.exe via registry: $candidate")
                            return $candidate
                        }
                    }
                }
                finally { $subKey.Dispose() }
            }
        }
        finally { $baseKey.Dispose() }
    }
    catch { }

    # 3. Check PATH
    $pathCmd = Get-Command "magick.exe" -ErrorAction SilentlyContinue
    if ($pathCmd -and $pathCmd.Source -and [System.IO.File]::Exists($pathCmd.Source))
    {
        $__logger.Info("Game Media Processor Reforged - Found magick.exe in PATH: $($pathCmd.Source)")
        return $pathCmd.Source
    }

    if ($NoPrompt) { return $null }

    # 4. Prompt user to select magick.exe
    $PlayniteApi.Dialogs.ShowMessage(
        "ImageMagick (magick.exe) was not found automatically.`nPlease select your magick.exe executable.",
        "Game Media Processor Reforged"
    )
    $selected = $PlayniteApi.Dialogs.SelectFile("ImageMagick|magick.exe")
    if ([string]::IsNullOrWhiteSpace($selected))
    {
        return $null
    }

    $selected = $selected.Trim()
    if (([System.IO.Path]::GetFileName($selected) -ine "magick.exe") -or (-not [System.IO.File]::Exists($selected)))
    {
        $PlayniteApi.Dialogs.ShowErrorMessage(
            "The selected file is not a valid magick.exe executable.",
            "Game Media Processor Reforged"
        )
        return $null
    }

    [System.IO.Directory]::CreateDirectory($CurrentExtensionDataPath) | Out-Null
    [System.IO.File]::WriteAllText($configPath, $selected, [System.Text.Encoding]::UTF8)
    $__logger.Info("Game Media Processor Reforged - Saved magick.exe path: $selected")
    return $selected
}

function Invoke-Magick
{
    param(
        [string]$MagickPath,
        [string[]]$Arguments
    )

    try
    {
        $output = & $MagickPath @Arguments 2>&1
        if ($LASTEXITCODE -ne 0)
        {
            $errText = ($output | Out-String).Trim()
            $__logger.Error("Game Media Processor Reforged - magick exited with code $LASTEXITCODE. Output: $errText")
            return [PSCustomObject]@{ Success = $false; Output = $errText }
        }
        return [PSCustomObject]@{ Success = $true; Output = (($output | Out-String).Trim()) }
    }
    catch
    {
        $__logger.Error("Game Media Processor Reforged - magick invocation failed: $($_.Exception.Message)")
        return [PSCustomObject]@{ Success = $false; Output = $_.Exception.Message }
    }
}

function Get-ImageDimensions
{
    param(
        [string]$MagickPath,
        [string]$ImageFilePath
    )

    # Use ImageMagick header-only ping so WebP, AVIF, ICO, PNG, JPG all work with zero GDI+ file locks
    $res = Invoke-Magick -MagickPath $MagickPath -Arguments @("identify", "-ping", "-format", "%w %h", $ImageFilePath)
    if ($res.Success -and $res.Output -match "^(\d+)\s+(\d+)")
    {
        return [PSCustomObject]@{
            Success = $true
            Width   = [int]$Matches[1]
            Height  = [int]$Matches[2]
        }
    }

    return [PSCustomObject]@{ Success = $false; Width = 0; Height = 0 }
}

function Get-GameMediaFilePath
{
    param(
        [object]$Game,
        [string]$MediaType
    )

    switch ($MediaType)
    {
        "Cover" {
            if ($Game.CoverImage) { return $PlayniteApi.Database.GetFullFilePath($Game.CoverImage) }
        }
        "Background" {
            if ($Game.BackgroundImage) { return $PlayniteApi.Database.GetFullFilePath($Game.BackgroundImage) }
        }
        "Icon" {
            if ($Game.Icon) { return $PlayniteApi.Database.GetFullFilePath($Game.Icon) }
        }
        "Logo" {
            $logoPath = [System.IO.Path]::Combine($PlayniteApi.Paths.ConfigurationPath, "ExtraMetadata", "games", $Game.Id.ToString(), "Logo.png")
            if ([System.IO.File]::Exists($logoPath)) { return $logoPath }
        }
    }
    return $null
}

function Add-TagToGame
{
    param(
        [object]$Game,
        [Guid]$TagId
    )

    if ($null -eq $Game.TagIds)
    {
        $Game.TagIds = New-Object 'System.Collections.Generic.List[Guid]'
    }

    if (-not $Game.TagIds.Contains($TagId))
    {
        $Game.TagIds.Add($TagId)
        $PlayniteApi.Database.Games.Update($Game)
    }
}

function Remove-TagFromGame
{
    param(
        [object]$Game,
        [Guid]$TagId
    )

    if ($null -ne $Game.TagIds -and $Game.TagIds.Contains($TagId))
    {
        $Game.TagIds.Remove($TagId) | Out-Null
        $PlayniteApi.Database.Games.Update($Game)
    }
}

function Backup-MediaFile
{
    param(
        [string]$Operation,
        [Guid]$GameId,
        [string]$FullImagePath,
        [bool]$SkipBackup
    )

    if ($SkipBackup) { return $true }

    try
    {
        $fileName = [System.IO.Path]::GetFileName($FullImagePath)
        $backupDir = [System.IO.Path]::Combine($CurrentExtensionDataPath, "ImagesBU", $Operation, $GameId.ToString())
        [System.IO.Directory]::CreateDirectory($backupDir) | Out-Null
        $backupFile = [System.IO.Path]::Combine($backupDir, $fileName)

        if (-not [System.IO.File]::Exists($backupFile))
        {
            [System.IO.File]::Copy($FullImagePath, $backupFile, $false)
        }
        return $true
    }
    catch
    {
        $__logger.Error("Game Media Processor Reforged - Failed to backup '$FullImagePath': $($_.Exception.Message)")
        return $false
    }
}

function Invoke-GameMediaProcessor
{
    param(
        [object[]]$Games,
        [string]$MediaType,
        [string]$Operation,
        [string]$TagName,
        [hashtable]$Options
    )

    if (-not $Games -or $Games.Count -eq 0)
    {
        $PlayniteApi.Dialogs.ShowMessage("No games selected to process.", "Game Media Processor Reforged")
        return
    }

    $magickPath = Resolve-MagickExecutable
    if (-not $magickPath) { return }

    $processedCount = 0
    $skippedCount = 0
    $failedCount = 0
    $missingMediaCount = 0
    $bytesBeforeTotal = 0L
    $bytesAfterTotal = 0L
    $cancelled = $false

    $progressOptions = New-Object Playnite.SDK.GlobalProgressOptions("Game Media Processor Reforged — $Operation ($MediaType)", $true)
    $progressOptions.IsIndeterminate = $false

    $PlayniteApi.Dialogs.ActivateGlobalProgress([System.Action[Playnite.SDK.GlobalProgressActionArgs]]{
        param($progress)

        $progress.ProgressMaxValue = $Games.Count
        $progress.CurrentProgressValue = 0

        $tagNoMediaName = "No Media: $MediaType"
        $tagNoMedia = $PlayniteApi.Database.Tags.Add($tagNoMediaName)
        $tagNoMediaId = $tagNoMedia.Id

        $toolTagId = [Guid]::Empty
        if ($TagName)
        {
            $tagMatch = $PlayniteApi.Database.Tags.Add($TagName)
            $toolTagId = $tagMatch.Id
        }

        $buffered = $PlayniteApi.Database.BufferedUpdate()
        try
        {
            foreach ($game in $Games)
            {
                if ($progress.CancelToken.IsCancellationRequested)
                {
                    $cancelled = $true
                    break
                }

                $progress.CurrentProgressValue++
                $progress.Text = "$Operation ($MediaType) — $($progress.CurrentProgressValue)/$($Games.Count): $($game.Name)"

                $rawPath = Get-GameMediaFilePath -Game $game -MediaType $MediaType
                if (-not $rawPath)
                {
                    $missingMediaCount++
                    Add-TagToGame -Game $game -TagId $tagNoMediaId
                    continue
                }

                Remove-TagFromGame -Game $game -TagId $tagNoMediaId

                # Skip remote URLs
                if ($rawPath -match "^https?://")
                {
                    $skippedCount++
                    continue
                }

                $fullPath = [System.IO.Path]::GetFullPath($rawPath)
                if (-not [System.IO.File]::Exists($fullPath))
                {
                    if ($MediaType -eq "Cover") { $game.CoverImage = $null; $PlayniteApi.Database.Games.Update($game) }
                    elseif ($MediaType -eq "Background") { $game.BackgroundImage = $null; $PlayniteApi.Database.Games.Update($game) }
                    elseif ($MediaType -eq "Icon") { $game.Icon = $null; $PlayniteApi.Database.Games.Update($game) }
                    $missingMediaCount++
                    $__logger.Info("Game Media Processor Reforged - '$($game.Name)' $MediaType file missing on disk; cleared database reference.")
                    continue
                }

                # Pre-checks that require reading image dimensions or transparency
                $shouldProcess = $true
                if ($Operation -eq "Resize" -and $Options.OnlyShrink)
                {
                    $dim = Get-ImageDimensions -MagickPath $magickPath -ImageFilePath $fullPath
                    if (-not $dim.Success) { $failedCount++; continue }
                    if ($dim.Width -le $Options.Width -and $dim.Height -le $Options.Height)
                    {
                        $shouldProcess = $false
                    }
                }
                elseif ($Operation -eq "ResizeCrop" -and $Options.OnlyShrink)
                {
                    $dim = Get-ImageDimensions -MagickPath $magickPath -ImageFilePath $fullPath
                    if (-not $dim.Success) { $failedCount++; continue }
                    if ($dim.Width -lt $Options.Width -or $dim.Height -lt $Options.Height)
                    {
                        $shouldProcess = $false
                    }
                }
                elseif ($Operation -eq "Trim" -and $Options.OnlyTransparent)
                {
                    $probe = Invoke-Magick -MagickPath $magickPath -Arguments @($fullPath, "-format", "%[hex:u.p{0,0}]", "info:")
                    if (-not $probe.Success) { $failedCount++; continue }
                    $hex = $probe.Output.Trim()
                    if (-not ($hex.Length -eq 8 -and $hex.EndsWith("00", [System.StringComparison]::OrdinalIgnoreCase)))
                    {
                        $shouldProcess = $false
                    }
                }

                if (-not $shouldProcess)
                {
                    $skippedCount++
                    continue
                }

                if (-not (Backup-MediaFile -Operation $Operation -GameId $game.Id -FullImagePath $fullPath -SkipBackup ([bool]$Options.SkipBackup)))
                {
                    $failedCount++
                    continue
                }

                $magickArgs = $null
                switch ($Operation)
                {
                    "Resize" {
                        $geom = if ($Options.KeepAspect) { "$($Options.Width)x$($Options.Height)" } else { "$($Options.Width)x$($Options.Height)!" }
                        $magickArgs = @("mogrify", "-quiet", "-resize", $geom, $fullPath)
                    }
                    "ResizeCrop" {
                        # Single-pass proportional fill + gravity crop with transparency preserved
                        $w = $Options.Width
                        $h = $Options.Height
                        $magickArgs = @("mogrify", "-quiet", "-resize", "${w}x${h}^", "-gravity", $Options.Gravity, "-background", "none", "-extent", "${w}x${h}", $fullPath)
                    }
                    "Trim" {
                        $magickArgs = @($fullPath, "-quiet", "-trim", "+repage", $fullPath)
                    }
                    "Flip" {
                        $magickArgs = @("mogrify", "-quiet", "-flop", $fullPath)
                    }
                    "Fade" {
                        $f = $Options.FadeLevel
                        $magickArgs = @(
                            $fullPath, "-quiet",
                            "-bordercolor", "black", "-fill", "white",
                            "(", "+clone", "-colorize", "100", "-shave", "${f}x${f}", "-border", "${f}x${f}", "-blur", "${f}x${f}", ")",
                            "-alpha", "Off", "-compose", "copyopacity", "-composite",
                            $fullPath
                        )
                    }
                    "Grayscale" {
                        $magickArgs = @("mogrify", "-quiet", "-grayscale", "Rec709Luminance", $fullPath)
                    }
                    "Colorshift" {
                        $angleStr = $Options.ColorAngle.ToString("0.##", [System.Globalization.CultureInfo]::InvariantCulture)
                        $magickArgs = @("mogrify", "-quiet", "-modulate", "100,100,$angleStr", $fullPath)
                    }
                    "Invert" {
                        $magickArgs = @("mogrify", "-quiet", "-channel", "RGB", "-negate", $fullPath)
                    }
                    "Optimize" {
                        # Handled below with temp-file size comparison & Playnite DB WebP conversion
                    }
                }

                if ($Operation -eq "Optimize")
                {
                    $origSize = ([System.IO.FileInfo]::new($fullPath)).Length
                    $ext = [System.IO.Path]::GetExtension($fullPath).ToLowerInvariant()
                    $convertToWebp = [bool]$Options.ConvertToWebP -and ($MediaType -ne "Logo") -and ($ext -ne ".webp")
                    $targetExt = if ($convertToWebp) { ".webp" } else { $ext }
                    $tempOut = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "gmpr_" + [Guid]::NewGuid().ToString("N") + $targetExt)

                    $optArgs = New-Object 'System.Collections.Generic.List[string]'
                    $optArgs.Add($fullPath)
                    $optArgs.Add("-quiet")
                    if ($Options.StripMetadata) { $optArgs.Add("-strip") }
                    if ($Options.Lossless)
                    {
                        if ($targetExt -eq ".webp")
                        {
                            $optArgs.Add("-define")
                            $optArgs.Add("webp:lossless=true")
                        }
                    }
                    else
                    {
                        $optArgs.Add("-quality")
                        $optArgs.Add([string]$Options.Quality)
                    }
                    $optArgs.Add($tempOut)

                    $result = Invoke-Magick -MagickPath $magickPath -Arguments ($optArgs.ToArray())
                    if ($result.Success -and [System.IO.File]::Exists($tempOut))
                    {
                        $newSize = ([System.IO.FileInfo]::new($tempOut)).Length
                        if ($Options.SkipIfLarger -and $newSize -ge $origSize)
                        {
                            try { [System.IO.File]::Delete($tempOut) } catch { }
                            $skippedCount++
                            continue
                        }

                        try
                        {
                            if ($convertToWebp)
                            {
                                $oldDbFile = switch ($MediaType)
                                {
                                    "Cover" { $game.CoverImage }
                                    "Background" { $game.BackgroundImage }
                                    "Icon" { $game.Icon }
                                }
                                $newDbFile = $PlayniteApi.Database.AddFile($tempOut, $game.Id)
                                switch ($MediaType)
                                {
                                    "Cover" { $game.CoverImage = $newDbFile }
                                    "Background" { $game.BackgroundImage = $newDbFile }
                                    "Icon" { $game.Icon = $newDbFile }
                                }
                                $PlayniteApi.Database.Games.Update($game)
                                if ($oldDbFile) { $PlayniteApi.Database.RemoveFile($oldDbFile) }
                            }
                            else
                            {
                                [System.IO.File]::Copy($tempOut, $fullPath, $true)
                            }

                            $bytesBeforeTotal += $origSize
                            $bytesAfterTotal += $newSize
                            $processedCount++
                            if ($toolTagId -ne [Guid]::Empty) { Add-TagToGame -Game $game -TagId $toolTagId }
                        }
                        catch
                        {
                            $failedCount++
                            $__logger.Error("Game Media Processor Reforged - Optimize apply failed for '$($game.Name)': $($_.Exception.Message)")
                        }
                        finally
                        {
                            try { [System.IO.File]::Delete($tempOut) } catch { }
                        }
                    }
                    else
                    {
                        try { if ([System.IO.File]::Exists($tempOut)) { [System.IO.File]::Delete($tempOut) } } catch { }
                        $failedCount++
                    }
                    continue
                }

                $result = Invoke-Magick -MagickPath $magickPath -Arguments $magickArgs
                if ($result.Success)
                {
                    $processedCount++
                    if ($toolTagId -ne [Guid]::Empty)
                    {
                        Add-TagToGame -Game $game -TagId $toolTagId
                    }
                }
                else
                {
                    $failedCount++
                }
            }

            # Remove tool tag if unused across the entire database
            if ($toolTagId -ne [Guid]::Empty)
            {
                $anyWithTag = $false
                foreach ($g in $PlayniteApi.Database.Games)
                {
                    if ($null -ne $g.TagIds -and $g.TagIds.Contains($toolTagId))
                    {
                        $anyWithTag = $true
                        break
                    }
                }
                if (-not $anyWithTag)
                {
                    $PlayniteApi.Database.Tags.Remove($toolTagId) | Out-Null
                }
            }
        }
        finally
        {
            $buffered.Dispose()
        }
    }, $progressOptions) | Out-Null

    $statusHeader = if ($cancelled) { "Cancelled by user." } else { "Finished." }
    $savingsLine = ""
    if ($Operation -eq "Optimize" -and $bytesBeforeTotal -gt 0)
    {
        $savedBytes = [math]::Max(0L, $bytesBeforeTotal - $bytesAfterTotal)
        $savedMB = [math]::Round($savedBytes / 1MB, 2)
        $savedPct = [math]::Round(($savedBytes * 100.0) / $bytesBeforeTotal, 1)
        $savingsLine = "`nDisk space saved: $savedMB MB ($savedPct%)"
    }
    $summary = "$statusHeader`n`nOperation: $Operation ($MediaType)`nGames in selection: $($Games.Count)`nImages processed: $processedCount`nSkipped: $skippedCount`nMissing media: $missingMediaCount`nFailed: $failedCount$savingsLine"
    $__logger.Info("Game Media Processor Reforged - $($summary -replace "`n", ' | ')")
    $PlayniteApi.Dialogs.ShowMessage($summary, "Game Media Processor Reforged")
}

function Invoke-RevertImages
{
    param(
        [object[]]$Games,
        [string]$MediaType,
        [string]$Operation
    )

    if (-not $Games -or $Games.Count -eq 0)
    {
        $PlayniteApi.Dialogs.ShowMessage("No games selected to revert.", "Game Media Processor Reforged")
        return
    }

    $revertedCount = 0
    $notFoundCount = 0
    $failedCount = 0
    $cancelled = $false

    $progressOptions = New-Object Playnite.SDK.GlobalProgressOptions("Game Media Processor Reforged — Reverting $Operation ($MediaType)", $true)
    $progressOptions.IsIndeterminate = $false

    $PlayniteApi.Dialogs.ActivateGlobalProgress([System.Action[Playnite.SDK.GlobalProgressActionArgs]]{
        param($progress)

        $progress.ProgressMaxValue = $Games.Count
        $progress.CurrentProgressValue = 0

        foreach ($game in $Games)
        {
            if ($progress.CancelToken.IsCancellationRequested)
            {
                $cancelled = $true
                break
            }

            $progress.CurrentProgressValue++
            $progress.Text = "Reverting $Operation ($MediaType) — $($progress.CurrentProgressValue)/$($Games.Count): $($game.Name)"

            $rawPath = Get-GameMediaFilePath -Game $game -MediaType $MediaType
            if (-not $rawPath -or $rawPath -match "^https?://")
            {
                $notFoundCount++
                continue
            }

            $fullPath = [System.IO.Path]::GetFullPath($rawPath)
            $fileName = [System.IO.Path]::GetFileName($fullPath)
            $backupFile = [System.IO.Path]::Combine($CurrentExtensionDataPath, "ImagesBU", $Operation, $game.Id.ToString(), $fileName)

            if (-not [System.IO.File]::Exists($backupFile))
            {
                $notFoundCount++
                continue
            }

            try
            {
                # Atomic-safe restore: overwrite live file first, only delete backup after copy succeeds
                [System.IO.File]::Copy($backupFile, $fullPath, $true)
                try { [System.IO.File]::Delete($backupFile) } catch { }
                $revertedCount++
            }
            catch
            {
                $failedCount++
                $__logger.Error("Game Media Processor Reforged - Failed to revert '$fullPath': $($_.Exception.Message)")
            }
        }
    }, $progressOptions) | Out-Null

    $statusHeader = if ($cancelled) { "Revert cancelled by user." } else { "Revert finished." }
    $summary = "$statusHeader`n`nOperation: $Operation ($MediaType)`nGames in selection: $($Games.Count)`nImages reverted: $revertedCount`nNo backup found: $notFoundCount`nFailed: $failedCount"
    $__logger.Info("Game Media Processor Reforged - $($summary -replace "`n", ' | ')")
    $PlayniteApi.Dialogs.ShowMessage($summary, "Game Media Processor Reforged")
}

function OpenMenu
{
    param($scriptMainMenuItemActionArgs)

    Add-Type -AssemblyName PresentationCore
    Add-Type -AssemblyName PresentationFramework

    [xml]$Xaml = @"
<Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Margin="20">
    <Grid.Resources>
        <Style TargetType="TextBlock" BasedOn="{StaticResource BaseTextBlockStyle}" />
    </Grid.Resources>
    <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Scope, Presets & ImageMagick Configuration -->
    <Border Grid.Row="0" BorderBrush="{DynamicResource NormalBorderBrush}" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,14">
        <Grid>
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="130"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <TextBlock Grid.Row="0" Grid.Column="0" Text="Quick Preset" VerticalAlignment="Center" Margin="0,0,10,8" FontWeight="SemiBold"/>
            <ComboBox Grid.Row="0" Grid.Column="1" Grid.ColumnSpan="2" Name="CbQuickPreset" SelectedIndex="0" Height="28" Margin="0,0,0,8">
                <ComboBoxItem Content="Custom (manual settings below)" Tag="custom"/>
                <ComboBoxItem Content="★ Best Cache Saver — WebP 85% (Covers, strip EXIF, skip larger)" Tag="webp_covers"/>
                <ComboBoxItem Content="★ Best Cache Saver — WebP 85% (Backgrounds, strip EXIF, skip larger)" Tag="webp_backgrounds"/>
                <ComboBoxItem Content="★ Playnite Cover Standard — 600×900 Resize &amp; Crop (Center, Only Shrink)" Tag="cover_600x900"/>
                <ComboBoxItem Content="★ Playnite Background HD — 1920×1080 Resize &amp; Crop (Center, Only Shrink)" Tag="bg_1920x1080"/>
                <ComboBoxItem Content="★ Playnite Icon Crisp — 256×256 Resize (Keep Aspect, Only Shrink)" Tag="icon_256"/>
                <ComboBoxItem Content="★ Logo Clean Trim — Remove Transparent Borders (ExtraMetadata Logos)" Tag="logo_trim"/>
            </ComboBox>

            <TextBlock Grid.Row="1" Grid.Column="0" Text="Game Selection" VerticalAlignment="Center" Margin="0,0,10,8"/>
            <ComboBox Grid.Row="1" Grid.Column="1" Name="CbGameSelection" SelectedIndex="1" Height="28" Margin="0,0,14,8">
                <ComboBoxItem Content="All games in database"/>
                <ComboBoxItem Content="Selected Games"/>
            </ComboBox>
            <CheckBox Grid.Row="1" Grid.Column="2" Name="CbNoBackup" IsChecked="False" Content="Skip Backup" VerticalAlignment="Center" Margin="0,0,0,8"
                      ToolTip="Do not save backup copies before modifying images (not recommended)."/>

            <TextBlock Grid.Row="2" Grid.Column="0" Text="Media Type" VerticalAlignment="Center" Margin="0,0,10,8"/>
            <ComboBox Grid.Row="2" Grid.Column="1" Name="CbMediaType" SelectedIndex="0" Height="28" Margin="0,0,14,8">
                <ComboBoxItem Content="Cover Image"/>
                <ComboBoxItem Content="Background Image"/>
                <ComboBoxItem Content="Icon"/>
                <ComboBoxItem Content="Logo (ExtraMetadata)"/>
            </ComboBox>
            <TextBlock Grid.Row="2" Grid.Column="2" Name="TextBackupInfo" VerticalAlignment="Center" Opacity="0.75" FontSize="12" Margin="0,0,0,8" Text="Backups: 0"/>

            <TextBlock Grid.Row="3" Grid.Column="0" Text="ImageMagick" VerticalAlignment="Center" Margin="0,0,10,0"/>
            <TextBox Grid.Row="3" Grid.Column="1" Name="BoxMagickPath" Height="26" IsReadOnly="True" VerticalContentAlignment="Center" Margin="0,0,8,0"
                     ToolTip="Path to magick.exe (detected automatically or set manually via Browse)."/>
            <StackPanel Grid.Row="3" Grid.Column="2" Orientation="Horizontal">
                <Button Name="ButtonBrowseMagick" Content="Browse..." Padding="10,4" Margin="0,0,6,0"/>
                <Button Name="ButtonDownloadMagick" Content="Get IM7" Padding="8,4" ToolTip="Open official ImageMagick 7 Windows download page."/>
            </StackPanel>
        </Grid>
    </Border>

    <!-- Tool Tabs -->
    <TabControl Grid.Row="1" Name="ControlTools" Margin="0,0,0,14">
        <TabItem Header="Resize">
            <StackPanel Margin="14">
                <TextBlock Text="Resize images to a target width and height (in pixels). Supports PNG, JPG, ICO, WebP, and AVIF." TextWrapping="Wrap" Margin="0,0,0,14"/>
                <WrapPanel VerticalAlignment="Center" Margin="0,0,0,12">
                    <TextBlock Text="Width:" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <TextBox Name="BoxResizeWidth" Width="75" Height="26" Margin="0,0,18,0" Text="600"/>
                    <TextBlock Text="Height:" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <TextBox Name="BoxResizeHeight" Width="75" Height="26" Text="900"/>
                </WrapPanel>
                <StackPanel Orientation="Horizontal">
                    <CheckBox Name="CbKeepAspect" IsChecked="True" Content="Keep Aspect Ratio" Margin="0,0,20,0"/>
                    <CheckBox Name="CbResizeShrink" IsChecked="True" Content="Only Shrink (never upscale)"/>
                </StackPanel>
            </StackPanel>
        </TabItem>

        <TabItem Header="Resize &amp; Crop">
            <StackPanel Margin="14">
                <TextBlock Text="Proportionally resize and crop images to exact pixel dimensions in a single pass, preserving transparency." TextWrapping="Wrap" Margin="0,0,0,14"/>
                <WrapPanel VerticalAlignment="Center" Margin="0,0,0,12">
                    <TextBlock Text="Width:" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <TextBox Name="BoxCropWidth" Width="70" Height="26" Margin="0,0,14,0" Text="600"/>
                    <TextBlock Text="Height:" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <TextBox Name="BoxCropHeight" Width="70" Height="26" Margin="0,0,14,0" Text="900"/>
                    <TextBlock Text="Gravity:" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <ComboBox Name="CbCropGravity" Width="115" Height="26" SelectedIndex="0">
                        <ComboBoxItem Content="Center"/>
                        <ComboBoxItem Content="North"/>
                        <ComboBoxItem Content="South"/>
                        <ComboBoxItem Content="East"/>
                        <ComboBoxItem Content="West"/>
                        <ComboBoxItem Content="NorthWest"/>
                        <ComboBoxItem Content="NorthEast"/>
                        <ComboBoxItem Content="SouthWest"/>
                        <ComboBoxItem Content="SouthEast"/>
                    </ComboBox>
                </WrapPanel>
                <CheckBox Name="CbCropShrink" IsChecked="True" Content="Only Shrink (skip images smaller than target)"/>
            </StackPanel>
        </TabItem>

        <TabItem Header="Trim">
            <StackPanel Margin="14">
                <TextBlock Text="Trim solid or transparent borders from all edges of each image and reset the virtual canvas (+repage)." TextWrapping="Wrap" Margin="0,0,0,14"/>
                <CheckBox Name="CbTrimTrans" IsChecked="True" Content="Only Trim Transparent Borders"/>
            </StackPanel>
        </TabItem>

        <TabItem Header="Flip">
            <StackPanel Margin="14">
                <TextBlock Text="Mirror selected images horizontally along the vertical axis. Original images are backed up so you can revert later." TextWrapping="Wrap"/>
            </StackPanel>
        </TabItem>

        <TabItem Header="Fade">
            <StackPanel Margin="14">
                <TextBlock Text="Softly fade image edges to transparent. Enter a whole-number fade radius in pixels (greater than 0)." TextWrapping="Wrap" Margin="0,0,0,14"/>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="Fade Radius (px):" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBox Name="BoxFadeEdges" Width="75" Height="26" Text="20"/>
                </StackPanel>
            </StackPanel>
        </TabItem>

        <TabItem Header="Grayscale">
            <StackPanel Margin="14">
                <TextBlock Text="Convert selected images to Rec709 luminance grayscale. Original color images are backed up so you can revert later." TextWrapping="Wrap"/>
            </StackPanel>
        </TabItem>

        <TabItem Header="Colorshift">
            <StackPanel Margin="14">
                <TextBlock Text="Rotate image hue by an angle between 0 and 360 degrees. Original images are backed up so you can revert later." TextWrapping="Wrap" Margin="0,0,0,14"/>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="Hue Shift (0–360°):" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBox Name="BoxColorShift" Width="75" Height="26" Text="90"/>
                </StackPanel>
            </StackPanel>
        </TabItem>

        <TabItem Header="Invert">
            <StackPanel Margin="14">
                <TextBlock Text="Invert the RGB color channels of selected images while preserving alpha transparency. Original images are backed up so you can revert later." TextWrapping="Wrap"/>
            </StackPanel>
        </TabItem>

        <TabItem Header="Optimize / WebP">
            <StackPanel Margin="14">
                <TextBlock Text="Shrink Playnite's media cache by compressing images or converting Covers, Backgrounds, and Icons to WebP (Logos stay PNG for ExtraMetadata compatibility)." TextWrapping="Wrap" Margin="0,0,0,12"/>
                <WrapPanel VerticalAlignment="Center" Margin="0,0,0,10">
                    <TextBlock Text="Format:" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <ComboBox Name="CbOptFormat" Width="245" Height="26" SelectedIndex="0" Margin="0,0,16,0">
                        <ComboBoxItem Content="Convert to WebP (Recommended)"/>
                        <ComboBoxItem Content="Keep Original Format"/>
                    </ComboBox>
                    <TextBlock Text="Quality:" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <ComboBox Name="CbOptQuality" Width="135" Height="26" SelectedIndex="1">
                        <ComboBoxItem Content="75% (Compact)" Tag="75"/>
                        <ComboBoxItem Content="85% (Balanced)" Tag="85"/>
                        <ComboBoxItem Content="90% (High)" Tag="90"/>
                        <ComboBoxItem Content="95% (Near-Lossless)" Tag="95"/>
                        <ComboBoxItem Content="Lossless" Tag="lossless"/>
                    </ComboBox>
                </WrapPanel>
                <StackPanel Orientation="Horizontal">
                    <CheckBox Name="CbOptStrip" IsChecked="True" Content="Strip EXIF / Metadata" Margin="0,0,20,0"/>
                    <CheckBox Name="CbOptSkipLarger" IsChecked="True" Content="Skip if output is larger"/>
                </StackPanel>
            </StackPanel>
        </TabItem>
    </TabControl>

    <!-- Action Bar -->
    <DockPanel Grid.Row="2" LastChildFill="False">
        <Button Name="ButtonDelBackup" Content="Delete Backups" Padding="14,7" DockPanel.Dock="Left"/>
        <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
            <Button Name="ButtonRevertImages" Content="Revert Images" Padding="14,7" Margin="0,0,10,0"/>
            <Button Name="ButtonProcessImages" Content="Process Images" Padding="16,7" IsDefault="True"/>
        </StackPanel>
    </DockPanel>
</Grid>
"@

    $xmlReader = [System.Xml.XmlNodeReader]::New($Xaml)
    $xmlForm = [Windows.Markup.XamlReader]::Load($xmlReader)

    $cbQuickPreset = $xmlForm.FindName("CbQuickPreset")
    $cbGameSelection = $xmlForm.FindName("CbGameSelection")
    $cbMediaType = $xmlForm.FindName("CbMediaType")
    $cbNoBackup = $xmlForm.FindName("CbNoBackup")
    $textBackupInfo = $xmlForm.FindName("TextBackupInfo")
    $boxMagickPath = $xmlForm.FindName("BoxMagickPath")
    $buttonBrowseMagick = $xmlForm.FindName("ButtonBrowseMagick")
    $buttonDownloadMagick = $xmlForm.FindName("ButtonDownloadMagick")
    $controlTools = $xmlForm.FindName("ControlTools")
    $boxResizeWidth = $xmlForm.FindName("BoxResizeWidth")
    $boxResizeHeight = $xmlForm.FindName("BoxResizeHeight")
    $cbKeepAspect = $xmlForm.FindName("CbKeepAspect")
    $cbResizeShrink = $xmlForm.FindName("CbResizeShrink")
    $boxCropWidth = $xmlForm.FindName("BoxCropWidth")
    $boxCropHeight = $xmlForm.FindName("BoxCropHeight")
    $cbCropGravity = $xmlForm.FindName("CbCropGravity")
    $cbCropShrink = $xmlForm.FindName("CbCropShrink")
    $cbTrimTrans = $xmlForm.FindName("CbTrimTrans")
    $boxFadeEdges = $xmlForm.FindName("BoxFadeEdges")
    $boxColorShift = $xmlForm.FindName("BoxColorShift")
    $cbOptFormat = $xmlForm.FindName("CbOptFormat")
    $cbOptQuality = $xmlForm.FindName("CbOptQuality")
    $cbOptStrip = $xmlForm.FindName("CbOptStrip")
    $cbOptSkipLarger = $xmlForm.FindName("CbOptSkipLarger")
    $buttonProcessImages = $xmlForm.FindName("ButtonProcessImages")
    $buttonRevertImages = $xmlForm.FindName("ButtonRevertImages")
    $buttonDelBackup = $xmlForm.FindName("ButtonDelBackup")

    $updateBackupLabel = {
        $stats = Get-BackupStats
        $textBackupInfo.Text = if ($stats.Count -gt 0) { "Backups: $($stats.Count) ($($stats.SizeMB) MB)" } else { "Backups: 0" }
    }
    & $updateBackupLabel

    $updateMagickDisplay = {
        $detected = Resolve-MagickExecutable -NoPrompt
        if ($detected) {
            $boxMagickPath.Text = $detected
        } else {
            $boxMagickPath.Text = "Not found — click Browse... to select magick.exe"
        }
    }
    & $updateMagickDisplay

    $buttonBrowseMagick.Add_Click({
        $selected = $PlayniteApi.Dialogs.SelectFile("ImageMagick|magick.exe")
        if ([string]::IsNullOrWhiteSpace($selected)) { return }
        $selected = $selected.Trim()
        if (([System.IO.Path]::GetFileName($selected) -ine "magick.exe") -or (-not [System.IO.File]::Exists($selected)))
        {
            $PlayniteApi.Dialogs.ShowErrorMessage("Please select a valid magick.exe file.", "Game Media Processor Reforged")
            return
        }
        [System.IO.Directory]::CreateDirectory($CurrentExtensionDataPath) | Out-Null
        $cfgPath = Join-Path $CurrentExtensionDataPath "ConfigMagicPath.ini"
        [System.IO.File]::WriteAllText($cfgPath, $selected, [System.Text.Encoding]::UTF8)
        & $updateMagickDisplay
    })

    $buttonDownloadMagick.Add_Click({
        Start-Process "https://imagemagick.org/script/download.php#windows"
    })

    $cbQuickPreset.Add_SelectionChanged({
        $item = $cbQuickPreset.SelectedItem
        if (-not $item -or -not $item.Tag) { return }
        switch ([string]$item.Tag)
        {
            "webp_covers" {
                $cbMediaType.SelectedIndex = 0
                $controlTools.SelectedIndex = 8
                $cbOptFormat.SelectedIndex = 0
                $cbOptQuality.SelectedIndex = 1
                $cbOptStrip.IsChecked = $true
                $cbOptSkipLarger.IsChecked = $true
            }
            "webp_backgrounds" {
                $cbMediaType.SelectedIndex = 1
                $controlTools.SelectedIndex = 8
                $cbOptFormat.SelectedIndex = 0
                $cbOptQuality.SelectedIndex = 1
                $cbOptStrip.IsChecked = $true
                $cbOptSkipLarger.IsChecked = $true
            }
            "cover_600x900" {
                $cbMediaType.SelectedIndex = 0
                $controlTools.SelectedIndex = 1
                $boxCropWidth.Text = "600"
                $boxCropHeight.Text = "900"
                $cbCropGravity.SelectedIndex = 0
                $cbCropShrink.IsChecked = $true
            }
            "bg_1920x1080" {
                $cbMediaType.SelectedIndex = 1
                $controlTools.SelectedIndex = 1
                $boxCropWidth.Text = "1920"
                $boxCropHeight.Text = "1080"
                $cbCropGravity.SelectedIndex = 0
                $cbCropShrink.IsChecked = $true
            }
            "icon_256" {
                $cbMediaType.SelectedIndex = 2
                $controlTools.SelectedIndex = 0
                $boxResizeWidth.Text = "256"
                $boxResizeHeight.Text = "256"
                $cbKeepAspect.IsChecked = $true
                $cbResizeShrink.IsChecked = $true
            }
            "logo_trim" {
                $cbMediaType.SelectedIndex = 3
                $controlTools.SelectedIndex = 2
                $cbTrimTrans.IsChecked = $true
            }
        }
    })

    $getSelectedGames = {
        if ($cbGameSelection.SelectedIndex -eq 0) { return @($PlayniteApi.Database.Games) }
        return @($PlayniteApi.MainView.SelectedGames)
    }

    $getMediaType = {
        switch ($cbMediaType.SelectedIndex)
        {
            0 { "Cover" }
            1 { "Background" }
            2 { "Icon" }
            3 { "Logo" }
            default { "Cover" }
        }
    }

    $toolNames = @("Resize", "ResizeCrop", "Trim", "Flip", "Fade", "Grayscale", "Colorshift", "Invert", "Optimize")

    $buttonProcessImages.Add_Click({
        $games = & $getSelectedGames
        $mediaType = & $getMediaType
        $toolIdx = $controlTools.SelectedIndex
        $operation = $toolNames[$toolIdx]
        $skipBackup = [bool]$cbNoBackup.IsChecked
        $options = @{ SkipBackup = $skipBackup }
        $tagName = ""

        switch ($operation)
        {
            "Resize" {
                $wText = $boxResizeWidth.Text.Trim()
                $hText = $boxResizeHeight.Text.Trim()
                if (-not ($wText -match "^\d+$" -and $hText -match "^\d+$" -and [int]$wText -gt 0 -and [int]$hText -gt 0))
                {
                    $PlayniteApi.Dialogs.ShowMessage("Please enter positive whole numbers for Width and Height.", "Game Media Processor Reforged")
                    return
                }
                $options.Width = [int]$wText
                $options.Height = [int]$hText
                $options.KeepAspect = [bool]$cbKeepAspect.IsChecked
                $options.OnlyShrink = [bool]$cbResizeShrink.IsChecked
                $tagName = "Resize: $mediaType $($options.Width)x$($options.Height)"
            }
            "ResizeCrop" {
                $wText = $boxCropWidth.Text.Trim()
                $hText = $boxCropHeight.Text.Trim()
                if (-not ($wText -match "^\d+$" -and $hText -match "^\d+$" -and [int]$wText -gt 0 -and [int]$hText -gt 0))
                {
                    $PlayniteApi.Dialogs.ShowMessage("Please enter positive whole numbers for Width and Height.", "Game Media Processor Reforged")
                    return
                }
                $gravity = if ($cbCropGravity.SelectedItem) { [string]$cbCropGravity.SelectedItem.Content } else { "Center" }
                $options.Width = [int]$wText
                $options.Height = [int]$hText
                $options.Gravity = $gravity
                $options.OnlyShrink = [bool]$cbCropShrink.IsChecked
                $tagName = "Resize & Crop: $mediaType $($options.Width)x$($options.Height)"
            }
            "Trim" {
                $options.OnlyTransparent = [bool]$cbTrimTrans.IsChecked
                $tagName = "Trim: $mediaType"
            }
            "Flip" {
                $tagName = "Flip: $mediaType"
            }
            "Fade" {
                $fText = $boxFadeEdges.Text.Trim()
                if (-not ($fText -match "^\d+$" -and [int]$fText -gt 0))
                {
                    $PlayniteApi.Dialogs.ShowMessage("Please enter a whole number greater than 0 for Fade Radius.", "Game Media Processor Reforged")
                    return
                }
                $options.FadeLevel = [int]$fText
                $tagName = "Fade: $mediaType $($options.FadeLevel)px"
            }
            "Grayscale" {
                $tagName = "Grayscale: $mediaType"
            }
            "Colorshift" {
                $rawShift = $boxColorShift.Text.Trim().Replace(",", ".")
                $degrees = 0.0
                $parsed = [double]::TryParse(
                    $rawShift,
                    [System.Globalization.NumberStyles]::Float,
                    [System.Globalization.CultureInfo]::InvariantCulture,
                    [ref]$degrees
                )
                if (-not $parsed -or $degrees -lt 0 -or $degrees -gt 360)
                {
                    $PlayniteApi.Dialogs.ShowMessage("Please enter a valid Hue Shift angle between 0 and 360.", "Game Media Processor Reforged")
                    return
                }
                $colorAngle = if ($degrees -lt 180) { (($degrees * 100.0) / 180.0) + 100.0 } else { (($degrees * 100.0) / 180.0) - 100.0 }
                $options.ColorAngle = [math]::Round($colorAngle, 2)
                $tagName = "Colorshift: $mediaType $([math]::Round($degrees, 1))deg"
            }
            "Invert" {
                $tagName = "Invert: $mediaType"
            }
            "Optimize" {
                $qualTag = if ($cbOptQuality.SelectedItem) { [string]$cbOptQuality.SelectedItem.Tag } else { "85" }
                $isLossless = ($qualTag -eq "lossless")
                $options.ConvertToWebP = ($cbOptFormat.SelectedIndex -eq 0)
                $options.Lossless = $isLossless
                $options.Quality = if ($isLossless) { 100 } else { [int]$qualTag }
                $options.StripMetadata = [bool]$cbOptStrip.IsChecked
                $options.SkipIfLarger = [bool]$cbOptSkipLarger.IsChecked
                $fmtLabel = if ($options.ConvertToWebP) { "WebP" } else { "Recompress" }
                $tagName = "Optimize ($fmtLabel): $mediaType"
            }
        }

        Invoke-GameMediaProcessor -Games $games -MediaType $mediaType -Operation $operation -TagName $tagName -Options $options
        & $updateBackupLabel
    })

    $buttonRevertImages.Add_Click({
        $games = & $getSelectedGames
        $mediaType = & $getMediaType
        $operation = $toolNames[$controlTools.SelectedIndex]

        Invoke-RevertImages -Games $games -MediaType $mediaType -Operation $operation
        & $updateBackupLabel
    })

    $buttonDelBackup.Add_Click({
        $stats = Get-BackupStats
        if ($stats.Count -eq 0)
        {
            $PlayniteApi.Dialogs.ShowMessage("There are no backed-up images in your ExtensionsData folder.", "Game Media Processor Reforged")
            return
        }

        $choice = $PlayniteApi.Dialogs.ShowMessage(
            "This will permanently delete $($stats.Count) backup image(s) ($($stats.SizeMB) MB).`n`nThis action cannot be undone. Continue?",
            "Game Media Processor Reforged",
            [System.Windows.MessageBoxButton]::YesNo
        )

        if ($choice -eq [System.Windows.MessageBoxResult]::Yes)
        {
            try
            {
                [System.IO.Directory]::Delete($stats.Root, $true)
                $PlayniteApi.Dialogs.ShowMessage("Deleted $($stats.Count) backup file(s) ($($stats.SizeMB) MB).", "Game Media Processor Reforged")
            }
            catch
            {
                $__logger.Error("Game Media Processor Reforged - Failed to delete backups: $($_.Exception.Message)")
                $PlayniteApi.Dialogs.ShowErrorMessage("Could not delete all backup files: $($_.Exception.Message)", "Game Media Processor Reforged")
            }
            & $updateBackupLabel
        }
    })

    $windowOptions = New-Object Playnite.SDK.WindowCreationOptions
    $windowOptions.ShowCloseButton = $true
    $windowOptions.ShowMaximizeButton = $false
    $windowOptions.ShowMinimizeButton = $false

    $window = $PlayniteApi.Dialogs.CreateWindow($windowOptions)
    $window.Content = $xmlForm
    $window.Width = 660
    $window.Height = 500
    $window.Title = "Game Media Processor Reforged"
    $window.Owner = $PlayniteApi.Dialogs.GetCurrentAppWindow()
    $window.WindowStartupLocation = "CenterOwner"

    $__logger.Info("Game Media Processor Reforged - Opening window.")
    $window.ShowDialog() | Out-Null
    $__logger.Info("Game Media Processor Reforged - Window closed.")
}
