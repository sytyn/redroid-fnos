#requires -Version 5.1
<#
.SYNOPSIS
  使用 Docker Hub PAT 更新 sytyn/redroid 的仓库说明（README）。

.DESCRIPTION
  Token 读取顺序：
    1. 环境变量 DOCKER_HUB_PAT
    2. Windows DPAPI 加密文件（默认 %USERPROFILE%\.docker\hub-pat.dpapi，
       仅当前 Windows 用户可解密）
  不会把 token 写入仓库或打印出来。

.EXAMPLE
  # 先存 token（只做一次）
  Read-Host "Docker Hub PAT" -AsSecureString |
    ConvertFrom-SecureString |
    Set-Content "$env:USERPROFILE\.docker\hub-pat.dpapi"

  # 更新 README
  .\tools\update-dockerhub-readme.ps1
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string]$Repository = 'sytyn/redroid',
  [string]$DocPath = '',
  [string]$TokenFile = (Join-Path $env:USERPROFILE '.docker\hub-pat.dpapi'),
  [string]$Description = 'Android 10-17 ANGLE redroid (arm64, RK3588/fnOS) · 安卓10-17 ANGLE 镜像'
)

$ErrorActionPreference = 'Stop'
if (-not $DocPath) { $DocPath = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) '..\docs\dockerhub-overview.md' }

function Get-Token {
  if ($env:DOCKER_HUB_PAT) { return $env:DOCKER_HUB_PAT.Trim() }
  if (Test-Path -LiteralPath $TokenFile) {
    $raw = (Get-Content -LiteralPath $TokenFile -Raw).Trim()
    if (-not $raw) { throw "DPAPI 文件为空：$TokenFile（请重新用 Read-Host -AsSecureString 写入）" }
    $sec = ConvertTo-SecureString $raw
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr).Trim() }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
  }
  throw "未找到 Docker Hub PAT：请设置环境变量 DOCKER_HUB_PAT，或用 DPAPI 文件 $TokenFile"
}

$doc = Get-Content -LiteralPath $DocPath -Raw -Encoding UTF8
$m = [regex]::Match($doc, '(?s)<!-- DOCKERHUB-README:START -->\r?\n(.*?)\r?\n<!-- DOCKERHUB-README:END -->')
if (-not $m.Success) { throw "在 $DocPath 中找不到 DOCKERHUB-README 标记区间" }
$readme = $m.Groups[1].Value.Trim().Replace("`r`n", "`n")

$token = Get-Token
$username = ($Repository -split '/')[0]
$authBody = @{ identifier = $username; secret = $token } | ConvertTo-Json
$auth = Invoke-RestMethod -Method Post -Uri 'https://hub.docker.com/v2/auth/token' `
  -Body ([Text.Encoding]::UTF8.GetBytes($authBody)) `
  -ContentType 'application/json; charset=utf-8'
$accessToken = $auth.access_token
if (-not $accessToken) { throw 'Docker Hub 未返回 access_token' }

$body = @{
  description      = $Description
  full_description = $readme
} | ConvertTo-Json -Depth 4

$uri = "https://hub.docker.com/v2/repositories/$Repository/"
if ($PSCmdlet.ShouldProcess($uri, 'PATCH Docker Hub repository description')) {
  $res = Invoke-RestMethod -Method Patch -Uri $uri -Body ([Text.Encoding]::UTF8.GetBytes($body)) `
    -Headers @{ Authorization = "Bearer $accessToken" } `
    -ContentType 'application/json; charset=utf-8'
  Write-Host "已更新 $Repository"
  Write-Host ("  描述: " + $res.description)
  Write-Host ("  README: " + $res.full_description.Length + " 字符")
}
