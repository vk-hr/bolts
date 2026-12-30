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
    "local =" | save -f ($luau | path join shell shell.luau)
    let broken = (do $run [preview --config $luau --output $plain])
    assert ($broken.exit_code == 1 and ($broken.stderr | str contains "shell.luau"))
    assert ($png == (open --raw $plain))
    print $"Preview smoke passed. Images in ($tmp)"
}
