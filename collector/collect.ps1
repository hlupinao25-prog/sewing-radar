# Швейный радар: самые просматриваемые швейные каналы YouTube и их залетевшие видео.
# Ключ YouTube берётся из переменной окружения YT_KEY (на GitHub это секрет)
# или из файла yt_key.txt рядом со скриптом.
# Только шитьё: поделки, вязание и прочее рукоделие отсекаются. Shorts не берём.
# Результат: docs/data.json, его читает сайт.

param([string]$Out = (Join-Path (Split-Path -Parent $PSScriptRoot) 'docs/data.json'))

$ErrorActionPreference = 'Stop'
$key = $env:YT_KEY
if (-not $key) { $key = Get-Content (Join-Path $PSScriptRoot 'yt_key.txt') -Raw }
$key = $key.Trim()
$api = 'https://www.googleapis.com/youtube/v3'
$errors = New-Object System.Collections.ArrayList
$units = 0

function Invoke-Yt($method, $params, $cost = 1) {
  $script:units += $cost
  $q = ($params.GetEnumerator() | ForEach-Object { "$($_.Key)=$([uri]::EscapeDataString([string]$_.Value))" }) -join '&'
  $wc = New-Object System.Net.WebClient
  $wc.Encoding = [System.Text.Encoding]::UTF8
  try { return ($wc.DownloadString("$api/$method`?$q&key=$key") | ConvertFrom-Json) }
  catch {
    $msg = $_.Exception.Message
    if ($_.Exception.InnerException -and $_.Exception.InnerException.Response) {
      try { $msg = (New-Object IO.StreamReader($_.Exception.InnerException.Response.GetResponseStream())).ReadToEnd() } catch {}
    }
    throw "YouTube $method : $msg"
  }
}

# Шитьё на разных языках и то, что не берём (поделки, вязание и т.п.)
$sewRe = 'шить|шьём|шьем|пошив|выкройк|швейн|оверлок|портн|крой|sew|sewing|dressmak|tailor|seamstress|quilt|costur|coser|moldes|patronaje|näh|naeh|schnittmuster|couture|coudre|dikiş|cucito|cucire|szyc|szyć|шиття|кравец'
$noRe = 'поделк|craft ideas|5-minute|crochet|вязан|вяжем|knit|stricken|tricot|бисер|bead|scrapbook|мыловар|soap|resin|эпоксид|origami|оригами|paper craft|amigurumi|амигуруми|макраме|macrame|slime|слайм'

$now = [DateTimeOffset]::UtcNow
$after30 = $now.AddDays(-30).ToString('yyyy-MM-ddTHH:mm:ssZ')

# 1. Ищем швейные видео за 30 дней (самые просматриваемые) и швейные каналы.
$videoQueries = 'шитьё', 'как сшить', 'выкройка', 'пошив одежды', 'швейная машина', 'оверлок', 'сшить платье', 'шьём сами', 'кройка и шитьё', 'шиття',
  'sewing', 'sewing tutorial', 'how to sew', 'sewing pattern', 'sewing machine', 'dressmaking', 'sew a dress', 'sewing tips', 'quilting',
  'costura', 'cómo coser', 'costura fácil', 'moldes de costura', 'nähen', 'nähanleitung', 'couture', 'tuto couture', 'dikiş', 'cucito', 'szycie'
$channelQueries = 'sewing', 'шитьё', 'costura', 'nähen', 'couture', 'dikiş', 'sewing tutorial', 'пошив'
$found = @{}   # id канала -> сколько раз встретился
foreach ($q in $videoQueries) {
  try {
    $r = Invoke-Yt 'search' @{ part = 'snippet'; type = 'video'; q = $q; order = 'viewCount'; publishedAfter = $after30; maxResults = 50 } 100
    foreach ($it in $r.items) { $found[$it.snippet.channelId] = 1 + [int]$found[$it.snippet.channelId] }
  } catch { [void]$errors.Add("поиск видео «$q»: $($_.Exception.Message)") }
}
foreach ($q in $channelQueries) {
  try {
    $r = Invoke-Yt 'search' @{ part = 'snippet'; type = 'channel'; q = $q; order = 'viewCount'; maxResults = 50 } 100
    foreach ($it in $r.items) { $found[$it.snippet.channelId] = 1 + [int]$found[$it.snippet.channelId] }
  } catch { [void]$errors.Add("поиск каналов «$q»: $($_.Exception.Message)") }
}
"Нашла каналов: $($found.Count)"

