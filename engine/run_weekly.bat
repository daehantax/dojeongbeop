@echo off
chcp 65001 >nul
set PYTHONIOENCODING=utf-8
rem 사무실 PC에서 주 1회 돌리는 파일입니다 (Windows 작업 스케줄러에 등록).
rem 인증값은 engine\LAW_OC.txt 첫 줄에서 읽습니다. 이 파일은 깃허브에 올라가지 않습니다.
rem 결과는 engine\reports 폴더에 날짜.md 로 생깁니다.
cd /d "%~dp0.."
python engine\test_lawwatch.py || goto :end
python engine\lawwatch.py
:end
pause
