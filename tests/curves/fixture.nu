def main [kind: string, dest: path] {
    let source = open --raw examples/widgets/curves/shell.blood
        | str replace 'pub fn shell(s: bolts.State, mut v: bolts.Shell) {' '@derive(std.Json)
pub struct State { n: u64 = 0 }
pub enum Msg { Tick }
pub fn update(mut _my: State, move _msg: Msg, mut _c: bolts.Cmds<Msg>) {}
pub fn on_io(mut my: State, move event: bolts.IoEvent, mut cmds: bolts.Cmds<Msg>) {
    if event is .Started { cmds.every("resize", 16) }
    if event is .Timer { .. } { my.n += 1 }
}

pub fn shell(s: bolts.State, my: State, mut v: bolts.Shell<Msg>) {'
        | str replace 'b.fill_path(notches(w), s.theme.bg())' 'let radius = 80.0 + 3.0 * std.f32.abs((my.n % 60).to_f32() - 30.0)
            b.fill_path(notches(w, radius), s.theme.bg())'
        | str replace 'fn notches(w: f32)' 'fn notches(w: f32, radius: f32)'
        | str replace -a '0.5 + 80.0' '0.5 + radius'
        | str replace -a '0.5 - 80.0' '0.5 - radius'
    if $kind == rect {
        $source | str replace 'b.fill_path(notches(w, radius), s.theme.bg())' 'b.spacer()
            b.styled("rectangle", bolts.Style {
                width: .Some(2.0 * (radius - 18.0)), height: .Some(44.0)
                bg: .Some(s.theme.bg()), radius: .Some(0.0)
            }) { mut _row => }
            b.spacer()' | save -f $dest
    } else {
        $source | save -f $dest
    }
}
