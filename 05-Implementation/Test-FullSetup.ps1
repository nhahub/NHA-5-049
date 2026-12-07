<#
  Test-FullSetup.ps1
  ------------------
  Tests UKTrainRides_Full_Setup.sql on a SEPARATE database (UKTrainRides_Test),
  then compares it with your real database (UKTrainRides) and writes test_report.txt.

  It NEVER changes your real database. It only:
    1) backs it up (safety),
    2) reads from it to compare numbers.

  HOW TO RUN (PowerShell, in the folder that holds this file and the .sql file):
      powershell -ExecutionPolicy Bypass -File .\Test-FullSetup.ps1
  If the .sql file is somewhere else:
      powershell -ExecutionPolicy Bypass -File .\Test-FullSetup.ps1 -SqlFile "D:\path\UKTrainRides_Full_Setup.sql"
#>
param(
    [string]$Server   = ".\SQLEXPRESS",
    [string]$User     = "ahmed",
    [string]$SqlFile  = "",
    [string]$CsvPath  = "D:\Depi Gradation Project\UK Train Rides\UK Train Rides\railway.csv",
    [string]$RealDb   = "UKTrainRides",
    [string]$TestDb   = "UKTrainRides_Test",
    [switch]$SkipBackup,
    [switch]$DropTestDb
)

$ErrorActionPreference = "Stop"
$here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
if (-not $SqlFile) { $SqlFile = Join-Path $here "UKTrainRides_Full_Setup.sql" }
$report = Join-Path $here "test_report.txt"
$lines  = New-Object System.Collections.Generic.List[string]
function Say([string]$m) { Write-Host $m; $lines.Add($m) }

# ---- 0) find sqlcmd -------------------------------------------------------
$sqlcmd = (Get-Command sqlcmd -ErrorAction SilentlyContinue).Source
if (-not $sqlcmd) {
    $sqlcmd = Get-ChildItem "C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\*\Tools\Binn\sqlcmd.exe",
                            "C:\Program Files (x86)\Microsoft SQL Server\*\Tools\Binn\sqlcmd.exe" `
                            -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $sqlcmd) { throw "sqlcmd.exe not found. Install 'Microsoft Command Line Utilities for SQL Server' or run from a machine with SSMS/SQL Express tools." }
if (-not (Test-Path $SqlFile)) { throw "SQL file not found: $SqlFile  (use -SqlFile to point to it)" }
if (-not (Test-Path $CsvPath)) { throw "CSV file not found: $CsvPath  (use -CsvPath to point to railway.csv)" }

# ---- 1) password ----------------------------------------------------------
$sec   = Read-Host "Password for SQL login '$User'" -AsSecureString
$plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))

function Invoke-Q([string]$Query, [string]$Db = "master", [switch]$NoHeader) {
    $a = @("-S", $Server, "-U", $User, "-P", $plain, "-d", $Db, "-I", "-b", "-W", "-C", "-s", " | ")
    if ($NoHeader) { $a += @("-h", "-1") }
    $a += @("-Q", $Query)
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { $out = & $sqlcmd @a 2>&1 } finally { $ErrorActionPreference = $old }
    if ($LASTEXITCODE -ne 0) { throw (($out | Out-String).Trim()) }
    $out
}

Say "=== Test of UKTrainRides_Full_Setup.sql ==="
Say ("Date    : " + (Get-Date -Format "yyyy-MM-dd HH:mm"))
Say "Server  : $Server   Login: $User"
Say "SQL file: $SqlFile"
Say "Test DB : $TestDb   (real DB: $RealDb - not modified)"
Say ""

# ---- 2) connection check --------------------------------------------------
Invoke-Q "SELECT @@VERSION" -NoHeader | Select-Object -First 1 | ForEach-Object { Say ("Connected: " + $_.Trim()) }

# ---- 3) backup of the real database --------------------------------------
if (-not $SkipBackup) {
    try {
        $stamp = Get-Date -Format "yyyyMMdd_HHmm"
        $q = "IF DB_ID(N'$RealDb') IS NOT NULL BEGIN DECLARE @p nvarchar(600) = CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS nvarchar(500)) + N'\${RealDb}_before_test_$stamp.bak'; BACKUP DATABASE [$RealDb] TO DISK = @p WITH INIT; SELECT N'Backup saved: ' + @p; END"
        Invoke-Q $q -NoHeader | Where-Object { $_ -match "Backup saved" } | ForEach-Object { Say $_.Trim() }
    } catch {
        Say ("WARNING: backup failed (continuing, real DB is not touched anyway): " + (($_.Exception.Message -split "`n")[0]))
    }
}

# ---- 4) prepare a test copy of the script --------------------------------
$txt = [IO.File]::ReadAllText($SqlFile)
$defaultCsv = "D:\Depi Gradation Project\UK Train Rides\UK Train Rides\railway.csv"
if ($txt.Contains($defaultCsv)) { $txt = $txt.Replace($defaultCsv, $CsvPath.Replace("'", "''")) }
else { Say "WARNING: default CSV path line not found in the script; the script's own path will be used." }
$txt = $txt.Replace("UKTrainRides", $TestDb)
$tmp = Join-Path $env:TEMP "UKTrainRides_Full_Setup_TEST.sql"
[IO.File]::WriteAllText($tmp, $txt, (New-Object Text.UTF8Encoding($false)))