# Каналы, которые всегда берём (always-channels.txt).
$always = @{}
$alwaysFile = Join-Path $PSScriptRoot 'always-channels.txt'
if (Test-Path $alwaysFile) { Get-Content $alwaysFile -Encoding UTF8 | ForEach-Object { $s = ($_ -replace '#.*$', '').Trim(); if ($s) { $always[$s] = 1; $found[$s] = 1 + [int]$found[$s] } } }

# 2. Данные каналов, оставляем только швейные.
$ids = @($found.Keys)
$chans = @()
for ($i = 0; $i -lt $ids.Count; $i += 50) {
  $chunk = $ids[$i..([math]::Min($i + 49, $ids.Count - 1))] -join ','
  try { $chans += @((Invoke-Yt 'channels' @{ part = 'snippet,statistics,contentDetails'; id = $chunk; maxResults = 50 }).items) }
  catch { [void]$errors.Add("каналы: $($_.Exception.Message)") }
}
$stopFile = Join-Path $PSScriptRoot 'stop-channels.txt'
$stop = @{}
if (Test-Path $stopFile) { Get-Content $stopFile -Encoding UTF8 | ForEach-Object { $s = $_.Trim().ToLower(); if ($s -and -not $s.StartsWith('#')) { $stop[$s] = 1 } } }
$chans = @($chans | Where-Object { -not $stop.ContainsKey(([string]$_.snippet.title).Trim().ToLower()) } | Where-Object {
  $t = ([string]$_.snippet.title).ToLower(); $d = ([string]$_.snippet.description).ToLower()
  $always.ContainsKey($_.id) -or (($t -match $sewRe -or $d -match $sewRe) -and $t -notmatch $noRe -and -not $_.statistics.hiddenSubscriberCount -and [int64]$_.statistics.subscriberCount -ge 1000)
} | Sort-Object { if ($always.ContainsKey($_.id)) { [int64]::MinValue } else { - [int64]$_.statistics.viewCount } } | Select-Object -First 300)
"Швейных каналов: $($chans.Count)"

# Прошлый сбор: чтобы показать рост подписчиков.
$prev = @{}
if (Test-Path $Out) {
  try { foreach ($c in (Get-Content $Out -Raw -Encoding UTF8 | ConvertFrom-Json).channels) { $prev[$c.id] = $c } } catch {}
}

function Get-Thumb($th) { foreach ($k in 'high', 'medium', 'default') { if ($th.$k.url) { return $th.$k.url } }; '' }

