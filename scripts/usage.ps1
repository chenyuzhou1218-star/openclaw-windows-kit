# AI usage on this PC, like model-usage on a Mac: tokens by model and by day, read from the local logs of
# Claude Code (~/.claude/projects/**/*.jsonl) and Codex (~/.codex/sessions/**/*.jsonl). Nothing leaves the PC.
#   usage.ps1                    the last 7 days
#   usage.ps1 -Days 30           a longer window          -Source claude|codex   one of them
#   usage.ps1 -Page [-NoOpen]    a usage page with charts
# Counts: input = new prompt tokens, cache_read = prompt tokens served from cache, cache_write = written to cache, output = reply tokens.
param([int] $Days = 7, [ValidateSet('all', 'claude', 'codex')] [string] $Source = 'all', [switch] $Page, [switch] $NoOpen)
. (Join-Path $PSScriptRoot 'lib.ps1')

Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Text.RegularExpressions;

public static class KitUsage {
    static readonly Regex Ts = new Regex("\"timestamp\":\"([^\"]+)\"");
    static readonly Regex MsgModel = new Regex("\"message\":\\{[^{}]*?\"model\":\"([^\"]+)\"");
    static readonly Regex AnyModel = new Regex("\"model\":\"([^\"]+)\"");
    static readonly Regex MsgId = new Regex("\"id\":\"(msg_[^\"]+)\"");

    static long Num(string s, int from, string key) {
        int i = s.IndexOf("\"" + key + "\":", from, StringComparison.Ordinal);
        if (i < 0 || i - from > 1200) return 0;
        i += key.Length + 3;
        long v = 0;
        while (i < s.Length && char.IsDigit(s[i])) { v = v * 10 + (s[i] - '0'); i++; }
        return v;
    }

    static string Day(string iso) {
        DateTime t;
        if (DateTime.TryParse(iso, null, System.Globalization.DateTimeStyles.RoundtripKind, out t)) return t.ToLocalTime().ToString("yyyy-MM-dd");
        return null;
    }

    static void Add(Dictionary<string, long[]> acc, string day, string model, long a, long b, long c, long d) {
        string k = day + "\t" + model;
        long[] v;
        if (!acc.TryGetValue(k, out v)) { v = new long[5]; acc[k] = v; }
        v[0] += a; v[1] += b; v[2] += c; v[3] += d; v[4] += 1;
    }

    static StreamReader Open(string path) {
        var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16);
        return new StreamReader(fs, new UTF8Encoding(false), false, 1 << 16);
    }

    // one row per day and model: day, model, input, cache_read, cache_write, output, calls
    public static string[] Claude(string path) {
        var acc = new Dictionary<string, long[]>();
        var seen = new HashSet<string>();
        using (var r = Open(path)) {
            string line;
            while ((line = r.ReadLine()) != null) {
                int u = line.IndexOf("\"usage\":{", StringComparison.Ordinal);
                if (u < 0 || line.IndexOf("\"type\":\"assistant\"", StringComparison.Ordinal) < 0) continue;
                var id = MsgId.Match(line);
                if (id.Success && !seen.Add(id.Groups[1].Value)) continue;   // one reply is logged once per content block
                var m = MsgModel.Match(line); if (!m.Success) m = AnyModel.Match(line);
                string model = m.Success ? m.Groups[1].Value : "unknown";
                if (model == "<synthetic>") continue;
                var ts = Ts.Matches(line);
                string day = ts.Count > 0 ? Day(ts[ts.Count - 1].Groups[1].Value) : null;
                if (day == null) continue;
                Add(acc, day, model, Num(line, u, "input_tokens"), Num(line, u, "cache_read_input_tokens"), Num(line, u, "cache_creation_input_tokens"), Num(line, u, "output_tokens"));
            }
        }
        return Rows(acc);
    }

    // Codex logs a running total; count what each event adds
    public static string[] Codex(string path) {
        var acc = new Dictionary<string, long[]>();
        string model = "unknown";
        long pIn = 0, pCache = 0, pOut = 0;
        using (var r = Open(path)) {
            string line;
            while ((line = r.ReadLine()) != null) {
                if (line.IndexOf("\"type\":\"turn_context\"", StringComparison.Ordinal) >= 0) {
                    var m = AnyModel.Match(line); if (m.Success) model = m.Groups[1].Value;
                    continue;
                }
                int t = line.IndexOf("\"total_token_usage\":{", StringComparison.Ordinal);
                if (t < 0) continue;
                long tin = Num(line, t, "input_tokens"), tcache = Num(line, t, "cached_input_tokens"), tout = Num(line, t, "output_tokens");
                long dIn = tin - pIn, dCache = tcache - pCache, dOut = tout - pOut;
                if (dIn < 0 || dOut < 0 || dCache < 0) { dIn = tin; dCache = tcache; dOut = tout; }
                pIn = tin; pCache = tcache; pOut = tout;
                if (dIn == 0 && dOut == 0) continue;
                var ts = Ts.Match(line);
                string day = ts.Success ? Day(ts.Groups[1].Value) : null;
                if (day == null) continue;
                Add(acc, day, model, Math.Max(0, dIn - dCache), dCache, 0, dOut);
            }
        }
        return Rows(acc);
    }

    static string[] Rows(Dictionary<string, long[]> acc) {
        var list = new List<string>();
        foreach (var kv in acc) list.Add(kv.Key + "\t" + string.Join("\t", Array.ConvertAll(kv.Value, x => x.ToString())));
        return list.ToArray();
    }
}
'@

