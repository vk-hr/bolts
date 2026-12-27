# Copied from Blood

`abi`, `color`, `gpu`, `motion`, `svg`, `ui` and `ui_renderer` come from [Blood](https://github.com/anomalyco/blood) at the commit in [`upstream/COMMIT`](upstream/COMMIT), under Blood's own [license](upstream/LICENSE) and [notices](upstream/THIRD-PARTY-NOTICES.md). [Why we copy them](../docs/packages.md#pinned-copy-of-ui).

Never edit the copies. Change or add a patch, then run the script on a checkout of Blood:

```sh
vendor/update.sh path/to/blood
```

| Patch | Why | Needed until |
|---|---|---|
| [`0001-manifests`](patches/0001-manifests.patch) | Upstream's manifests name files by their place in upstream's repository | `ui` works as an external package on NixOS |
| [`0002-renderer-package`](patches/0002-renderer-package.patch) | The renderer's C is a package of its own, so configs that use `ui` don't compile or link it | Same |
| [`0003-transparent-offscreen`](patches/0003-transparent-offscreen.patch) | Offscreen drawing was always opaque | Upstream has it |
| [`0004-transparent-colours`](patches/0004-transparent-colours.patch) | Translucent colours were too light in windows | Upstream fixes it |
| [`0005-measure-without-renderer`](patches/0005-measure-without-renderer.patch) | Only a renderer could register fonts, and layout measures before the first one opens | Upstream can do it |
| [`0006-every-script`](patches/0006-every-script.patch) | Only one font stood in for missing characters, emoji had no colour, and text of mixed directions was reversed | Upstream fixes it |

Left out: tests, examples, and the parts for other systems.
