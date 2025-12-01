# Requer PowerShell 7+ (recomendado) e Windows 11
# Execução: Clique direito > Run with PowerShell (como Admin) ou:
#   pwsh -NoProfile -ExecutionPolicy Bypass -File .\Limpa-Docker-WSL.ps1

# ===== Utilitários =====
function Require-Admin {
  if (-not ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()
      ).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Host "Solicitando privilégios de administrador..." -ForegroundColor Yellow
    $scriptPath = $MyInvocation.ScriptName
    if (-not $scriptPath) { $scriptPath = $PSCommandPath }
    Start-Process powershell "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`"" -Verb RunAs
    exit 0
  }
}

function Size-Pretty([long]$bytes) {
  $sizes = "B","KB","MB","GB","TB"
  $i = 0
  while ($bytes -ge 1024 -and $i -lt $sizes.Length-1) { $bytes /= 1024; $i++ }
  "{0:N2} {1}" -f $bytes, $sizes[$i]
}

function Find-AllVhdxFiles {
  Write-Host "\n== Buscando arquivos VHDX no sistema ==" -ForegroundColor Cyan
  $allVhdx = @()
  
  $searchPaths = @(
    $env:USERPROFILE,
    $env:LOCALAPPDATA,
    $env:APPDATA,
    "C:\ProgramData"
  )
  
  foreach ($path in $searchPaths) {
    if (Test-Path $path) {
      Write-Host "Buscando em: $path" -ForegroundColor Gray
      $found = Get-ChildItem -Path $path -Recurse -Filter "*.vhdx" -ErrorAction SilentlyContinue
      foreach ($file in $found) {
        $size = Size-Pretty $file.Length
        Write-Host "  Encontrado: $($file.FullName) ($size)" -ForegroundColor Green
        $allVhdx += $file.FullName
      }
    }
  }
  
  return $allVhdx | Select-Object -Unique
}

function Get-VhdxPaths {
  $paths = @()

  # Docker Desktop VHDX (caminhos mais comuns)
  $dockerPaths = @(
    "AppData\Local\Docker\wsl\data\ext4.vhdx",
    "AppData\Local\Docker\wsl\disk\docker_data.vhdx",
    "AppData\Local\Docker\wsl\main\ext4.vhdx"
  )
  
  foreach ($dockerPath in $dockerPaths) {
    $fullPath = Join-Path $env:USERPROFILE $dockerPath
    if (Test-Path $fullPath) { $paths += $fullPath }
  }

  # Distros WSL (instaladas via Microsoft Store)
  $pkgRoot = Join-Path $env:LOCALAPPDATA "Packages"
  if (Test-Path $pkgRoot) {
    Get-ChildItem $pkgRoot -Directory -Filter "*Linux*" -ErrorAction SilentlyContinue |
      ForEach-Object {
        $vhd = Join-Path $_.FullName "LocalState\ext4.vhdx"
        if (Test-Path $vhd) { $paths += $vhd }
      }
  }

  # Distros WSL instaladas manualmente
  $manualPaths = @(
    "$env:LOCALAPPDATA\lxss\ext4.vhdx",
    "$env:LOCALAPPDATA\wsl\*\ext4.vhdx"
  )
  
  foreach ($pattern in $manualPaths) {
    Get-ChildItem $pattern -ErrorAction SilentlyContinue | ForEach-Object {
      $paths += $_.FullName
    }
  }

  $paths | Select-Object -Unique
}

function Try-Compact-With-WSLManage($distro) {
  try {
    # Usar wsl diretamente sem .exe para evitar problemas de caminho
    $result = & wsl --manage $distro --compact 2>&1
    return $LASTEXITCODE -eq 0
  } catch { 
    return $false 
  }
}