try {
    $Days = [math]::Max(1, [math]::Min($Days, 365))
    $since = (Get-Date).Date.AddDays(1 - $Days)
    $sinceKey = $since.ToString('yyyy-MM-dd')
    $cacheFile = Join-Path (Get-KitHome) 'usage-cache.json'
    $cache = @{}
    if (Test-Path -LiteralPath $cacheFile) {
        try { ([IO.File]::ReadAllText($cacheFile, $script:KitUtf8) | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $cache[$_.Name] = $_.Value } } catch { $cache = @{} }
    }
    $newCache = @{}
    $sources = @()
    if ($Source -in 'all', 'claude') { $sources += , @('claude', (Join-Path $env:USERPROFILE '.claude\projects')) }
    if ($Source -in 'all', 'codex') { $sources += , @('codex', (Join-Path $env:USERPROFILE '.codex\sessions')) }

    $rows = New-Object System.Collections.ArrayList
    $found = [ordered]@{}; $scanned = 0; $fromCache = 0
    foreach ($src in $sources) {
        $kind = $src[0]; $dir = $src[1]
        $found[$kind] = (Test-Path -LiteralPath $dir)
        if (-not $found[$kind]) { continue }
        foreach ($f in (Get-ChildItem -LiteralPath $dir -Recurse -Filter *.jsonl -File -ErrorAction SilentlyContinue)) {
            if ($f.LastWriteTime -lt $since) { continue }
            $sig = "$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"
            $c = $cache[$f.FullName]
            if ($c -and $c.sig -eq $sig) { $lines = @($c.rows); $fromCache++ }
            else {
                try { $lines = if ($kind -eq 'claude') { [KitUsage]::Claude($f.FullName) } else { [KitUsage]::Codex($f.FullName) } } catch { continue }
                $scanned++
            }
            $newCache[$f.FullName] = [ordered]@{ sig = $sig; rows = @($lines) }
            $project = if ($kind -eq 'claude') { $f.FullName.Substring($dir.Length + 1).Split('\')[0] } else { 'codex' }
            foreach ($l in $lines) {
                $p = $l -split "`t"
                if ($p[0] -lt $sinceKey) { continue }
                [void]$rows.Add([pscustomobject]@{ source = $kind; day = $p[0]; model = $p[1]; project = $project
                    input = [long]$p[2]; cache_read = [long]$p[3]; cache_write = [long]$p[4]; output = [long]$p[5]; calls = [long]$p[6] })
            }
        }
    }
    # keep what was read for files outside this window too, so a longer window later is still fast
    foreach ($k in $cache.Keys) { if (-not $newCache.ContainsKey($k) -and (Test-Path -LiteralPath $k)) { $newCache[$k] = $cache[$k] } }
    [IO.File]::WriteAllText($cacheFile, ($newCache | ConvertTo-Json -Depth 4 -Compress), $script:KitUtf8)

    function Sum-Group { param($Items)
        $o = [ordered]@{ input = 0L; cache_read = 0L; cache_write = 0L; output = 0L; calls = 0L }
        foreach ($i in $Items) { $o.input += $i.input; $o.cache_read += $i.cache_read; $o.cache_write += $i.cache_write; $o.output += $i.output; $o.calls += $i.calls }
        $o.total = $o.input + $o.cache_read + $o.cache_write + $o.output
        return $o
    }
    $byModel = @($rows | Group-Object { $_.source + '|' + $_.model } | ForEach-Object {
        $s = Sum-Group $_.Group; $k = $_.Name -split '\|', 2
        $r = [ordered]@{ source = $k[0]; model = $k[1] }; foreach ($x in $s.Keys) { $r[$x] = $s[$x] }; $r
    } | Sort-Object { $_.total } -Descending)
    $byDay = @(0..($Days - 1) | ForEach-Object {
        $d = $since.AddDays($_).ToString('yyyy-MM-dd')
        $s = Sum-Group @($rows | Where-Object { $_.day -eq $d })
        $r = [ordered]@{ day = $d }; foreach ($x in $s.Keys) { $r[$x] = $s[$x] }
        $r.models = [ordered]@{}
        foreach ($g in ($rows | Where-Object { $_.day -eq $d } | Group-Object model)) { $r.models[$g.Name] = (Sum-Group $g.Group).total }
        $r
    })
    $byProject = @($rows | Group-Object project | ForEach-Object { $s = Sum-Group $_.Group; [ordered]@{ project = $_.Name; total = $s.total; output = $s.output; calls = $s.calls } } |
        Sort-Object { $_.total } -Descending | Select-Object -First 8)
    $result = [ordered]@{ ok = $true; days = $Days; since = $sinceKey; sources = $found; total = (Sum-Group $rows); by_model = $byModel; by_day = $byDay
        top_projects = $byProject; files_read = $scanned; files_cached = $fromCache }
    if ($Page) {
        $pg = Write-KitPage -Template 'usage.html' -Data ([ordered]@{ generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); usage = $result }) -NoOpen:$NoOpen -Width 1100 -Height 860
        Out-Result ([ordered]@{ ok = $true; path = $pg.path; opened_with = $pg.opened_with; total = $result.total }); return
    }
    Out-Result $result
} catch { Stop-WithError $_.Exception.Message }
