# Omaday

A fast, native, open-source journal for [Omarchy](https://omarchy.org) — inspired by Day One and Omawrite.

![Omaday](docs/screenshot.png)

## Features

- **Native & instant**: Built with C++17 and Qt Quick (Qt 6), matching Omarchy's native app stack. Follows your Omarchy theme (light and dark), Hyprland corner rounding, and language live.
- **Calm writing canvas**: Omawrite-style centered Markdown editor with subtle live syntax highlighting and a collapsible sidebar (`Ctrl+\`) for focus mode.
- **Simple metadata**: Each entry stores an editable date and `#tags`, saved atomically as one Markdown file per entry.
- **Password-encrypted vault**: Optional client-side encryption using `libsodium` (Argon2id key derivation + XChaCha20-Poly1305 AEAD). Filenames are UUIDs so dates, titles, and tags never leak. Opening Omaday always prompts for your passphrase when encryption is enabled.
- **Zero-config sync**: Point your vault at any synced folder (Dropbox, Syncthing, Nextcloud) or click once in Settings → Sync to sync with a private GitHub repository (`omaday-vault`) via `gh` CLI (or any Git remote URL).
- **Day One import**: Import Day One `.json` or `.zip` exports in Settings → Import with automatic deduplication.
- **Omarchy top-bar plugin (`max.omaday`)**: Shows a subtle journal icon + written-today indicator on your bar. Left-click opens a minimal quick-entry panel; right-click launches the full app.
- **Headless CLI**: Scriptable commands (`status`, `quick`, `list`, `unlock`, `lock`, `sync`) with `--json` output.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+N` | New entry |
| `Ctrl+\` | Toggle sidebar (focus mode) |
| `Alt+Up` / `Alt+Down` | Previous / next entry |
| `Ctrl+Shift+S` | Sync now |
| `Ctrl+Shift+D` | Delete entry |
| `Ctrl+L` | Lock vault |
| `Ctrl+,` | Open settings |
| `F1` / `Ctrl+?` | Show or hide shortcuts |
| `Ctrl+Q` / `Ctrl+W` | Quit |

## Build & Install

Dependencies on Arch / Omarchy: `base-devel cmake qt6-base qt6-declarative qt6-svg qt6-wayland libsodium libsecret`.

```bash
./bin/build
./bin/test
cmake --install build --prefix ~/.local
```

### Top-Bar Plugin (`max.omaday`)

```bash
rm -rf ~/.config/omarchy/plugins/max.omaday
cp -r plugin ~/.config/omarchy/plugins/max.omaday
omarchy plugin validate ~/.config/omarchy/plugins/max.omaday
omarchy bar put max.omaday --section right
```

## Sync Setup

Open **Settings** (`Ctrl+,`) → **Sync** and choose whichever fits your setup:

1. **Synced folder** (Dropbox, Syncthing, Nextcloud): click **Choose folder…** and pick a folder inside your synced directory. Existing entries are copied automatically.
2. **GitHub private repo**: click **Connect** (uses `gh` CLI to create or reuse a private `omaday-vault` repository) or paste any Git remote URL. Optionally enable **Auto-sync on save**.

> If you enable vault encryption first, only AEAD-encrypted blobs and a password-wrapped key file are stored in the folder or pushed to GitHub.

## Vault Layout

Entries live in `~/.local/share/omaday/vault/` (configurable in Settings → Sync or via `--vault PATH`):

```text
vault/
├── vault.json          # format version, encryption mode, Argon2id params, wrapped key
└── entries/
    ├── <uuid>.md       # unencrypted Markdown with YAML frontmatter
    └── <uuid>.enc      # encrypted AEAD payload (when encryption is enabled)
```

## Headless CLI

```bash
omaday status --json
omaday quick --text "Evening walk by the river" --tags "walk,daily" --location "Home"
omaday list --tag daily --json
omaday sync --json
omaday lock
```

## License

MIT — see [LICENSE](LICENSE).
