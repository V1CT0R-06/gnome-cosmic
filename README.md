# GNOME-COSMIC

A GNOME-inspired workflow for COSMIC with GNOME Adwaita Dark and native COSMIC applications.

Press Super or move the pointer to the top-left corner to open Workspaces. Type to search. The profile adds horizontal workspaces, floating windows by default, a slim top panel and a centred, auto-hiding dock.

## Install

Supports COSMIC 1.12.x on x86-64 Linux with dpkg. Tested on Pop!_OS 24.04 with COSMIC 1.12.0. Requires Python 3.10+ and Git. Run as your desktop user.

```sh
git clone https://github.com/V1CT0R-06/gnome-cosmic.git
cd gnome-cosmic
./install.sh --check
./install.sh
```

The first check and installation download and verify the dark theme. The installer uses Adwaita icons and Adwaita Sans or Cantarell when available. It keeps your dock geometry, wallpaper and light theme.

If Hot Corner is missing, the installer builds it from a pinned revision. Allow several minutes, internet access, a C compiler and a few GB of temporary space. If Rust is missing, curl downloads a temporary minimal toolchain.

## Roll back

Run `./rollback.sh` from the same directory. Add `--check` to preview either operation. Keep the private, ignored `backup/` directory until rollback. The installer saves each changed setting before writing it. Both commands stop on conflicting local edits. Rollback removes only applet files installed by this profile.

## Shortcuts

| Keys | Action |
| --- | --- |
| Super / Super+A | Overview / app library |
| Super+Tab / Alt+Tab | Switch windows |
| Super+Page Up or Page Down | Previous or next workspace |
| Add Shift to the workspace shortcut | Move the window with you |
| Super+Left or Right | Snap a floating window |
| Super+Up / Super+H | Toggle maximisation / minimise |
| Super+E / Ctrl+Alt+T | Home folder / terminal |
| Super+S / Super+L | Settings / lock |
| Super+1–9 | Launch pinned apps in installation order |

Existing custom bindings take priority. Pins, clock preferences and display assignments stay intact. Numbered launchers require `gtk-launch` and do not follow later pin changes. COSMIC has no restore-only action, so Super+Down is disabled unless already assigned.

## Licence and credits

GPL-3.0-only. Built for [COSMIC](https://github.com/pop-os/cosmic-epoch). [Hot Corner by lethevimlet](https://github.com/lethevimlet/cosmic-applets/tree/83ec86c3ee047468f93e8ba55771162af2b0435a/cosmic-applet-hot-corner) is GPL-3.0-only and built separately. The swipe applet is excluded.

[GNOME Adwaita Dark by CodePolygon](https://github.com/CodePolygon/cosmic-themes/blob/c066dacba37704c38c6a71cc58d9e5191099dced/GNOME/GNOME%20Adwaita%20Dark.ron) is listed on [COSMIC Themes](https://cosmic-themes.org/?search=gnome). Upstream specifies no licence. The installer fetches the theme separately and verifies its SHA-256 checksum.
