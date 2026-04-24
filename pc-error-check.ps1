# PC Error Check Script
# Checks Windows system for common errors and issues

param(
    [switch]$Detailed,
    [switch]$Export
)

function Write-Header {
    param([string]$Text)
    Write-Host "`n$('=' * 60)" -ForegroundColor Cyan
    Write-Host $Text -ForegroundColor Cyan
    Write-Host "$('=' * 60)`n" -ForegroundColor Cyan
}

function Write-StatusLine {
    param(
        [string]$Status,
        [string]$Value,
        [ValidateSet('OK', 'Warning', 'Error', 'Info')]
        [string]$Level = 'Info'
    )

    $color = @{
        'OK'      = 'Green'
        'Warning' = 'Yellow'
        'Error'   = 'Red'
        'Info'    = 'White'
    }

    Write-Host $Status -ForegroundColor $color[$Level] -NoNewline
    Write-Host ": $Value"
}

# Check if running as admin
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "⚠ Warning: Some checks require administrator privileges. Consider running as admin for complete results." -ForegroundColor Yellow
}

$results = @()

# 1. DISK SPACE CHECK
Write-Header "1. DISK SPACE"
$disks = Get-Volume | Where-Object { $_.DriveLetter }
foreach ($disk in $disks) {
    $used = $disk.Size - $disk.SizeRemaining
    $percentUsed = [math]::Round(($used / $disk.Size) * 100, 2)
    $status = if ($percentUsed -gt 90) { 'Error' } elseif ($percentUsed -gt 75) { 'Warning' } else { 'OK' }

    Write-StatusLine "Drive $($disk.DriveLetter): " "$percentUsed% used ($([math]::Round($disk.SizeRemaining / 1GB, 2)) GB free)" $status
    $results += @{ Check = "Disk $($disk.DriveLetter)"; Status = $status; Details = "$percentUsed% used" }
}

# 2. MEMORY CHECK
Write-Header "2. MEMORY"
$memory = Get-CimInstance Win32_OperatingSystem
$totalMem = [math]::Round($memory.TotalVisibleMemorySize / 1MB, 2)
$freeMem = [math]::Round($memory.FreePhysicalMemory / 1MB, 2)
$usedMem = $totalMem - $freeMem
$memPercent = [math]::Round(($usedMem / $totalMem) * 100, 2)
$memStatus = if ($memPercent -gt 90) { 'Error' } elseif ($memPercent -gt 80) { 'Warning' } else { 'OK' }

Write-StatusLine "Total Memory" "$totalMem GB" 'Info'
Write-StatusLine "Used Memory" "$usedMem GB ($memPercent%)" $memStatus
Write-StatusLine "Free Memory" "$freeMem GB" $memStatus
$results += @{ Check = "Memory"; Status = $memStatus; Details = "$memPercent% used" }

# 3. SYSTEM EVENT LOG ERRORS (Last 24 hours)
Write-Header "3. SYSTEM EVENT LOG ERRORS (Last 24 hours)"
$errorCount = 0
$warningCount = 0

try {
    $yesterday = (Get-Date).AddHours(-24)
    $errors = Get-EventLog -LogName System -EntryType Error -After $yesterday | Measure-Object
    $warnings = Get-EventLog -LogName System -EntryType Warning -After $yesterday | Measure-Object

    $errorCount = $errors.Count
    $warningCount = $warnings.Count

    $eventStatus = if ($errorCount -gt 10) { 'Error' } elseif ($errorCount -gt 0) { 'Warning' } else { 'OK' }

    Write-StatusLine "Critical Errors" $errorCount $eventStatus
    Write-StatusLine "Warnings" $warningCount 'Warning'
    $results += @{ Check = "System Errors"; Status = $eventStatus; Details = "$errorCount errors, $warningCount warnings" }
} catch {
    Write-StatusLine "System Log Check" "Could not access event log" 'Error'
    $results += @{ Check = "System Errors"; Status = 'Error'; Details = "Access denied" }
}

# 4. APPLICATION ERRORS
Write-Header "4. APPLICATION ERRORS (Last 24 hours)"
try {
    $yesterday = (Get-Date).AddHours(-24)
    $appErrors = Get-EventLog -LogName Application -EntryType Error -After $yesterday | Measure-Object
    $appErrorCount = $appErrors.Count

    $appStatus = if ($appErrorCount -gt 5) { 'Error' } elseif ($appErrorCount -gt 0) { 'Warning' } else { 'OK' }

    Write-StatusLine "Application Errors" $appErrorCount $appStatus
    $results += @{ Check = "Application Errors"; Status = $appStatus; Details = "$appErrorCount errors" }
} catch {
    Write-StatusLine "Application Log Check" "Could not access event log" 'Error'
    $results += @{ Check = "Application Errors"; Status = 'Error'; Details = "Access denied" }
}

# 5. WINDOWS UPDATE STATUS
Write-Header "5. WINDOWS UPDATE STATUS"
try {
    $updateSession = New-Object -ComObject Microsoft.Update.Session
    $updateSearcher = $updateSession.CreateupdateSearcher()
    $searchResult = $updateSearcher.Search("IsInstalled=0")
    $pendingUpdates = $searchResult.Updates.Count

    $updateStatus = if ($pendingUpdates -gt 0) { 'Warning' } else { 'OK' }

    Write-StatusLine "Pending Updates" $pendingUpdates $updateStatus
    $results += @{ Check = "Windows Updates"; Status = $updateStatus; Details = "$pendingUpdates updates pending" }
} catch {
    Write-StatusLine "Windows Update Check" "Could not check updates" 'Warning'
    $results += @{ Check = "Windows Updates"; Status = 'Warning'; Details = "Could not check" }
}

