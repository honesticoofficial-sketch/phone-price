[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

# LGU+ 공식 공시지원금 수집 래퍼 (플래그십 115k + 2025~2026 A시리즈 115k + 2025~2026 키즈폰 29k)
& (Join-Path $PSScriptRoot "pipeline_crawl_lgu_auto_search.ps1")
