# LimpaDocker

Scripts para limpeza e otimização do Docker no Windows, liberando espaço em disco removendo artefatos não utilizados e compactando arquivos VHDX do WSL.

## Arquivos

### `limpa-docker.bat`
Script básico em Batch para limpeza rápida do Docker.

**Funcionalidades:**
- Remove imagens, containers e redes não utilizados
- Limpa cache de build do BuildKit
- Remove volumes anônimos
- Exibe uso de disco antes e depois da limpeza

**Uso:**
```cmd
limpa-docker.bat
```

### `Limpa-Docker-WSL.ps1`
Script avançado em PowerShell para limpeza completa do Docker + otimização WSL.

**Funcionalidades:**
- Limpeza completa do Docker (prune + cache de build)
- Compactação automática de arquivos VHDX do WSL
- Busca e otimiza todos os arquivos VHDX do sistema
- Suporte para Windows Home e Pro/Enterprise
- Compactação via `wsl --manage --compact` e fallback via diskpart
- Interface com feedback detalhado de tamanhos

**Requisitos:**
- PowerShell 7+ (recomendado)
- Windows 11
- Privilégios de administrador

**Uso:**
```powershell
# Clique direito > Run with PowerShell (como Admin)
# ou
pwsh -NoProfile -ExecutionPolicy Bypass -File .\Limpa-Docker-WSL.ps1
```

## Benefícios

- **Libera espaço significativo**: Remove GB de dados não utilizados
- **Otimiza performance**: Compacta arquivos VHDX fragmentados
- **Automático**: Detecta e processa todas as distros WSL
- **Seguro**: Não remove containers em execução ou volumes nomeados
- **Compatível**: Funciona em Windows Home e Pro/Enterprise

## Quando usar

- Quando o Docker está consumindo muito espaço em disco
- Após desenvolvimento intenso com muitas imagens/containers
- Periodicamente para manutenção do sistema
- Quando arquivos VHDX do WSL estão muito grandes