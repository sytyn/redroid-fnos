param(
  [string[]]$Tags = @('17.0.0-angle'),
  [string]$Repo = 'sytyn/redroid',
  [string]$Nas = $env:FNOS_SSH_HOST,
  [string]$WorkDir = (Join-Path $env:TEMP 'redroid-push'),
  [switch]$AllAngle,
  [switch]$KeepTar,
  [switch]$ReuseLocal,
  [switch]$ContinueOnError,
  [int]$PushRetries = 10,
  [int]$RetryDelaySec = 10
)

# Push self-built redroid images from the fnOS NAS to Docker Hub using the
# Windows Docker Desktop login (docker login already done on this machine).
# Example:
#   .\tools\push-dockerhub.ps1                          # 17.0.0-angle -> sytyn/redroid:17.0.0-angle
#   .\tools\push-dockerhub.ps1 -AllAngle                # all 10-17 angle images
#   .\tools\push-dockerhub.ps1 -Tags 16.0.0-angle,15.0.0-angle
#   .\tools\push-dockerhub.ps1 -Repo sytyn/redroid-fnos -Tags 17.0.0-angle

$ErrorActionPreference = 'Stop'
if (-not $Nas) {
  throw 'Set FNOS_SSH_HOST or pass -Nas, e.g. user@your-fnos-host'
}
if ($AllAngle) {
  $Tags = @('17.0.0-angle','16.0.0-angle','15.0.0-angle','14.0.0-angle','13.0.0-angle','12.0.0-angle','11.0.0-angle','10.0.0-angle')
}
if (-not $Tags) { throw 'No tags specified' }
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

$failedTags = @()
foreach ($tag in $Tags) {
  try {
    $src = "redroid/redroid:$tag"
    $dst = "${Repo}:$tag"
    $tgz = Join-Path $WorkDir ("redroid-" + ($tag -replace '[:/]', '_') + '.tar.gz')
    $needLoad = $true
    if ($ReuseLocal) {
      docker image inspect $src *> $null
      if ($LASTEXITCODE -eq 0) {
        $needLoad = $false
        Write-Host "==> [$tag] using local image $src (skip export/load)"
      }
    }
    if ($needLoad) {
      Write-Host "==> [$tag] exporting $src from $Nas"
      if (Test-Path $tgz) { Remove-Item $tgz -Force }
      cmd /c "ssh $Nas ""sudo docker save $src | gzip -1"" > ""$tgz"""
      if ($LASTEXITCODE -ne 0) { throw "export failed for $src (exit $LASTEXITCODE)" }
      Write-Host "==> [$tag] loading $([math]::Round((Get-Item $tgz).Length / 1MB, 1)) MB into Windows Docker"
      docker load -i $tgz
      if ($LASTEXITCODE -ne 0) { throw "docker load failed for $src" }
    }
    docker tag $src $dst
    if ($LASTEXITCODE -ne 0) { throw "docker tag failed: $src -> $dst" }
    $pushed = $false
    for ($attempt = 1; $attempt -le $PushRetries; $attempt++) {
      Write-Host "==> [$tag] pushing $dst (attempt $attempt/$PushRetries)"
      $pushOut = docker push $dst 2>&1
      $pushExit = $LASTEXITCODE
      $pushOut | Where-Object { $_ -notmatch ': Waiting$' } | ForEach-Object { Write-Host $_ }
      if ($pushExit -eq 0) { $pushed = $true; break }
      if ($attempt -lt $PushRetries) {
        $delay = [Math]::Min($RetryDelaySec * $attempt, 60)
        Write-Host "==> [$tag] push failed (exit $pushExit), retry in $delay s..."
        Start-Sleep -Seconds $delay
      }
    }
    if (-not $pushed) { throw "docker push failed for $dst after $PushRetries attempts" }
    if (-not $KeepTar -and (Test-Path $tgz)) { Remove-Item $tgz -Force }
    Write-Host "==> [$tag] done: $dst"
  } catch {
    Write-Host "==> [$tag] ERROR: $_"
    $failedTags += $tag
    if (-not $ContinueOnError) { throw }
  }
}
if ($failedTags.Count -gt 0) {
  Write-Host "==> FAILED TAGS: $($failedTags -join ', ')"
  exit 1
}