# 6. WINDOWS DEFENDER STATUS
Write-Header "6. WINDOWS DEFENDER"
try {
    $defender = Get-MpComputerStatus -ErrorAction SilentlyContinue
    if ($defender) {
        $defenderStatus = if ($defender.AntivirusEnabled) { 'OK' } else { 'Error' }
        Write-StatusLine "Antivirus Enabled" $defender.AntivirusEnabled $defenderStatus
        Write-StatusLine "Real-time Protection" $defender.RealTimeProtectionEnabled $defenderStatus
        $lastScanTime = $defender.QuickScanTime
        Write-StatusLine "Last Quick Scan" $lastScanTime 'Info'
        $results += @{ Check = "Windows Defender"; Status = $defenderStatus; Details = "Enabled: $(if($defender.AntivirusEnabled) { 'Yes' } else { 'No' })" }
    }
} catch {
    Write-StatusLine "Windows Defender Status" "Could not access" 'Warning'
    $results += @{ Check = "Windows Defender"; Status = 'Warning'; Details = "Could not access" }
}

# 7. NETWORK CONNECTIVITY
Write-Header "7. NETWORK CONNECTIVITY"
$ipConfig = Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.NetProfile }
$networkStatus = if ($ipConfig) { 'OK' } else { 'Error' }

Write-StatusLine "Network Connection" $(if ($ipConfig) { 'Connected' } else { 'Disconnected' }) $networkStatus

try {
    $pingResult = Test-Connection -ComputerName 8.8.8.8 -Count 1 -Quiet
    $internetStatus = if ($pingResult) { 'OK' } else { 'Error' }
    Write-StatusLine "Internet Connectivity" $(if ($pingResult) { 'Reachable' } else { 'Unreachable' }) $internetStatus
    $results += @{ Check = "Internet"; Status = $internetStatus; Details = "Google DNS: $(if($pingResult) { 'OK' } else { 'Failed' })" }
} catch {
    Write-StatusLine "Internet Connectivity" "Could not test" 'Warning'
}

# 8. DISK HEALTH CHECK (if available)
Write-Header "8. DISK HEALTH (S.M.A.R.T.)"
try {
    $smartStatus = Get-PhysicalDisk -ErrorAction SilentlyContinue
    if ($smartStatus) {
        foreach ($disk in $smartStatus) {
            $health = $disk.HealthStatus
            $healthColor = if ($health -eq 'Healthy') { 'OK' } else { 'Error' }
            Write-StatusLine "Disk $($disk.FriendlyName)" $health $healthColor
            $results += @{ Check = "Disk Health: $($disk.FriendlyName)"; Status = $healthColor; Details = $health }
        }
    }
} catch {
    Write-Host "S.M.A.R.T. check not available" -ForegroundColor Yellow
}

# 9. SERVICES CHECK
Write-Header "9. CRITICAL SERVICES"
$criticalServices = @('WinDefend', 'wuauserv', 'BITS', 'Dnscache', 'RpcSs')
foreach ($service in $criticalServices) {
    try {
        $svc = Get-Service -Name $service -ErrorAction SilentlyContinue
        if ($svc) {
            $svcStatus = if ($svc.Status -eq 'Running') { 'OK' } else { 'Error' }
            Write-StatusLine "Service: $service" $svc.Status $svcStatus
            $results += @{ Check = "Service: $service"; Status = $svcStatus; Details = $svc.Status }
        }
    } catch {
        Write-StatusLine "Service: $service" "Not found" 'Warning'
        $results += @{ Check = "Service: $service"; Status = 'Warning'; Details = "Not found" }
    }
}

# 10. STARTUP PROGRAMS
Write-Header "10. STARTUP PROGRAMS"
try {
    $startupPrograms = Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue
    $startupCount = ($startupPrograms | Measure-Object).Count
    Write-StatusLine "Programs in Startup" $startupCount 'Info'
    if ($Detailed -and $startupPrograms) {
        $startupPrograms | Select-Object -First 10 | ForEach-Object { Write-Host "  - $($_.Name)" }
    }
} catch {
    Write-StatusLine "Startup Programs" "Could not enumerate" 'Warning'
}

# SUMMARY
Write-Header "SUMMARY"
$errors = ($results | Where-Object { $_.Status -eq 'Error' }).Count
$warnings = ($results | Where-Object { $_.Status -eq 'Warning' }).Count
$healthy = ($results | Where-Object { $_.Status -eq 'OK' }).Count

Write-Host "Checks Completed: $($results.Count)" -ForegroundColor Cyan
Write-StatusLine "✓ Healthy" $healthy 'OK'
Write-StatusLine "⚠ Warnings" $warnings 'Warning'
Write-StatusLine "✗ Errors" $errors 'Error'

if ($errors -eq 0 -and $warnings -eq 0) {
    Write-Host "`n✓ Your PC is in good condition!" -ForegroundColor Green
} elseif ($errors -eq 0) {
    Write-Host "`n⚠ Your PC has some warnings that should be addressed." -ForegroundColor Yellow
} else {
    Write-Host "`n✗ Your PC has errors that need attention!" -ForegroundColor Red
}

# Export results if requested
if ($Export) {
    $timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
    $filename = "pc-error-report_$timestamp.csv"
    $results | Export-Csv -Path $filename -NoTypeInformation
    Write-Host "`n✓ Report exported to: $filename" -ForegroundColor Green
}

Write-Host ""
