[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$outPath = Join-Path $repoRoot "data\skt_pipeline_crawled.json"

Write-Host "=========================================================="
Write-Host " [SKT 공식 공시지원금 수집 파이프라인 (고가: 번이/기변 · 저가A/키즈: 신규/번이 분리)]"
Write-Host " - 플래그십(최근 4년): 베스트109 (109,000원) · 번이(20)/기변(31) 전용"
Write-Host " - 2025~2026 A시리즈: 베스트109 (109,000원) · 신규(11)/번이(20) 전용"
Write-Host " - 2025~2026 키즈폰 (isKids=true): ZEM플랜 베스트 (26,000원) · 신규(11)/번이(20) 전용"
Write-Host "=========================================================="

function Test-IsExcludedGeneral($name) {
    if (-not $name) { return $true }
    $clean = $name.Trim()
    # 워치, 태블릿, 버즈, 외산폰, 폴더폰(시니어/스타일/클래식) 전면 제외
    if ($clean -match '(?i)워치|Watch|버즈|Buds|태블릿|탭|Tab|패드|Pad|샤오미|홍미|Redmi|모토|Moto|ZTE|낫싱|Nothing|시니어|스타일\s*폴더|클래식\s*폴더|폴더2|맘편안') {
        return $true
    }
    return $false
}

function Get-ReleaseYearFromStr($relStr, $effDate) {
    if ($relStr -and ($relStr -match '(20\d{2})')) { return [int]$Matches[1] }
    if ($effDate -and ($effDate -match '^(20\d{2})')) { return [int]$Matches[1] }
    return 0
}

function Classify-SktDevice($name, $relStr, $effDate) {
    if (Test-IsExcludedGeneral $name) { return $null }
    $clean = $name.Trim()

    # 1) 플래그십 (최근 4개년: iPhone 15~18/AIR/Duo, Galaxy S23~S26/FE, Z Flip/Fold 5~8)
    if ($clean -match '(?i)(iPhone|아이폰)\s*(15|16|17|18|Air|Duo|듀오)') {
        return @{ category = 'FLAGSHIP'; group = 'IPHONE'; isKids = $false }
    }
    if ($clean -match '(?i)(S23|S24|S25|S26)') {
        return @{ category = 'FLAGSHIP'; group = 'S'; isKids = $false }
    }
    if ($clean -match '(?i)(플립|Flip)\s*(5|6|7|8)|(폴드|Fold)\s*(5|6|7|8)') {
        return @{ category = 'FLAGSHIP'; group = 'FOLD'; isKids = $false }
    }

    # 2) 2024년 이전 구형 저가/키즈폰 명시적 차단
    if ($clean -match '(?i)A1[0-6]\b|A2[0-5]\b|A3[0-5]\b|A5[0-5]\b|퀀텀\s*[1-5]\b|와이드\s*[1-7]\b|포켓몬\s*에디션\s*[1-3]\b|시나모롤|춘식이') {
        return $null
    }

    $relYear = Get-ReleaseYearFromStr $relStr $effDate

    # 3) 2025년 이후 출시 SKT 키즈폰 (ZEM폰 포켓피스, 갤럭시 와이드8/9 등)
    if ($clean -match '(?i)ZEM폰\s*포켓피스|ZEM.*키즈|키즈폰|와이드\s*(8|9|10)\b|Wide\s*(8|9|10)\b') {
        if ($relYear -gt 0 -and $relYear -lt 2025) { return $null }
        return @{ category = 'KIDS'; group = 'KIDS'; isKids = $true }
    }

    # 4) 2025년 이후 출시 갤럭시 A시리즈 (A17, A18, A36, A37, 퀀텀6, 퀀텀7 등)
    if ($clean -match '(?i)(갤럭시\s*A|Galaxy\s*A|SM-A)(1[7-9]|2[6-9]|3[6-9]|5[6-9])|퀀텀\s*([6-9]|10)\b') {
        if ($relYear -gt 0 -and $relYear -lt 2025) { return $null }
        return @{ category = 'A_SERIES'; group = 'A'; isKids = $false }
    }

    return $null
}

$sktPlanHighId = "NA00009800" # 베스트109 (109,000원)
$results = @{}

# 1) T다이렉트샵 공식 공시 (5G: modelNwType=5G, LTE: modelNwType=PHONE, 베스트109 기준)
#    - 플래그십: 번이(20) · 기변(31)만 수집 (신규 미수집)
#    - 2025~2026 A시리즈·키즈: 신규(11) · 번이(20)만 수집 (기변 미수집)
foreach ($nw in @("5G", "PHONE")) {
    foreach ($scrb in @(@{cd="11";t="NEW"}, @{cd="20";t="MNP"}, @{cd="31";t="CHG"})) {
        $url = "https://shop.tworld.co.kr/notice?modelNwType=$nw&scrbTypCd=$($scrb.cd)&prodId=$sktPlanHighId"
        try {
            $res = Invoke-WebRequest -Uri $url -UserAgent "Mozilla/5.0" -UseBasicParsing -TimeoutSec 15
            $html = if ($res.Content -is [string]) { $res.Content } else { [System.Text.Encoding]::UTF8.GetString($res.Content) }
            if ($html -match '_this\.products\s*=\s*parseObject\((\[[\s\S]*?\])\);') {
                $json = $Matches[1] | ConvertFrom-Json
                foreach ($d in $json) {
                    $pName = $d.productNm
                    $cls = Classify-SktDevice $pName "" $d.factoryDt
                    if (-not $cls) { continue }
                    $isBudgetKids = ($cls.category -ne 'FLAGSHIP')
                    if ((-not $isBudgetKids) -and $scrb.t -eq "NEW") { continue }
                    if ($isBudgetKids -and $scrb.t -eq "CHG") { continue }
                    $key = $pName.Trim()
                    if (-not $results.ContainsKey($key)) {
                        $results[$key] = [ordered]@{
                            model = $key
                            group = $cls.group
                            isBudgetOrKids = [bool]$isBudgetKids
                            isKids = [bool]$cls.isKids
                            factoryPrice = [int]$d.factoryPrice
                            planName = if ($cls.isKids) { "ZEM플랜 베스트 (26,000원)" } else { "베스트109 (109,000원)" }
                            planPrice = if ($cls.isKids) { 26000 } else { 109000 }
                            subsidies = if ($isBudgetKids) { [ordered]@{ NEW = 0; MNP = 0 } } else { [ordered]@{ MNP = 0; CHG = 0 } }
                            effDate = "$($d.effStaDt)"
                            releaseDate = "$($d.factoryDt)"
                        }
                    }
                    if (-not $cls.isKids) {
                        $results[$key].subsidies[$scrb.t] = [int]$d.telecomSaleAmt
                    }
                }
            }
        } catch {
            Write-Warning "Tworld [$nw/$($scrb.t)] 조회 경고: $($_.Exception.Message)"
        }
    }
}

# 2) 스마트초이스 SKT 공식 5G/LTE 공시 보완 (출시일 검증 + 키즈폰 ZEM플랜 베스트 26,000원 실측 적용)
$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36"
foreach ($svcPair in @(@{code="PHONE_5G";tag="5G"}, @{code="PHONE_LTE";tag="LTE"})) {
    $codeMeta = @{}
    try {
        $listRes = Invoke-RestMethod -Uri "https://www.smartchoice.or.kr/smc/mobile/getTelProductList.do" -Method Post `
            -Headers @{ "User-Agent" = $ua; "Referer" = "https://www.smartchoice.or.kr/smc/mobile/dantongTelList.do" } `
            -ContentType "application/x-www-form-urlencoded; charset=UTF-8" `
            -Body "dan_Company=SKT&planSKTService=$($svcPair.code)&p_Group=&p_Group2=&dan_Service=&dan_Service2=&dan_Mau=SS&searchType=danTelSearch" -TimeoutSec 15
        foreach ($it in $listRes[0].listProductData) {
            $c = if ($it.skt_Pn) { $it.skt_Pn } else { $it.productName }
            if ($c) { $codeMeta[$c] = @{ name = $it.dan_Pc_Name; rel = $it.used_Phone_Release } }
        }
        $tblRes = Invoke-WebRequest -Uri "https://www.smartchoice.or.kr/smc/mobile/dantongTelList.do" -Method Post `
            -Headers @{ "User-Agent" = $ua; "Referer" = "https://www.smartchoice.or.kr/smc/mobile/dantongTelList.do" } `
            -ContentType "application/x-www-form-urlencoded; charset=UTF-8" `
            -Body "searchType=danTelSearch&searchOrder=orderASC&p_Group=PHONE&dan_Service=$($svcPair.tag)&p_Group2=&dan_Service2=&dan_Company=SKT&planSKTService=$($svcPair.code)&dan_Mau=SS&productName=all&dan_Plan_Code=all" `
            -UseBasicParsing -TimeoutSec 20
        $html = $tblRes.Content
        $rows = [regex]::Matches($html, '<tr class="dan ([^"]*)"[^>]*>([\s\S]*?)</tr>')
        foreach ($rm in $rows) {
            $toks = $rm.Groups[1].Value.Trim() -split '\s+'
            $danTok = $toks | Where-Object { $_ -like 'dan*' -and $_ -notin @('dan','danSS','danAP','danETC') } | Select-Object -First 1
            if (-not $danTok) { continue }
            $mCode = $danTok.Substring(3)
            $meta = $codeMeta[$mCode]
            if (-not $meta) { continue }
            $cls = Classify-SktDevice $meta.name $meta.rel ""
            if (-not $cls -or $cls.category -eq 'FLAGSHIP') { continue }

            $tds = [regex]::Matches($rm.Groups[2].Value, '<td\b[^>]*>([\s\S]*?)</td>')
            if ($tds.Count -lt 4) { continue }
            $planText = ($tds[0].Groups[1].Value -replace '<[^>]+>', ' ') -replace '\s+', ' '
            $fp = [int](($tds[1].Groups[1].Value -replace '[^0-9]', ''))
            $chg = [int](($tds[2].Groups[1].Value -replace '[^0-9]', ''))
            $mnp = [int](($tds[3].Groups[1].Value -replace '[^0-9]', ''))

            $isMatchPlan = if ($cls.isKids) {
                ($planText -match 'ZEM플랜\s*베스트|26,000')
            } else {
                ($planText -match '베스트\s*109|5GX\s*프리미엄|109,000')
            }
            if (-not $isMatchPlan) { continue }

            $key = $meta.name.Trim()
            $results[$key] = [ordered]@{
                model = $key
                modelCode = $mCode
                group = $cls.group
                isBudgetOrKids = $true
                isKids = [bool]$cls.isKids
                factoryPrice = $fp
                planName = if ($cls.isKids) { "ZEM플랜 베스트 (26,000원)" } else { "베스트109 (109,000원)" }
                planPrice = if ($cls.isKids) { 26000 } else { 109000 }
                subsidies = [ordered]@{ NEW = $mnp; MNP = $mnp }
                releaseDate = $meta.rel
            }
        }
    } catch {
        Write-Warning "SmartChoice SKT [$($svcPair.tag)] 조회 경고: $($_.Exception.Message)"
    }
}

$finalList = @($results.Values | Sort-Object model)
$finalList | ConvertTo-Json -Depth 6 | Set-Content -Path $outPath -Encoding UTF8
Write-Host "  ✅ SKT 수집 완료: 총 $($finalList.Count)개 모델 저장 -> $outPath"
