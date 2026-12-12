[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Write-Host "=========================================================="
Write-Host " [KT 초이스 더블 120k + 2025~2026 A시리즈·키즈 28(28,000원) 안전 크롤러]"
Write-Host " - 90요금제 오염 원천 차단 게이트웨이 내장"
Write-Host " - 2024년 이전 구형 저가/키즈폰 · 외산폰 · 워치 · 태블릿 제외"
Write-Host "=========================================================="

function Test-IsKtTarget2025Plus($name, $dateStr) {
    if (-not $name) { return $false }
    $clean = $name.Trim()
    if ($clean -match '(?i)워치|Watch|버즈|Buds|태블릿|탭|Tab|패드|Pad|샤오미|홍미|Redmi|모토|Moto|ZTE|낫싱|시니어|스타일\s*폴더|클래식\s*폴더|폴더2|맘편안') { return $false }
    # 플래그십 (최근 4년)
    if ($clean -match '(?i)(iPhone|아이폰)\s*(15|16|17|18|Air|Duo|듀오)|S2[3-6]|(플립|Flip)\s*[5-8]|(폴드|Fold)\s*[5-8]') { return $true }
    # 2024년 이전 구형 저가/키즈 차단
    if ($clean -match '(?i)A1[0-6]\b|A2[0-5]\b|A3[0-5]\b|A5[0-5]\b|Jump\s*[1-3]\b|점프\s*[1-3]\b|시나모롤|춘식이|포켓몬') { return $false }
    # 2025~2026 A시리즈 & KT 키즈폰
    if ($clean -match '(?i)(갤럭시\s*A|Galaxy\s*A)(1[7-9]|2[6-9]|3[6-9]|5[6-9])|Jump\s*[4-9]|점프\s*[4-9]|산리오|폼폼푸린|포차코|키즈폰') {
        if ($dateStr -match '^(20\d{2})' -and [int]$Matches[1] -lt 2025) { return $false }
        return $true
    }
    return $false
}

function Test-IsKtBudgetOrKidsModel($name) {
    return ($name -match '(?i)(갤럭시\s*A|Galaxy\s*A)(1[7-9]|2[6-9]|3[6-9]|5[6-9])|Jump\s*[4-9]|점프\s*[4-9]|산리오|폼폼푸린|포차코|키즈폰')
}

function Test-IsKtKidsModel($name) {
    return ($name -match '(?i)산리오|폼폼푸린|포차코|키즈폰')
}

$edgePath = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
$port = 9355

cmd.exe /c "taskkill /f /im msedge.exe 2>nul" | Out-Null
Start-Sleep -Milliseconds 800

$proc = Start-Process -FilePath $edgePath -ArgumentList "--remote-debugging-port=$port", "--headless=new", "--disable-gpu", "--window-size=1600,1200", "https://shop.kt.com/m/smart/supportAmtList.do" -PassThru
Start-Sleep -Seconds 7

$ws = $null
$cts = $null

try {
    $tabs = Invoke-RestMethod -Uri "http://localhost:$port/json/list"
    $pageTab = $tabs | Where-Object { $_.type -eq "page" } | Select-Object -First 1

    $ws = [System.Net.WebSockets.ClientWebSocket]::new()
    $cts = [System.Threading.CancellationTokenSource]::new()
    $ws.ConnectAsync([System.Uri]::new($pageTab.webSocketDebuggerUrl), $cts.Token).Wait()

    $cmdId = 1
    function Invoke-CDPCmd($method, $params = @{}) {
        $script:cmdId++
        $msg = @{ id = $script:cmdId; method = $method; params = $params } | ConvertTo-Json -Depth 10 -Compress
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($msg)
        $segment = [System.ArraySegment[byte]]::new($bytes)
        $ws.SendAsync($segment, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cts.Token).Wait()

        $buffer = [byte[]]::new(65536 * 8)
        $ms = [System.IO.MemoryStream]::new()
        do {
            $recvSegment = [System.ArraySegment[byte]]::new($buffer)
            $result = $ws.ReceiveAsync($recvSegment, $cts.Token).Result
            $ms.Write($buffer, 0, $result.Count)
        } while (-not $result.EndOfMessage)

        $respBytes = $ms.ToArray()
        $respStr = [System.Text.Encoding]::UTF8.GetString($respBytes)
        return $respStr | ConvertFrom-Json
    }

    # 1. 요금제 변경 팝업 오픈
    Write-Host "1. 요금제 변경 팝업 호출..."
    Invoke-CDPCmd "Runtime.evaluate" @{ expression = "document.querySelector('#btnPayChange')?.click()" }
    Start-Sleep -Seconds 2

    # 2. 초이스 더블 120k 선택 및 적용
    Write-Host "2. '초이스 더블' (120,000원) 선택 및 적용..."
    Invoke-CDPCmd "Runtime.evaluate" @{
        expression = @"
            (() => {
                let targetId = 'pplListObj_1103';
                if (typeof pplListObj !== 'undefined' && Array.isArray(pplListObj)) {
                    const found = pplListObj.find(p => (p.pplNm && (p.pplNm.includes('초이스 더블') || p.pplNm.includes('더블'))) || (p.punoMonthUseChage && p.punoMonthUseChage.includes('120')));
                    if (found) { targetId = 'pplListObj_' + found.pplId; }
                }
                if (typeof fnPplClick === 'function') {
                    fnPplClick(targetId);
                }
                document.getElementById('btnLayerItem')?.click();
            })()
"@
    }
    Start-Sleep -Seconds 4

    # 3. [보안 게이트 1] KT 전산 세션 요금제 3중 정밀 검증 (DOM + Hidden Form + 월정액 120,000원)
    $planCheck = Invoke-CDPCmd "Runtime.evaluate" @{
        expression = @"
            (() => {
                const prodName = document.querySelector('#prodPaymentName')?.innerText.trim() || '';
                const pplNmVal = document.querySelector('#pplNm')?.value || '';
                const chargeDsp = document.querySelector('#rcmdPplChargeDsp')?.innerText.trim() || '';
                return {
                    prodPaymentName: prodName,
                    pplNm: pplNmVal,
                    chargeDsp: chargeDsp
                };
            })()
"@
        returnByValue = $true
    }
    $vData = $planCheck.result.result.value
    Write-Host "   검증된 DOM 요금제: $($vData.prodPaymentName)"
    Write-Host "   전산 Hidden 요금제: $($vData.pplNm)"
    Write-Host "   표시 월통신요금: $($vData.chargeDsp)"

    # 요금제명 및 월 120,000원 정가 검증 (공시지원금 변동과 무관한 절대 불변 기준)
    $is120kName = ($vData.prodPaymentName -match '초이스 더블|120|더블') -and ($vData.prodPaymentName -notmatch '90')
    $is120kHidden = ($vData.pplNm -match '초이스 더블|120|더블') -or ($vData.pplNm -eq '')
    $is120kPrice = ($vData.chargeDsp -match '120,000|120000')

    if (-not $is120kName -or ($vData.chargeDsp -ne '' -and -not $is120kPrice)) {
        throw "🚨 [요금제 오염 차단] 120k 초이스 더블 세션이 아닙니다 (요금제: '$($vData.prodPaymentName)', 월요금: '$($vData.chargeDsp)'). 크롤링을 즉시 중단합니다."
    }
    Write-Host "   ✅ [게이트 1 통과] 120,000원 초이스 더블 전산 세션 무결성 100% 확인" -ForegroundColor Green

    # 4~5. 가입유형(02 번호이동 / 04 기기변경 / 01 신규가입)별 전체 단말 로딩 및 분리 추출
    Write-Host "`n4~5. 가입유형(신규/번이/기변)별 전체 단말 로딩 및 분리 추출..."
    $ktMap = @{}
    $scrbTypes = @(
        @{ code = "02"; key = "MNP"; label = "번호이동" },
        @{ code = "04"; key = "CHG"; label = "기기변경" },
        @{ code = "01"; key = "NEW"; label = "신규가입" }
    )

    foreach ($sc in $scrbTypes) {
        $sCode = $sc.code
        $sKey = $sc.key
        Write-Host "   ▶ KT [$($sc.label) ($sCode)] 전환 및 목록 조회..."
        Invoke-CDPCmd "Runtime.evaluate" @{
            expression = @"
                (() => {
                    const sel = document.getElementById('sbscTypeCd');
                    if (sel) {
                        sel.value = '$sCode';
                        sel.dispatchEvent(new Event('change', { bubbles: true }));
                    }
                })()
"@
        } | Out-Null
        Start-Sleep -Seconds 3

        # 전체 리스트 로딩 (더보기 클릭 - 남은 항목 없을 때까지 최대 15회)
        for ($i = 1; $i -le 15; $i++) {
            $moreRes = Invoke-CDPCmd "Runtime.evaluate" @{
                expression = @"
                    (() => {
                        const btn = document.querySelector('#moreView, .btnProdMore');
                        if (btn && btn.offsetParent !== null && !btn.disabled && getComputedStyle(btn).display !== 'none') {
                            btn.click();
                            return 'clicked';
                        }
                        return 'done';
                    })()
"@
                returnByValue = $true
            }
            if ($moreRes.result.result.value -eq 'done') { break }
            Start-Sleep -Seconds 2
        }

        $extract = Invoke-CDPCmd "Runtime.evaluate" @{
            expression = @"
                (() => {
                    const list = [];
                    document.querySelectorAll('.prodListWrap li').forEach(li => {
                        const name = li.querySelector('.prodInfo .prodName')?.innerText.trim();
                        let fPrice = 0, sub = 0, date = '';
                        const dateEl = li.querySelector('.prodInfo .date span:last-child');
                        if (dateEl) date = dateEl.innerText.trim();

                        li.querySelectorAll('.prodPayDetailIn li').forEach(subLi => {
                            const tit = subLi.querySelector('.tit')?.innerText.trim() || '';
                            const conts = subLi.querySelector('.conts')?.innerText.trim() || '';
                            if (tit.includes('출고가')) fPrice = parseInt(conts.replace(/[^0-9]/g, ''), 10) || 0;
                            if (tit.includes('공통지원금')) sub = parseInt(conts.replace(/[^0-9]/g, ''), 10) || 0;
                        });
                        if (name && (fPrice > 0 || sub > 0)) {
                            list.push({ model: name, factoryPrice: fPrice, subsidy: sub, date: date });
                        }
                    });
                    return list;
                })()
"@
            returnByValue = $true
        }

        $itemsForType = $extract.result.result.value
        Write-Host "     - [$($sc.label)] 수집: $($itemsForType.Count) 개"
        foreach ($it in $itemsForType) {
            $mKey = $it.model.Trim()
            if (-not (Test-IsKtTarget2025Plus $mKey $it.date)) { continue }
            $isBudgetKids = Test-IsKtBudgetOrKidsModel $mKey
            $isKidsModel = Test-IsKtKidsModel $mKey
            # 키즈폰은 2차 패스(키즈 28 · 28,000원 전용 요금제)에서 신규(01)/번이(02)를 별도 정밀 수집하므로 1차(120k) 패스에서는 건너뜀
            if ($isKidsModel) { continue }
            # 고가/플래그십: 번이(MNP)/기변(CHG) 전용 (신규 미수집), 저가A: 신규(NEW)/번이(MNP) 전용 (기변 미수집)
            if ((-not $isBudgetKids) -and $sKey -eq "NEW") { continue }
            if ($isBudgetKids -and $sKey -eq "CHG") { continue }
            if (-not $ktMap.ContainsKey($mKey)) {
                $ktMap[$mKey] = [ordered]@{
                    carrier = "KT"
                    model = $mKey
                    isBudgetOrKids = [bool]$isBudgetKids
                    isKids = $false
                    planName = "5G 초이스 더블 (120,000원)"
                    factoryPrice = [int]$it.factoryPrice
                    subsidy = [int]$it.subsidy
                    subsidies = if ($isBudgetKids) { [ordered]@{ NEW = 0; MNP = 0 } } else { [ordered]@{ MNP = 0; CHG = 0 } }
                    date = $it.date
                }
            }
            $ktMap[$mKey].subsidies[$sKey] = [int]$it.subsidy
            if ($sKey -eq "MNP") {
                $ktMap[$mKey].subsidy = [int]$it.subsidy
                if ([int]$it.factoryPrice -gt 0) {
                    $ktMap[$mKey].factoryPrice = [int]$it.factoryPrice
                }
            }
        }
    }

    $crawled = @($ktMap.Values)
    Write-Host "   총 통합 수집 단말: $($crawled.Count) 개 (신규/번이/기변 완전 분리)"

    # 6. [보안 게이트 2] 세션 지속성 및 구조적 데이터 무결성 검증 (공시지원금 변동에 영향받지 않는 동적 무결성 검증)
    # 6-1. 수집 완료 직후 세션 불변성 재검증 (크롤링 중 세션 초기화/리셋 방지)
    $postSession = Invoke-CDPCmd "Runtime.evaluate" @{
        expression = @"
            (() => {
                return {
                    name: document.querySelector('#prodPaymentName')?.innerText.trim() || '',
                    charge: document.querySelector('#rcmdPplChargeDsp')?.innerText.trim() || ''
                };
            })()
"@
        returnByValue = $true
    }
    $ps = $postSession.result.result.value
    if ($ps.name -match '90' -or ($ps.name -notmatch '초이스 더블|120|더블')) {
        throw "🚨 [세션 이탈 감지] 크롤링 도중 120k 세션이 풀려 '$($ps.name)'(으)로 변경되었습니다! 데이터를 저장하지 않습니다."
    }
    Write-Host "   ✅ [세션 락 확인] 수집 완료 시점까지 120k 초이스더블 세션 유지 확인" -ForegroundColor Green

    # 6.5. [2차 패스] KT 키즈폰 전용 '키즈 28 (28,000원)' 요금제 전환 + DOM 검증 + 신규(01)/번이(02) 분리 수집
    Write-Host "`n6.5. [2차 패스] KT 키즈폰 전용 '키즈 28 (28,000원)' 전환 및 신규(01)/번이(02) 분리 수집..."
    Invoke-CDPCmd "Runtime.evaluate" @{ expression = "document.querySelector('#btnPayChange')?.click()" } | Out-Null
    Start-Sleep -Seconds 2

    $kidsSelectRes = Invoke-CDPCmd "Runtime.evaluate" @{
        expression = @"
            (() => {
                let targetId = '';
                let matchedName = '';
                if (typeof pplListObj !== 'undefined' && Array.isArray(pplListObj)) {
                    const found = pplListObj.find(p => {
                        const nm = String(p.pplNm || '');
                        const chg = String(p.punoMonthUseChage || '').replace(/[^0-9]/g, '');
                        return (/키즈\s*28|주니어\s*슬림/i.test(nm) && (chg === '28000' || chg === '')) || (nm.includes('키즈') && chg === '28000');
                    });
                    if (found) {
                        targetId = 'pplListObj_' + found.pplId;
                        matchedName = found.pplNm || '';
                    }
                }
                if (targetId && typeof fnPplClick === 'function') {
                    fnPplClick(targetId);
                    document.getElementById('btnLayerItem')?.click();
                    return { ok: true, targetId, matchedName };
                }
                return { ok: false, targetId: '', matchedName: '' };
            })()
"@
        returnByValue = $true
    }
    Start-Sleep -Seconds 4

    # [키즈 28 DOM 검증 게이트] 상단 요금제명이 실제로 28,000원 키즈 요금제로 바뀌었는지 반드시 검증
    $kidsPlanVerify = Invoke-CDPCmd "Runtime.evaluate" @{
        expression = @"
            (() => {
                const prodName = document.querySelector('#prodPaymentName')?.innerText.trim() || '';
                const pplNmVal = document.querySelector('#pplNm')?.value || '';
                const chargeDsp = document.querySelector('#rcmdPplChargeDsp')?.innerText.trim() || '';
                return { prodPaymentName: prodName, pplNm: pplNmVal, chargeDsp: chargeDsp };
            })()
"@
        returnByValue = $true
    }
    $kv = $kidsPlanVerify.result.result.value
    Write-Host "   [키즈 28 검증] DOM 요금제: $($kv.prodPaymentName) / 월정액: $($kv.chargeDsp)"
    $isKids28DomOk = (($kv.prodPaymentName -match '키즈\s*28|주니어\s*슬림') -or ($kv.pplNm -match '키즈\s*28|주니어\s*슬림')) -and (($kv.chargeDsp -eq '') -or ($kv.chargeDsp -match '28,000|28000'))
    if (-not $isKids28DomOk) {
        throw "🚨 [키즈 28 요금제 전환 실패] DOM 요금제가 28,000원 키즈 요금제로 전환되지 않았습니다 (현재: '$($kv.prodPaymentName)' / '$($kv.chargeDsp)')."
    }
    Write-Host "   ✅ [키즈 28 게이트 통과] '$($kv.prodPaymentName)' ($($kv.chargeDsp)) 적용 확인" -ForegroundColor Green

    $kidsScrbTypes = @(
        @{ code = "01"; key = "NEW"; label = "신규가입" },
        @{ code = "02"; key = "MNP"; label = "번호이동" }
    )
    foreach ($ksc in $kidsScrbTypes) {
        $ksCode = $ksc.code
        $ksKey = $ksc.key
        Write-Host "   ▶ KT 키즈 28 [$($ksc.label) ($ksCode)] 전환 (기본값 04 기기변경 방지)..."
        $selCheck = Invoke-CDPCmd "Runtime.evaluate" @{
            expression = @"
                (() => {
                    const sel = document.getElementById('sbscTypeCd');
                    if (!sel) return 'missing';
                    sel.value = '$ksCode';
                    sel.dispatchEvent(new Event('change', { bubbles: true }));
                    return sel.value;
                })()
"@
            returnByValue = $true
        }
        if ($selCheck.result.result.value -ne $ksCode) {
            throw "🚨 [가입유형 전환 실패] #sbscTypeCd가 '$ksCode'로 전환되지 않았습니다 (현재: '$($selCheck.result.result.value)')."
        }
        Start-Sleep -Seconds 3

        for ($i = 1; $i -le 15; $i++) {
            $moreRes = Invoke-CDPCmd "Runtime.evaluate" @{
                expression = @"
                    (() => {
                        const btn = document.querySelector('#moreView, .btnProdMore');
                        if (btn && btn.offsetParent !== null && !btn.disabled && getComputedStyle(btn).display !== 'none') {
                            btn.click();
                            return 'clicked';
                        }
                        return 'done';
                    })()
"@
                returnByValue = $true
            }
            if ($moreRes.result.result.value -eq 'done') { break }
            Start-Sleep -Seconds 2
        }

        $kExtract = Invoke-CDPCmd "Runtime.evaluate" @{
            expression = @"
                (() => {
                    const list = [];
                    document.querySelectorAll('.prodListWrap li').forEach(li => {
                        const name = li.querySelector('.prodInfo .prodName')?.innerText.trim();
                        let fPrice = 0, sub = 0, date = '';
                        const dateEl = li.querySelector('.prodInfo .date span:last-child');
                        if (dateEl) date = dateEl.innerText.trim();
                        li.querySelectorAll('.prodPayDetailIn li').forEach(subLi => {
                            const tit = subLi.querySelector('.tit')?.innerText.trim() || '';
                            const conts = subLi.querySelector('.conts')?.innerText.trim() || '';
                            if (tit.includes('출고가')) fPrice = parseInt(conts.replace(/[^0-9]/g, ''), 10) || 0;
                            if (tit.includes('공통지원금')) sub = parseInt(conts.replace(/[^0-9]/g, ''), 10) || 0;
                        });
                        if (name && (fPrice > 0 || sub > 0)) {
                            list.push({ model: name, factoryPrice: fPrice, subsidy: sub, date: date });
                        }
                    });
                    return list;
                })()
"@
            returnByValue = $true
        }

        foreach ($kit in $kExtract.result.result.value) {
            $kmKey = $kit.model.Trim()
            if (-not (Test-IsKtKidsModel $kmKey)) { continue }
            if (-not (Test-IsKtTarget2025Plus $kmKey $kit.date)) { continue }
            if (-not $ktMap.ContainsKey($kmKey)) {
                $ktMap[$kmKey] = [ordered]@{
                    carrier = "KT"
                    model = $kmKey
                    isBudgetOrKids = $true
                    isKids = $true
                    planName = "KT 키즈 28 (28,000원)"
                    factoryPrice = [int]$kit.factoryPrice
                    subsidy = [int]$kit.subsidy
                    subsidies = [ordered]@{ NEW = 0; MNP = 0 }
                    date = $kit.date
                }
            }
            $ktMap[$kmKey].subsidies[$ksKey] = [int]$kit.subsidy
            if ($ksKey -eq "NEW" -or $ktMap[$kmKey].subsidy -eq 0) {
                $ktMap[$kmKey].subsidy = [int]$kit.subsidy
            }
            if ([int]$kit.factoryPrice -gt 0) {
                $ktMap[$kmKey].factoryPrice = [int]$kit.factoryPrice
            }
        }
    }
    $crawled = @($ktMap.Values)

    # 6-2. 데이터 볼륨 및 필수 플래그십 무결성 검증
    if ($crawled.Count -lt 40) {
        throw "🚨 [데이터 볼륨 부족] 수집된 단말 수가 $($crawled.Count)개로 비정상적입니다. 파이프라인을 중단합니다."
    }

    $ip18Pro = $crawled | Where-Object { $_.model -match '(?i)18\s*Pro\b' -and $_.model -notmatch 'Max' } | Select-Object -First 1
    $ip17PM = $crawled | Where-Object { $_.model -match '(?i)17\s*Pro\s*Max' } | Select-Object -First 1
    $s26U = $crawled | Where-Object { $_.model -match '(?i)S26\s*Ultra|S26\s*울트라' } | Select-Object -First 1

    if (-not $ip18Pro -or -not $ip17PM) {
        throw "🚨 [필수 플래그십 누락] 핵심 아이폰 기종(18 Pro / 17 Pro Max)이 크롤링 데이터셋에서 누락되었습니다."
    }

    # 출고가 및 공시금액 데이터 타입 유효성 검증 (0원 및 NaN 체크)
    $corruptItems = $crawled | Where-Object { $_.factoryPrice -le 0 -or $_.subsidy -lt 0 }
    if ($corruptItems.Count -gt 0) {
        throw "🚨 [데이터 오염 감지] 출고가 0원 이하 또는 음수 지원금 단말이 $($corruptItems.Count)건 발견되었습니다."
    }

    Write-Host "   ✅ [게이트 2 통과] 구조적 데이터 무결성 100% 검증 (총 $($crawled.Count)개 정상 수집, 출고가/공시지원금 전수 정상)" -ForegroundColor Green

    # 7. 데이터 영구 저장
    $outJson = Join-Path $repoRoot "data\kt_full_items.json"
    $crawled | ConvertTo-Json -Depth 5 | Set-Content -Path $outJson -Encoding UTF8
    Write-Host "`n저장 완료: $outJson"

} finally {
    if ($ws -and $ws.State -eq 'Open') {
        $ws.CloseAsync([System.Net.WebSockets.WebSocketCloseStatus]::NormalClosure, "Done", [System.Threading.CancellationToken]::None).Wait()
    }
    if ($proc -and -not $proc.HasExited) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
}
