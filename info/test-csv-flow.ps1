#
# Integration test script:
# 1) Wait for API to be ready
# 2) Trigger CSV import job
# 3) Poll and verify expected product names are in MariaDB
#
param(
  [string]$BaseUrl = "http://localhost:8181/api",
  [int]$TimeoutSec = 90,
  [int]$PollIntervalSec = 2
)

$importUrl = "$BaseUrl/product/import"
$productsUrl = "$BaseUrl/product"

# Based on src/main/resources/products.csv and BatchConfig#itemProcessor()
$expectedNames = @("LAPTOP", "PHONE", "TABLET", "MONITOR", "KEYBOARD")

function Invoke-JsonGet([string]$url) {
  return Invoke-RestMethod -Method Get -Uri $url -ContentType "application/json" -ErrorAction Stop
}

function Wait-ForApi([int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    try {
      $resp = Invoke-JsonGet $productsUrl
      if ($null -ne $resp) { return $true }
    } catch {
      Start-Sleep -Seconds 1
    }
    Start-Sleep -Seconds 1
  }
  return $false
}

function Names-MatchAll([array]$products, [array]$names) {
  $found = @{}
  foreach ($p in $products) {
    if ($null -ne $p.name) { $found[$p.name] = $true }
  }
  foreach ($n in $names) {
    if (-not $found.ContainsKey($n)) { return $false }
  }
  return $true
}

Write-Host "Waiting for API: $productsUrl"
if (-not (Wait-ForApi -timeoutSec $TimeoutSec)) {
  Write-Error "API not ready within ${TimeoutSec}s. Please ensure the app is running."
  exit 1
}

Write-Host "Trigger import job: POST $importUrl"
$importResp = Invoke-RestMethod -Method Post -Uri $importUrl -ContentType "application/json" -ErrorAction Stop
Write-Host "Import response: $importResp"

$deadline = (Get-Date).AddSeconds($TimeoutSec)
while ((Get-Date) -lt $deadline) {
  try {
    $products = @((Invoke-JsonGet $productsUrl))
    $countOk = ($products.Count -eq $expectedNames.Count)
    if ($countOk -and (Names-MatchAll -products $products -names $expectedNames)) {
      Write-Host "OK: expected products found (uppercase name)."
      exit 0
    }
  } catch {
    # Ignore transient errors during import/polling.
  }

  Start-Sleep -Seconds $PollIntervalSec
}

try {
  $products = @((Invoke-JsonGet $productsUrl))
  $currentNames = ($products | ForEach-Object { $_.name }) -join ", "
  Write-Error "FAIL: timeout waiting for expected products. Count=$($products.Count), Current names: $currentNames"
} catch {
  Write-Error "FAIL: unable to read product list. Please check API/DB connectivity."
}

exit 1

