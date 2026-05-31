@echo off
echo =======================================================
echo ===    Mira Sync Windows Build & Package System    ===
echo =======================================================
echo.

:: Navigate up to the project root directory
cd %~dp0\..

echo [1/4] Cleaning build cache...
call flutter clean

echo.
echo [2/4] Fetching Flutter dependencies...
call flutter pub get

echo.
echo [3/4] Compiling Windows release package...
call flutter build windows --release

if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [ERROR] Build failed! 
    echo Please make sure you have Visual Studio installed with the "Desktop development with C++" workload active.
    echo.
    pause
    exit /b %ERRORLEVEL%
)

:: Define deployment path on user's Windows Desktop
set "DEST=%USERPROFILE%\Desktop\MiraSync_Windows"

echo.
echo [4/4] Deploying compiled release package to Windows Desktop...
if exist "%DEST%" rmdir /s /q "%DEST%"
mkdir "%DEST%"

:: Copy the entire compiled release directory (executable, dlls, assets) to Desktop
xcopy /E /I /Y "build\windows\x64\runner\Release" "%DEST%"

echo.
echo =======================================================
echo SUCCESS! Mira Sync has been compiled successfully.
echo.
echo Your ready-to-run Windows application is located at:
echo %DEST%
echo.
echo To launch the application:
echo 1. Open the folder: MiraSync_Windows
echo 2. Double-click the executable: Mira Sync.exe
echo =======================================================
echo.
pause