# 3. Последние видео каждого канала: средние просмотры и залетевшие ролики.
$channelsOut = New-Object System.Collections.ArrayList
$videosOut = New-Object System.Collections.ArrayList
foreach ($c in $chans) {
  try {
    $pl = Invoke-Yt 'playlistItems' @{ part = 'contentDetails'; playlistId = $c.contentDetails.relatedPlaylists.uploads; maxResults = 50 }
    $vids = @($pl.items | ForEach-Object { $_.contentDetails.videoId })
    if (-not $vids) { continue }
    $vs = @((Invoke-Yt 'videos' @{ part = 'snippet,statistics,contentDetails,player'; id = ($vids -join ','); maxResults = 50; maxHeight = 720 }).items)
  } catch { [void]$errors.Add("$($c.snippet.title): $($_.Exception.Message)"); continue }
  $long = @($vs | ForEach-Object {
    if (-not $_.contentDetails.duration -or $_.snippet.liveBroadcastContent -ne "none") { return }
    $dur = [int][System.Xml.XmlConvert]::ToTimeSpan($_.contentDetails.duration).TotalSeconds
    $isShort = $dur -le 60 -or ($dur -le 180 -and ("$($_.snippet.title) $($_.snippet.description)" -match '#shorts'))
    # Вертикальный кадр (высота больше ширины) идёт в отдельную вкладку.
    $vert = [int]$_.player.embedHeight -gt [int]$_.player.embedWidth
    if (-not $isShort -and $_.statistics.viewCount) { [pscustomobject]@{ v = $_; dur = $dur; vert = $vert; views = [int64]$_.statistics.viewCount; age = ($now - [DateTimeOffset]$_.snippet.publishedAt).TotalDays } }
  })
  $all = $long
  $long = @($all | Where-Object { -not $_.vert })
  $vlist = @($all | Where-Object { $_.vert })
  $base = @($long | Where-Object { $_.age -le 180 } | ForEach-Object { $_.views } | Sort-Object)
  $median = if ($base.Count -ge 3) { [math]::Max(1, $base[[int][math]::Floor($base.Count / 2)]) } else { 0 }
  # Вертикальные сравниваем с вертикальными роликами канала, если их хватает.
  $vbase = @($vlist | Where-Object { $_.age -le 180 } | ForEach-Object { $_.views } | Sort-Object)
  $vmedian = if ($vbase.Count -ge 3) { [math]::Max(1, $vbase[[int][math]::Floor($vbase.Count / 2)]) } else { $median }
  $recent = @($long | Where-Object { $_.age -le 30 })
  $hot = 0
  $title = [string]$c.snippet.title
  $lang = if ("$title $($c.snippet.description)" -match '[а-яё]') { 'ru' } else { 'world' }
  foreach ($x in @($recent) + @($vlist | Where-Object { $_.age -le 30 })) {
    $m = if ($x.vert) { $vmedian } else { $median }
    if (-not $m) { continue }
    if ($x.v.snippet.title -match $noRe) { continue }
    $score = [math]::Round($x.views / $m, 2)
    if ($score -ge 3 -and -not $x.vert) { $hot++ }
    if ($score -lt 1.5) { continue }
    [void]$videosOut.Add([ordered]@{
      id = $x.v.id; title = [string]$x.v.snippet.title; url = "https://www.youtube.com/watch?v=$($x.v.id)"
      photo = Get-Thumb $x.v.snippet.thumbnails; channel = $title; channelUrl = "https://www.youtube.com/channel/$($c.id)"
      subs = [int64]$c.statistics.subscriberCount; date = [int64]([DateTimeOffset]$x.v.snippet.publishedAt).ToUnixTimeSeconds()
      views = $x.views; likes = [int64]$x.v.statistics.likeCount; comments = [int64]$x.v.statistics.commentCount
      dur = $x.dur; vert = [bool]$x.vert; median = [int64]$m; score = $score; lang = $lang
      tags = @($x.v.snippet.tags | Where-Object { $_ } | Select-Object -First 15)
    })
  }
  $subs = [int64]$c.statistics.subscriberCount
  $p = $prev[$c.id]
  [void]$channelsOut.Add([ordered]@{
    id = $c.id; title = $title; url = "https://www.youtube.com/channel/$($c.id)"; photo = Get-Thumb $c.snippet.thumbnails
    country = [string]$c.snippet.country; lang = $lang
    subs = $subs; views = [int64]$c.statistics.viewCount; videos = [int64]$c.statistics.videoCount
    views30 = [int64](($recent | Measure-Object views -Sum).Sum); new30 = $recent.Count
    median = [int64]$median; hot = $hot
    subsGrow = $(if ($p) { $subs - [int64]$p.subs } else { $null })
    lastVideo = $(if ($long) { [int64]([DateTimeOffset]($long | Sort-Object age | Select-Object -First 1).v.snippet.publishedAt).ToUnixTimeSeconds() } else { 0 })
  })
}

$data = [ordered]@{
  lastRun = $now.ToUnixTimeMilliseconds()
  channels = @($channelsOut | Sort-Object { - $_.views30 })
  videos = @($videosOut | Sort-Object { - $_.score })
}
New-Item -ItemType Directory -Force (Split-Path -Parent $Out) | Out-Null
[IO.File]::WriteAllText($Out, (ConvertTo-Json $data -Depth 5 -Compress), (New-Object System.Text.UTF8Encoding($false)))
"Готово. Каналов: $($channelsOut.Count), видео: $($videosOut.Count), залетели (x3+): $(@($videosOut | Where-Object { $_.score -ge 3 }).Count). Израсходовано баллов: $units из 10000"
if ($errors.Count) { 'Ошибки:'; $errors | Select-Object -First 15 }
