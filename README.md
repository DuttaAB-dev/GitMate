# Smart Git Client

Cross-platform desktop Git client built with Flutter and [`Smart-VCS-Kit`](../Smart-VCS-Kit).

## Features

- **3-pane desktop layout**: resizable Files/Refs sidebar, file status table with green-plus `StageCheckbox` (index staging, tri-state partial staging), and inspector (**Diff | Commit | History | Blame**).
- **Partial staging**: stage, unstage, or discard individual hunks and lines (`git apply --cached`).
- **Built-in editor & diff tabs**: side-by-side and unified diff viewer, minimap, change markers, review package export (`.patch`, `.html`, `.md`).
- **Log & commit graph**: virtualised topological/date commit graph with ref chips, paging, author/pickaxe/date filters, and resizable commit details pane.
- **Remote operations & credentials**: Fetch / Pull / Push split buttons, progress dialogs with cancel, SSH host-key verification, askpass retry with `git credential approve`, silent auto-fetch, and clone dialog with partial/shallow options.
- **Merge, rebase & conflicts**: Merge dialog with incoming commit preview, simple & interactive rebase editor, full 3-way conflict resolver (ours/theirs/both/base/custom, binary, add/delete, external merge tool), operation banner (including bisect Good/Bad/Skip/Reset).
- **Productivity tools**: Stash manager, worktrees, submodules, tags, dry-run clean, `git grep`, archive export, patches/`git am`/`format-patch`, Git LFS, sparse checkout, repo config & `.gitignore` editor.
- **Settings & shortcuts**: Full 8-tab Settings window, customizable toolbar, desktop CSD chrome, and rebindable keyboard shortcuts searchable via `Ctrl+Shift+P`.
- **Hosting integrations**: GitHub (`gh` CLI) pull requests, checks, reviews, issues, clone tab, and CI indicator (Phase 14); GitLab (`glab` CLI) planned for Phase 15.

## Prerequisites

- **Git >= 2.30** installed and on `PATH` (Smart Git Client does **not** bundle `git`).
- Optional: **`gh`** (GitHub CLI) and/or **`glab`** (GitLab CLI) for hosting features.

## Development

```bash
# Static analysis
dart analyze lib test

# Tests (inside Fedora toolbox on immutable hosts)
toolbox run -c fedora-toolbox-44 flutter test

# Debug Linux build
toolbox run -c fedora-toolbox-44 flutter build linux --debug

# Package AppImage (dist/Smart-Git-Client-<version>-x86_64.AppImage)
chmod +x scripts/build_appimage.sh
./scripts/build_appimage.sh --dry-run
make appimage
```
