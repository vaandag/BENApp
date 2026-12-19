@echo off
setlocal
set "PHP_EXE=D:\php\php.exe"
set "PUBLIC_DIR=%~dp0public"
set "ROUTER=%PUBLIC_DIR%\router.php"
if not exist "%PHP_EXE%" (
  echo PHP bulunamadi: %PHP_EXE%
  echo PHP yolunu bu dosyada duzenleyin.
  pause
  exit /b 1
)
if not exist "%ROUTER%" (
  echo API router bulunamadi: %ROUTER%
  pause
  exit /b 1
)
REM Local development default: user ID 1 is the BEN admin for testing.
REM Set BEN_ADMIN_USER_IDS before launching to override this default.
if not defined BEN_ADMIN_USER_IDS (
  set "BEN_ADMIN_USER_IDS=1"
)
REM Local development disables the production moderation gate unless explicitly overridden.
REM Production PHP-FPM must set BEN_MODERATION_REQUIRED=1 and supply the reviewed term list.
if not defined BEN_MODERATION_REQUIRED (
  set "BEN_MODERATION_REQUIRED=0"
)

echo BEN yonetici kullanici ID'leri: %BEN_ADMIN_USER_IDS%
echo BEN API baslatiliyor: http://0.0.0.0:8080
echo API sanal yollari router.php uzerinden index.php dosyasina yonlendirilecek.
"%PHP_EXE%" -d upload_max_filesize=32M -d post_max_size=40M -d max_execution_time=120 -d max_input_time=120 -S 0.0.0.0:8080 -t "%PUBLIC_DIR%" "%ROUTER%"
endlocal
