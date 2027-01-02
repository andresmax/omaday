# Omaday

A fast, native, open-source journal and Omarchy top-bar prompt launcher for [Omarchy](https://omarchy.org) — inspired by Day One and Omawrite.

![Omaday app and Omarchy top-bar plugin](preview.png)

## Highlights

- **Omarchy top-bar plugin (`io.github.andresmax.omaday`)** — Adds a subtle journal icon to your bar with a daily-entry indicator dot and streak tooltip. Left-click opens a keyboard-friendly journaling prompt launcher (blank entry, daily gratitude, or a shuffleable random prompt); right-click opens the full app.
- **Native & instant** — Built in C++17 and Qt Quick (Qt 6) to match Omarchy's native app stack. Opens in under a fifth of a second and follows your Omarchy theme (light and dark), live font scale, Hyprland corner rounding, and language automatically.
- **Calm, distraction-free writing** — Centered Markdown canvas with live formatting, subtle bottom-bar metadata (date picker, `#tags`, word count), and an animated collapsible sidebar (`Ctrl+\`) for focus mode.
- **Plain files, zero lock-in** — Every entry is stored atomically as a single Markdown file with YAML frontmatter in `~/.local/share/omaday/vault/`.
- **Optional password encryption** — Client-side vault encryption using `libsodium` (`Argon2id` + `XChaCha20-Poly1305`). Filenames are UUIDs so titles, dates, and tags never leak, and opening Omaday always prompts for your passphrase when encryption is enabled.
- **Simple sync** — Point your vault at any synced folder (Dropbox, Syncthing, Nextcloud) or connect a private GitHub repository (`omaday-vault`) in one click via `gh` CLI (or any Git remote).
- **Day One migration** — Import Day One `.json` or `.zip` exports right from Settings → Import (or via the CLI) with automatic deduplication.
- **Headless CLI** — Scriptable commands (`status`, `quick`, `list`, `import dayone`, `sync`, `unlock`, `lock`) with `--json` output.

## Dependencies

- **Runtime (Arch / Omarchy)**: `qt6-base`, `qt6-declarative`, `qt6-svg`, `qt6-wayland`, `libsodium`, `libsecret`, `libarchive`, `git`
- **Build from source**: `base-devel`, `cmake`
- **Optional**: `github-cli` (`gh`) for one-click private GitHub vault sync
- **Top-bar plugin**: Requires Omarchy 4.5 / 4.6+ and the `omaday` desktop app installed on `PATH` (for example `~/.local/bin/omaday`). The shell plugin itself requires no elevated privileges.

Install Arch / Omarchy dependencies with:

```bash
sudo pacman -S --needed base-devel cmake git libarchive libsodium libsecret \
  qt6-base qt6-declarative qt6-svg qt6-wayland
```

## Install

### 1. Install the Omarchy Top-Bar Plugin

Install directly from GitHub via Omarchy's plugin CLI:

```bash
omarchy plugin add https://github.com/andresmax/omaday --enable
```

To place it manually on a specific bar section:

```bash
omarchy bar put io.github.andresmax.omaday --section right
```

> The bar widget launches the `omaday` desktop app and reads today's streak via `omaday status --json`. Install the desktop app below so clicking prompts opens Omaday.

### 2. Install the Desktop App

#### Option A: Download a Prebuilt Release (Linux x86_64)

Download `omaday-vX.Y.Z-linux-x86_64.tar.gz` from the [GitHub Releases](https://github.com/andresmax/omaday/releases) page, verify its signed GitHub build provenance attestation (which binds the archive to the exact tagged workflow build on `andresmax/omaday`), and extract into `~/.local`:

```bash
gh attestation verify omaday-vX.Y.Z-linux-x86_64.tar.gz --repo andresmax/omaday
mkdir -p ~/.local
tar -xzf omaday-vX.Y.Z-linux-x86_64.tar.gz -C ~/.local
```

If you prefer verifying without `gh`, compare `sha256sum omaday-vX.Y.Z-linux-x86_64.tar.gz` against an independently pinned digest (for example, the digest recorded in the verified GitHub attestation log or workflow run) before extracting. Make sure `~/.local/bin` is on your `PATH`. Omaday will appear in your Omarchy app launcher (`Super + Space`) and as the `omaday` CLI command.

#### Option B: Build from Source

```bash
git clone https://github.com/andresmax/omaday.git
cd omaday
./bin/build
./bin/test
cmake --install build --prefix ~/.local
```

## Usage

### Top-Bar Plugin

- **Left-click** the journal icon to open the prompt panel (`New Entry`, `Gratitude`, or `Random Prompt`).
- **Right-click** the journal icon to open the full Omaday app.
- **Keyboard inside the panel**: `1`, `2`, `3` launch a card directly, `R` shuffles the random prompt, `Up`/`Down` and `Enter` navigate and open, and `Esc` closes the panel.
- A subtle dot appears on the bar icon once you have written an entry today, and hovering shows your current writing streak.

### Desktop App Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+N` | New entry |
| `Ctrl+\` | Toggle sidebar (focus mode) |
| `Alt+Up` / `Alt+Down` | Previous or next entry |
| `Ctrl+Shift+S` | Sync now (or open Sync settings) |
| `Ctrl+Shift+D` | Delete entry |
| `Ctrl+L` | Lock vault |
| `Ctrl+,` | Open settings |
| `F1` / `Ctrl+?` | Show or hide shortcuts |
| `Ctrl+Q` / `Ctrl+W` | Quit |

## Encryption

Open **Settings** (`Ctrl+,`) → **Vault & encryption** to set a passphrase:

- Entries are encrypted on disk with **Argon2id** key derivation and **XChaCha20-Poly1305** authenticated encryption (`libsodium`).
- Each entry is stored as `entries/<uuid>.enc` so filenames reveal no dates, titles, or tags.
- Opening Omaday always prompts for your passphrase when encryption is enabled.
- You can change your passphrase or disable encryption at any time from Settings.

## Sync

Open **Settings** (`Ctrl+,`) → **Sync** and choose the workflow you already use:

1. **Synced folder** — Click **Choose folder…** and select a directory inside Dropbox, Syncthing, or Nextcloud. Existing entries are copied over automatically, and because each entry is a single file, your sync client handles the rest.
2. **GitHub private repo** — Click **Connect** to create or reuse a private `omaday-vault` repository using the GitHub CLI (`gh`), or paste any Git remote URL. Optionally enable **Auto-sync on save**.

> Enable vault encryption before syncing if you only want encrypted ciphertext stored in your synced folder or pushed to GitHub.

## Migrating from Day One

Export your journal from Day One as **JSON** (either the `.zip` archive or the extracted `.json` file), then:

- In Omaday, open **Settings** (`Ctrl+,`) → **Import** → **Choose file…**, or
- Run from the terminal:

```bash
omaday import dayone ~/Downloads/DayOneExport.zip
```

Entries, creation dates, and tags are preserved, Day One Markdown escapes and moment stubs are cleaned up, and re-running an import skips entries already in your vault.

## Headless CLI

```bash
omaday status --json
omaday quick --text "Evening walk by the river" --tags "walk,daily"
omaday list --tag daily --json
omaday import dayone ~/Downloads/DayOneExport.zip --json
omaday sync --json
omaday lock
```

## Vault Layout

Default location: `~/.local/share/omaday/vault/` (configurable in Settings → Sync or with `--vault PATH`):

```text
vault/
├── vault.json          # format version, encryption mode, Argon2id params, wrapped key
└── entries/
    ├── <uuid>.md       # unencrypted Markdown with YAML frontmatter
    └── <uuid>.enc      # encrypted AEAD payload (when encryption is enabled)
```

## Updating

Update the Omarchy top-bar plugin:

```bash
omarchy plugin update io.github.andresmax.omaday
```

Update a source checkout of the desktop app:

```bash
git pull --ff-only
./bin/update
```

## Removal

Remove the Omarchy top-bar plugin:

```bash
omarchy plugin remove io.github.andresmax.omaday
```

Remove the desktop app files installed under `~/.local`:

```bash
rm -f ~/.local/bin/omaday \
      ~/.local/share/applications/omaday.desktop \
      ~/.local/share/icons/hicolor/scalable/apps/omaday.svg
rm -rf ~/.local/share/licenses/omaday ~/.local/share/omaday/icons
```

Your journal vault in `~/.local/share/omaday/vault/` is preserved on uninstall. Delete that directory manually only if you also want to erase your local entries.

## License

MIT — see [LICENSE](LICENSE).
