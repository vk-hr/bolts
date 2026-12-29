# Check the outermost border pixels, including both ends of each centered
# panel. Use the bar's immediate neighbor as the border color.
def main [dir: path] {
    let points = [
        [640 32] [510 45] [769 45]
        [0 416] [159 416] [1120 416] [1279 416]
        [410 770] [869 770] [640 799]
    ]
    let outside = [[509 45] [770 45] [160 416] [1119 416] [409 770] [870 770]]
    let fmt = $points | append $outside | each {|p| $"%[pixel:p{($p.0),($p.1)}]" } | str join "\n"
    let colors = magick ($dir | path join typed.png) -format $fmt info: | lines
    if ($colors | first ($points | length) | uniq | length) != 1 or ($colors.0 in ($colors | skip ($points | length))) {
        error make {msg: $"Unexpected borders ($colors)"}
    }
    print $"Verified ($points | length) border pixels and ($outside | length) adjacent pixels"
}
