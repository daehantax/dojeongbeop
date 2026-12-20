@echo off
chcp 65001 >nul
set PYTHONIOENCODING=utf-8
rem 사무실 PC에서 주 1회 돌릴 때 쓰는 파일 (Windows 작업 스케줄러에 등록)
rem 1) 아래 LAW_OC 값을 국가법령정보 Open API 인증값으로 바꿉니다.
rem 2) 이 파일이 있는 폴더의 한 단계 위(레포 맨 위)에서 실행됩니다.
set LAW_OC=여기에_인증값
cd /d "%~dp0.."
python engine\test_lawwatch.py || goto :eof
python engine\lawwatch.py
pause
