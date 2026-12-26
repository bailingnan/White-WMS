param([switch]$CheckApps)

$ErrorActionPreference = 'Stop'
$compose = Join-Path $PSScriptRoot 'docker-compose.local.yml'

if (-not $CheckApps) {
    docker compose -f $compose up -d
    if ($LASTEXITCODE) { throw 'Docker Compose failed. Check the log above.' }

    # Compose --wait treats successful one-shot containers as stopped services.
    $deadline = (Get-Date).AddMinutes(3)
    do {
        $rows = docker compose -f $compose ps -a --format '{{.Service}} {{.State}} {{.ExitCode}} {{.Health}}'
        if ($LASTEXITCODE -or !$rows) { throw 'Cannot read Docker Compose status.' }
        $pending = foreach ($row in $rows) {
            $name, $state, $code, $health = $row -split '\s+'
            if ($name -like '*-init' -and $state -eq 'exited' -and $code -eq '0') { continue }
            if ($state -in 'exited', 'dead' -or $health -eq 'unhealthy') {
                docker compose -f $compose logs --tail 30 $name | Out-Host
                throw "Service failed: $name"
            }
            if ($state -ne 'running' -or $health -ne 'healthy') { $name }
        }
        if (!$pending) {
            Write-Host 'Infrastructure ready. Start WMS 1, then WMS 2 in IntelliJ IDEA.'
            return
        }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)
    throw "Timed out waiting for: $($pending -join ', ')"
}

# Check both service discovery and HTTP health. Do not restart any application.
$nacos = 'http://127.0.0.1:8848/nacos/v3'
$login = Invoke-RestMethod -Method Post -Uri "$nacos/auth/user/login" -Body @{username='nacos'; password='nacos'} -TimeoutSec 5
$list = Invoke-RestMethod -Uri "$nacos/admin/ns/service/list?namespaceId=public&pageNo=1&pageSize=100&accessToken=$($login.accessToken)" -TimeoutSec 5
$healthy = $list.data.pageItems | Where-Object { $_.groupName -eq 'DEFAULT_GROUP' -and $_.healthyInstanceCount -gt 0 }
$headers = @{Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('ruoyi:123456'))}
$apps = [ordered]@{
    'system' = '9201'
    'resource' = '9204'
    'snailjob-server' = '8800/snail-job'
    'snailai-server' = '8900/snail-ai'
    'monitor' = '9100'
    'auth' = '9210'
    'gateway' = '8080'
    'gen' = '9202'
    'job' = '9203'
    'workflow' = '9205'
    'ai' = '9206'
    'demo' = '9401'
    'test-mq' = '9402'
}
$failed = foreach ($app in $apps.GetEnumerator()) {
    $name = "ruoyi-$($app.Key)"
    try {
        $result = Invoke-RestMethod -Uri "http://127.0.0.1:$($app.Value)/actuator/health" -Headers $headers -TimeoutSec 5
        if ($result.status -ne 'UP') { throw "Health: $($result.status)" }
        if ($name -notin $healthy.name) { throw 'No healthy instance in Nacos' }
        Write-Host "UP  $name"
    } catch {
        Write-Warning "$name - $_"
        $name
    }
}
if ($failed) { throw "Not ready: $($failed -join ', ')" }
$captcha = Invoke-RestMethod -Uri 'http://127.0.0.1:8080/auth/code' -TimeoutSec 5
if ($captcha.code -ne 200) { throw 'Gateway to auth check failed.' }
Write-Host "All $($apps.Count) apps ready. GET /auth/code OK."
