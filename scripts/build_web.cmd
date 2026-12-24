@echo off
rem One-click Web export to docs/ (GitHub Pages source: main branch /docs)
setlocal
set "ROOT=%~dp0.."
set "GODOT=D:\Dev\Godot\godot.cmd"

if not exist "%ROOT%\docs" mkdir "%ROOT%\docs"
if not exist "%ROOT%\docs\.gdignore" type nul > "%ROOT%\docs\.gdignore"

call "%GODOT%" --headless --path "%ROOT%" --import
if errorlevel 1 (
  echo [build_web] import failed
  exit /b %errorlevel%
)

call "%GODOT%" --headless --path "%ROOT%" --export-release "Web"
if errorlevel 1 (
  echo [build_web] export failed
  exit /b %errorlevel%
)

echo [build_web] OK: docs/index.html
exit /b 0
