@echo off
title AI Relay - ChatGPT and Claude
cd /d "%~dp0"
if not exist ".env" (
  echo.
  echo  No .env file found. Copy .env.example to .env and add your API keys first.
  echo.
  pause
  exit /b 1
)
node relay.mjs %*
echo.
pause
