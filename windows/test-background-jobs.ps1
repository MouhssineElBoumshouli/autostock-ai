# Used by .github/workflows/windows-app.yml on a running AutoStock with an empty shop: imports parts and
# sales, then checks that forecasts and order suggestions were made. $Address must be the one $Shop logged in at: the login cookie belongs to it.
param([Parameter(Mandatory)] $Shop, [string] $Address = "http://127.0.0.1:8765")
$ErrorActionPreference = "Stop"
$headers = @{ Origin = "http://localhost:8765" } # the address the app accepts changes from

function Wait-Import([string] $Wanted) {
  for ($i = 0; $i -lt 120; $i++) {
    $job = Invoke-RestMethod "$Address/api/imports/current" -WebSession $Shop
    if ($job.status -eq $Wanted) { return $job }
    if ($job.status -eq "failed") { throw "The import failed: $($job.error)" }
    Start-Sleep 1
  }
  throw "The import never became '$Wanted' (still '$($job.status)')"
}

function Import-Lines([string] $Kind, [string[]] $Lines, [hashtable] $Mapping) {
  $edge = [guid]::NewGuid().ToString()
  $body = @("--$edge", 'Content-Disposition: form-data; name="kind"', "", $Kind, "--$edge",
    "Content-Disposition: form-data; name=`"file`"; filename=`"$Kind.csv`"", "Content-Type: text/csv", "",
    ($Lines -join "`n"), "--$edge--", "") -join "`r`n"
  $job = Invoke-RestMethod "$Address/api/imports/upload" -Method Post -Body $body -WebSession $Shop -Headers $headers `
    -ContentType "multipart/form-data; boundary=$edge"
  Invoke-RestMethod "$Address/api/imports/$($job.id)/check" -Method Post -WebSession $Shop -Headers $headers `
    -ContentType "application/json" -Body (@{ mapping = $Mapping } | ConvertTo-Json) | Out-Null
  Wait-Import "checked" | Out-Null
  Invoke-RestMethod "$Address/api/imports/$($job.id)/save" -Method Post -WebSession $Shop -Headers $headers | Out-Null
  return Wait-Import "saved"
}

$parts = @("SKU;Name;Qty;Branch;Supplier") + (1..20 | ForEach-Object { "P-$_;Part $_;1;Main;Test Supplier" })
$saved = Import-Lines "parts" $parts @{ "0" = "sku"; "1" = "name"; "2" = "quantity"; "3" = "branch"; "4" = "supplier" }
if ($saved.summary.counts.new_parts -ne 20) { throw "Parts were not imported: $($saved.summary.counts | ConvertTo-Json -Compress)" }

$sales = @("Date;SKU;Qty;Branch")
foreach ($day in 1..180) {
  $date = (Get-Date).AddDays(-$day).ToString("dd'/'MM'/'yyyy")
  $sales += 1..20 | ForEach-Object { "$date;P-$_;$(1 + ($day + $_) % 4);Main" }
}
$saved = Import-Lines "sales" $sales @{ "0" = "date"; "1" = "sku"; "2" = "quantity"; "3" = "branch" }
if ($saved.summary.counts.new_sales -ne 3600) { throw "Sales were not imported: $($saved.summary.counts | ConvertTo-Json -Compress)" }

for ($i = 0; $i -lt 180; $i++) { # the sales import starts a forecast run by itself
  $run = Invoke-RestMethod "$Address/api/forecasts/runs/latest" -WebSession $Shop
  if ($run -and $run.series_count -eq 20) { break }
  if ($run.status -eq "failed") { throw "The forecast run failed" }
  Start-Sleep 1
}
if ($run.status -ne "done" -or $run.series_count -ne 20) { throw "No forecasts were made: $($run | ConvertTo-Json -Compress)" }
$orders = Invoke-RestMethod "$Address/api/orders/suggestions/latest" -WebSession $Shop
if (-not $orders.id) { throw "No order suggestions were made" }
Write-Host "Imported 20 parts and 3600 sales, made $($run.series_count) forecasts in $($run.seconds) s, and order suggestions."
