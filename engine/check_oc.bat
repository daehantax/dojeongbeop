@echo off
chcp 65001 >nul
set PYTHONIOENCODING=utf-8
rem 인증값(OC)이 통하는지 한 번만 시험합니다. 더블클릭해서 실행합니다.
rem 먼저 engine 폴더에 LAW_OC.txt 파일을 만들고 첫 줄에 인증값만 적어 둡니다.
cd /d "%~dp0.."
python engine\lawwatch.py --check
pause
