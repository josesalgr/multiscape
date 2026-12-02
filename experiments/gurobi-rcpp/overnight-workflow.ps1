# Sequential continuation; safe to restart because benchmark phases checkpoint IDs.
param([int]$ScreenProcessId=37780)
$ErrorActionPreference='Stop'
$repoRoot=(Get-Location).Path
$env:R_LIBS_USER=(Resolve-Path ../gurobi-rcpp-library).Path
$env:PATH='C:/Msys64/ucrt64/bin;C:/Msys64/usr/bin;'+$env:PATH
$env:R_MAKEVARS_USER=Join-Path $repoRoot 'experiments/gurobi-rcpp/Makevars.local'
$env:GUROBI_HOME='C:/gurobi1202/win64'
$rscript='C:/Program Files/R/R-4.4.1/bin/Rscript.exe'
$results='experiments/gurobi-rcpp/overnight-results'
while($ScreenProcessId -gt 0 -and (Get-Process -Id $ScreenProcessId -ErrorAction SilentlyContinue)) {
  Start-Sleep -Seconds 30
}
$screen=Import-Csv "$results/screen.csv"
if($screen.Count -ne 108){throw "Initial screening incomplete: $($screen.Count)/108 jobs. Inspect overnight-screen.local.log."}
function Invoke-RTask([string]$script,[string]$phase) {
  [pscustomobject]@{phase=$phase;script=$script;started_utc=[datetime]::UtcNow.ToString('o')} |
    ConvertTo-Json | Set-Content "$results/workflow-state.json"
  Write-Output "START $phase $([datetime]::UtcNow.ToString('o'))"
  if($phase -in @('extra','fixed','long','extended')) {
    & $rscript --vanilla $script $phase 2>&1 | Tee-Object -FilePath "experiments/gurobi-rcpp/overnight-$phase.local.log"
  } else {
    & $rscript --vanilla $script 2>&1 | Tee-Object -FilePath "experiments/gurobi-rcpp/overnight-$phase.local.log"
  }
  if($LASTEXITCODE -ne 0){throw "R task $phase failed with exit code $LASTEXITCODE"}
  Write-Output "DONE $phase"
}
Invoke-RTask 'experiments/gurobi-rcpp/overnight-extra-checks.R' 'extra-checks'
Invoke-RTask 'experiments/gurobi-rcpp/run.R' 'new-bridge-regression'
Get-FileHash experiments/gurobi-rcpp/bridge.cpp,experiments/gurobi-rcpp/repair-heuristic.h,experiments/gurobi-rcpp/overnight-run-v2.R,experiments/gurobi-rcpp/overnight-extra-functions.R |
  Select-Object Algorithm,Hash,Path | ConvertTo-Json | Set-Content "$results/source-hashes-v2.json"
Invoke-RTask 'experiments/gurobi-rcpp/overnight-run-v2.R' 'extra'
Invoke-RTask 'experiments/gurobi-rcpp/overnight-run-v2.R' 'fixed'
Invoke-RTask 'experiments/gurobi-rcpp/overnight-run-v2.R' 'long'
Invoke-RTask 'experiments/gurobi-rcpp/overnight-run-v2.R' 'extended'
Invoke-RTask 'experiments/gurobi-rcpp/overnight-heuristic-sweep.R' 'heuristic-sweep'
Invoke-RTask 'experiments/gurobi-rcpp/overnight-analyze.R' 'analysis'
& 'C:/Program Files/WindowsApps/OpenAI.CodexPrimaryRuntime.v26-1123-915-0_26.1123.915.0_x64__3k8sg7r9htsxt/dependencies/python/python.exe' experiments/gurobi-rcpp/overnight-report.py
if($LASTEXITCODE -ne 0){throw 'PDF report generation failed'}
[pscustomobject]@{phase='ready_for_visual_qa';finished_utc=[datetime]::UtcNow.ToString('o')} |
  ConvertTo-Json | Set-Content "$results/workflow-state.json"
Write-Output 'WORKFLOW COMPLETE - report requires visual QA before delivery'
