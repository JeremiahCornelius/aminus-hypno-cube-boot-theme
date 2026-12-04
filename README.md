<div align="center">

# Hypno Cube: GRUB2 + Plymouth Boot Theme

<img src="docs/hypno-cube.gif" alt="Hypno Cube animation by A-minus" width="240">

**A matched GRUB2 and Plymouth theme pair. Both stages draw the same animation frame at the same pixel position, so the boot menu flows into the splash without a jump.**

Artwork: **[Hypno Cube](https://www.instagram.com/p/DL3-brrOq2r/) by [A-minus](https://ko-fi.com/heyyminus)**, used with the artist's explicit permission.

</div>

---

## Artwork credit

The looping animation in this theme is **Hypno Cube**, an original work by **A-minus**.

- Original post: <https://www.instagram.com/p/DL3-brrOq2r/>
- Support the artist: <https://ko-fi.com/heyyminus>

The artist gave explicit permission for its use in this theme. **The artwork is not covered by this repository's license.** A-minus keeps all rights to it. If you want to use Hypno Cube outside this theme, or redistribute it in another project, ask the artist for permission. If you like the work, consider supporting A-minus on Ko-fi.

---

## Overview

| Stage | What you see |
|---|---|
| **GRUB menu** | Hypno Cube frame 1 at screen centre, with the boot menu below it in Ubuntu-style dialog styling |
| **Entry selected** | The menu disappears and the frame stays exactly where it was. GRUB's "Loading Linux…" messages are hidden. |
| **Kernel → Plymouth** | GRUB's framebuffer is kept through the kernel handoff, and Plymouth's first frame lands on the same pixels |
| **Plymouth** | Hypno Cube loops at 10 fps (70 frames) until boot completes |
| **LUKS unlock** | Ubuntu bgrt/spinner passphrase dialog, recoloured from orange `#E95420` to blue-white `#F4F5FF` |
| **Updates / upgrades / reset** | Ubuntu-style title, progress bar and percentage in the same palette |
| **Shutdown / reboot** | Same looping animation |

### Screenshots

Captured at 3840×2160 from the real renderers: GRUB via `grub-emu` and Plymouth via `plymouthd`.

| GRUB menu | GRUB → kernel handoff |
|---|---|
| ![GRUB menu](docs/grub-menu.png) | ![GRUB handoff](docs/grub-handoff.png) |

| Plymouth LUKS prompt | Plymouth update mode |
|---|---|
| ![LUKS prompt](docs/plymouth-luks.png) | ![Update mode](docs/plymouth-updates.png) |

---

## Requirements

- Debian forky (testing) or another Debian-family distro using `initramfs-tools`
- GRUB **≥ 2.12** for `desktop-image-scale-method` and the align options. Older GRUB gets an automatic fallback.
- `plymouth` and `plymouth-label`, plus `fonts-dejavu-core` (the installer pulls in any that are missing)
- UEFI GOP or VBE support for your panel's native mode. The theme is authored for 3840×2160 and scales to anything else.

## Install

```sh
git clone https://github.com/JeremiahCornelius/aminus-hypno-cube-boot-theme.git
cd aminus-hypno-cube-boot-theme
sudo ./install.sh
```

The installer is **idempotent**: re-running it converges to the same state. It rebuilds the initramfs for every kernel, regenerates `grub.cfg`, and then confirms that the theme, the script plugin, the label plugin and a font all made it into the initramfs.

| Option | Effect |
|---|---|
| `--uninstall` | Removes everything and restores the original `plymouthd.conf` values |
| `--no-rebuild` | Skips `update-initramfs` / `update-grub` |
| `AMINUS_GFXMODE=WxH,auto` | Overrides the GRUB mode (use with `sudo -E`) |

```sh
AMINUS_GFXMODE=2560x1440,auto sudo -E ./install.sh
sudo ./install.sh --uninstall
```

### Test without rebooting

```sh
sudo plymouthd; sudo plymouth show-splash; sleep 8; sudo plymouth quit
sudo plymouthd; sudo plymouth show-splash
sudo plymouth ask-for-password --prompt="Please unlock disk test"; sudo plymouth quit
```

---

## What gets installed

| Path | Purpose |
|---|---|
| `/usr/share/plymouth/themes/aminus/` | Script-module theme, 70 keyed frames, recoloured dialog assets (2× for 4K) |
| `/etc/plymouth/plymouthd.conf` | `Theme=aminus`, `DeviceScale=1`, `ShowDelay=0`. The original values are saved to `/var/lib/aminus-boot-theme/`. |
| `/boot/grub/themes/aminus/` | `theme.txt`, menu background, handoff background, fonts, 9-slice selection box |
| `/etc/grub.d/06_aminus_handoff` | Sets the gfxterm background and overrides `load_video` so boot-time messages are hidden |
| `/etc/default/grub.d/aminus.cfg` | `GRUB_THEME`, `GRUB_GFXMODE=3840x2160,auto`, `GRUB_GFXPAYLOAD_LINUX=keep`, kernel args |

The drop-in appends `quiet splash loglevel=3 vt.global_cursor_default=0` to `GRUB_CMDLINE_LINUX_DEFAULT`, adding only tokens that are missing. Your `/etc/default/grub` is never edited.

---

## How the seamless handoff works

```
GRUB gfxmenu ──► entry selected ──► kernel (simpledrm) ──► Plymouth
 background.png    handoff.png        framebuffer kept       frame-0.png
 frame 0 @ origin  frame 0 @ origin   (gfxpayload=keep)      frame 0 @ origin
```

All three stages put frame 0 at the same origin. At 3840×2160 that's **(1752, 862)**. GRUB's menu and post-selection screen were verified pixel-identical (0 delta) to the handoff image. Plymouth's rendered frames match the same composite within 1 LSB (alpha-blend rounding).

**GRUB quirks this theme works around:**

1. **`GRUB_BACKGROUND` is ignored when `GRUB_THEME` is set.** `00_header` treats them as either/or, so after you pick an entry the screen would drop to black. `06_aminus_handoff` sets the gfxterm background independently.
2. **The theme's terminal box stays on screen while an entry boots**, and gfxterm stretches its background into that box. The theme uses a full-screen, borderless terminal window, so the handoff image maps 1:1.
3. **"Loading Linux… / Loading initial ramdisk…"** is echoed by `10_linux`. `load_video` is the first command of every Linux menu entry, and the snippet overrides it to set black-on-black text. This happens only once an entry is booting, so the interactive console and editor keep normal colours.

**Plymouth details:**

- `DeviceScale=1` keeps Plymouth from doubling images on HiDPI panels, so frames draw 1:1 at 4K.
- `ShowDelay=0` draws the first frame immediately, with no black gap.
- All geometry goes through `px(v) = v × screen_height / 2160`. At 1080p, for example, everything is exactly half size.

### Geometry reference

| | Value |
|---|---|
| Reference mode | 3840×2160 |
| Animation size | 336×436 (union bounding box of all 1024² source frames + 8 px) |
| Animation position | Screen centre, scaled by height |
| Dialog / progress bar | 70% screen height (Ubuntu bgrt `DialogVerticalAlignment`) |
| Messages | 86% screen height |
| Accent | `#F4F5FF` (replaces `#E95420` and its `#EF8661` focus-ring tint) |
| Secondary text | `#8A8C94` |

---

## Repository layout

```
aminus-hypno-cube-boot-theme//
├── install.sh                 # idempotent installer / uninstaller
├── plymouth/aminus/           # Plymouth script theme + assets
├── grub/aminus/               # GRUB2 theme + assets + fonts
├── grub/06_aminus_handoff     # /etc/grub.d snippet
├── grub/aminus.cfg            # /etc/default/grub.d drop-in
├── tools/build_assets.py      # regenerates every image from source frames
└── docs/                      # README media
```

## Rebuilding assets

`tools/build_assets.py` regenerates every image from a numbered PNG sequence (`name-1.png … name-N.png`) and Ubuntu's `spinner` theme directory. It needs `python3-pil`, `python3-numpy` and `grub-common` (for `grub-mkfont`).

```sh
python3 tools/build_assets.py <frames_dir> /usr/share/plymouth/themes/spinner .
```

The script:

- crops each frame to the animation's union bounding box;
- keys the source's navy backdrop (`#00041E`) to alpha, preserving the original dot colours, so the animation sits on pure black;
- recolours Ubuntu's `entry.png` / `lock.png` / `bullet.png` and scales them 2× (nearest neighbour) for 4K;
- composites frame 0 onto the GRUB menu and handoff backgrounds at the Plymouth origin;
- generates GRUB `.pf2` fonts from DejaVu (Latin subset).

If the frame count, frame rate or crop changes, update `FRAMES` / `TICKS_PER_FRAME` in `plymouth/aminus/aminus.script` and `CROP` / `SRC_BG` in the build script.

---

## Troubleshooting

| Symptom | Check |
|---|---|
| GRUB shows plain text, no theme | `GRUB_TERMINAL=console` in `/etc/default/grub` (the installer warns about this) |
| Logo jumps or resizes at handoff | Firmware lacks 3840×2160. Run `videoinfo` in the GRUB console and set `AMINUS_GFXMODE` to a supported native mode. |
| LUKS prompt has no text | `lsinitramfs /boot/initrd.img-$(uname -r) \| grep -E 'label.*\.so\|\.ttf'`. Install `plymouth-label` and rebuild. |
| One blink mid-boot | Normal when the GPU's KMS driver takes over from simpledrm, which is outside the theme's control |
| Theme ignored entirely | `plymouth-set-default-theme` should print `aminus`. Confirm `splash` is in `/proc/cmdline`. |

## Known limitations

- Caps Lock and keyboard-layout indicators from Ubuntu's two-step theme aren't reproduced, because Plymouth's script API doesn't expose that state.
- GRUB menu fonts and item heights are fixed pixel sizes tuned for 2160p. They're readable at lower resolutions but not proportional.
- With `GRUB_TIMEOUT_STYLE=hidden`, the GRUB console (`c`) shows the logo behind the text.

---

## Credits

| Component | Author | License |
|---|---|---|
| **Hypno Cube** animation | **[A-minus](https://ko-fi.com/heyyminus)** ([original](https://www.instagram.com/p/DL3-brrOq2r/)) | All rights reserved. Used with permission; **not** covered by this repo's license. |
| Passphrase entry, lock and bullet assets (recoloured) | Jakub Steiner (jimmac), Plymouth `spinner` theme | GPL-2.0-or-later |
| Layout reference: Ubuntu `bgrt` theme | Plymouth / Ubuntu | GPL-2.0-or-later |
| Placement and looping reference: `hexagon_dots` | Aditya Shakya ([adi1090x](https://github.com/adi1090x/plymouth-themes)) | GPL-3.0 (reference only, no code copied) |
| GRUB fonts (generated `.pf2`) | DejaVu Fonts | Bitstream Vera / DejaVu license |

## License

Theme code (scripts, configuration and build tooling) is licensed under **GPL-2.0-or-later**, matching the Plymouth assets it derives from. See `LICENSE`.

The **Hypno Cube** artwork in `plymouth/aminus/frame-*.png`, `grub/aminus/background.png`, `grub/aminus/handoff.png` and `docs/hypno-cube.gif` belongs to **A-minus** and is excluded from that license.
