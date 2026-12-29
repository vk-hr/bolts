def ticks [file: path] {
    let rows = open --raw $file | lines | each {|s| $s | split row " " }
    if ($rows | length) != 2 { error make {msg: "Expected supervisor and shell"} }
    $rows | each {|r| ($r.13 | into int) + ($r.14 | into int) } | math sum
}
def main [dir: path] {
    let hz = getconf CLK_TCK | into int
    let events = open --raw ($dir | path join triggers) | from csv -n | rename run mode ns
    let loads = $events | chunks 33 | each {|batch|
        let n = $batch.0.run
        let dt = ($batch.30.ns - $batch.0.ns) / 1e9
        let cpu = ((ticks ($dir | path join $"after-($n)")) - (ticks ($dir | path join $"before-($n)"))) / $hz
        {run: $n, elapsed_s: $dt, cpu_s: $cpu, core_percent: ($cpu * 100 / $dt)}
    }
    $loads | save -f ($dir | path join cpu.csv)
    print $loads
    let times = open --raw ($dir | path join live.log) | lines | parse -r '^present,\d+,(?<ns>\d+)' | get ns | into int
    let spans = open --raw ($dir | path join duration) | from csv -n | rename mode ns | each {|event|
        let frames = $times | where $it >= $event.ns and $it < ($event.ns + 500000000)
        {mode: $event.mode, frames: ($frames | length), trigger_ms: ((($frames | last) - $event.ns) / 1e6), visible_ms: ((($frames | last) - $frames.0) / 1e6)}
    }
    print $spans
    $spans | save -f ($dir | path join duration.csv)
}
