param(
    [ValidatePattern('^COM[1-9][0-9]*$')]
    [string]$PortName,

    [switch]$SmokeOnly,

    [switch]$Diagnostic,

    [switch]$LoadSram,

    [switch]$ExpectColdBoot,

    [ValidateRange(10, 600)]
    [int]$ButtonWaitSeconds = 120
)

$ErrorActionPreference = 'Stop'

if (($LoadSram -and $Diagnostic) -or ($ExpectColdBoot -and ($LoadSram -or $Diagnostic))) {
    throw 'Choose one of -LoadSram, -Diagnostic, or -ExpectColdBoot.'
}

if (!$PortName) {
    $portNames = @([System.IO.Ports.SerialPort]::GetPortNames())
    if ($portNames.Count -ne 1) {
        throw "Specify the board port with -PortName COM9 (substitute its listed port). Available ports: $($portNames -join ', ')"
    }
    $PortName = $portNames[0]
}

if ($LoadSram) {
    $programmer = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\programmer_cli.exe'
    $bitstream = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'impl\pnr\SmartRoom.fs')).Path
    $logFolder = Join-Path $PSScriptRoot 'build'
    New-Item -ItemType Directory -Force $logFolder | Out-Null
    Write-Host 'Checking the connected Tang Nano 9K before loading SmartRoom.'
    $scan = & $programmer --scan --cable-index 4 --channel 0 --output (Join-Path $logFolder 'gowin-scan.txt')
    $scanText = $scan -join "`n"
    if ($LASTEXITCODE -ne 0 -or $scanText -notmatch '0x1100481B' -or $scanText -notmatch '(?m)^\s*1 device\(s\) found!') {
        $scan | Write-Host
        throw 'Gowin did not find exactly one Tang Nano 9K FPGA. Check the USB cable and close any open serial terminal.'
    }
    Write-Host 'Loading SmartRoom.fs into temporary SRAM.'
    $programLog = Join-Path $logFolder 'gowin-sram-program.txt'
    $programResult = & $programmer --device GW1NR-9C --operation_index 2 --fsFile $bitstream --cable-index 4 --channel 0 --output $programLog
    if ($LASTEXITCODE -ne 0 -or ($programResult -join "`n") -notmatch '(?m)^\s*Finished\.') {
        $programResult | Select-Object -Last 8 | Write-Host
        throw "SRAM load failed. Gowin output is in $programLog."
    }
    Write-Host 'SRAM load succeeded.'
}

$port = [System.IO.Ports.SerialPort]::new($PortName, 115200, 'None', 8, 'One')
$port.Handshake = 'None'
$port.ReadTimeout = 450
$port.WriteTimeout = 450
$total = if ($SmokeOnly) { 4 } else { 7 }
$passed = 0

function Read-BoardStatus([string]$Commands = '') {
    $port.Write($Commands + '?')
    try {
        $status = [char]$port.ReadByte()
    } catch {
        if ($_.Exception.GetBaseException() -is [System.TimeoutException]) {
            throw "No UART reply on $PortName. Check that SmartRoom is still running and that $PortName is the board's serial port."
        }
        throw
    }
    if ($status -cnotin @([char]'W', [char]'R', [char]'X', [char]'E')) {
        throw ('Unexpected UART byte 0x{0:X2} from {1}.' -f [int]$status, $PortName)
    }
    return [string]$status
}

function Assert-Status([string]$Expected, [string]$Commands = '') {
    $actual = Read-BoardStatus $Commands
    if ($actual -cne $Expected) {
        throw "Expected status $Expected, received $actual."
    }
}

function Wait-ForStatus([string]$Expected, [string]$Commands, [int]$Seconds) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        $actual = Read-BoardStatus $Commands
        if ($actual -ceq $Expected) { return }
        Start-Sleep -Milliseconds 200
    } while ($timer.Elapsed.TotalSeconds -lt $Seconds)
    throw "Timed out waiting for status $Expected. Last status was $actual."
}

