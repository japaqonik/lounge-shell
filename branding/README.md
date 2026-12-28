# Lounge Shell branding

One tile from the main menu, sitting back in a lounge chair. The chair is an
"L" leaned back by 17°; the tile has the same 42:30 proportions as `Tile.qml`.

| File | Use |
|---|---|
| `logo-horizontal-*.svg` | README header, documentation |
| `logo-stacked-*.svg` | Square or narrow places |
| `logo-mark-*.svg` | Chair without the name, 48 px and up |
| `logo-mark-small-*.svg` | The same with thicker strokes, below 48 px |
| `logo-mark-white.svg`, `logo-mark-black.svg` | One color |
| `app-icon.svg`, `png/app-icon-*.png` | Application icon (up to 48 px from `app-icon-small.svg`) |
| `png/social-preview.png` | GitHub: Settings → General → Social preview |

`dark` files go on dark backgrounds, `light` files on light ones.

| Color | On dark | On light |
|---|---|---|
| Chair, "lounge" | `#f2f5f7` | `#101418` |
| Tile | `#4fc3f7` | `#0277bd` |
| "shell" | `#93a1ad` | `#5b6975` |

In the launcher the logo is `shell/components/Logo.qml`: its tile follows the
accent color chosen in the settings. Everywhere else the tile stays blue.

Leave empty space around the logo of at least half the chair's width. Do not
straighten the chair or put anything else in it.
