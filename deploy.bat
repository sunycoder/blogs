@echo off
setlocal

echo ===========================
echo    博客一键部署
echo ===========================

:: 检查是否有修改
git status --porcelain | findstr /R ".md\|config.ts\|astro.config.mjs" >nul
if %errorlevel% equ 0 (
    echo [INFO] 发现文件修改，正在提交...
    
    :: 添加所有修改
    git add .
    
    :: 自动提交（带时间戳）
    for /f "tokens=2-4 delims=/ " %%a in ('date /t') do set mydate=%%c-%%a-%%b
    for /f "tokens=1-2 delims=: " %%a in ('time /t') do set mytime=%%a%%b
    git commit -m "Auto update: %mydate% %mytime%"
    
    :: 推送到 GitHub
    git push origin main
    
    echo.
    echo ? 推送完成！等待 GitHub Actions 部署...
    echo ?? 查看部署进度: https://github.com/sunycoder/blogs/actions
) else (
    echo [INFO] 暂无文件修改
)

echo.
echo ?? 完成！
pause