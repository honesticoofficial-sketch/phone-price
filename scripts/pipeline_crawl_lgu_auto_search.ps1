[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Write-Host "=========================================================="
Write-Host " [LGU+ 실시간 검색 기반 100% 실측 자동 크롤러 (2025~2026 저가·키즈 포함)]"
Write-Host " - 검색 버튼: .c-ibtn-find (문자삭제 버튼 .c-btn-clear 오클릭 원천 차단)"
Write-Host " - 플래그십 & 2025~2026 A시리즈: 프리미어슈퍼/플러스플랜115 (115,000원)"
Write-Host " - 2025~2026 키즈폰 (isKids=true): 데이터플랜750M(키즈+2.5GB) (29,000원)"
Write-Host "=========================================================="

$edgePath = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
$port = 9268

cmd.exe /c "taskkill /f /im msedge.exe 2>nul" | Out-Null
Start-Sleep -Milliseconds 800

$proc = Start-Process -FilePath $edgePath -ArgumentList "--remote-debugging-port=$port", "--headless=new", "--disable-gpu", "--window-size=1600,1200", "about:blank" -PassThru
Start-Sleep -Seconds 3

$ws = $null
$cts = $null

try {
    $tabs = Invoke-RestMethod -Uri "http://localhost:$port/json/list"
    $pageTab = $tabs | Where-Object { $_.type -eq "page" } | Select-Object -First 1

    $ws = [System.Net.WebSockets.ClientWebSocket]::new()
    $cts = [System.Threading.CancellationTokenSource]::new()
    $ws.ConnectAsync([System.Uri]::new($pageTab.webSocketDebuggerUrl), $cts.Token).Wait()

    $cmdId = 1
    function Invoke-CDP($method, $params = @{}) {
        $script:cmdId++
        $msg = @{ id = $script:cmdId; method = $method; params = $params } | ConvertTo-Json -Depth 10 -Compress
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($msg)
        $ws.SendAsync([System.ArraySegment[byte]]::new($bytes), [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cts.Token).Wait()

        $buffer = [byte[]]::new(65536 * 8)
        $ms = [System.IO.MemoryStream]::new()
        do {
            $result = $ws.ReceiveAsync([System.ArraySegment[byte]]::new($buffer), $cts.Token).Result
            $ms.Write($buffer, 0, $result.Count)
        } while (-not $result.EndOfMessage)

        return [System.Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
    }

    Write-Host "1. LGU+ 공식 공시지원금 페이지 접속..."
    Invoke-CDP "Page.navigate" @{ url = "https://www.lguplus.com/mobile/financing-model" }
    Start-Sleep -Seconds 7

    Write-Host "2. 115k 요금제 선택 및 적용..."
    Invoke-CDP "Runtime.evaluate" @{ expression = "(() => { const b = Array.from(document.querySelectorAll('button')).find(x => x.innerText.includes('더 많은 요금제 보기')); if (b) b.click(); })()" }
    Start-Sleep -Seconds 2
    Invoke-CDP "Runtime.evaluate" @{ expression = "(() => { const t = Array.from(document.querySelectorAll('label, button')).find(x => x.innerText.includes('115,000') && x.offsetParent !== null); if (t) t.click(); })()" }
    Start-Sleep -Seconds 1
    Invoke-CDP "Runtime.evaluate" @{ expression = "(() => { const b = Array.from(document.querySelectorAll('button')).find(x => (x.innerText.includes('적용') || x.innerText.includes('확인')) && x.offsetParent !== null); if (b) b.click(); })()" }
    Start-Sleep -Seconds 3

    # 검색 대상 키워드 분리:
    # - 플래그십: 번이(MNP)/기변(CHG)만 수집 (신규 미수집)
    # - 2025~2026 저가 A시리즈: 신규(NEW)/번이(MNP)만 수집 (기변 미수집)
    # - 2025~2026 키즈폰(isKids=true): 29,000원 키즈요금제 기준 신규(NEW)/번이(MNP)만 수집
    $flagshipKeywords = @("iPhone 18", "iPhone 17", "iPhone 16", "iPhone 15", "S26", "S25", "S24", "S23", "Fold", "Flip")
    $budgetKeywords = @("A18", "A17", "A37", "A36", "Buddy5", "Buddy4")
    $searchKeywords = $flagshipKeywords + $budgetKeywords
    $kidsKeywords = @("무너에디션2", "키즈폰")

    $crawledLguMap = @{}

    # 개통유형 순회
    $scrbList = @(
        @{ code = "MNP"; name = "번호이동" },
        @{ code = "CHG"; name = "기기변경" },
        @{ code = "NEW"; name = "신규가입" }
    )

    foreach ($scrb in $scrbList) {
        $sCode = $scrb.code
        $sName = $scrb.name
        Write-Host "`n>>> [LGU+ $sName ($sCode)] 라디오 전환..."

        Invoke-CDP "Runtime.evaluate" @{
            expression = @"
                (() => {
                    const l = Array.from(document.querySelectorAll('label')).find(x => x.innerText.trim() === '$sName' && x.offsetParent !== null);
                    if (l) l.click();
                })()
"@
        }
        Start-Sleep -Seconds 2

        foreach ($kw in $searchKeywords) {
            # Search with .c-ibtn-find
            Invoke-CDP "Runtime.evaluate" @{
                expression = @"
                    (() => {
                        const inp = document.getElementById('cfrmSearch-1-1');
                        if (!inp) return;
                        inp.value = '$kw';
                        inp.dispatchEvent(new Event('input', { bubbles: true }));
                        inp.dispatchEvent(new Event('change', { bubbles: true }));
                        const findBtn = document.querySelector('.c-ibtn-find');
                        if (findBtn) findBtn.click();
                    })()
"@
            }
            Start-Sleep -Seconds 2

            # Extract rows
            $extract = Invoke-CDP "Runtime.evaluate" @{
                expression = @"
                    (() => {
                        const t = document.querySelectorAll('table')[1] || document.querySelector('table');
                        if (!t) return [];
                        return Array.from(t.querySelectorAll('tbody tr')).map(tr => {
                            return Array.from(tr.querySelectorAll('td, th')).map(c => c.innerText.trim().replace(/\s+/g, ' '));
                        }).filter(r => r.length >= 5 && !r[0].includes('검색 결과가 없습니다'));
                    })()
"@
                returnByValue = $true
            }

            $rows = $extract.result.result.value
            $matchCount = 0
            if ($rows) {
                foreach ($r in $rows) {
                    $mName = $r[0]
                    # Filter out helper rows, 2024년 이전 구형, 외산/워치/태블릿/폴더폰 제외
                    if ($mName -match '유지|선택약정') { continue }
                    if ($mName -match '(?i)워치|Watch|탭|Tab|패드|Pad|iPad|버즈|샤오미|홍미|모토|Moto|ZTE|스타일\s*폴더|클래식\s*폴더') { continue }
                    if ($mName -match '(?i)A1[0-6]\b|A2[0-5]\b|A3[0-5]\b|A5[0-5]\b|버디\s*[1-3]\b|Buddy\s*[1-3]\b|춘식이|SM-A165N-UM|SM-A155|SM-A165N\b|SM-A245|SM-A256|SM-A346|SM-A356') { continue }
                    $isKidsItem = ($mName -match '(?i)무너에디션2|SM-A175N-M2|키즈폰')
                    if ($isKidsItem) { continue } # 키즈폰은 아래 29,000원 키즈 전용 요금제 단계에서 별도 수집
                    $isBudgetA = ($mName -match '(?i)(갤럭시\s*A|Galaxy\s*A|SM-A)(1[7-9]|2[6-9]|3[6-9]|5[6-9])|Buddy\s*[4-9]|버디\s*[4-9]')
                    if ((-not $isBudgetA) -and $sCode -eq "NEW") { continue } # 고가폰 신규 미수집
                    if ($isBudgetA -and $sCode -eq "CHG") { continue }       # 저가 A시리즈 기변 미수집

                    $fPrice = [int]($r[1] -replace '[^0-9]', '')
                    $sAmt = [int]($r[4] -replace '[^0-9]', '')
                    $dDate = $r[2]

                    $key = $mName.Trim()
                    if (-not $crawledLguMap.ContainsKey($key)) {
                        $crawledLguMap[$key] = @{
                            model = $key
                            isBudgetOrKids = [bool]$isBudgetA
                            isKids = $false
                            factoryPrice = $fPrice
                            planName = "5G 프리미어 슈퍼 (115,000원)"
                            planPrice = 115000
                            subsidies = if ($isBudgetA) { @{ NEW = 0; MNP = 0 } } else { @{ MNP = 0; CHG = 0 } }
                            effDate = $dDate
                        }
                    }
                    $crawledLguMap[$key].subsidies[$sCode] = $sAmt
                    $matchCount++
                }
            }
            Write-Host "    - [$kw] 수집: $matchCount 개 행"
        }
    }

    # 2025~2026 키즈폰 전용: 데이터플랜750M(키즈+2.5GB) 29,000원 기준 수집 (isKids: true)
    Write-Host "`n>>> [LGU+ 키즈폰] 데이터플랜750M(키즈+2.5GB) 29,000원 요금제 전환..."
    Invoke-CDP "Runtime.evaluate" @{ expression = "(() => { const b = Array.from(document.querySelectorAll('button')).find(x => x.innerText.includes('더 많은 요금제 보기')); if (b) b.click(); })()" } | Out-Null
    Start-Sleep -Seconds 2
    Invoke-CDP "Runtime.evaluate" @{ expression = "(() => { const t = Array.from(document.querySelectorAll('label, button')).find(x => x.offsetParent !== null && (x.innerText.includes('750MB') || x.innerText.includes('750M')) && x.innerText.includes('29,000')); if (t) t.click(); })()" } | Out-Null
    Start-Sleep -Seconds 1
    Invoke-CDP "Runtime.evaluate" @{ expression = "(() => { const b = Array.from(document.querySelectorAll('button')).find(x => (x.innerText.includes('적용') || x.innerText.includes('확인')) && x.offsetParent !== null); if (b) b.click(); })()" } | Out-Null
    Start-Sleep -Seconds 3

    # 키즈폰은 기변 불가 -> 신규가입(NEW) / 번호이동(MNP)만 수집!
    $kidsScrbList = @(
        @{ code = "NEW"; name = "신규가입" },
        @{ code = "MNP"; name = "번호이동" }
    )
    foreach ($scrb in $kidsScrbList) {
        $sCode = $scrb.code
        $sName = $scrb.name
        Invoke-CDP "Runtime.evaluate" @{
            expression = "(() => { const l = Array.from(document.querySelectorAll('label')).find(x => x.innerText.trim() === '$sName' && x.offsetParent !== null); if (l) l.click(); })()"
        } | Out-Null
        Start-Sleep -Seconds 2

        foreach ($kw in $kidsKeywords) {
            Invoke-CDP "Runtime.evaluate" @{
                expression = "(() => { const inp = document.getElementById('cfrmSearch-1-1'); if (!inp) return; inp.value = '$kw'; inp.dispatchEvent(new Event('input', { bubbles: true })); inp.dispatchEvent(new Event('change', { bubbles: true })); const findBtn = document.querySelector('.c-ibtn-find'); if (findBtn) findBtn.click(); })()"
            } | Out-Null
            Start-Sleep -Seconds 2
            $extractK = Invoke-CDP "Runtime.evaluate" @{
                expression = "(() => { const t = document.querySelectorAll('table')[1] || document.querySelector('table'); if (!t) return []; return Array.from(t.querySelectorAll('tbody tr')).map(tr => Array.from(tr.querySelectorAll('td, th')).map(c => c.innerText.trim().replace(/\s+/g, ' '))).filter(r => r.length >= 5 && !r[0].includes('검색 결과가 없습니다')); })()"
                returnByValue = $true
            }
            if ($extractK.result.result.value) {
                foreach ($r in $extractK.result.result.value) {
                    $mName = $r[0]
                    if ($mName -match '유지|선택약정|춘식이|SM-A165N-UM|SM-A245') { continue }
                    if ($mName -notmatch '(?i)무너에디션2|SM-A175N-M2|키즈폰') { continue }
                    $fPrice = [int]($r[1] -replace '[^0-9]', '')
                    $sAmt = [int]($r[4] -replace '[^0-9]', '')
                    $dDate = $r[2]
                    $key = $mName.Trim()
                    if (-not $crawledLguMap.ContainsKey($key)) {
                        $crawledLguMap[$key] = @{
                            model = $key
                            isBudgetOrKids = $true
                            isKids = $true
                            factoryPrice = $fPrice
                            planName = "데이터플랜750M(키즈+2.5GB) (29,000원)"
                            planPrice = 29000
                            subsidies = @{ NEW = 0; MNP = 0 }
                            effDate = $dDate
                        }
                    }
                    $crawledLguMap[$key].subsidies[$sCode] = $sAmt
                }
            }
        }
    }

    Write-Host "`n=== LGU+ 공식 검색 기반 총 수집 단말 수: $($crawledLguMap.Keys.Count) 개 ==="
    $finalList = $crawledLguMap.Values | Sort-Object model

    $outJson = Join-Path $repoRoot "data\lgu_pipeline_crawled.json"
    $finalList | ConvertTo-Json -Depth 5 | Set-Content -Path $outJson -Encoding UTF8
    Write-Host "저장 완료: $outJson"

    # Display iPhone 17 & 18 rows
    Write-Host "`n=== [LGU+ 공식 실측 결과 요약] ==="
    $finalList | Where-Object { $_.model -like "*17*" -or $_.model -like "*18*" } | 
        Select-Object model, factoryPrice, @{n="신규";e={$_.subsidies.NEW}}, @{n="번이";e={$_.subsidies.MNP}}, @{n="기변";e={$_.subsidies.CHG}} | 
        Format-Table -AutoSize | Out-String | Write-Host

} finally {
    if ($ws -and $ws.State -eq 'Open') {
        $ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, "Done", [System.Threading.CancellationToken]::None).Wait()
    }
    if ($proc -and -not $proc.HasExited) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
}