function Try-OptimizeVHD($vhdxPath) {
  try {
    # Verificar se o arquivo existe e não está em uso
    if (-not (Test-Path $vhdxPath)) {
      Write-Warning "Arquivo não encontrado: $vhdxPath"
      return $false
    }
    
    # Tentar com Hyper-V primeiro (Windows Pro/Enterprise)
    Import-Module Hyper-V -ErrorAction SilentlyContinue | Out-Null
    if (Get-Command Optimize-VHD -ErrorAction SilentlyContinue) {
      try {
        Optimize-VHD -Path $vhdxPath -Mode Full -ErrorAction Stop
        return $true
      } catch {
        Write-Verbose "Hyper-V falhou: $($_.Exception.Message)"
      }
    }
    
    # Fallback via diskpart (funciona no Home)
    $diskpartScript = @"
select vdisk file="$vhdxPath"
attach vdisk readonly
compact vdisk
detach vdisk
exit
"@
    
    $tempFile = New-TemporaryFile
    try {
      Set-Content -LiteralPath $tempFile.FullName -Value $diskpartScript -Encoding ASCII
      $process = Start-Process diskpart.exe -ArgumentList "/s","`"$($tempFile.FullName)`"" -Wait -NoNewWindow -PassThru
      return $process.ExitCode -eq 0
    } finally {
      Remove-Item $tempFile.FullName -Force -ErrorAction SilentlyContinue
    }
    
  } catch {
    Write-Verbose "Erro na compactação: $($_.Exception.Message)"
    return $false
  }
}

# ===== Início =====
Require-Admin

Write-Host "==== Docker Cleanup + WSL Compact (Windows 11) ====" -ForegroundColor Cyan
Write-Host "Isso vai remover artefatos Docker NÃO usados e pode liberar muitos GB." -ForegroundColor Yellow
$ok = Read-Host "Continuar? (S/N)"
if ($ok.ToUpper() -ne "S") { Write-Host "Cancelado."; exit 0 }

# 1) Verificações
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
  Write-Warning "Docker CLI não encontrado no PATH. Pulei a parte do prune."
  $dockerCli = $false
} else { $dockerCli = $true }

# 2) Mostrar uso inicial
if ($dockerCli) {
  Write-Host "`n== Uso de disco Docker (antes) ==" -ForegroundColor Cyan
  docker system df 2>$null
}

# 3) Limpeza Docker (prune geral + cache de build)
if ($dockerCli) {
  Write-Host "`n== Limpando cache de build (BuildKit) ==" -ForegroundColor Cyan
  docker builder prune -a -f   # remove cache de build não usado

  Write-Host "`n== Prune geral (imagens, containers, redes, +volumes) ==" -ForegroundColor Cyan
  docker system prune -a --volumes -f   # remove tudo que não está em uso (inclui volumes anônimos)
}

# 4) Desligar WSL para liberar locks
Write-Host "`n== Desligando WSL ==" -ForegroundColor Cyan
wsl --shutdown

# 5) Compactar via wsl --manage (se disponível) por distro
Write-Host "`n== Compactando VHDX das distros (wsl --manage --compact) ==" -ForegroundColor Cyan

# Melhor parsing da saída do wsl --list --verbose
$wslOutput = & wsl --list --verbose 2>$null
if ($wslOutput) {
  $distros = @()
  $lines = $wslOutput -split "`n" | Where-Object { $_.Trim() -ne "" }
  
  foreach ($line in $lines) {
    # Pular cabeçalho
    if ($line -match "NAME|---") { continue }
    
    # Extrair nome da distro (primeira coluna)
    $parts = $line.Trim() -split "\s+"
    if ($parts.Length -ge 3 -and $parts[0] -ne "*") {
      $distros += $parts[0]
    } elseif ($parts.Length -ge 4 -and $parts[0] -eq "*") {
      $distros += $parts[1]
    }
  }
  
  $compactOk = $false
  foreach ($d in $distros) {
    if ($d) {
      Write-Host "Tentando compactar '$d' ..." -NoNewline
      if (Try-Compact-With-WSLManage $d) { 
        Write-Host " OK" -ForegroundColor Green
        $compactOk = $true 
      } else { 
        Write-Host " indisponível" -ForegroundColor Yellow
      }
    }
  }
} else {
  Write-Warning "Não foi possível listar as distros WSL"
  $compactOk = $false
}

# 6) Buscar todos os arquivos VHDX
$allVhdx = Find-AllVhdxFiles

# 7) Fallback: compactar VHDX diretamente (inclui docker-desktop-data)
if (-not $compactOk) {
  Write-Host "`n'wsl --manage --compact' indisponível. Fazendo fallback para compactação direta de VHDX..." -ForegroundColor Yellow
}
$vhdxList = $allVhdx
if ($vhdxList.Count -gt 0) {
  Write-Host "`n== Compactando arquivos VHDX encontrados ==" -ForegroundColor Cyan
  foreach ($v in $vhdxList) {
    if (-not (Test-Path $v)) { continue }
    $before = (Get-Item $v).Length
    Write-Host (" -> {0}" -f $v)
    if (Try-OptimizeVHD $v) {
      $after = (Get-Item $v).Length
      Write-Host ("    Tamanho: {0} -> {1}" -f (Size-Pretty $before), (Size-Pretty $after))
    } else {
      Write-Warning "    Falha ao compactar: $v"
    }
  }
} else {
  Write-Warning "Nenhum arquivo VHDX encontrado para compactar."
}

# 8) Mostrar uso final
if ($dockerCli) {
  Write-Host "`n== Uso de disco Docker (depois) ==" -ForegroundColor Cyan
  docker system df 2>$null
}

Write-Host "`nLimpeza concluída! Pressione qualquer tecla para sair..." -ForegroundColor Green
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")