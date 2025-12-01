@echo off
setlocal enableextensions
title Limpa Docker (prune) - Windows 11

where docker >nul 2>&1
if errorlevel 1 (
  echo [ERRO] Docker CLI nao encontrado no PATH.
  echo Instale/abra o Docker Desktop e tente de novo.
  goto :end
)

echo.
echo ==== Uso de disco do Docker (ANTES) ====
docker system df

echo.
echo ATENCAO: Isso vai remover objetos NAO utilizados (imagens, containers, redes)
echo e VOLUMES ANONIMOS. Nao mexe em volumes nomeados nem em containers rodando.
echo.

choice /C SN /M "Continuar com a limpeza?"
if errorlevel 2 goto end

echo.
echo Limpando cache de build (BuildKit)...
docker builder prune -a -f

echo.
echo Prune geral (imagens, containers, redes e volumes ANONIMOS)...
docker system prune -a --volumes -f

echo.
echo ==== Uso de disco do Docker (DEPOIS) ====
docker system df

:end
echo.
echo Concluido. Se precisar, reinicie o Docker Desktop.
exit /b
