<#
    update-oss-stats.ps1 — обновляет счётчики вклада в открытый код.

    Что делает:
      1. спрашивает публичный поиск GitHub, сколько PR автора смерджено / открыто / закрыто;
      2. собирает список проектов, куда принят хотя бы один патч;
      3. проставляет свежие числа в eljees.github.io/index.html, tumanov-portfolio/oss.yaml
         и в блок OSS-STATS внутри tumanov-portfolio/portfolio.md;
      4. коммитит и пушит оба репозитория, если что-то изменилось.

    Запуск вручную:  pwsh -File .\tools\update-oss-stats.ps1
    Используется GitHub CLI с существующей авторизованной сессией.
    Коммиты и пуши собирает github_activity.py (Python 3.9+).
    Проверка без записи и публикации: -VerifyOnly.
    Обновление файлов без коммита и отправки: -WriteOnly.
    Полнота страниц и независимые счётчики проверяются до изменения файлов.
#>

param([switch]$VerifyOnly, [switch]$WriteOnly)

$ErrorActionPreference = 'Stop'
$Author = 'Eljees'

$SiteRoot = Split-Path -Parent $PSScriptRoot
$RepoRoot = Join-Path (Split-Path -Parent $SiteRoot) 'tumanov-portfolio'
$LogFile  = Join-Path $PSScriptRoot 'update-oss-stats.log'

function Log($m){
  $line = ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m)
  Write-Host $line
  if (-not $VerifyOnly) { Add-Content -Path $LogFile -Value $line -Encoding utf8 }
}