Invoke-Q "IF DB_ID(N'$TestDb') IS NOT NULL BEGIN ALTER DATABASE [$TestDb] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$TestDb]; END" | Out-Null

# ---- 5) run the script on the test database ------------------------------
Say ""
Say "Running the full script on $TestDb ... (about a minute)"
$log = Join-Path $here "test_build_log.txt"
$sw  = [Diagnostics.Stopwatch]::StartNew()
$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
try { & $sqlcmd -S $Server -U $User -P $plain -d master -i $tmp -f 65001 -I -b -W -C -s " | " -o $log 2>&1 | Out-Null } finally { $ErrorActionPreference = $old }
$code = $LASTEXITCODE
$sw.Stop()
if ($code -ne 0) {
    Say "BUILD FAILED (exit code $code). Last lines of the log:"
    Get-Content $log -Tail 25 | ForEach-Object { Say ("   " + $_) }
    $lines | Out-File $report -Encoding utf8
    Write-Host "`nReport saved: $report  - send me this file."
    exit 1
}
Say ("Build finished OK in {0:N0} seconds." -f $sw.Elapsed.TotalSeconds)
Say ""
Say "--- Final checks printed by the script itself ---"
Get-Content $log | Where-Object { $_.Trim() } | ForEach-Object { Say ("   " + $_) }

# ---- 6) compare test DB with the real DB ---------------------------------
function Cmp([string]$label, [string]$expr) {
    $r = $expr.Replace("{DB}", "[$RealDb]")
    $t = $expr.Replace("{DB}", "[$TestDb]")
    $q = "SET NOCOUNT ON; SELECT CAST(($r) AS nvarchar(100)) + N' | ' + CAST(($t) AS nvarchar(100));"
    try {
        $o = (Invoke-Q $q -NoHeader | Where-Object { $_.Trim() } | Select-Object -First 1).Trim()
        $p = $o -split " \| "
        $flag = if ($p[0] -eq $p[1]) { "OK" } else { "DIFF" }
        $script:results += $flag
        Say ("{0,-30} real={1,-16} test={2,-16} {3}" -f $label, $p[0], $p[1], $flag)
    } catch {
        $script:results += "ERROR"
        Say ("{0,-30} ERROR: {1}" -f $label, (($_.Exception.Message -split "`n")[0]))
    }
}
$script:results = @()

Say ""
Say "--- Row counts: real DB vs test DB ---"
foreach ($t in "Fact","Capacity","Feedback","Dim Reason","Dim Departure Station","Dim Arrival Station",
               "Dim Date","Dim Time","Dim Status","Dim Refund","Dim Purchase","Dim Payment","Dim Railcard",
               "Dim Ticket Class","Dim Ticket Type","Dim customer Action","Dim Follow-up-Action","Dim Delay Bucket") {
    Cmp "rows: $t" "SELECT COUNT(*) FROM {DB}.dw.[$t]"
}

Say ""
Say "--- Fact column sums: real DB vs test DB ---"
foreach ($c in "Price","Delay Minutes","Delay Bucket ID","Reason ID","Departure Station ID","Arrival Station ID","Departure Time Key","Capacity Key") {
    Cmp "sum Fact[$c]" "SELECT SUM(CAST([$c] AS bigint)) FROM {DB}.dw.Fact"
}

Say ""
Say "--- Success Rate per reason ---"
foreach ($r in "Signal Failure","Technical Issue","Weather","Staffing","Staff Shortage","Traffic") {
    Cmp "success: $r" "SELECT [Success Rate] FROM {DB}.dw.[Dim Reason] WHERE [Reason for Delay] = N'$r'"
}
Cmp "sum Feedback score" "SELECT SUM([Satisfaction Score]) FROM {DB}.dw.Feedback"
Cmp "sum Capacity AVG Tickets" "SELECT CAST(SUM([AVG Tickets]) AS decimal(18,4)) FROM {DB}.dw.Capacity"

# ---- 7) verdict -----------------------------------------------------------
$bad = ($script:results | Where-Object { $_ -ne "OK" }).Count
Say ""
if ($bad -eq 0) { Say "VERDICT: ALL MATCH - the combined script rebuilds the same database. Safe to send to teammates." }
else            { Say "VERDICT: $bad line(s) differ or failed - send me this report before sending the script to anyone." }

if ($DropTestDb) {
    Invoke-Q "ALTER DATABASE [$TestDb] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$TestDb];" | Out-Null
    Say "Test database dropped."
} else {
    Say "Test database kept: $TestDb  (drop later with: DROP DATABASE [$TestDb];  or re-run with -DropTestDb)"
}

$lines | Out-File $report -Encoding utf8
Write-Host "`nReport saved: $report  - send me this file (or paste its content)."
