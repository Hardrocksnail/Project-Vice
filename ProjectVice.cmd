@echo off
rem Project Vice: a launcher for VIctory-NVIDIA-8GB (ProjectVice.ps1), its settings kept in
rem settings.json here.
rem   ProjectVice.cmd           the window
rem   ProjectVice.cmd -Play     the title with the saved settings, no window (the F1 menu's
rem                             SAVE AND RESTART NOW starts it so)
rem   ProjectVice.cmd -DryRun   the switches the saved settings give
if "%~1"=="" (
  start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0ProjectVice.ps1"
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0ProjectVice.ps1" %*
)
