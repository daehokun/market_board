# Fetches ~13 months of daily closes from Yahoo Finance and writes data.js (loaded by index.html)
$ErrorActionPreference = 'Continue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$symbols = @(
  '^GSPC','^IXIC','^DJI','^RUT','^GSPTSE','^BVSP','^MXX',
  '^STOXX50E','^GDAXI','^FTSE','^FCHI','^IBEX','^SSMI',
  '^KS11','^KQ11','^N225','^HSI','000001.SS','399001.SZ','^TWII','^NSEI','^AXJO','^STI',
  'KRW=X','DX-Y.NYB','JPY=X','EURUSD=X','CNY=X',
  '^TNX','^TYX','^IRX',
  'GC=F','SI=F','CL=F','BZ=F','NG=F','HG=F',
  'BTC-USD','ETH-USD','^VIX'
)
# ---- peer groups: peers.csv (업종, 구분, 이름, 티커, 업종설명) ----
# 티커가 비어 있으면 이름으로 검색(한글: Naver 자동완성, 영문: Yahoo 검색)해서 채우고 CSV에 저장합니다.
function Test-YahooSymbol($sym) {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri "https://query1.finance.yahoo.com/v8/finance/chart/$([uri]::EscapeDataString($sym))?range=5d&interval=1d" -Headers @{'User-Agent'='Mozilla/5.0'} -TimeoutSec 20
    return [bool](($r.Content | ConvertFrom-Json).chart.result[0].meta.regularMarketPrice)
  } catch { return $false }
}
function Convert-NaverItem($it) {
  if ($it.nationCode -eq 'KOR') {
    if ($it.typeCode -eq 'KOSDAQ') { return "$($it.code).KQ" }
    return "$($it.code).KS"
  }
  $rc = [string]$it.reutersCode
  $us = @('NASDAQ','NYSE','AMEX','NYSEARCA','NYSE ARCA','NYSEMKT')
  if ($us -contains ([string]$it.typeCode).ToUpper()) { return ([string]$it.code).Replace('.', '-') }
  $dot = $rc.LastIndexOf('.')
  if ($dot -lt 0) { return $rc }
  $base = $rc.Substring(0, $dot); $suf = $rc.Substring($dot + 1).ToUpper()
  switch ($suf) {
    { $_ -in 'O','N','A','K','P','OQ' } { return $base.Replace('.', '-') }
    'S'  { return "$base.SW" }
    'HK' { return ($base.TrimStart('0').PadLeft(4, '0')) + '.HK' }
    default { return "$base.$suf" }
  }
}
function Resolve-Ticker($name, $kind) {
  $cands = @()
  if ($name -match '[가-힣]') {
    $u = "https://ac.stock.naver.com/ac?q=$([uri]::EscapeDataString($name))&target=stock"
    $r = Invoke-WebRequest -UseBasicParsing -Uri $u -Headers @{'User-Agent'='Mozilla/5.0'} -TimeoutSec 20
    $j = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json
    $items = @($j.items)
    if ($kind -eq 'kr') { $items = @($items | Where-Object { $_.nationCode -eq 'KOR' }) } else { $items = @($items | Where-Object { $_.nationCode -ne 'KOR' }) }
    $items = @($items | Sort-Object @{Expression={ if ($_.name -eq $name) { 0 } else { 1 } }})
    foreach ($it in $items) { $cands += [pscustomobject]@{ sym = (Convert-NaverItem $it); label = "$($it.name), $($it.typeName)" } }
  } else {
    $u = "https://query2.finance.yahoo.com/v1/finance/search?q=$([uri]::EscapeDataString($name))&quotesCount=15&newsCount=0&lang=en-US&region=US"
    $j = (Invoke-WebRequest -UseBasicParsing -Uri $u -Headers @{'User-Agent'='Mozilla/5.0'} -TimeoutSec 20).Content | ConvertFrom-Json
    $eq = @($j.quotes | Where-Object { $_.quoteType -eq 'EQUITY' })
    if ($kind -eq 'kr') { $eq = @($eq | Where-Object { $_.symbol -match '\.(KS|KQ)$' }) }
    # 주 거래소 우선: OTC 가장 뒤, 독일·캐나다 등 보조 상장 다음
    $eq = @($eq | Sort-Object @{Expression={ if ($_.exchDisp -match 'OTC|SET') { 2 } elseif ($_.exchDisp -match 'NASDAQ|NYSE|Tokyo|Paris|XETRA|London|Swiss|Milan|Amsterdam|Copenhagen|Taiwan|Hong Kong|Shanghai|Shenzhen|Toronto|Frankfurt|Madrid|Stockholm|Sydney|KOSPI|KOSDAQ|Korea') { 0 } else { 1 } }})
    foreach ($q in $eq) { $cands += [pscustomobject]@{ sym = $q.symbol; label = "$($q.longname), $($q.exchDisp)" } }
  }
  if (-not $cands.Count) { return $null }
  Write-Host ("[검색] {0} -> 후보: {1}" -f $name, (($cands | Select-Object -First 4 | ForEach-Object { "$($_.sym) ($($_.label))" }) -join ' / '))
  foreach ($c in ($cands | Select-Object -First 3)) { if (Test-YahooSymbol $c.sym) { return $c } }
  return $null
}
function ConvertTo-JStr($x) { return ([string]$x | ConvertTo-Json -Compress) }

