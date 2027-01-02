use std/assert
# Run from the checkout root inside the development shell.
def main [binary: path = "out/bolts"] {
    let exe = ($binary | path expand)
    mkdir out
    let tmp = (mktemp -d -p out preview.XXXXXXXX | path expand)
    $env.XDG_CACHE_HOME = ($tmp | path join cache)
    $env.XDG_RUNTIME_DIR = $tmp
    $env.BOLTS_ROOT = $env.PWD
    $env.VK_DRIVER_FILES = $env.BOLTS_TEST_DRIVER
    hide-env -i DISPLAY WAYLAND_DISPLAY WAYLAND_SOCKET
    let bus = $"--config-file=($env.BOLTS_TEST_BUS)"
    let run = {|args|
        ^dbus-run-session $bus -- bash -c 'export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"; exec dbus-run-session "$@"' _ $bus -- $exe ...$args | complete
    }
    let base = [preview --config examples/luau-shell --width 800 --height 200 --scale 1.25]
    let plain = ($tmp | path join plain.png)
    let inspected = ($tmp | path join inspect.png)
    let repeat = ($tmp | path join repeat.png)
    for dest in [$plain $repeat] {
        let result = (do $run [...$base --output $dest])
        if $result.exit_code != 0 { error make {msg: $result.stderr} }
    }
    let png = (open --raw $plain)
    # PNG signature and 1000 x 250 IHDR dimensions.
    assert (($png | bytes at 0..7) == 0x[89504E470D0A1A0A])
    assert (($png | bytes at 16..23) == 0x[000003E8000000FA])
    assert ($png == (open --raw $repeat))
    assert ((do $run [...$base --inspect --output $inspected]).exit_code == 0)
    assert ($png != (open --raw $inspected))
    assert ((do $run [preview --scale 0 --output $plain]).exit_code == 2)
    assert ((do $run [...$base --output $tmp]).exit_code == 1)

    let state = ($tmp | path join state.json)
    let sample = (do $run [preview --print-state])
    assert ($sample.exit_code == 0)
    $sample.stdout | save $state
    let render = {|args|
        let result = (do $run [preview ...$args --state $state --output $repeat])
        if $result.exit_code != 0 { error make {msg: $result.stderr} }
        open --raw $repeat
    }
    let args = ($base | skip 1)
    assert ((do $render $args) == $png)
    let example = (open --raw docs/config.md | split row '## Preview a Luau shell' | last | split row '```json' | get 1 | split row '```' | first)
    $example | save -f $state
    let cover = ($tmp | path join cover.png)
    cp $plain $cover
    let changed = (do $render $args)
    assert ($changed != $png)
    assert ((do $render $args) == $changed)

    let panel = ($tmp | path join panel)
    mkdir $panel
    'local b = require("bolts")
local showing = false
b.run(function(s: b.State): { b.Surface }
    local surfaces = { b.surface({ id = "bar", place = "bar", body = b.text("Radio") }) }
    if showing then
        table.insert(surfaces, b.surface({
            id = "player", place = "overlay", width = 160,
            body = b.picture(s.players[1].cover, 128),
        }))
    end
    return surfaces
end, {
    on_ipc = function(e: b.IpcEvent): b.ActionResult
        if e.target == "panel" and e.payload == "player" then
            showing = true
            return b.action.toggle_overlay("player")
        end
        return nil
    end,
})' | save ($panel | path join shell.luau)
    let closed = [--config $panel --width 400 --height 240]
    let opened = [...$closed --emit panel player]
    let visible = (do $render $opened)
    assert ($visible != (do $render $closed))
    cp -f $inspected $cover
    assert ($visible != (do $render $opened))

    let shell = ($panel | path join shell.luau)
    let invalid = (open --raw $shell | str replace 'place = "overlay"' 'place = "osd", height = 58')
    $invalid | save -f $shell
    let bad = (do $run [preview ...$opened --state $state --output $repeat])
    assert ($bad.exit_code == 1)
    assert ($bad.stderr | str contains "surfaces[1].height: not supported on osd")

    let docs = (open --raw docs/config.md | split row '### Supply answers to' | last)
    $docs | split row '```json' | get 1 | split row '```' | first | save -f $state
    $docs | split row '```luau' | get 1 | split row '```' | first | save -f $shell
    let sunny = (do $render $closed)
    '{}' | save -f $state
    assert ($sunny != (do $render $closed))

    let marker = ($tmp | path join ran)
    let written = ($tmp | path join written)
    let real = ($tmp | path join listing)
    'real content' | save $real
    $real | save ($tmp | path join path.txt)
    'local b = require("bolts")
local clock = os.clock
local user, listing, rate = "Loading", "Loading", "Loading"
local bytes, start
b.run(function(s)
    local age = os.time() == s.clock.unix and "now" or "later"
    return { b.surface({ id = "bar", place = "bar", body = b.text(user .. " " .. listing .. " " .. rate .. " " .. age) }) }
end, {
    on_io = function(e)
        if e.kind == "started" then
            assert(clock() == 0)
            return {
                b.cmd.exec("system:user", { "touch", "MARKER" }),
                b.cmd.write_file("save", "WRITTEN", "data"),
                b.cmd.exec("list", { "echo", "LISTING" }),
                b.cmd.read_file("net", "LISTING"),
            }
        elseif e.kind == "exec" and e.id == "system:user" then
            user = e.stdout
        elseif e.kind == "exec" and e.id == "list" then
            assert(e.stdout == "LISTING")
            return b.cmd.read_file("list", e.stdout)
        elseif e.kind == "file_read" and e.id == "list" then
            listing = string.split(e.content, string.char(0))[2]
        elseif e.kind == "file_read" and e.id == "net" then
            if bytes then
                rate = tostring((tonumber(e.content) - bytes) / (clock() - start))
            else
                bytes, start = tonumber(e.content), clock()
                return b.cmd.after("net", 2000)
            end
        elseif e.kind == "timer" then
            return b.cmd.read_file("net", "LISTING")
        end
    end,
    on_ipc = function()
        assert(rate == "2000")
        return b.cmd.exec("system:user", { "touch", "MARKER" })
    end,
})' | str replace -a MARKER $marker | str replace -a WRITTEN $written | str replace -a LISTING $real | save -f $shell
    let initial = (do $render $closed)
    '{"io":[]}' | save -f $state
    let pending = (do $render $closed)
    let answers = '{"clock":{"unix":1710000000},"io":[
        {"kind":"exec","id":"system:user","stdout":"guest"},
        {"kind":"file_read","id":"list","content":"one\u0000two"},
        {"kind":"exec","id":"list","stdout":{"file":"path.txt"}},
        {"kind":"file_read","id":"net","content":"1000"},
        {"kind":"timer","id":"net"},
        {"kind":"file_read","id":"net","content":"5000"}
    ]}'
    $answers | save -f $state
    let filled = (do $render $closed)
    assert ($initial != $filled)
    assert ($filled == (do $render $closed))
    $answers | str replace ']}' ',{"kind":"exec","id":"system:user","stdout":"after"}]}' | save -f $state
    let emitted = (do $render $opened)
    $answers | str replace system:user system:usr | save -f $state
    let warned = ($tmp | path join warned.png)
    let unused = (do $run [preview ...$closed --state $state --output $warned])
    assert ($unused.exit_code == 0)
    for part in [$"($state): io[0] was not used. The shell has no open request for exec 'system:usr'" "open requests: " "exec 'system:user'" "file_written 'save'"] {
        assert ($unused.stderr | str contains $part)
    }
    assert not ($marker | path exists)
    assert not ($written | path exists)
    let direct = {|label|
        'local b = require("bolts")
b.run(function()
    return { b.surface({ id = "bar", place = "bar", body = b.text("LABEL") }) }
end)' | str replace LABEL $label | save -f $shell
        do $render $closed
    }
    '{}' | save -f $state
    assert ($emitted == (do $direct "after two 2000 now"))
    assert ($pending == (do $direct "Loading Loading Loading now"))
    assert ($filled == (do $direct "guest two 2000 now"))
    assert ((open --raw $warned) == (do $direct "Loading two 2000 now"))

    '{"audio":{"sinkz":[]}}' | save -f $state
    let invalid = (do $run [...$base --state $state --output $repeat])
    assert ($invalid.exit_code == 1 and ($invalid.stderr | str contains "audio.sinkz"))
    assert ($invalid.stderr | str contains "state.json")

    let config = ($tmp | path join config)
    assert ((do $run [init --config $config]).exit_code == 0)
    let blood = (do $run [check --config $config])
    if $blood.exit_code != 0 { error make {msg: $blood.stderr} }
    let rejected = (do $run [preview --config $config --output $plain])
    assert ($rejected.exit_code == 1 and ($rejected.stderr | str contains "Luau"))
    let luau = ($tmp | path join luau)
    assert ((do $run [init --luau --config $luau]).exit_code == 0)
    let starter = [preview --config $luau --width 800 --height 200 --scale 1.25 --output $repeat]
    assert ((do $run $starter).exit_code == 0)
    assert ($png != (open --raw $repeat))
    for case in [
        {opts: "style={raduis=2}", error: "style.raduis: unknown style name"}
        {opts: "widht=120", error: "widht: unknown option"}
    ] {
        'local b = require("bolts")
b.run(function()
    return {{ id="test", place="panel", body=b.text("test", {OPTS}) }}
end)' | str replace OPTS $case.opts | save -f ($luau | path join shell shell.luau)
        for command in [check preview] {
            let result = (do $run [$command --config $luau])
            assert ($result.exit_code == 1 and ($result.stderr | str contains $"surfaces[0].body.($case.error)"))
        }
    }
    "local =" | save -f ($luau | path join shell shell.luau)
    let broken = (do $run [preview --config $luau --output $plain])
    assert ($broken.exit_code == 1 and ($broken.stderr | str contains "shell.luau"))
    assert ($png == (open --raw $plain))
    print $"Preview smoke passed. Images in ($tmp)"
}
