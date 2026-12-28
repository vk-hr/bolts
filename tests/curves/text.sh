# Verify that opaque fill and a label share one transparent surface at both scales.
set -eu
source tests/curves/session.sh
results=$D/$1
mkdir "$results"
export XDG_CONFIG_HOME=$results/config
mkdir -p "$XDG_CONFIG_HOME/bolts/shell"
nu -c 'open --raw examples/widgets/curves/shell.blood | str replace "b.fill_path(notches(w), s.theme.bg())" "b.fill_path(notches(w), s.theme.bg())
            b.text(\"Convex\")" | save ($env.XDG_CONFIG_HOME | path join bolts shell shell.blood)'
"${BOLTS_BIN:-out/b1/candidate-bolts}" run --name label >"$results/bolts.log" 2>&1 &
client=$!
for scale in 1 1.5; do
    niri msg output winit scale "$scale"
    sleep 1
    crop=75x25+0+10
    if [[ $scale == 1.5 ]]; then crop=112x38+0+15; fi
    visible=false
    for attempt in {1..40}; do
        kill -0 "$client"
        grim "$results/$scale.png"
        # Entire crop lies inside the solid left notch. Require a dark
        # background and light glyphs, excluding the wallpaper and edge.
        if [[ $(magick "$results/$scale.png" -crop "$crop" -colorspace Gray -threshold 50% -format '%[fx:mean>0.02&&mean<0.2]' info:) == 1 ]]; then
            visible=true
            break
        fi
        sleep .5
    done
    test "$visible" = true
done