function Save-Utf8($path, $text){
  [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
}

# gh uses the existing authenticated account; no credential is written to files.
$ProfileToday = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([datetime]::UtcNow, 'Russian Standard Time').Date
$today = $ProfileToday.ToString('dd.MM.yyyy')
$isoDate = $ProfileToday.ToString('yyyy-MM-dd')
$baseQuery = "is:pr author:$Author -user:$Author is:public"

function Search-GitHub($q, $page = 1, $perPage = 100) {
  $raw = & gh api --method GET search/issues -f "q=$q" -f "per_page=$perPage" -f "page=$page" -f 'sort=created' -f 'order=asc'
  if ($LASTEXITCODE -ne 0) { throw 'GitHub search failed; no statistics will be published' }
  $result = ($raw -join "`n") | ConvertFrom-Json
  if ($result.incomplete_results) { throw 'GitHub search is incomplete; no statistics will be published' }
  return $result
}
function Search-Count($query) { (Search-GitHub $query 1 1).total_count }

function Search-QueryForInterval($query, $start, $end) {
  if ($start -and $end) { return "$query created:$start..$end" }
  if ($start) { return "$query created:>=$start" }
  if ($end) { return "$query created:<=$end" }
  return $query
}

function Add-SearchItems($query, $count, $items, $start = '', $end = '') {
  if ($count -eq 0) { return }
  $partition = Search-QueryForInterval $query $start $end

  if ($count -gt 1000) {
    # GitHub Search only exposes the first 1,000 items per query. Use the
    # creation timestamp of the 501st item to split the query without overlap.
    $middlePage = Search-GitHub $partition 6
    if ($middlePage.total_count -ne $count -or $middlePage.items.Count -ne 100) {
      throw 'Search changed before partitioning; retry later'
    }
    $pivot = ([datetimeoffset]$middlePage.items[0].created_at).UtcDateTime
    $split = $pivot.ToString('yyyy-MM-ddTHH:mm:ssZ')
    $before = $pivot.AddSeconds(-1).ToString('yyyy-MM-ddTHH:mm:ssZ')
    $left = Search-Count (Search-QueryForInterval $query $start $before)
    $right = Search-Count (Search-QueryForInterval $query $split $end)
    if ($left -eq 0 -or $right -eq 0 -or ($left + $right) -ne $count) {
      throw 'Search partitions do not cover the expected results; retry later'
    }
    Add-SearchItems $query $left $items $start $before
    Add-SearchItems $query $right $items $split $end
    return
  }

  foreach ($page in 1..([math]::Ceiling($count / 100))) {
    $result = Search-GitHub $partition $page
    if ($result.total_count -ne $count) { throw 'Search changed during pagination; retry later' }
    foreach ($item in $result.items) {
      if ($items.ContainsKey($item.html_url)) { throw 'Duplicate search page item; retry later' }
      $items[$item.html_url] = $item
    }
  }
}

Log '--- старт ---'
$mergedQuery = "$baseQuery is:merged"
$openQuery = "$baseQuery is:open"
$closedQuery = "$baseQuery is:closed is:unmerged"
$merged = Search-Count $mergedQuery
$open = Search-Count $openQuery
$closed = Search-Count $closedQuery
$total = $merged + $open + $closed
if ($total -eq 0 -or (Search-Count $baseQuery) -ne $total) {
  throw 'Search totals disagree with the individual PR states; retry later'
}

# Prefer one result set where it fits. The state queries are disjoint and
# still checked against the combined total when split across multiple queries.
$items = @{}
if ($total -le 1000) {
  Add-SearchItems $baseQuery $total $items
} else {
  Add-SearchItems $mergedQuery $merged $items
  Add-SearchItems $openQuery $open $items
  Add-SearchItems $closedQuery $closed $items
}
if ($items.Count -ne $total) { throw 'Missing search results; no statistics will be published' }
$repos = @{}; $mergedRepos = @{}
$actualMerged=0; $actualOpen=0; $actualClosed=0
foreach ($item in $items.Values) {
  $rp = $item.repository_url -replace '^https://api.github.com/repos/', ''
  $repos[$rp] = 1
  if ($item.pull_request.merged_at) {
    $actualMerged++; $mergedRepos[$rp] = 1
  } elseif ($item.state -eq 'open') { $actualOpen++ } else { $actualClosed++ }
}
if ($actualMerged -ne $merged -or $actualOpen -ne $open -or $actualClosed -ne $closed) {
  throw 'Full result set disagrees with independent count queries; no statistics will be published'
}
$projects = $mergedRepos.Count; $touched = $repos.Count
Log "смерджено всего $merged, открыто $open, закрыто без merge $closed; проектов $projects, репозиториев $touched"
$activityRaw = & python (Join-Path $PSScriptRoot 'github_activity.py')
if ($LASTEXITCODE -ne 0) { throw 'GitHub activity incomplete; no statistics will be published' }
$activity = $activityRaw | ConvertFrom-Json -AsHashtable
if ($activity.as_of_utc -is [datetime]) {
  $activity.as_of_utc = $activity.as_of_utc.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}
$activity.account_created_at = ([datetimeoffset]$activity.account_created_at).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
if ($activity.earliest_recorded_push_at) {
  $activity.earliest_recorded_push_at = ([datetimeoffset]$activity.earliest_recorded_push_at).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
}
$periodStart = $activity.account_created_at.Substring(0, 10)
Log "коммитов за всё время $($activity.commit_contributions), пушей в доступной истории $($activity.pushes)"
if ($VerifyOnly) {
  [ordered]@{ merged=$merged; open=$open; closed_unmerged=$closed; total=$total; projects=$projects; repos=$touched; updated_iso=$isoDate; period_start=$periodStart; activity=$activity } | ConvertTo-Json
  exit 0
}

# ── 1. index.html ───────────────────────────────────────────────
$indexPath = Join-Path $SiteRoot 'index.html'
$html = Get-Content -Path $indexPath -Raw -Encoding utf8
$numbers = @{
  merged=$merged; open=$open; projects=$projects; repos=$touched
  total=$total; closed=$closed; commits=$activity.commit_contributions; pushes=$activity.pushes
}
foreach ($key in $numbers.Keys) {
  $pattern = '(?<=<b id="oss-{0}">)\d+(?=</b>)' -f $key
  if ([regex]::Matches($html, $pattern).Count -ne 1) { throw "Missing or duplicate counter: $key" }
  $html = [regex]::Replace($html, $pattern, [string]$numbers[$key])
}
$html = [regex]::Replace($html, '(?<=<span id="oss-updated">)[^<]*(?=</span>)', $today)
$html = [regex]::Replace($html, '(?<=<span id="site-updated">)[^<]*(?=</span>)', $today)
Save-Utf8 $indexPath $html

# ── 1b. oss-stats.json — источник правды для страницы ───────────
# Числа в index.html — всего лишь последний снимок для поисковиков и режима без JS.
# Страница на загрузке читает oss-stats.json и переписывает их, поэтому коммит
# index.html из устаревшей копии больше не показывает посетителям старые цифры.
$jsonPath = Join-Path $SiteRoot 'oss-stats.json'
$stats = [ordered]@{
  merged          = $merged
  period_start    = $periodStart
  period_end      = $isoDate
  scope           = 'Public PRs authored by Eljees in repositories owned by others'
  open            = $open
  closed_unmerged = $closed
  total           = $total
  projects        = $projects
  repos           = $touched
  updated         = $today
  updated_iso     = $isoDate
  activity        = $activity
}
Save-Utf8 $jsonPath ((($stats | ConvertTo-Json) + "`n").Replace("`r`n", "`n"))

# ── 1c. sitemap.xml — дата последнего изменения страницы ────────
$sitemapPath = Join-Path $SiteRoot 'sitemap.xml'
if (Test-Path $sitemapPath) {
  $sm = Get-Content -Path $sitemapPath -Raw -Encoding utf8
  $sm = [regex]::Replace($sm, '(?<=<lastmod>)[^<]*(?=</lastmod>)', $isoDate)
  Save-Utf8 $sitemapPath $sm
}

# ── 2. oss.yaml ─────────────────────────────────────────────────
$sb = [System.Text.StringBuilder]::new()
[void]$sb.AppendLine('# Вклад в открытый код. Источник и методика: https://github.com/Eljees/eljees.github.io#github-activity')
[void]$sb.AppendLine('# counts: только публичные PR автора Eljees вне собственных репозиториев.')
[void]$sb.AppendLine("author: $Author")
[void]$sb.AppendLine("updated: `"$isoDate`"")
[void]$sb.AppendLine("period_start: `"$periodStart`"")
[void]$sb.AppendLine("period_end: `"$isoDate`"")
[void]$sb.AppendLine('counts:')
[void]$sb.AppendLine("  merged: $merged          # принятых pull request в чужие проекты")
[void]$sb.AppendLine("  open: $open           # открытых, ожидают решения мейнтейнеров")
[void]$sb.AppendLine("  closed_unmerged: $closed # закрытых без принятия")
[void]$sb.AppendLine("  total: $total")
[void]$sb.AppendLine("  projects_with_merged: $projects   # проектов, куда приняли хотя бы один PR")
[void]$sb.AppendLine("  repos_touched: $touched         # всего затронутых репозиториев")
[void]$sb.AppendLine('query:')
[void]$sb.AppendLine("  merged: `"$baseQuery is:merged`"")
[void]$sb.AppendLine("  open: `"$baseQuery is:open`"")
[void]$sb.AppendLine("  closed_unmerged: `"$baseQuery is:closed is:unmerged`"")
[void]$sb.AppendLine('# Коммиты за всё время и пуши, найденные в доступной истории публичных репозиториев Eljees.')
[void]$sb.AppendLine('activity:')
foreach ($entry in $activity.GetEnumerator()) {
  $value = $entry.Value | ConvertTo-Json -Compress
  [void]$sb.AppendLine("  $($entry.Key): $value")
}
[void]$sb.AppendLine('projects_with_merged:')
foreach ($k in ($mergedRepos.Keys | Sort-Object)) { [void]$sb.AppendLine("  - $k") }
Save-Utf8 (Join-Path $RepoRoot 'oss.yaml') ($sb.ToString().Replace("`r`n", "`n"))

# ── 3. portfolio.md, блок между маркерами ───────────────────────
$mdPath = Join-Path $RepoRoot 'portfolio.md'
$md = Get-Content -Path $mdPath -Raw -Encoding utf8
$statLine = @"
Число коммитов в публичных репозиториях, учтённых GitHub с момента создания аккаунта, — **$($activity.commit_contributions)**. Число пушей в доступной истории публичных репозиториев Eljees, включая форки, — **$($activity.pushes)**.

На **$today** всего отправлено **$total** публичных PR в сторонние репозитории. Принято **$merged**, открыто **$open**, закрыто без слияния **$closed**. Хотя бы один PR принят в **$projects** из **$touched** репозиториев.
"@
$md = [regex]::Replace($md, '(?s)(?<=<!-- OSS-STATS -->\r?\n).*?(?=\r?\n<!-- /OSS-STATS -->)', $statLine)
$md = [regex]::Replace($md, '(?m)^Актуально на .*$', ("Актуально на {0} · As of {1}" -f $today, $isoDate))
Save-Utf8 $mdPath ($md.Replace("`r`n", "`n"))
if ($WriteOnly) { return }

# ── 4. коммит и пуш ─────────────────────────────────────────────
# git пишет предупреждения и прогресс в stderr; при ErrorActionPreference=Stop
# PowerShell считает это ошибкой и обрывает скрипт — поэтому глушим поток и
# проверяем результат по коду возврата.
$ErrorActionPreference = 'Continue'
$failed = $false
foreach ($dir in @($SiteRoot, $RepoRoot)) {
  $name = Split-Path -Leaf $dir
  Push-Location $dir
  try {
    $dirty = git status --porcelain 2>&1 | Where-Object { $_ -notmatch '^warning:' }
    if ($dirty) {
      if ($dir -eq $SiteRoot) { git add -- index.html oss-stats.json sitemap.xml 2>&1 | Out-Null }
      else { git add -- oss.yaml portfolio.md 2>&1 | Out-Null }
      if (-not (git diff --cached --name-only)) { Pop-Location; continue }
      git commit -m "Обновлены счётчики открытого кода: $merged смерджено, $open открыто ($today)" 2>&1 | Out-Null
      if ($LASTEXITCODE -ne 0) { Log "$name : commit вернул $LASTEXITCODE"; $failed = $true; Pop-Location; continue }
      # На удалённой ветке могли появиться чужие коммиты — без этого push
      # отлетает как non-fast-forward (локальная ветка не продолжение удалённой).
      git pull --rebase 2>&1 | Out-Null
      $code = $LASTEXITCODE
      if ($code -ne 0) {
        git rebase --abort 2>&1 | Out-Null
        Log "$name : pull --rebase вернул $code — вероятен конфликт, push пропущен, нужны руки"
        $failed = $true; Pop-Location; continue
      }
      git push 2>&1 | Out-Null
      if ($LASTEXITCODE -eq 0) { Log "$name : запушено" } else { Log "$name : push вернул $LASTEXITCODE"; $failed = $true }
    } else {
      Log "$name : без изменений"
    }
  } catch {
    Log "$name : сбой — $($_.Exception.Message)"
    $failed = $true
  }
  Pop-Location
}
if ($failed) {
  Log '--- завершено с ошибками ---'
  exit 1
}
Log '--- готово ---'
