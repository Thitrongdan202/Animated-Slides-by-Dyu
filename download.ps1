# MorphSlides Studio - PowerShell Interactive Downloader
# Usage: irm https://raw.githubusercontent.com/Thitrongdan202/Animated-Slides-by-Dyu/main/download.ps1 | iex

$ErrorActionPreference = "Stop"

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    [Console]::InputEncoding  = [System.Text.Encoding]::UTF8
    $OutputEncoding           = [System.Text.Encoding]::UTF8
} catch {
    # Ignore console encoding errors in non-interactive hosts
}

try {
    [Net.ServicePointManager]::SecurityProtocol = `
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
}

$DefaultManifestUrl = "https://raw.githubusercontent.com/Thitrongdan202/Animated-Slides-by-Dyu/main/manifest.json"

function Encode-UrlPath {
    param([Parameter(Mandatory = $true)][string]$RelativePath)
    $parts = $RelativePath.TrimStart('/') -split '/'
    $encoded = $parts | ForEach-Object { [Uri]::EscapeDataString($_) }
    return ($encoded -join '/')
}

function Format-Size {
    param([int]$SizeKb)
    if ($SizeKb -ge 1024) {
        return ("{0:N1} MB" -f ($SizeKb / 1024.0))
    }
    return ("{0} KB" -f $SizeKb)
}

function Get-ManifestData {
    $localPath = $env:PPT_MANIFEST_LOCAL
    if (-not [string]::IsNullOrWhiteSpace($localPath) -and (Test-Path -LiteralPath $localPath)) {
        $rawText = Get-Content -LiteralPath $localPath -Raw -Encoding UTF8
        return ($rawText | ConvertFrom-Json)
    }
    Write-Host "Đang tải danh mục từ kho lưu trữ..." -ForegroundColor Cyan
    $resp = Invoke-WebRequest -Uri $DefaultManifestUrl -UseBasicParsing
    if ($resp.Content -is [byte[]]) {
        $rawText = [System.Text.Encoding]::UTF8.GetString($resp.Content)
    } else {
        $rawText = [string]$resp.Content
    }
    return ($rawText | ConvertFrom-Json)
}

function Invoke-DownloadBatch {
    param(
        [Parameter(Mandatory = $true)][string]$Repo,
        [Parameter(Mandatory = $true)][string]$Branch,
        [Parameter(Mandatory = $true)][string]$DestRoot,
        [Parameter(Mandatory = $true)][array]$Queue
    )

    if (-not $Queue -or $Queue.Count -eq 0) {
        Write-Host "Không có mẫu nào được chọn." -ForegroundColor Yellow
        return
    }

    $total = $Queue.Count
    $okCount = 0
    $failCount = 0
    $touchedDirs = New-Object System.Collections.Generic.HashSet[string]

    Write-Host ""
    for ($i = 0; $i -lt $total; $i++) {
        $entry = $Queue[$i]
        $catSlug = $entry.CategorySlug
        $item = $entry.Item
        $destDir = Join-Path $DestRoot $catSlug
        if (-not (Test-Path -LiteralPath $destDir)) {
            New-Item -ItemType Directory -Force -Path $destDir | Out-Null
        }
        [void]$touchedDirs.Add((Resolve-Path -LiteralPath $destDir).Path)

        $destFile = Join-Path $destDir $item.filename
        $encodedRel = Encode-UrlPath -RelativePath $item.template_path
        $fileUrl = "https://raw.githubusercontent.com/$Repo/$Branch/$encodedRel"

        Write-Host ("[{0}/{1}] Đang tải {2} ({3}) ... " -f ($i + 1), $total, $item.filename, (Format-Size $item.size_kb)) -NoNewline
        try {
            Invoke-WebRequest -Uri $fileUrl -OutFile $destFile -UseBasicParsing
            Write-Host "Xong" -ForegroundColor Green
            $okCount++
        } catch {
            Write-Host "Lỗi: $($_.Exception.Message)" -ForegroundColor Red
            $failCount++
        }
    }

    Write-Host ""
    Write-Host ("Hoàn tất: {0}/{1} tệp tải thành công." -f $okCount, $total) -ForegroundColor Cyan
    if ($failCount -gt 0) {
        Write-Host ("Thất bại: {0} tệp." -f $failCount) -ForegroundColor Red
    }
    foreach ($dirPath in $touchedDirs) {
        Write-Host ("Thư mục lưu: {0}" -f $dirPath) -ForegroundColor Gray
    }
    Write-Host ""
}

function Start-TemplateDownloader {
    try {
        $manifest = Get-ManifestData
    } catch {
        Write-Host "Không thể tải manifest.json: $($_.Exception.Message)" -ForegroundColor Red
        return
    }

    $repo = if ($manifest.repo) { [string]$manifest.repo } else { "Thitrongdan202/Animated-Slides-by-Dyu" }
    $branch = if ($manifest.branch) { [string]$manifest.branch } else { "main" }
    $destRoot = if (-not [string]::IsNullOrWhiteSpace($env:PPT_DEST_DIR)) {
        $env:PPT_DEST_DIR
    } else {
        Join-Path (Get-Location).Path "Powerpoint-Templates"
    }

    $categories = @($manifest.categories)
    if ($categories.Count -eq 0) {
        Write-Host "Danh mục trống." -ForegroundColor Yellow
        return
    }

    while ($true) {
        Write-Host ""
        Write-Host "============================================================" -ForegroundColor DarkCyan
        Write-Host "  POWERPOINT TEMPLATE COLLECTION - CHỌN DANH MỤC TẢI VỀ" -ForegroundColor White
        Write-Host ("  Repo: {0} (nhánh: {1})" -f $repo, $branch) -ForegroundColor Gray
        Write-Host "============================================================" -ForegroundColor DarkCyan

        $totalAll = 0
        for ($i = 0; $i -lt $categories.Count; $i++) {
            $cat = $categories[$i]
            $count = @($cat.items).Count
            $totalAll += $count
            Write-Host ("  [{0,2}] {1} ({2} mẫu)" -f ($i + 1), $cat.name, $count)
        }
        Write-Host "------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host ("  [A]  Tải toàn bộ kho template ({0} mẫu)" -f $totalAll)
        Write-Host "  [0]  Thoát"
        Write-Host ""

        $choice = (Read-Host "Nhập lựa chọn danh mục (1-$($categories.Count), A, 0)").Trim()
        if ($choice -eq "0") {
            Write-Host "Đã thoát trình tải template."
            return
        }

        if ($choice.ToUpperInvariant() -eq "A") {
            $allQueue = @()
            foreach ($cat in $categories) {
                foreach ($it in @($cat.items)) {
                    $allQueue += [PSCustomObject]@{
                        CategorySlug = [string]$cat.slug
                        Item         = $it
                    }
                }
            }
            Invoke-DownloadBatch -Repo $repo -Branch $branch -DestRoot $destRoot -Queue $allQueue
            continue
        }

        $catIndex = 0
        if (-not [int]::TryParse($choice, [ref]$catIndex) -or $catIndex -lt 1 -or $catIndex -gt $categories.Count) {
            Write-Host "Lựa chọn không hợp lệ. Vui lòng thử lại." -ForegroundColor Yellow
            continue
        }

        $selectedCat = $categories[$catIndex - 1]
        $items = @($selectedCat.items)

        while ($true) {
            Write-Host ""
            Write-Host ("--- Danh mục: {0} ({1} mẫu) ---" -f $selectedCat.name, $items.Count) -ForegroundColor Cyan
            for ($j = 0; $j -lt $items.Count; $j++) {
                $it = $items[$j]
                $prefix = if (-not [string]::IsNullOrWhiteSpace($it.subgroup)) { "[$($it.subgroup)] " } else { "" }
                Write-Host ("  [{0,2}] {1}{2} ({3})" -f ($j + 1), $prefix, $it.name, (Format-Size $it.size_kb))
            }
            Write-Host "------------------------------------------------------------" -ForegroundColor DarkGray
            Write-Host "  Nhập số (ví dụ: 1 hoặc 1,3,5) | [A] Tải tất cả mục này | [B] Quay lại | [0] Thoát"

            $subChoice = (Read-Host "Lựa chọn của bạn").Trim()
            $upperSub = $subChoice.ToUpperInvariant()

            if ($upperSub -eq "0") {
                Write-Host "Đã thoát trình tải template."
                return
            }
            if ($upperSub -eq "B") {
                break
            }
            if ($upperSub -eq "A") {
                $catQueue = foreach ($it in $items) {
                    [PSCustomObject]@{
                        CategorySlug = [string]$selectedCat.slug
                        Item         = $it
                    }
                }
                Invoke-DownloadBatch -Repo $repo -Branch $branch -DestRoot $destRoot -Queue @($catQueue)
                continue
            }

            $tokens = $subChoice -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
            $queue = @()
            $seen = New-Object System.Collections.Generic.HashSet[int]
            $invalid = $false
            foreach ($tok in $tokens) {
                $num = 0
                if (-not [int]::TryParse($tok, [ref]$num) -or $num -lt 1 -or $num -gt $items.Count) {
                    $invalid = $true
                    break
                }
                if ($seen.Add($num)) {
                    $queue += [PSCustomObject]@{
                        CategorySlug = [string]$selectedCat.slug
                        Item         = $items[$num - 1]
                    }
                }
            }

            if ($invalid -or $queue.Count -eq 0) {
                Write-Host "Giá trị nhập không hợp lệ. Hãy nhập số từ 1-$($items.Count), cách nhau bởi dấu phay." -ForegroundColor Yellow
                continue
            }

            Invoke-DownloadBatch -Repo $repo -Branch $branch -DestRoot $destRoot -Queue $queue
        }
    }
}

Start-TemplateDownloader
