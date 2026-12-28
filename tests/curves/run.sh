set -eu
bash tests/curves/build.sh
source tests/curves/session.sh
results=$D/$1
mkdir "$results"
cp "$D"/{weston.log,niri.log,interfaces} "$results"
export XDG_CACHE_HOME=$results/cache
for scale in 1 1.5; do
    niri msg output winit scale "$scale"
    sleep 1
    niri msg outputs >"$results/output-$scale"
    width=1280
    if [[ $scale == 1.5 ]]; then width=853; fi
    for i in 1 2 3; do
        for kind in rect path; do
            name=$results/$kind-$scale-$i
            export XDG_CONFIG_HOME=$D/config-$kind
            mkdir -p "$XDG_CONFIG_HOME/bolts/shell"
            nu tests/curves/fixture.nu "$kind" "$XDG_CONFIG_HOME/bolts/shell/shell.blood"
            cp "$XDG_CONFIG_HOME/bolts/shell/shell.blood" "$name.blood"
            LD_PRELOAD=$D/feedback.so "${BOLTS_BIN:-out/b1/candidate-bolts}" run --name "$kind" >"$name.log" 2>&1 &
            client=$!
            for attempt in {1..400}; do
                if [[ $(grep -c '^present,' "$name.log") -ge 100 ]]; then break; fi
                kill -0 "$client"
                sleep .1
            done
            cp "$name.log" "$name.timing"
            timeout 6 "$D/capture" "$width" 2>"$name.edges"
            grim "$name.png"
            kill "$client"
            wait "$client" || true
            unset client
        done
    done
done
