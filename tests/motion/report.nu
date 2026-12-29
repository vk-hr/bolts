def main [dir: path] {
    let mode = open --raw ($dir | path join output)
    if not ($mode | str contains '1280x800 @ 60.000 Hz') or not ($mode | str contains 'Scale: 1') {
        error make {msg: 'Expected nested 1280x800, scale 1, 60 Hz'}
    }
    let events = open --raw ($dir | path join triggers) | from csv -n | rename run mode ns
    let log = open --raw ($dir | path join live.log) | lines
    let frames = $log | parse -r '^present,(?<id>\d+),(?<ns>\d+)' | update ns { into int }
    let bar = $frames.0.id
    let times = $frames | where id == $bar | get ns
    let masks = $log | parse -r '^mask,(?<x>\d+),(?<width>\d+)' | update x { into int } | update width { into int }
    if ($masks | any {|m| 2 * $m.x + $m.width != 1280 or $m.width < 216 or $m.width > 416 }) {
        error make {msg: 'Off-center or out-of-range mask'}
    }
    let widths = $masks.width | uniq
    if ($widths | length) < 50 or not ([216 270 350 416] | all {|n| $n in $widths }) {
        error make {msg: 'Missing intermediate or settled widths'}
    }
    # A mask for a moving bar precedes the frame callback and buffer
    # commit. The first mask is for the initial layer configure.
    let changes = $log | window 2 | where {|w| $w.0 starts-with "mask," } | skip 1
    if ($changes | any {|w| $w.1 != $"frame,($bar)" }) {
        error make {msg: "Mask committed separately from frame"}
    }
    for sample in [[calendar 350] [music 270] [volume 216] [notification 416]] {
        let left = 640 - $sample.1 / 2
        let right = 640 + $sample.1 / 2
        let format = [640 $left ($right - 1) ($left - 1) $right] | each {|x| $"%[pixel:p{($x),4}]" } | str join "\n"
        let colors = magick ($dir | path join $"($sample.0).png") -format $format info: | lines
        if ($colors | first 3 | uniq | length) != 1 or $colors.0 in ($colors | last 2) {
            error make {msg: $"Wrong painted edges for ($sample.0)"}
        }
    }
    let rows = $events | chunks 33 | each {|batch|
        let active = $times | where $it >= $batch.0.ns and $it < $batch.30.ns
        let intervals = $active | window 2 | each {|w| ($w.1 - $w.0) / 1e6 } | sort
        let n = $intervals | length
        let idle = $times | where $it >= $batch.31.ns and $it < $batch.32.ns | length
        {run: $batch.0.run, intervals: $n, p95_ms: ($intervals | get (($n * 0.95 | math ceil) - 1)), max_ms: ($intervals | last), idle_frames: $idle}
    }
    $rows | save -f ($dir | path join summary.csv)
    print $rows
    print $"($masks | length) centered masks, ($widths | length) distinct widths"
    if ($rows | length) != 3 or ($rows | any {|r| $r.intervals < 30 or $r.p95_ms > (2000 / 60) or $r.idle_frames > 1 }) { exit 1 }
}