$csvPath = Join-Path $dir 'peers.csv'
$peerRows = @()
$groupOrder = New-Object System.Collections.ArrayList
$groupDesc = @{}
$changed = $false
if (Test-Path $csvPath) {
  $rows = @(Import-Csv -Path $csvPath -Encoding UTF8)
  foreach ($r in $rows) {
    $grp = ([string]$r.'업종').Trim(); $kind = ([string]$r.'구분').Trim().ToLower()
    $nm = ([string]$r.'이름').Trim(); $tk = ([string]$r.'티커').Trim()
    if (-not $grp -or (-not $nm -and -not $tk)) { continue }
    $k = if ($kind -in '한국','국내','kr') { 'kr' } else { 'gl' }
    if (-not $tk) {
      try { $c = Resolve-Ticker $nm $k } catch { $c = $null; Write-Host "[검색] $nm 실패: $($_.Exception.Message)" }
      if ($c) { $tk = $c.sym; $r.'티커' = $tk; $changed = $true; Write-Host "       => $nm = $tk ($($c.label))" }
      else { Write-Host "       => $nm : 티커를 찾지 못했습니다. peers.csv 의 티커 칸에 직접 입력해 주세요."; continue }
    }
    if (-not $nm) { $nm = $tk }
    if (-not $groupOrder.Contains($grp)) { [void]$groupOrder.Add($grp) }
    $d = ([string]$r.'업종설명').Trim(); if ($d -and -not $groupDesc.ContainsKey($grp)) { $groupDesc[$grp] = $d }
    $peerRows += [pscustomobject]@{ g = $grp; k = $k; s = $tk; n = $nm }
  }
  if ($changed) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('업종,구분,이름,티커,업종설명')
    foreach ($r in $rows) {
      $f = @($r.'업종', $r.'구분', $r.'이름', $r.'티커', $r.'업종설명') | ForEach-Object { '"' + ([string]$_).Replace('"', '""') + '"' }
      [void]$sb.AppendLine(($f -join ','))
    }
    try { [System.IO.File]::WriteAllText($csvPath, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true))); Write-Host 'peers.csv 에 찾은 티커를 저장했습니다.' }
    catch { Write-Host "peers.csv 저장 실패(엑셀에서 열려 있나요?): $($_.Exception.Message)" }
  }
} else { Write-Host 'peers.csv 가 없습니다.' }
$allPeerSyms = @($peerRows | ForEach-Object { $_.s } | Select-Object -Unique)
$gjson = @()
foreach ($grp in $groupOrder) {
  $mk = { param($kk) '[' + ((@($peerRows | Where-Object { $_.g -eq $grp -and $_.k -eq $kk }) | ForEach-Object { '[' + (ConvertTo-JStr $_.s) + ',' + (ConvertTo-JStr $_.n) + ']' }) -join ',') + ']' }
  $gjson += '{"id":' + (ConvertTo-JStr ('g' + $gjson.Count)) + ',"name":' + (ConvertTo-JStr $grp) + ',"desc":' + (ConvertTo-JStr $groupDesc[$grp]) + ',"kr":' + (& $mk 'kr') + ',"gl":' + (& $mk 'gl') + '}'
}
$peersRaw = '{"groups":[' + ($gjson -join ',') + ']}'
foreach ($s in $allPeerSyms) { if ($symbols -notcontains $s) { $symbols += $s } }
$now = [DateTimeOffset]::UtcNow
$p1 = $now.AddDays(-400).ToUnixTimeSeconds()
$p2 = $now.ToUnixTimeSeconds()
$out = [ordered]@{}
$i = 0
foreach ($s in $symbols) {
  $i++
  $enc = [uri]::EscapeDataString($s)
  $url = "https://query1.finance.yahoo.com/v8/finance/chart/${enc}?period1=$p1&period2=$p2&interval=1d"
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri $url -Headers @{'User-Agent'='Mozilla/5.0'} -TimeoutSec 25
    $j = $r.Content | ConvertFrom-Json
    $res = $j.chart.result[0]
    $ts = @($res.timestamp)
    $cl = @($res.indicators.quote[0].close)
    $t = New-Object System.Collections.Generic.List[long]
    $c = New-Object System.Collections.Generic.List[double]
    for ($k = 0; $k -lt $ts.Count; $k++) {
      if ($null -ne $cl[$k]) { $t.Add([long]$ts[$k]); $c.Add([math]::Round([double]$cl[$k], 4)) }
    }
    # use the live price as the latest point
    $mp = $res.meta.regularMarketPrice; $mt = $res.meta.regularMarketTime
    if ($null -ne $mp -and $null -ne $mt) {
      $lastDay = [DateTimeOffset]::FromUnixTimeSeconds($t[$t.Count-1]).UtcDateTime.Date
      $mDay = [DateTimeOffset]::FromUnixTimeSeconds([long]$mt).UtcDateTime.Date
      if ($mDay -le $lastDay) { $c[$c.Count-1] = [double]$mp } else { $t.Add([long]$mt); $c.Add([double]$mp) }
    }
    $out[$s] = [ordered]@{ t = $t.ToArray(); c = $c.ToArray(); cur = $res.meta.currency }
    Write-Host ("[{0}/{1}] {2} OK ({3} pts)" -f $i, $symbols.Count, $s, $t.Count)
  } catch {
    Write-Host ("[{0}/{1}] {2} FAIL: {3}" -f $i, $symbols.Count, $s, $_.Exception.Message)
  }
}
# ---- valuation (FY1/FY2 PER, PBR) for peer symbols via Yahoo quoteSummary ----
$ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120 Safari/537.36'
$ws = New-Object Microsoft.PowerShell.Commands.WebRequestSession
try { Invoke-WebRequest -UseBasicParsing -Uri 'https://fc.yahoo.com' -WebSession $ws -UserAgent $ua -ErrorAction SilentlyContinue | Out-Null } catch {}
$crumb = ''
try { $crumb = (Invoke-WebRequest -UseBasicParsing -Uri 'https://query1.finance.yahoo.com/v1/test/getcrumb' -WebSession $ws -UserAgent $ua -TimeoutSec 20).Content } catch { Write-Host "crumb FAIL: $($_.Exception.Message)" }
$fxCache = @{}
function Get-Fx($from, $to) {
  if ($from -eq $to) { return 1.0 }
  $k = "$from$to"
  if ($fxCache.ContainsKey($k)) { return $fxCache[$k] }
  $v = $null
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri "https://query1.finance.yahoo.com/v8/finance/chart/${from}${to}=X?range=5d&interval=1d" -Headers @{'User-Agent'='Mozilla/5.0'} -TimeoutSec 20
    $v = [double](($r.Content | ConvertFrom-Json).chart.result[0].meta.regularMarketPrice)
  } catch {}
  $fxCache[$k] = $v
  return $v
}
$val = [ordered]@{}
if ($crumb) {
  $peerSyms = $allPeerSyms
  $vi = 0
  foreach ($s in $peerSyms) {
    $vi++
    if (-not $out.Contains($s)) { continue }
    $u = "https://query2.finance.yahoo.com/v10/finance/quoteSummary/$([uri]::EscapeDataString($s))?modules=defaultKeyStatistics,earningsTrend,financialData,price&crumb=$([uri]::EscapeDataString($crumb))"
    try {
      $j = (Invoke-WebRequest -UseBasicParsing -Uri $u -WebSession $ws -UserAgent $ua -TimeoutSec 25).Content | ConvertFrom-Json
      $r = $j.quoteSummary.result[0]
      $price = $out[$s].c[$out[$s].c.Count - 1]
      $cur = $out[$s].cur; $mult = 1.0
      if ($cur -eq 'GBp') { $cur = 'GBP'; $mult = 100.0 }
      $fin = $r.financialData.financialCurrency
      if (-not $fin) { $fin = $cur }
      $fx = Get-Fx $fin $cur
      $t0 = $r.earningsTrend.trend | Where-Object { $_.period -eq '0y' } | Select-Object -First 1
      $t1 = $r.earningsTrend.trend | Where-Object { $_.period -eq '+1y' } | Select-Object -First 1
      $e1 = $t0.earningsEstimate.avg.raw; $e2 = $t1.earningsEstimate.avg.raw
      $pe1 = $null; $pe2 = $null
      if ($fx -and $null -ne $e1) { if ($e1 -gt 0) { $pe1 = [math]::Round($price / ($e1 * $fx * $mult), 2) } else { $pe1 = 'NM' } }
      if ($fx -and $null -ne $e2) { if ($e2 -gt 0) { $pe2 = [math]::Round($price / ($e2 * $fx * $mult), 2) } else { $pe2 = 'NM' } }
      # PBR = market cap / latest quarterly common equity (consistent across markets)
      $pbr = $null
      try {
        $q = (Invoke-WebRequest -UseBasicParsing -Uri "https://query1.finance.yahoo.com/ws/fundamentals-timeseries/v1/finance/timeseries/$([uri]::EscapeDataString($s))?type=quarterlyCommonStockEquity&period1=$p1&period2=$p2" -Headers @{'User-Agent'='Mozilla/5.0'} -TimeoutSec 25).Content | ConvertFrom-Json
        $eqs = $q.timeseries.result[0].quarterlyCommonStockEquity
        $last = $eqs[$eqs.Count - 1]
        $eq = [double]$last.reportedValue.raw
        $eqCur = $last.currencyCode; if (-not $eqCur) { $eqCur = $fin }
        $mcap = $r.price.marketCap.raw
        $fx2 = Get-Fx $eqCur $cur
        if ($mcap -and $eq -gt 0 -and $fx2) { $pbr = [double]$mcap / ($eq * $fx2) }
      } catch {}
      if ($null -ne $pbr) { $pbr = [math]::Round($pbr, 2) }
      $fy = $r.defaultKeyStatistics.nextFiscalYearEnd.fmt
      $val[$s] = [ordered]@{ pe1 = $pe1; pe2 = $pe2; pbr = $pbr; fy = $fy; fin = $fin }
      Write-Host ("[val {0}/{1}] {2} pe1={3} pe2={4} pbr={5} fy={6} fin={7}" -f $vi, $peerSyms.Count, $s, $pe1, $pe2, $pbr, $fy, $fin)
    } catch {
      Write-Host ("[val {0}/{1}] {2} FAIL: {3}" -f $vi, $peerSyms.Count, $s, $_.Exception.Message)
    }
  }
}
$valJson = $val | ConvertTo-Json -Depth 4 -Compress
if (-not $val.Count) { $valJson = '{}' }
$json = $out | ConvertTo-Json -Depth 6 -Compress
if ($out.Count -lt [int]($symbols.Count * 0.8)) {
  Write-Host "Too many failed symbols ($($out.Count)/$($symbols.Count)); keeping the previous data.js"
  exit 1
}
$stamp = [DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(9)).ToString('yyyy-MM-dd HH:mm') + ' KST'
$js = "window.PEER_GROUPS = $($peersRaw.Trim());`nwindow.VALUATION = $valJson;`nwindow.MARKET_DATA = $json;`nwindow.MARKET_UPDATED = '$stamp';`n"
[System.IO.File]::WriteAllText((Join-Path $dir 'data.js'), $js, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Saved data.js ($($out.Count) symbols)"
