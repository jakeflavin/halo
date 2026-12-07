# The disk image window

`Scripts/release.sh` builds `Halo.dmg` with [dmgbuild](https://github.com/dmgbuild/dmgbuild), using `settings.py`. It writes Finder's window layout into the image, so no Finder automation is needed.

| File | What |
|---|---|
| `settings.py` | Window 660 × 420 pt, icons 128 pt. Halo at (170, 200), Applications at (490, 200). No toolbar, sidebar, status bar or path bar; the `.app` extension hidden |
| `background.tiff` | The background at 1× and 2×, joined with `tiffutil -cathidpicheck` |
| `VolumeIcon.icns` | The icon of the mounted disk: the app icon |

The background's source is `Site/source/dmg-background.html`: a light neutral field, a warm glow behind Halo's icon and an arrow to Applications. Finder changes the colour of icon names in dark mode but not the background, so each name sits on a mid-tone tag that reads in both.

To change it, edit the HTML, run `swift Site/source/render.swift` from the repository root (it writes `background.png` and `background@2x.png` here), then:

```sh
cd Scripts/dmg && tiffutil -cathidpicheck background.png background@2x.png -out background.tiff && rm background.png background@2x.png
```

To remake the volume icon, run `iconutil -c icns` on a folder holding the PNGs from `Halo/Resources/Assets.xcassets/AppIcon.appiconset`.
