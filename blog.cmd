@echo off
chcp 65001 >nul

:menu
cls
echo ===========================
echo    博客操作菜单
echo ===========================
echo 1. 本地预览 (pnpm dev)
echo 2. 创建新文章 (pnpm new-post)
echo 3. 构建网站 (pnpm build)
echo 4. 预览构建 (pnpm preview)
echo 5. 部署到 GitHub (git push)
echo 6. 一键创建文章
echo 0. 退出
echo ===========================

set /p choice="请输入数字: "

if "%choice%"=="1" (
    pnpm dev
    goto menu
)
if "%choice%"=="2" (
    set /p "title=文章标题: "
    pnpm new-post "%title%"
    echo.
    pause
    goto menu
)
if "%choice%"=="3" (
    pnpm build
    echo ✅ 构建完成！
    pause
    goto menu
)
if "%choice%"=="4" (
    pnpm preview
    goto menu
)
if "%choice%"=="5" (
    git add .
    git commit -m "Auto update: %date%"
    git push origin main
    echo ✅ 部署中...
    echo 👉 查看: https://github.com/sunycoder/blogs/actions
    pause
    goto menu
)
if "%choice%"=="6" (
    set /p "title=文章标题: "
    pnpm new-post "%title%"
    echo.
    echo ✅ 文章已创建！
    echo 📂 文件位置: src\content\posts\
    echo 💡 编辑完成后，回到菜单按【5】部署
    pause
    goto menu
)
if "%choice%"=="0" exit

goto menu