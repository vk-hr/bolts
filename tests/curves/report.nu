def p95 [times: list<int>] {
    let deltas = $times | window 2 | each {|w| ($w.1 - $w.0) / 1_000_000 } | sort
    $deltas | get ((($deltas | length) * 0.95 | math ceil) - 1)
}

def main [folder: path] {
    for scale in ['1' '1.5'] {
        let mode = open --raw ($folder | path join $"output-($scale)")
        if not ($mode | str contains 'Current mode: 1280x800 @ 60.000 Hz') or not ($mode | lines | any {|line| ($line | str trim) == $"Scale: ($scale)" }) {
            error make {msg: $"Unexpected nested output at scale ($scale)"}
        }
    }
    let rows = glob ($folder | path join '*.timing') | sort | each {|file|
        let prefix = $file | str replace -r '[.]timing$' ''
        let events = open --raw $file | lines | parse -r '^(?<kind>present|request),(?<surface>\d+),(?<ns>\d+)'
        let active = $events | where kind == present | group-by surface | transpose id values | sort-by {|r| $r.values | length } | last
        let times = $active.values.ns | into int
        let requests = $events | where surface == $active.id and kind == request | get ns | into int
        let edges = open --raw ($prefix + '.edges') | lines | skip 1 | parse '{ns},{x}'
        let during = open --raw ($prefix + ".log") | lines
            | skip (open --raw $file | lines | length)
            | parse -r "^present,(?<surface>[0-9]+),(?<ns>[0-9]+)"
            | where surface == $active.id | get ns | into int
        let xs = $edges.x | into int
        let scale = $prefix | path basename | split row '-' | get 1 | into float
        let low = $xs | math min
        let high = $xs | math max
        let positions = $xs | uniq | length
        let short = ($during | length) < 31 or ($times | length) < 91 or ($requests | length) < 61
        let start_error = ($low - 640 - 62 * $scale | math abs)
        let end_error = ($high - 640 - 152 * $scale | math abs)
        if $short or ($xs | length) != 65 or $positions < 24 or $start_error > 10 or $end_error > 10 {
            error make {msg: $"Invalid trial ($prefix) ($positions) positions ($low)..($high)"}
        }
        {
            trial: ($prefix | path basename)
            present_ms: (p95 ($times | skip 30 | first 31))
            present60_ms: (p95 ($times | skip 30 | first 61))
            commit_ms: (p95 ($requests | skip 30 | first 31))
            capture_ms: (p95 ($edges.ns | into int | first 31))
            present_capturing_ms: (p95 ($during | first 31))
            positions: $positions
            min: $low
            max: $high
        }
    }
    $rows | save -f ($folder | path join summary.csv)
    print ($rows | table -e)
    if ($rows | length) != 12 or ($rows | any {|r| $r.present_ms > (2000 / 60) }) { exit 1 }
}
