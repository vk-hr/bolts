# xdg

Finds icons by name in the installed icon themes (following the [icon theme specification](https://specifications.freedesktop.org/icon-theme-spec/latest/) 0.13) and discovers desktop applications (following the [desktop entry specification](https://specifications.freedesktop.org/desktop-entry-spec/latest/)). Pure Blood with no dependencies.

It gives you icon paths and parsed desktop entries. Reading icon images and spawning commands is up to you.

```sh
blood pkg add https://github.com/vk-hr/bolts.git --path=pkg/xdg --rev=<commit> --caps=Env,Fs
```

```blood
let icons = xdg.Icons.new(xdg.icon_folders())     // once, reads nothing yet
let path = icons.find(xdg.Search { name: "firefox", size: 24, scale: 2, theme: "Papirus-Dark", shorten: false })

let apps = xdg.apps.discover()
let hits = xdg.apps.search(apps, "ffx")
let argv = hits[0].command()
```

`find` needs `std.sys.Fs`, and `icon_folders` needs `std.sys.Env`. So both your package and its dependency on `xdg` state `caps: [.Env, .Fs]`, which `--caps` does for the dependency.

## Which file it picks

1. The file itself, if the name is an absolute path. Many programs send one.
2. `Search.first`, for tray items that send an `IconThemePath`: loose files in it, then themes in it.
3. The theme, then those it inherits from, then hicolor. In each, a folder made for the size and scale comes first, then the closest.
4. Loose files in the icon folders and `pixmaps`.

- **Shorter names:** without `input-mouse-usb`, a theme's `input-mouse` is used before its parent is asked, as the [naming specification](https://specifications.freedesktop.org/icon-naming-spec/latest/) says. It also says not to do this for apps, so set `shorten: false` for an app's own icon.
- **SVG or PNG:** when a folder has both, a PNG made for exactly this size wins, else the SVG. Set `svg: false` if you can't draw SVG.
- **Symbolic icons:** look at the path you get, not at the name you asked for, to see if it is one. `x-symbolic` may lead to a colored `x.svg`.
- **Without an `index.theme` for hicolor,** which is a package of its own, the usual folders are tried.
- **XPM files are skipped.** Names ending in `.png`, `.svg` or `.xpm` are searched without it.

## Which theme

No standard says where the user's choice is kept, so it is an argument. What programs do:

| Desktop | Where |
|---|---|
| GNOME, and most GTK programs on Wayland | The `icon-theme` key of `org.gnome.desktop.interface`, through GSettings or the settings portal (`org.freedesktop.portal.Settings`) |
| GTK without those | `gtk-icon-theme-name` in `~/.config/gtk-3.0/settings.ini` or `gtk-4.0/settings.ini` |
| KDE | `Theme` under `[Icons]` in `~/.config/kdeglobals` |
| Qt elsewhere | `icon_theme` in `~/.config/qt6ct/qt6ct.conf` |

Many bars simply have a setting of their own.

## Speed, and staying up to date

A folder is read when a search first needs it, then kept. Measured with a release build, an empty home folder and warm disk caches, on a shared desktop with a load of 2.5:

| Search at size 24 | First | Again |
|---|---|---|
| Papirus-Dark, `firefox`, in a new `Icons` | 3 ms | 1.4 µs |
| Papirus-Dark, `input-mouse-usb`, the first to need every size | 34 ms | 27 µs |
| Papirus-Dark, a name that doesn't exist, the first to need every parent | 18 ms | 0.2 ms |
| Adwaita, a name that doesn't exist, in a new `Icons` | 8 ms | 16 µs |

"Again" is the mean of 1000. Folders in `Search.first` aren't kept, and are asked each time.

`icons.refresh()` forgets everything if a folder changed, and says so. It takes 0.6 ms (Adwaita) to 1.1 ms (Papirus) after the searches above. The specification suggests checking at most every 5 seconds. It also notices links that lead elsewhere, which is how NixOS updates.

## Untrusted input

Names, sizes and `Search.first` may come from other programs. A name can't leave its folder. Themes that inherit from each other, broken or huge index files and links that lead nowhere do no harm. **The file found may still be anything:** limit how much of it you read, for example with `std.sys.Fs.read_regular_bounded`.

## Desktop entries (`xdg.apps`)

- `xdg.apps.discover()` reads `.desktop` files from `$XDG_DATA_HOME/applications` and `$XDG_DATA_DIRS/applications`, computing subdirectory desktop IDs (`foo/bar.desktop` -> `foo-bar.desktop`) with first-match shadowing.
- Filters out `Hidden=true`, `NoDisplay=true`, non-`Application` entries, and honors `OnlyShowIn` / `NotShowIn` against `$XDG_CURRENT_DESKTOP`.
- `app.command()` (or `xdg.apps.expand_exec`) unquotes `Exec` and expands `%f`, `%F`, `%u`, `%U`, `%i`, `%c`, `%k`, and `%%` into `Vec<str>` argv.
- `xdg.apps.search(apps, query)` ranks matching applications using substring and subsequence fuzzy scoring over `name`, `keywords`, `generic_name`, `comment`, and `id`.

## Not here

Finding the user's theme, `icon-theme.cache`, `.icon` files, and `file:` addresses.

## Tests

`blood test pkg/xdg`, from the repository root. The themes in `testdata/` were made for the tests.
