def main [dir: path] {
    let events = open --raw ($dir | path join triggers) | from csv -n | rename action run trial ns
    let frames = open --raw ($dir | path join live.log) | lines
        | parse -r '^(?<kind>request|present),(?<id>\d+),(?<ns>\d+)'
        | update ns { into int }
    if ($dir | path join first | path exists) {
        let start = open --raw ($dir | path join first) | str trim | into int
        let commits = $frames | where ns >= $start and kind == request | first 2
        let first = $frames | where ns >= $start and kind == present and id == $commits.1.id | first
        print $"First open (($first.ns - $start) / 1e6) ms"
    }
    if ($events | length) != 180 { error make {msg: 'Expected 90 open/close pairs'} }
    let rows = $events | chunks 2 | each {|pair|
        let start = $pair.0.ns
        let visible = $frames | where ns >= $start and ns < $pair.1.ns
        # Newly mapped layers have both the initial empty commit and a
        # buffer commit. Ignore single commits from the clock on the bar.
        let ids = $visible | where kind == request | get id | uniq -c | where count >= 2 | get value
        if ($ids | length) != 2 { error make {msg: $"Unexpected commits ($visible)"} }
        # The input target is created first. Only the second layer paints.
        let first = $visible | where kind == present and id == $ids.1 | first
        {run: $pair.0.run, trial: $pair.0.trial, id: $ids.1, ms: (($first.ns - $start) / 1e6)}
    }
    $rows | save -f ($dir | path join latency.csv)
    let summary = $rows | group-by run | transpose run samples | each {|batch|
        let times = $batch.samples.ms | sort
        {run: $batch.run, n: ($times | length), median: ($times | math median), p95: $times.28, max: ($times | last)}
    }
    $summary | save -f ($dir | path join summary.csv)
    print $summary
    if ($summary | length) != 3 or ($summary | any {|x| $x.n != 30 or $x.p95 > 100 }) { exit 1 }
}
