# Omaday

A fast, native, open-source journal for [Omarchy](https://omarchy.org) — inspired by Day One and Omawrite.

![Omaday](docs/screenshot.png)

## Features

- **Native & instant**: Built with C++17 and Qt Quick (Qt 6), matching Omarchy's native app stack. Follows your Omarchy theme (light and dark), Hyprland corner rounding, and language live.
- **Calm writing canvas**: Omawrite-style centered Markdown editor with subtle live syntax highlighting and a collapsible sidebar (`Ctrl+\`) for focus mode.
- **Simple metadata**: Each entry stores an editable date/time, location, and `#tags`, saved atomically as one Markdown file per entry.
- **Password-encrypted vault**: Optional client-side encryption using `libsodium` (Argon2id key derivation + XChaCha20-Poly1305 AEAD). Filenames are UUIDs so dates, titles, locations, and tags never leak. Unlocked session keys live in your OS session keyring (`libsecret`) and are wiped on lock or screen lock.
- **Cloudflare R2 / S3 sync**: Bring your own Cloudflare R2 (free tier) or any S3-compatible bucket via built-in AWS SigV4 sync. Credentials are stored in your OS keyring, never in plaintext config files. Conflicts preserve both versions automatically.
- **Omarchy top-bar plugin (`max.omaday`)**: Shows a subtle journal icon + written-today indicator on your bar. Left-click opens a quick-capture panel with streak counter and inline unlock; right-click launches the full app.
- **Headless CLI**: Scriptable commands (`status`, `quick`, `list`, `unlock`, `lock`, `sync`) with `--json` output.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+N` | New entry |
| `Ctrl+F` | Search entries |
| `Ctrl+\` | Toggle sidebar (focus mode) |
| `Alt+Up` / `Alt+Down` | Previous / next entry |
| `Ctrl+Shift+S` | Sync now |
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

## Cloudflare R2 Sync Setup

1. Create a private bucket in Cloudflare R2 and an R2 API Token with **Object Read & Write** permissions for that bucket.
2. Open **Settings** (`Ctrl+,`) → **Cloudflare R2 Sync**:
   - **Endpoint URL**: `https://<account-id>.r2.cloudflarestorage.com`
   - **Bucket**: your bucket name
   - **Region**: `auto`
   - **Prefix**: `omaday/` (or any folder prefix)
   - **Access Key ID** & **Secret Access Key**: saved in your OS keyring (`libsecret`).
3. Click **Save**, then **Sync now** (`Ctrl+Shift+S`) or enable **Auto-sync**.

> If you enable vault encryption first, only AEAD-encrypted blobs and a password-wrapped key file are uploaded to R2.

## Vault Layout

Entries live in `~/.local/share/omaday/vault/` (override with `--vault PATH`):

```text
vault/
├── vault.json          # format version, encryption mode, Argon2id params, wrapped key
├── sync-state.json     # local sync cache (not uploaded)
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
