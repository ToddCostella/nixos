# herdr-app customisations

Personal files for the Herdr desktop app (`herdr-app`, packaged in
`modules/herdr-app.nix`). Home-manager links each path below into
`~/.config/herdr-app/` with `mkOutOfStoreSymlink`, so the app reads (and
hot-reloads) this checkout directly — no rebuild needed to iterate.

| Path | What |
|---|---|
| `layouts/main-img.json` | Clone of the shipped `main` layout: the spaces list uses `spaces-img`, the tab bar uses `tabs-plus`, and the right panel stack gains a `jira` block |
| `mods/spaces-img/` | Clone of the shipped `spaces` mod that shows an image per space |
| `mods/tabs-plus/` | Clone of the shipped `tabs` mod that adds extra panel buttons (`EXTRA_PANELS`) next to Files/Changes, only in matching spaces. Edits tagged `tabs-plus` |
| `mods/jira/` | Side panel listing my open Jira issues (In Progress / To Do, Epics excluded) grouped into collapsible epic sections. Shown in `buoyancy` spaces. Reads `JIRA_EMAIL` / `JIRA_API_TOKEN` from `~/.secrets.env` (`refresh-secrets`) |

Everything else in `~/.config/herdr-app` is Herdr's (shipped mods/layouts and
`AGENTS.md`, rewritten on every start) or runtime state (`shared.json`,
`view.json`, `layouts/.state/`) and is deliberately NOT managed here.

## Space images

`mods/spaces-img/icons.js` maps a space to a file in `mods/spaces-img/icons/`:
key = the space's name lower-cased with any leading emoji dropped (or its
`sp…` id). PNG, JPEG or SVG; square works best. Unmapped spaces keep Herdr's
coloured letter/emoji avatar.

Size is one constant: `const ICON = 27;` in `mods/spaces-img/main.js` (shipped
avatar: 18). Row height and the worktree indent derive from it.

Every change from upstream's `spaces` mod is tagged `spaces-img` in
`main.js`. Clones are never updated by Herdr, so to pick up upstream fixes:
`herdr-app do mod.clone '{"name":"spaces","as":"spaces-tmp"}'`, re-apply the
tagged edits, and replace `mods/spaces-img/main.js` with the result.

## Gotchas

- **Validate after editing:** `herdr-app check ~/.config/herdr-app/mods/spaces-img`.
  `herdr-app status` lists load errors; a broken save keeps the last good
  version running.
- **Escape hatch:** `ctrl-alt-shift-escape` drops back to the stock `main`
  layout; switch back with `ctrl-shift-l`.
- **Symlinks and hot reload:** edits in this checkout hot-reload through the
  links, but the app's watcher only follows symlinks that exist when it
  starts. If a link is newly added (a new path in `modules/herdr-app.nix`),
  restart the app once after the rebuild; until then edits are ignored
  (`touch -h` on the link in `~/.config/herdr-app` forces a one-off reload).
  Verified 2026-12-01 on herdr-app 0.1.18.

## Image credits

- `nixos.png` — NixOS snowflake, from nixos-artwork, CC-BY 4.0.
- `mail.svg` — Numix-Circle icon theme, GPL-3.0.
- `buoyancy.svg` — Buoyancy logo, from the buoyancy-platform frontend.
- `paris.png`, `taichi.png` — supplied by Todd.