try {
    try {
        $port.Open()
    } catch {
        throw "Couldn't open $PortName. Close any serial terminal or other copy of this test and try again. $($_.Exception.GetBaseException().Message)"
    }
    Write-Host "Testing SmartRoom on $PortName at 115200 baud. Leave S1 released until prompted."
    Start-Sleep -Milliseconds 100
    $port.DiscardInBuffer()

    if ($Diagnostic) {
        Write-Host 'Sending H for three seconds and listening for the diagnostic board.'
        $codes = @()
        for ($sample = 0; $sample -lt 15; $sample++) {
            $port.Write('H')
            Start-Sleep -Milliseconds 200
            $codes += $port.ReadExisting().ToCharArray()
        }
        $validCodes = @($codes | Where-Object { $_ -cin @([char]'A', [char]'B', [char]'C', [char]'D') })
        if ($validCodes.Count -eq 0) {
            throw "No diagnostic A/B/C/D bytes received on $PortName. If diagnostic LED1 lit, the FPGA received H and the missing path is from the FPGA to the PC."
        }
        Write-Host "Diagnostic UART bytes: $($validCodes -join '')"
        Write-Host 'A = no button, B = FPGA pin 4, C = FPGA pin 3, D = both. LED1 stays lit if the FPGA received H.'
        return
    }

    # Clear prior button latches so a rerun can start from a known state.
    $initial = Read-BoardStatus
    if ($ExpectColdBoot -and $initial -cne 'W') {
        throw "Expected cold startup status W before sending a heartbeat. Received $initial."
    }
    if ($initial -cin @('X', 'E')) {
        Write-Host 'Clearing the previous test latch. Release S1.'
        Wait-ForStatus R HC 8
    }
    Write-Host "[PASS $((++$passed))/$total] USB UART returned a valid SmartRoom status ($initial)."

    Assert-Status R H
    Write-Host "[PASS $((++$passed))/$total] Heartbeat accepted. R means ready."

    # Send one final heartbeat and then poll with '?' alone. Keep the
    # previous ready sample to bracket when the FPGA watchdog expired.
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $port.Write('H')
    $lastReady = 0.0
    do {
        $status = Read-BoardStatus
        $elapsed = $timer.Elapsed.TotalSeconds
        if ($status -ceq 'W') { break }
        if ($status -cne 'R') { throw "Unexpected status $status during watchdog test. Leave S1 released." }
        $lastReady = $elapsed
        Start-Sleep -Milliseconds 100
    } while ($elapsed -lt 3.2)
    if ($status -cne 'W' -or $elapsed -lt 1.8 -or $lastReady -gt 2.2) {
        throw ('Expected a watchdog timeout around 2 seconds. Last ready {0:F2}s, final status {1} at {2:F2}s.' -f $lastReady, $status, $elapsed)
    }
    Write-Host ('[PASS {0}/{1}] Watchdog expired between {2:F2} and {3:F2} seconds. W means heartbeat missing.' -f (++$passed), $total, $lastReady, $elapsed)

    Assert-Status R H
    Write-Host "[PASS $((++$passed))/$total] A fresh heartbeat restored ready."

    if (!$SmokeOnly) {
        Write-Host 'ACTION 1: Tap the button marked S1 briefly, then let go.'
        Wait-ForStatus X H $ButtonWaitSeconds
        Start-Sleep -Milliseconds 650
        Assert-Status X H
        Write-Host "[PASS $((++$passed))/$total] Exit latched. X means exit."
        Wait-ForStatus R HC 10

        Write-Host 'ACTION 2: Hold S1 for about 2 seconds, then let go.'
        Wait-ForStatus E H $ButtonWaitSeconds
        Start-Sleep -Milliseconds 2300
        Assert-Status E C
        Assert-Status E H
        Write-Host "[PASS $((++$passed))/$total] Emergency stayed latched through timeout, stale clear, and heartbeat recovery."

        Wait-ForStatus R HC 10
        Write-Host "[PASS $((++$passed))/$total] Clear with a fresh heartbeat restored ready after release."
    }
} finally {
    $port.Dispose()
    if ($passed -eq $total) {
        Write-Host "Complete: $passed/$total checks passed. The port is closed. LED2 should return after about two seconds."
    }
}
