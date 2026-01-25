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
echo 5. 部署到 GitHub (拉取+推送)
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
    echo 🔄 正在拉取远程更新...
    git pull --no-edit
    
    if %errorlevel% neq 0 (
        echo.
        echo ❌ 拉取失败！请手动解决冲突
        echo 💡 执行: git status 查看冲突文件
        pause
        goto menu
    )
    
    git add .
    git commit -m "Auto update: %date%"
    git push origin main
    
    echo.
    echo ✅ 部署成功！
    echo 👉 查看状态: https://github.com/sunycoder/blogs/actions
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