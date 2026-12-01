param(
    [string]$Symbol = "BTCUSD",
    [string]$Period = "M15",
    [string]$From = "",
    [string]$To = "",
    [int]$TimeoutMinutes = 30,
    [string]$Set = "",
    [switch]$Optimize
)
$ProjectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$LogDir = Join-Path $ProjectRoot "logs"
$Terminal = "C:\MT5_Tester\terminal64.exe"
$TesterDir = "C:\MT5_Tester\Tester"
$Ini = Join-Path $LogDir "tester.ini"
$ReportName = "ai_tester_report"
$ExpertLink = "C:\MT5_Tester\MQL5\Experts\AI"
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
if($Set -eq "") {
    $Set = Join-Path $ProjectRoot "tools\tester\AI.set"
} elseif(-not [System.IO.Path]::IsPathRooted($Set)) {
    $Set = Join-Path $ProjectRoot $Set
}
if($From -eq "" -or $To -eq "") {
    $first = Get-Date -Day 1
    $From = $first.AddDays(-7).ToString("yyyy.MM.dd")
    $To = $first.AddDays(-1).ToString("yyyy.MM.dd")
}
$compile = & (Join-Path $PSScriptRoot "compile.ps1") *>&1 | Out-String
if($compile -notmatch "Result: 0 errors") { Write-Host $compile; exit 1 }
if(-not (Test-Path $ExpertLink)) {
    New-Item -ItemType Junction -Path $ExpertLink -Target $ProjectRoot | Out-Null
}
Get-ChildItem $TesterDir -Directory -Filter "Agent-*" -ErrorAction SilentlyContinue |
    ForEach-Object { Remove-Item (Join-Path $_.FullName "logs\*.log") -ErrorAction SilentlyContinue }
Remove-Item "C:\MT5_Tester\$ReportName*" -ErrorAction SilentlyContinue
$profile = "C:\MT5_Tester\MQL5\Profiles\Tester"
New-Item -ItemType Directory -Path $profile -Force | Out-Null
Copy-Item $Set (Join-Path $profile "AI.set") -Force
@"
[Tester]
Expert=AI\AI.ex5
ExpertParameters=AI.set
Symbol=$Symbol
Period=$Period
Model=4
Optimization=$([int][bool]$Optimize * 2)
OptimizationCriterion=0
FromDate=$From
ToDate=$To
ForwardMode=0
Deposit=50000
Currency=USD
Leverage=100
Visual=0
Report=$ReportName
ReplaceReport=1
ShutdownTerminal=1
"@ | Set-Content -Path $Ini -Encoding ASCII
$process = Start-Process $Terminal -ArgumentList "/portable", "/config:`"$Ini`"" -PassThru
if(-not $process.WaitForExit($TimeoutMinutes * 60 * 1000)) {
    Stop-Process -Id $process.Id -Force
    exit 1
}
$files = Get-ChildItem $TesterDir -Directory -Filter "Agent-*" -ErrorAction SilentlyContinue |
    ForEach-Object { Get-ChildItem (Join-Path $_.FullName "logs") -Filter "*.log" -ErrorAction SilentlyContinue }
$text = ($files | Sort-Object LastWriteTime | ForEach-Object {
    $raw = [System.IO.File]::ReadAllBytes($_.FullName)
    if($raw.Length -ge 2 -and $raw[0] -eq 0xFF -and $raw[1] -eq 0xFE) {
        [System.Text.Encoding]::Unicode.GetString($raw, 2, $raw.Length - 2)
    } else {
        [System.Text.Encoding]::UTF8.GetString($raw)
    }
}) -join "`r`n"
Set-Content -Path (Join-Path $LogDir "tester_latest.log") -Value $text -Encoding UTF8
Start-Sleep -Seconds 5
Get-ChildItem "C:\MT5_Tester" -Filter "$ReportName*" -File -ErrorAction SilentlyContinue |
    ForEach-Object { Copy-Item $_.FullName $LogDir -Force }
$lines = $text -split "`r?`n"
if($Optimize) {
    $xmlFile = Join-Path $LogDir "$ReportName.xml"
    if(Test-Path $xmlFile) {
        [xml]$xml = Get-Content $xmlFile -Raw
        $rows = @($xml.Workbook.Worksheet.Table.Row)
        $headers = @($rows[0].Cell | ForEach-Object { $_.Data.'#text' })
        $results = foreach($row in $rows | Select-Object -Skip 1) {
            $record = [ordered]@{}
            for($i = 0; $i -lt $headers.Count; $i++) {
                $record[$headers[$i]] = $row.Cell[$i].Data.'#text'
            }
            [pscustomobject]$record
        }
        $csv = Join-Path $LogDir "optimization_latest.csv"
        $results | Export-Csv $csv -NoTypeInformation
        $results | Select-Object -First 10 | Format-Table -AutoSize | Out-String -Width 240
        exit 0
    }
}
Write-Host "ENTRY: $(($lines | Where-Object {$_ -match '\[ENTRY\]'}).Count) EXIT: $(($lines | Where-Object {$_ -match '\[EXIT\]'}).Count)"
$lines | Where-Object { $_ -match "final balance|\[ORDER-ERROR\]|\[EXIT-ERROR\]" } |
    Select-Object -Last 20 | ForEach-Object { Write-Host $_ }
