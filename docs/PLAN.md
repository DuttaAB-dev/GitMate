# Smart Git Client — Phased Build Plan

> **History.** Every phase below is done. Current rules and commands are in [AGENTS.md](../AGENTS.md), and later UI changes are in [UI_DECISIONS.md](UI_DECISIONS.md); both override this file. D1–D7 remain the original design spec.

## Context

`~/MyProjects/Smart-SVN-Client` is a mature Flutter desktop SVN client (~37k lines in `lib/`, 3-pane layout, side-by-side diff, built-in editor, conflict resolver, partial commits, review export, revision graph, configurable toolbar/menus, settings window, AppImage packaging). We want a **Git** client with the same look and workflow, built by a less capable agent in **pausable phases**.

Decisions made with the user:
- **Monorepo-style split with a shared package under its own name**: the code both apps share goes into a new project **`Smart-VCS-Kit`** (Dart package `smart_vcs_kit`). The new app **`Smart-Git-Client`** (`smart_git_client`) depends on it by path. The SVN app is **not touched** until the optional last phase.
- **The Git backend comes first.** A complete, tested headless `GitService` is built before most of the UI work.
- **Hosting integrations**: a provider abstraction, then full **GitHub (`gh` CLI)** and **GitLab (`glab` CLI)** phases, with extension points for Gitea, Bitbucket and Azure DevOps.
- **Branding**: a **green accent** in place of the blue one. In the file table, checked rows show a **green plus** instead of the blue tick.

### Key technical choices (fixed; don't revisit them)
| Topic | Choice | Why |
|---|---|---|
| Git engine | Run the system **`git` CLI** as a subprocess with machine-readable output (`--porcelain=v2 -z`, `--format` with `%x1f`/`%x1e` separators, `for-each-ref --format`) | Supports every Git feature (hooks, LFS, credential helpers, SSH, signing, sparse checkout, worktrees). There is no maintained libgit2 binding for Dart. It also matches the SVN app's `svn` CLI design. |
| Minimum git | 2.30 (warn below that) | Needed for `switch`/`restore`, `--force-if-includes`, `sparse-checkout` and porcelain v2 `--show-stash`. |
| Hosting | `gh` and `glab` CLIs (`--json`, `gh api`, `glab api`) behind `HostingProvider` | The CLIs handle auth, tokens, SSO and enterprise hosts. JSON output is stable. REST providers can be added later behind the same interface. |
| Staging UX | The table checkbox **is the Git index**. Ticking runs `git add`, unticking runs `git restore --staged`. A partly staged file shows a tri-state (green minus). | This is the native Git meaning of the green plus. The SVN app's "checked for commit" set is not needed. |
| Partial staging | Build a patch from the selected lines and pipe it to `git apply --cached` (`-R` to unstage; `git apply -R` without `--cached` to discard) | Much simpler and safer than the SVN app's trick of temporarily rewriting the file. |

### Directory layout (target)
```
~/MyProjects/
  Smart-SVN-Client/      (existing, read-only for phases 0–15)
  Smart-VCS-Kit/         (new, git-initialised) package: smart_vcs_kit
  Smart-Git-Client/      (new, git-initialised) app: smart_git_client
     docs/PLAN.md        (a copy of this file)
     docs/PROGRESS.md    (phase log, updated at the end of every phase)
```

---

## Ground rules for the executing agent (read before every phase)

1. **Do one phase per session, in strict order.** At the start, read `Smart-Git-Client/docs/PLAN.md`, `docs/PROGRESS.md`, and `AGENTS.md`. Find the first phase whose status is not `done`. If the user asks for a **later** phase while earlier phases are still `todo` or `in_progress`, **STOP and ask** before proceeding — never silently skip phases. At the end of the phase, update `PROGRESS.md` (files ported, line counts vs SVN source, deviations, open issues), commit, and **STOP**.
2. **Never edit `~/MyProjects/Smart-SVN-Client`** (other agents edit it concurrently, and it is not under git). Copy files out of it, never modify it. The only exception is Phase 16.
3. **Copy, THEN adapt — NEVER write UI files from scratch.** Whenever a phase says "port X" (or maps to an existing SVN screen, widget, dialog, service, or model):
   - **First run `cp`** from `~/MyProjects/Smart-SVN-Client/lib/...` to `Smart-Git-Client/lib/...` (do NOT hand-rewrite a shorter lookalike!).
   - **Then edit** the copied file: replace duplicated kit imports with `package:smart_vcs_kit/smart_vcs_kit.dart`, rename `Svn*`/`WorkingCopy*` to `Git*`/`Repo*`, swap include/stage `Checkbox` widgets for `StageCheckbox`, keep `AppAccent.gitGreen`, and wire Git behaviour.
   - **If you need to write a new file**, check whether a related SVN file exists first. Never replace a 500–1,800-line SVN widget/dialog with a 100-line minimal stub.
4. **Read APIs before calling them.** Before using a kit widget, service, or model you haven't read in the current session, inspect its constructor/method signature with `read_file` or `grep` (for example: `AppDialog` uses `child:`, `AppDropdown` uses `AppDropdownItem` + `dense: true`, `FileEditorState` exposes `load()`/`save()`/`text.text`, `GitVersion.parse(...)`, `WindowControlService.close()`). Do not guess parameter names.
5. **Reuse `Smart-VCS-Kit` and keep shared invariants.** Do not re-implement widgets that already live in `Smart-VCS-Kit`. Never add a placeholder button/stub for a feature listed in the **current** phase's bullet list. Check `AppTheme`'s desktop menu constraints (`maxHeight: 26`).
6. **Mandatory Parity Gate before marking a phase `done`.** Before updating `PROGRESS.md`:
   - Run `wc -l` on every file you ported alongside its SVN source file. **If a ported file is under ~70% of the SVN source's line count**, explain specifically why (e.g., code moved to `smart_vcs_kit` or SVN-only feature dropped per D7) — otherwise finish porting the missing parts first.
   - Confirm **every** bullet point and **every** named file in that phase's section actually exists and is wired into the UI (not merely created and unused).
   - Check D1–D7 (accent green, green-plus `StageCheckbox`, `AppDialog`, `ContextMenuHost`, `AppRadii`, `AppTheme.monoStyle`).
7. **Static checks, tests, and build (exact commands on this Fedora immutable host):**
   - Static analysis: `dart analyze lib test` (or explicit changed paths; **never** run `flutter analyze` — inotify limits break it). Must report **0 errors** (fix warnings/infos in files you touch).
   - Tests: `toolbox run -c fedora-toolbox-44 flutter test` (runs inside the toolbox where `cmake` and GTK/X11/Xi dev libraries live). For real-process widget tests, use `tester.runAsync` and repeated pumps (see `Smart-SVN-Client/test/conflict_resolver_widget_test.dart`, function `settle`). For unit tests touching `git`, create temp repos with `GIT_CONFIG_GLOBAL=/dev/null` (`NUL` on Windows), `GIT_CONFIG_NOSYSTEM=1`, and `-c user.name=Test -c user.email=t@e.st`.
   - Build check (every UI phase, Phases 7–15): `toolbox run -c fedora-toolbox-44 flutter build linux --debug` must succeed.
8. **Commit at the end of each phase** in **every** modified repo (`Smart-VCS-Kit` and/or `Smart-Git-Client`): `git commit -m "Phase N: <title>"`.
9. If a CLI flag in this plan doesn't match the installed `git`/`gh`/`glab` version, check `<tool> <cmd> --help`, use what works, and note it in `PROGRESS.md`.
10. Network/remote servers may be offline. Every remote operation must fail gracefully: show a clear message and never hang. Background operations (auto-fetch) must never pop up an auth prompt.
11. **Every UI phase must follow the "Design & UI specification" section below (D1–D7).** Anything not listed there must still match the existing SVN app's look and behaviour.

**Handoff prompt to start each session:**
> Read ~/MyProjects/Smart-Git-Client/AGENTS.md, docs/PLAN.md, and docs/PROGRESS.md. Execute only the next unfinished phase in strict order using copy-then-adapt from Smart-SVN-Client. Do not skip phases or write minimal stubs. Pass the Parity Gate (line-count comparison vs SVN source, dart analyze lib test, toolbox flutter test, and toolbox flutter build linux --debug for UI phases), update PROGRESS.md with actual file counts and results, commit, and stop.

---

## Design & UI specification (applies to every phase)

The Git client must look and feel like the SVN client. The only intentional visual changes are the **green accent** and the **green-plus stage checkbox**. Everything below is either carried over from the SVN app (cited by file) or a Git-specific decision that is already made.

### D1. Visual design system (carried over)
- **Toolkit**: `material_ui` (Material 3), with desktop density everywhere and no touch-sized controls.
- **Corner radii** (`AppRadii`, libadwaita): control 9, card 12, popover/menu/window 15, dialog 18.
- **Neutral palette** (unchanged from `app_theme.dart`):
  - Dark: bg `#161616`, surface `#1F1F1F`, surfaceAlt `#282828`, border `#353535`, text `#E8E8E8`/`#9E9E9E`
  - Light: bg `#F3F5F8`, surface `#FFFFFF`, surfaceAlt `#F6F8FA`, border `#D0D7DE`, text `#1F2328`/`#656D76`
- **Accent (green)**: dark `#3FB950`, light `#1A7F37`. Used for:
  - filled buttons, focus rings (1.5px), the selected tab indicator, switches, radios, sliders and progress bars
  - the dialog header icon badge, links, the logo and graph lane 0
  - selected table row tint: primary at 16% (22% when hovered); plain hover is 8%
  - context-menu target row: a primary border at 80%
- **Hover**: `HoverSurface` uses a **neutral grey** fill, never the accent.
- **Status colours** are semantic and independent of the accent:

  | Git state | Colour (dark / light) |
  |---|---|
  | Modified (`M`) | blue `#58A6FF` / `#0969DA` |
  | Added (`A`) | green `#3FB950` / `#1A7F37` |
  | Deleted (`D`) | red `#F85149` / `#CF222E` |
  | Renamed/Copied (`R`/`C`) | purple `#BC8CFF` / `#8250DF` |
  | Type change (`T`), submodule | teal `#39C5CF` / `#1B7C83` |
  | Conflicted (`U`, `AA`, `DD`) | amber `#D29922` / `#9A6700` |
  | Untracked (`?`) | grey `#9E9E9E` / `#6E7781` |
  | Ignored (`!`) | dim `#7C7C7C` / `#8C959F` |

  Blue survives **only** as the "modified" status colour. Every other hard-coded blue becomes `colorScheme.primary`.
- **Density**:
  - menus: 26px rows, 12.5px text, 4px inset, rounded hover (`_withDesktopMenus`)
  - table header 28px, compact rows
  - form controls 36px tall with 13px field text (the form theme in `app_theme.dart`)
- **Fonts**: the system UI font and system monospace are detected by `WindowControlService.capabilities`, and the user can override both. Monospace (`AppTheme.monoStyle`) is used for diffs, the editor, log SHAs, blame, the console and branch names in chips.
- **Icons**: Material *outlined* set, the same style as the SVN toolbar.
- **Dialogs**: always `AppDialog`, never `AlertDialog`:
  - header: icon badge, title, optional subtitle, close button
  - footer: actions right-aligned
  - optional thin progress bar under the header while a command runs
  - destructive actions use `AppDestructiveButton` (red); yes/no prompts use the confirm helper in `app_dialog.dart`
- **Loading and messages**: `DelayedSpinner` (no flash for fast loads). Inline messages use the info/success/warning/error kinds from `AppFormWidgets`.

### D2. Window and layout (carried over, with Git additions marked **new**)
- **Title bar**: custom CSD title bar (`window_title_bar.dart`) holding:
  - the logo
  - the menu bar, inside or below the title bar
  - the branch chip, when the toolbar row is hidden
  - **new**: the hosting chip (Phase 14)
  - the Settings gear at the trailing edge
  - window controls on the left, on the right, or auto-detected from the desktop environment
  - optional macOS global menu bar
  - `WindowResizeFrame` for resizing
- **Workspace tabs**: pill tabs (`workspace_tab_bar.dart`).
  - "New Tab" opens the Welcome view. Middle-click closes a tab. Tabs can be dragged to reorder.
  - Tab context menu: Close, Close Others, Close to the Right, Move Left/Right, Bring to Front, Send to Back, Copy Path, Reveal.
  - Tab types: repository, file editor, diff, and **new** Log/Graph and Pull Requests.
- **Three panes** with 4px draggable splitters. Left pane width is clamped to 160–420px and the inspector to at least 280px. Widths are saved. Each side pane can be toggled; the diff can be expanded to fill the window.
  - **Left**: a segmented header **Files | Refs** (**new**).
    - Files: the directory tree with dirty-count badges, a "changed only" filter and a recursive/direct toggle.
    - Refs: local branches, remotes, tags, stashes, worktrees and submodules.
  - **Centre**: the file table with a search box, a filter dropdown and sortable columns.
  - **Right**: the inspector, with tabs **Diff | Commit | History | Blame**. (SVN's "Blame & Properties" becomes "Blame"; Git has no properties.)
- **Bottom**: the collapsible **Git Command Console**, showing each command line, its duration and exit code, with copy and clear. Next to it, the **Terminal** (Phase 17): a shell in the repository root.
- **Operation banner** (**new**): a strip above the file table while a merge, rebase, cherry-pick, revert, am or bisect is in progress, with Continue/Skip/Abort.
- **Welcome view**: logo and title; Open Repository, Clone, Init; Recent repositories (with remove); "Restore previous session".
- **Settings** opens in its own window (`--window=settings`, same as the SVN app) with the tabs listed in D5.

### D3. Interaction conventions (carried over)
- Every list or table has a right-click context menu (`ContextMenuHost`), and the right-clicked row is outlined.
- Every command is in the menus, searchable with **Search Actions (Ctrl+Shift+P)**, and its shortcut can be rebound in Settings → Shortcuts.
- Destructive commands (discard, hard reset, force push, delete branch, clean, drop stash) confirm first. The confirmation lists the affected files, commits or refs and uses a red button.
- Long commands never block the UI:
  - progress is shown in a dialog or strip with Cancel
  - output larger than 64 KB is parsed on a background isolate
  - rebuilds are limited with `SelectorBuilder`/`ChangeSignal`, as in the SVN controller
- Errors show a friendly sentence first. An expandable "Details" section shows the command line, the exit code and stderr.
- The app remembers:
  - the session (open tabs, active tab, pane widths)
  - recent repositories, recent clone URLs and recent commit messages
  - the per-repo filter and sort settings
- Offline remotes produce "Remote unreachable", never a login prompt. Local features keep working.

### D4. Git-specific UI decisions (already decided)
| Area | Decision |
|---|---|
| Stage checkbox | `StageCheckbox` (plus style) is used **wherever a tick means "include/stage"**: the main file table (header and rows), the Commit tab file list, the stage-lines dialog, and the stash/clean "selected files" lists. Plain settings and option checkboxes stay Material checkboxes, which turn green with a white tick through the theme. |
| Checkbox meaning | Checked = staged in the index. Partial (green minus) = file has both staged and unstaged changes. Clicking a partial box stages the rest. |
| Status column | A two-letter `XY` badge (index / worktree), e.g. `M·`, `·M`, `MM`, `A·`, `R·`, `??`, `UU`, coloured by the dominant state, with a full-text tooltip. |
| Filters | Changes (default), Staged, Unstaged, Untracked, Conflicted, Ignored, All files. |
| Commit tab | Staged list on top, then the message editor (subject/body guides at 50/72, a ruler, recent messages dropdown, commit template). Toggles: Amend, Sign-off, Sign, Bypass hooks. Buttons: **Commit** and **Commit & Push**. |
| Branch chip | Shows `⎇ main ↑2 ↓1`, a CI dot (Phase 14) and a warning icon after a failed auto-fetch. Clicking it opens a searchable quick switcher with "New branch…". |
| Log/Graph | A workspace tab, not a dialog. Graph column first; ref chips coloured local green / remote grey / tag amber / HEAD bold. A details pane below. |
| Diff | Side-by-side (default) or unified. Stage/Unstage/Discard hunk buttons sit on each hunk header. Untracked files show as all-added. Renames show `old → new`. Images get a side-by-side preview. |
| Remote buttons | Fetch, Pull and Push are split buttons: the main click does the default, and the arrow opens the options (prune / rebase / ff-only / force-with-lease / tags). |
| Push of a new branch | Sets the upstream automatically. No prompt unless several remotes exist. |
| Force push | Always `--force-with-lease --force-if-includes`, behind a red confirmation. A plain `--force` is never offered. |

### D5. Settings and options inventory (SVN → Git)
Every existing SVN app option is kept unless marked otherwise. Preference keys are renamed with the `smart_git_` prefix.

| SVN preference key | Git app |
|---|---|
| `recent_working_copies` | `recent_repositories` |
| `recent_repo_urls` | `recent_clone_urls` |
| `recent_commit_messages` | keep |
| `custom_svn_executable` | `custom_git_executable` |
| `merge_tool_command` | keep |
| `default_conflict_policy` | **drop** (Git always stops on conflict). Replace with `merge_conflict_style` (merge / diff3 / zdiff3) and `rerere_enabled`. |
| `auto_open_conflict_resolver` | keep |
| `theme_mode`, `diff_view_mode`, `ui_font_family`, `monospace_font_family`, `monospace_font_size` | keep |
| `show_ignored_files` | keep |
| `check_remote_updates` | becomes `auto_fetch_enabled` plus `auto_fetch_interval_minutes` (off / 5 / 10 / 30) |
| `menu_bar_placement`, `window_controls_position`, `use_macos_global_menu_bar` | keep |
| `toolbar_visible`, `toolbar_style`, `toolbar_hidden_items`, `toolbar_placement` | keep (with the Git toolbar items from D6) |
| `directories_pane_visible`, `inspector_pane_visible` | keep, plus **new** `left_pane_mode` (files / refs) |
| `keyboard_shortcuts`, `last_session`, `editor_settings` | keep (editor settings unchanged: font size, word wrap, line numbers, indent mode/size, trim trailing whitespace, final newline, autosave and interval, minimap, highlight current line, change markers) |

**Settings window tabs**:
1. **General**
   - git executable: path, Browse, Test (shows the version), Apply
   - default clone folder
   - recent repositories with Clear
   - Reset all settings
2. **Appearance & Fonts**
   - theme (system / light / dark)
   - UI font, monospace font and size, with a live preview
3. **Window & Chrome**
   - menu position, window controls, macOS global menu
   - project and inspector panes
   - toolbar: visible, position (own row / in menu bar), style (icons+labels / icons only), which buttons, reset
4. **Git** (new)
   - global `user.name` / `user.email`
   - default branch name (`init.defaultBranch`)
   - pull mode (merge / rebase / ff-only) and autostash on pull/rebase
   - prune on fetch, fetch tags
   - auto-fetch on/off and interval
   - `push.autoSetupRemote`, confirm before push
   - commit signing (off / GPG / SSH, signing key) and sign-off by default
   - subject length guide (50/72), "Commit & Push" button visible
   - conflict style, rerere
   - auto-open the conflict resolver
   - external merge tool (presets, Check, Clear, Apply) and external diff tool
   - credential helper (read-only, from config) with "Forget saved credentials for host…" (`git credential reject`)
5. **Repository & Diff**
   - default diff layout, ignore whitespace, context lines, word diff
   - rename detection on/off
   - untracked files shown (all / normal / none) and show ignored files
   - show submodule changes
   - log page size (500), graph order (topological / date)
   - show remote branches in the graph by default
   - date format (relative / absolute)
6. **Editor**: unchanged from the SVN app.
7. **Hosting** (new, Phase 14)
   - detected CLIs and versions (`gh`, `glab`) with custom paths
   - accounts per host with Log in / Log out
   - self-managed hosts (GitHub Enterprise, GitLab)
   - default merge method, delete branch after merge, create PRs as draft by default
   - show CI status on the branch chip
8. **Keyboard Shortcuts**: unchanged editor (search, rebind, reset one, reset all).

### D6. Toolbar, menus and default shortcuts
**Toolbar items** (`ToolbarItem`, groups separated by dividers; each has an icon, short label and menu label as in `toolbar_models.dart`):
- Group 0: Open Repository, Clone
- Group 1: Refresh, Fetch▾, Pull▾, Push▾, Commit, Stage All, Discard
- Group 2: Branch▾ (switcher), Merge, Rebase, Stash▾, Graph
- Group 3 (only when a hosting provider is detected): Pull Requests, Create PR

**Menus** (in the order of `app_menu_bar.dart`; each item has a description line as in the SVN app):
- **File**: New Tab, Open Repository…, Open Recent ▸, Clone Repository…, Init Repository…, Open Review Patch…, Close Active Tab, Settings…, Exit/Quit
- **Edit**: Select All Files, Clear Selection, Stage All, Unstage All, Copy Selected Path(s), Copy Repository Path, Reveal in File Manager
- **View**: Appearance ▸ (menu/controls placement), Toolbar ▸ (row/menu bar/hide, labels, buttons, reset), Project Pane, Inspector Pane, Left Pane: Files/Refs, Diff Layout ▸, Inspector Tab ▸, Show Untracked ▸, Show Ignored Files, Git Command Console, Terminal, Refresh
- **Repository**: Fetch, Pull ▸, Push ▸, Commit…, Amend Last Commit…, Stage Selected, Unstage Selected, Discard Selected…, Stash ▸, Clean…, Export Changes for Review…, Apply Patch…, Archive…, Remotes…, Submodules ▸, Worktrees ▸, LFS ▸, Sparse Checkout…, Repository Settings…
- **Branch**: Switch Branch…, New Branch…, Rename/Delete Branch…, Merge…, Rebase…, Interactive Rebase…, Cherry-pick…, New Tag…, Log / Graph, Bisect ▸, Continue / Skip / Abort current operation
- **Hosting** (Phase 14): Pull Requests, Create Pull Request…, Issues, Open Repository in Browser, Account…
- **Window**: Next/Previous Tab, Move Tab Left/Right, Bring to Front, Send to Back, Minimize
- **Help**: Search Actions…, Git Binary & Diagnostics…, Keyboard Shortcuts, About Smart Git Client
- **Editor menu** (when a file tab is active): unchanged (Lines, Transform, Sort & Filter Lines)

**Default shortcuts** (`primary` = Ctrl, or ⌘ on macOS). General, Tabs, Edit and View bindings are kept from `shortcut_models.dart`. Git bindings:

| Action | Binding | Former SVN action |
|---|---|---|
| Search Actions | Ctrl+Shift+P | |
| Settings | Ctrl+, | |
| Shortcuts | Ctrl+/ | |
| Quit | Ctrl+Q | |
| New Tab | Ctrl+T | |
| Open Repository | Ctrl+O | |
| Clone | Ctrl+Shift+O | checkout |
| Log / Graph | Ctrl+L | repo browser was Ctrl+Shift+L |
| Close Tab | Ctrl+W | |
| Next/Previous Tab | Ctrl+Tab / Ctrl+Shift+Tab | |
| Select All | Ctrl+A | |
| Copy Paths | Ctrl+Shift+C | |
| Refresh | F5 / Ctrl+R | |
| Toggle Project Pane | Ctrl+B | |
| Toggle Inspector | Ctrl+Alt+B | |
| Expand Diff | F11 / Ctrl+Shift+D | |
| Console | Ctrl+` | |
| Terminal | Alt+F12 | |
| Pull | Ctrl+U | update |
| Fetch | Ctrl+Shift+F | |
| Commit | Ctrl+K | |
| Push | Ctrl+Shift+K | |
| Stage Selected | Ctrl+Shift+A | add |
| Unstage Selected | Ctrl+Shift+U | |
| Stash | Ctrl+Shift+S | |
| Switch Branch | Ctrl+Shift+B | |
| Merge… | Ctrl+Shift+M | branch/merge |
| Graph | Ctrl+G | |
| Export for Review | Ctrl+Shift+E | |
| Toggle stage (in table) | Space | |

New shortcut categories: General, Tabs & Repositories, Selection, View, **Git**, **Hosting**. Store each binding under the enum `name`, and never rename an enum value once shipped.

### D7. Things that are **not** carried over
- SVN-only features: lock/unlock, `svn:` properties, update-to-revision, the repository browser (`svn list`), cleanup (replaced by Clean, and `gc` under Tools), the SVN conflict accept policies, and `status -u`.
- The partial-commit "rewrite the working file temporarily" mechanism, replaced by index staging.
- The bundled `svn` fallback in the AppImage. git is not bundled; a first-run screen explains how to install it.

---

## Phase 0: Bootstrap both projects

**Goal**: empty projects that compile, are under git, and contain the plan.
1. `flutter create --template=package Smart-VCS-Kit` and rename the package to `smart_vcs_kit` in its pubspec. Dependencies (match the versions in the SVN pubspec): `material_ui`, `path`, `intl`, `window_manager`, `file_selector`, `shared_preferences`.
2. `flutter create --platforms=linux,macos,windows --org com.smartvcs --project-name smart_git_client Smart-Git-Client`. Pubspec: the SVN app's dependencies minus `xml`, plus `smart_vcs_kit: {path: ../Smart-VCS-Kit}`. `sdk: ^3.14.3`.
3. Copy `analysis_options.yaml` and `.gitignore` from the SVN app into both. Copy this plan to `Smart-Git-Client/docs/PLAN.md` and create `docs/PROGRESS.md` with one table row per phase (status: todo).
4. Linux runner: copy `Smart-SVN-Client/linux/runner/*` window-setup changes (custom title bar, etc.). Diff the SVN `linux/` folder against a fresh `flutter create` to see what was customised. Set the binary name to `smart_git_client` and the application id to `com.smartvcs.smart_git_client`. Do the same for macOS and Windows where those runners were customised.
5. `git init` both projects and make the first commit.

**Exit**: `flutter build linux --debug` succeeds for Smart-Git-Client, and `dart analyze lib` is clean in both.

---

## Phase 1: Shared kit, part 1 (theme, accent, primitives)

**Goal**: the theme and the controller-free UI primitives live in the kit, with a configurable accent and the green-plus checkbox.

**Port into `smart_vcs_kit/lib/src/…`**, and export everything from `lib/smart_vcs_kit.dart`:
- `theme/app_theme.dart` (from `lib/ui/theme/app_theme.dart`)
- `widgets/`: `app_dialog`, `app_dropdown`, `app_form_widgets`, `app_tab_strip`, `hover_surface`, `context_menu_host`, `delayed_spinner`, `selector_builder`, `app_logo_mark`
- `utils/desktop_utils.dart`

**Accent system (new)**:
- Add `class AppAccent { lightPrimary, darkPrimary, lightOnPrimary, darkOnPrimary, CheckMarkStyle checkMark }` with presets:
  - `AppAccent.svnBlue`: dark `0xFF4C9AFF`, light `0xFF0969DA`, `CheckMarkStyle.tick`
  - `AppAccent.gitGreen`: dark `0xFF3FB950`, light `0xFF1A7F37`, `CheckMarkStyle.plus`
- Change `AppTheme.light/dark({String? uiFontFamily, AppAccent accent = AppAccent.svnBlue})`. Replace the hard-coded `primary` constants with `accent.*Primary`. Attach `AppAccentTheme extends ThemeExtension` carrying the accent so widgets can read `checkMark`.
- When the accent is green, `colorScheme.secondary` (used for success messages) can stay green. Set `colorScheme.tertiary` and any other role that was green to a value that doesn't clash. Check every `Color(0xFF…)` literal in the ported files and replace the UI-chrome blues (selection, focus, links) with `colorScheme.primary`.

**`StageCheckbox` widget (new, `widgets/stage_checkbox.dart`)**:
- API: `StageCheckbox({required bool? value /* null = partial */, required ValueChanged<bool>? onChanged, String? tooltip, double size = 18})`.
- Reads `AppAccentTheme.checkMark`:
  - `tick`: renders the existing Material `Checkbox` (keeps the SVN look).
  - `plus`: an 18×18 rounded square (radius 4).
    - Unchecked: 1.5px border in `textSecondary`.
    - Checked: border and fill `primary` at 15% opacity, with a **bold green `Icons.add_rounded` (14px) in `primary`**.
    - Partial: the same box with `Icons.remove_rounded`.
    - Hover: 8% primary overlay. Disabled: 40% opacity.
- Accessibility: wrap in `Semantics(checked:, toggled:)`, `FocusableActionDetector` (Space/Enter toggle), and a 28px hit area.

**Tests (kit `test/`)**: copy `app_theme_and_settings_test.dart` parts that only touch the theme. Add `stage_checkbox_test.dart`:
- the plus icon is shown when checked under `gitGreen`
- the tick is shown under `svnBlue`
- partial shows the minus
- a tap calls `onChanged`
- the icon colour equals `colorScheme.primary`

**Exit**: kit analyzes clean, tests pass.

---

## Phase 2: Shared kit, part 2 (diff, editor, conflict, window, process primitives)

**Goal**: all reusable non-VCS logic and widgets are in the kit.

**Port**:
- **Diff**
  - `diff/diff_models.dart`: rename `SvnDiffLineType`→`DiffLineType`, `SvnDiffLine`→`DiffLine`, `SvnSideBySideRow`→`SideBySideRow`, `SvnDiffHunk`→`DiffHunk` and `SvnDiffFile`→`DiffFile` (from `lib/models/svn_models.dart`, around lines 382–516). Add these fields to `DiffFile`: `oldPath`, `newPath`, `changeKind` (added/deleted/modified/renamed/copied/typeChanged), `oldMode`, `newMode`, `similarity`.
  - `diff/unified_diff_parser.dart`: take `SvnXmlParser.parseUnifiedDiff` (`lib/services/svn_xml_parser.dart:426+`) and make it understand **both** the SVN `Index:` headers and the Git headers: `diff --git a/x b/y`, `new file mode`, `deleted file mode`, `old mode/new mode`, `similarity index`, `rename from/to`, `copy from/to`, `index abc..def 100644`, `Binary files … differ`, `GIT binary patch`, and `\ No newline at end of file`.
  - `diff/diff_viewer.dart`, `diff/side_by_side_layout.dart`, `diff/side_by_side_diff_view.dart`
- **Editor**: `editor/`: `file_editor_state`, `editor_commands`, `editor_settings`, `text_operations`, `line_diff`, `editor_decorations`, `editor_find_bar`
- **Conflict**: `conflict/conflict_markers.dart`, `conflict/merge_tool.dart` (presets for external merge tools)
- **Window**: `window/window_chrome_models.dart`, `window/window_control_service.dart`, `window/window_resize_frame.dart`
- **Shortcuts**: `shortcuts/key_binding.dart`, containing only `KeyBinding` and its helpers from `shortcut_models.dart`. `AppShortcutAction` and `ShortcutMap` stay app-specific.
- **Process**: `process/command_runner.dart`
  - Generalise `SvnProcessRunner`/`SystemSvnProcessRunner`/`SvnProcessResult` from `lib/services/svn_process_runner.dart` into `CommandRunner`/`SystemCommandRunner`/`CommandResult`/`CommandLogEntry`, parameterised by executable name.
  - Add: `Map<String,String>? environment`, `String? stdin`, `Stream<String> progress` (the stderr lines, for `--progress`), a cancellation token that kills the process, a timeout, and an `onCommandLogged` callback.
  - Keep the executable-resolution logic: custom path, then `PATH`, then the bundled fallback.
  - VCS-specific error classification stays out of the kit.

**Rule**: if a file imports `svn_controller.dart`, it does **not** go into the kit. Note it for the app phases instead.

**Tests**: copy and adapt the SVN tests that only touch these files: `side_by_side_diff_test`, `combined_diff_test`, `diff_collapse_and_tabs_test` (only the diff parts), `editor_*_test`, `text_operations_test`, `window_chrome_test`, `svn_executable_resolution_test` (becoming `command_runner_resolution_test`). Add `unified_diff_parser_git_test.dart` with fixtures for:
- a modified file
- a new file
- a deleted file
- a rename with 90% similarity and changes
- a pure rename
- a mode change
- a binary file
- no newline at EOF
- a path with spaces/unicode (with `core.quotepath=off`)

**Exit**: all kit tests pass, `dart analyze lib test` is clean.

---

## Phase 3: Git runner, errors and environment (backend 1/4)

**Goal**: a robust way to run `git`.

Create in `smart_git_client/lib/services/`:
- **`git_runner.dart`**: `GitRunner` wraps the kit `CommandRunner`.
  - Every call prepends `-c color.ui=false -c core.quotepath=off -c core.pager=cat -c i18n.logOutputEncoding=UTF-8 --no-pager`. Diff calls add `--no-ext-diff --src-prefix=a/ --dst-prefix=b/` so user config can't break parsing.
  - Environment: `GIT_TERMINAL_PROMPT=0`, `LC_ALL=C.UTF-8` (fall back to `C` on macOS/Windows if it isn't available), `GIT_OPTIONAL_LOCKS=0` for read-only commands (status/diff/log), `GIT_ASKPASS` and `SSH_ASKPASS` pointing at the askpass script (Phase 6), `SSH_ASKPASS_REQUIRE=force`, `GIT_EDITOR=true` unless a call overrides it.
  - Supports stdin (`git apply`, `git credential`), streaming progress (`--progress` lines like `Receiving objects:  45% (…)` parsed into `GitProgress{phase, percent}`), and cancel.
- **`git_exception.dart`**: `GitException` with `kind` classified from stderr and the exit code:
  - `notARepository`, `authFailed` (`Authentication failed`, `could not read Username`, `403`, `401`, `Permission denied (publickey)`)
  - `hostKeyUnknown` (`Host key verification failed`), `network` (`Could not resolve host`, `Connection refused`, `timed out`, `unable to access`, `No route to host`); network errors are never treated as auth errors
  - `nonFastForward` (`[rejected]`, `fetch first`, `non-fast-forward`), `mergeConflict` (`CONFLICT (`, `Automatic merge failed`), `localChangesWouldBeOverwritten`, `indexLocked` (`index.lock`), `untrackedWouldBeOverwritten`, `nothingToCommit`, `detachedHead`, `unknown`
  - Fields: `message`, `stderr`, `stdout`, `exitCode`, `commandLine`
- **`git_executable.dart`**: resolve `git` (custom path from settings, then `PATH`; `git.exe` on Windows). `checkVersion()` parses `git version 2.43.0` and returns a `GitVersion`, warning below 2.30.

**Tests**: fake-runner unit tests for the classification (one stderr sample per kind), plus one real-git test that runs `git --version` and `git rev-parse` in a temp repo.
**Exit**: tests pass.

---

## Phase 4: Git models and parsers (backend 2/4)

**Goal**: pure-Dart parsers for every machine output. Each is tested with fixtures that are captured from real git in the test setup or stored as strings.

`lib/models/git_models.dart`:
- `GitFileStatus { path, origPath?, indexStatus (X), worktreeStatus (Y), isUntracked, isIgnored, isConflicted, conflictKind, submodule? }`
  - Computed getters: `isStaged`, `isUnstaged`, `isPartiallyStaged`, `stageState` (`true`/`false`/`null` for the checkbox), `displayKind`
- `GitStatusKind`, with `label` and `badgeColor(brightness)`. Port the colour table from `SvnStatusKind.badgeColor` (`lib/models/svn_models.dart` ~line 118): modified blue, added green, deleted red, renamed purple, untracked grey, conflicted amber, ignored dim, typeChanged teal.
- `GitBranchStatus { head, oid, upstream?, ahead, behind, isDetached, isInitial, stashCount }`
- `GitCommit { sha, parents, authorName, authorEmail, authorTime, committerName, committerEmail, commitTime, refs (decorations), subject, body }`
- `GitRef { fullName, shortName, kind (localBranch/remoteBranch/tag/stash/head), sha, upstream?, ahead, behind, isHead, subject, date, peeledSha }`
- `GitRemote { name, fetchUrl, pushUrl }`, `GitStash { index, sha, message, branch, date }`, `GitWorktree`, `GitSubmodule`, `GitBlameLine`, `GitConfigEntry { scope, key, value }`, `GitChangedFile { status, path, oldPath }`
- `RepoOperationState`: none/merging/rebasing(interactive, step i of n)/cherryPicking/reverting/bisecting/applyingMailbox

`lib/services/git_parsers.dart` holds one static function per output:

| Function | Command |
|---|---|
| `parseStatusV2` | `git status --porcelain=v2 --branch --show-stash -z --untracked-files=all` |
| `parseLog` | `git log --format=%H%x1f%P%x1f%an%x1f%ae%x1f%at%x1f%cn%x1f%ce%x1f%ct%x1f%D%x1f%s%x1f%b%x1e` (split on `\x1e`, then on `\x1f`) |
| `parseRefs` | `git for-each-ref --format='%(refname)%1f%(objectname)%1f%(*objectname)%1f%(upstream)%1f%(upstream:track)%1f%(HEAD)%1f%(committerdate:unix)%1f%(contents:subject)' refs/heads refs/remotes refs/tags` |
| `parseNameStatusZ` | `git diff-tree --root -r -z -M --name-status --no-commit-id <sha>` and `git diff --name-status -z` |
| `parseBlamePorcelain` | `git blame --line-porcelain -- <path>` |
| `parseStashList` | `git stash list --format=%gd%x1f%H%x1f%ct%x1f%gs%x1e` |
| `parseWorktrees` | `git worktree list --porcelain -z` |
| `parseSubmodules` | `git submodule status --recursive` |
| `parseRemotes` | `git remote -v` |
| `parseConfigList` | `git config --list --show-scope -z` |
| `parseLsTree` | `git ls-tree -z -l <rev> <path>` |
| `detectOperationState` | Not a parser: checks `.git/MERGE_HEAD`, `rebase-merge/` (`msgnum`/`end`), `rebase-apply/`, `CHERRY_PICK_HEAD`, `REVERT_HEAD`, `BISECT_LOG` via `git rev-parse --git-path` |

Porcelain v2 status cheat-sheet (with `-z`, each record ends in NUL; record type `2` is followed by an extra NUL-terminated origPath):
`# branch.oid`, `# branch.head`, `# branch.upstream`, `# branch.ab +A -B`, `# stash N`, `1 XY sub mH mI mW hH hI path`, `2 XY sub mH mI mW hH hI Xscore path\0orig`, `u XY sub m1 m2 m3 mW h1 h2 h3 path`, `? path`, `! path`. `.` in X or Y means unchanged. Unmerged XY values are `DD AU UD UA DU AA UU`.

Parse large output on a background isolate, reusing the `parseInBackground` pattern from `Smart-SVN-Client/lib/services/svn_service.dart:17`.

**Tests**: `git_parsers_test.dart` with every record type, unicode paths, empty repo (`(initial)`), detached HEAD, gone upstream (`[gone]`), a merge commit with 2 parents, and an empty body.
**Exit**: tests pass.

---

## Phase 5: GitService, core commands (backend 3/4)

**Goal**: `lib/services/git_service.dart`, a headless async API like `SvnService`. Every method throws `GitException`.

- **Repo**: `findRepoRoot(path)` (`rev-parse --show-toplevel`), `gitDir`, `isBare`, `init(path, {initialBranch})`, `clone(url, dir, {branch, depth, recurseSubmodules, filterBlobNone, sparse, progress, cancel})`
- **Status**: `status(repo) → (GitBranchStatus, List<GitFileStatus>)`, `operationState(repo)`
- **Staging**: `stage(paths)` (`add -A -- …`, with a pathspec-from-file over stdin for big selections: `--pathspec-from-file=- --pathspec-file-nul`), `unstage(paths)` (`restore --staged`; on an unborn branch use `rm --cached`), `stageAll`, `unstageAll`, `applyPatch(patch, {cached, reverse})` via stdin `git apply --whitespace=nowarn [--cached] [-R] -`
- **Discard**: `discard(paths)` (`restore --worktree --source=HEAD`, plus `clean -f --` for untracked), `checkoutFileAt(rev, path)`
- **Diff**: `diffWorktree(path?)`, `diffStaged(path?)`, `diffCommit(sha, {path})` (`show --format= -M`), `diffRange(a, b, {path})`, `diffUntracked(path)` (`diff --no-index -- /dev/null path`; exit code 1 is **success** here), options `ignoreWhitespace (-w)`, `contextLines`, `wordDiff`. Returns raw text plus a parsed `List<DiffFile>` from the kit parser.
- **Show**: `showFile(rev, path)` (`show rev:path`, including `:1:`/`:2:`/`:3:` index stages), `catBlobAsBytes` for binary/image preview
- **Commit**: `commit({message, amend, signoff, gpgSign, noVerify, author, allowEmpty, onlyPaths})` with the message via `-F -` over stdin; `lastCommitMessage()`; `commitTemplate()` (`config commit.template`)
- **Log**: `log({refs, all, maxCount, skip, path, follow, author, grep, pickaxe -S, since, until, firstParent, noMerges})`, `changedFiles(sha)`, `reflog(ref)`, `fileHistory(path)` (`--follow`)
- **Blame**: `blame(path, {rev, ignoreWhitespace})`
- **Refs**: `refs()`, `currentBranch()`, `createBranch(name, {startPoint, checkout, track})`, `renameBranch`, `deleteBranch({force})`, `checkout(ref)` (`switch`, `switch --detach`, `switch -c --track` for remote branches), `setUpstream`, `unsetUpstream`
- **Tags**: `createTag(name, {sha, message (annotated), sign})`, `deleteTag`, `pushTag`, `deleteRemoteTag`
- **Remotes**: `remotes()`, `addRemote`, `renameRemote`, `removeRemote`, `setRemoteUrl`, `prune`, `fetch({remote, all, prune, tags, progress, cancel})`, `pull({mode: merge|rebase|ffOnly, autostash})`, `push({remote, refspec, setUpstream, forceWithLease, forceIfIncludes, tags, progress, cancel})`
- **Config**: `getConfig(key, {scope})`, `setConfig`, `unsetConfig`, `listConfig`

**Tests** (`git_service_test.dart`, real git in temp repos plus a local bare repo as the "remote"):
- init, then add, commit and log
- stage/unstage/partial `applyPatch --cached`
- branch, switch, merge fast-forward
- clone from bare, then push, then fetch on a second clone (ahead/behind counts)
- untracked diff exit code 1 handled
- rename detected in status (`2` record)

**Exit**: tests pass.

---

## Phase 6: GitService, advanced commands and credentials (backend 4/4)

**Integration**:
- `merge(ref, {noFf, ffOnly, squash, noCommit, message})`, `abortMerge`
- `rebase(onto, {autostash})`, `rebaseContinue`, `rebaseSkip`, `rebaseAbort`, `interactiveRebase(base, List<RebaseTodoItem>)`:
  1. Write the todo to a temp file.
  2. Run with `GIT_SEQUENCE_EDITOR` set to a generated script that copies it over `$1` (`.cmd` on Windows).
  3. For `reword`, emit `pick` followed by `exec git commit --amend --allow-empty -F <msgfile>`.
  4. `squash`/`fixup` use `GIT_EDITOR=true`.
- `cherryPick(shas, {noCommit, mainline})` with continue/abort/skip
- `revert(shas, {noCommit, mainline})` with continue/abort
- `reset(sha, mode: soft|mixed|hard|keep)`

**Conflicts**:
- `conflictVersions(path)` gets base/ours/theirs from `show :1:/:2:/:3:path`
- `resolveUseOurs`/`resolveUseTheirs` (`checkout --ours|--theirs -- path`, then `add`)
- `markResolved(path)` (`add`), `markUnresolved` (`checkout -m -- path`)

**Stash**: `stashPush({message, includeUntracked, keepIndex, staged, paths})`, `stashList`, `stashApply(i, {index})`, `stashPop`, `stashDrop`, `stashShow(i)` (a diff), `stashBranch(name, i)`

**Worktrees**: `worktreeList`, `worktreeAdd(path, {branch, newBranch, detach})`, `worktreeRemove({force})`, `worktreePrune`, `worktreeLock`/`worktreeUnlock`

**Submodules**: `submoduleStatus`, `submoduleInit`, `submoduleUpdate({init, recursive, remote})`, `submoduleSync`, `submoduleAdd(url, path)`

**Housekeeping**:
- `cleanPreview({dirs, ignored})` (`clean -n -d [-x]`), `clean`
- `gitignore` helpers (append a pattern to `.gitignore` or `.git/info/exclude`), `checkIgnore(path)` (`check-ignore -v`)
- `gc`, `fsck` (simple wrappers)

**Bisect**: `bisectStart(bad, good)`, `bisectGood`, `bisectBad`, `bisectSkip`, `bisectReset`, `bisectLog`

**Patches**:
- `formatPatch(range, outDir)`, `am(files, {threeWay})` with abort/continue
- `apply(patchFile, {check, threeWay, cached})`
- `archive(ref, outFile, {format zip|tar.gz})`

**LFS** (only if `git lfs version` succeeds): `lfsTrack(pattern)`, `lfsUntrack`, `lfsPull`, `lfsLocks`, `lfsLock`, `lfsUnlock`

**Sparse checkout**: `sparseInit({cone})`, `sparseSet(dirs)`, `sparseList`, `sparseDisable`

**Search**: `grep(pattern, {rev, ignoreCase, regex})` (`grep -n -z --null`)

**Signing**: read/set `commit.gpgsign`, `gpg.format` (openpgp/ssh), `user.signingkey`

**Credentials (`services/git_credentials.dart`)**:
- Generate askpass scripts once into the app support dir:
  - `askpass.sh`: `#!/bin/sh` that prints `$SMART_GIT_USER` when `$1` contains "Username", and `$SMART_GIT_PASS` otherwise
  - `askpass.cmd`: the Windows equivalent
  - Make them executable.
- When `GitException.kind == authFailed` and the call was user-initiated, the controller shows the auth dialog. Retry with the env vars set (never put them on the command line). On success, offer "Remember" by piping `protocol/host/username/password` to `git credential approve`.
- SSH key passphrases go through `SSH_ASKPASS` plus the same dialog.
- `hostKeyUnknown`: show the fingerprint from `ssh-keyscan -t ed25519,rsa <host>`. On confirm, append it to `~/.ssh/known_hosts`.
- Background calls (auto-fetch) set `GIT_ASKPASS` to a script that fails immediately (`exit 1`), and set `GIT_SSH_COMMAND="ssh -o BatchMode=yes"`.

**Tests**:
- merge conflict, then `conflictVersions`, then resolve, then commit
- interactive rebase that squashes 3 commits into 1 and rewords one
- stash push/pop with untracked files
- cherry-pick conflict, then abort
- worktree add/remove
- askpass script prints the right value for each prompt (run it directly)
- `detectOperationState` during merge, rebase and cherry-pick

**Exit**: tests pass. **The backend is complete.**

---

## Phase 7: App shell, controller and repo tabs (UI 1/6)

**Goal**: open repositories in tabs and see their status. This is the first runnable app.

- Port `lib/state/svn_controller.dart` (3.4k lines) as `lib/state/git_controller.dart`. **Port it section by section.** Keep the tab management, session tracking, preferences, command log, theme/font handling, file editor tabs and diff tabs. Delete the SVN-only logic. Rename `WorkingCopyTabState` to `RepoTabState` with these fields: `repoRoot`, `branchStatus`, `files`, `operationState`, `refs`, `selectedPaths`, `filter`, `sortColumn`, `isRefreshing`.
  - Refresh triggers: on tab activation, on window focus (from `windowService`), after every mutating command, and on a debounced 2s poll of `.git/index` and `.git/HEAD` mtimes.
- Port into the app's `lib/`, adapting `SvnController` to `GitController` (**copy the real SVN files and adapt — do NOT write minimal stubs**):
  - `models/`: `session_models`, `toolbar_models` (Git toolbar items from D6), `shortcut_models` (reuse kit `KeyBinding`, full `AppShortcutAction` enum from D6 with categories, descriptions, conflict detection, JSON persistence)
  - `services/`: `preferences_service` (full D5 key inventory with prefix `smart_git_`)
  - `state/`: `diff_tab_state`, `git_controller` (multi-tab repo + editor + diff tabs, `paneWidths` notifier, session tracking & restore, command logs, appearance/chrome/font/toolbar/shortcut/editor prefs, commit drafts, diff loading, file editor lifecycle, debounced `.git/index` & `.git/HEAD` polling)
  - `main.dart`: `WindowControlService`, `--window=settings` support (placeholder until Phase 13), system font detection, session tracking, `AppTheme.light/dark(accent: AppAccent.gitGreen)`, appearance-scoped rebuilds, title "Smart Git Client"
  - `ui/widgets/app_menu_bar.dart` and `ui/dialogs/action_search_dialog.dart` (moved from Phase 12 because `window_title_bar.dart` and `home_screen.dart` depend on them; D6 Git menus, `Ctrl+Shift+P` command palette)
  - `ui/screens/home_screen.dart`: `WindowResizeFrame`, `AppLifecycleListener` unsaved-editor quit prompt, `ShortcutMap` dispatch, `MenuBar` / `WindowTitleBar` / `TopToolbar` / `WorkspaceTabBar`, rendering repo + editor + diff tabs, `CommandConsoleBar`, Settings hook
  - `ui/widgets/`: `window_title_bar` (OS/DE CSD controls, drag area, focus dimming, inline/below menus, compact toolbar strip, branch chip, Settings gear), `workspace_tab_bar` (overflow scroll + arrows + wheel, drag-to-reorder, full tab context menu), `top_toolbar` (`TopToolbar` + `MenuBarToolbarStrip`, customize menu, overflow, hidden items), `welcome_view` (restore session card, git version/missing banner, Open/Clone/Init cards, recent repos with remove/reveal), `command_console_bar` (expandable console with exit codes/durations/copy/clear + editor status bar), `directory_tree_pane`, `state/working_copy_tree.dart` (`repo_tree.dart`)
- `AppLogoMark`: green, with a branch glyph.
- Opening a folder: `findRepoRoot`. If the folder isn't a repo, offer "Initialize repository here". If a picked folder contains several repos one level deep, open all of them (same behaviour as the SVN app).

**Exit**: app launches; open/close/restore tabs; the welcome view works; the console logs git commands. Port `test/session_restore_test.dart` and `test/widget_test.dart`.

---

## Phase 8: File status table, staging and the green-plus checkbox (UI 2/6)

- Port `lib/ui/widgets/file_status_table.dart`.
  - Columns: **stage checkbox** | `St` (two-letter `XY` badge, e.g. `M·`, `·M`, `MM`, `A·`, `R·`, `??`, `UU`, with a tooltip like "Staged: modified / Unstaged: modified") | Name | Path | Author (last commit, optional). Drop the Rev/lock columns.
  - **Replace both `Checkbox` widgets** (header "check all" at `file_status_table.dart:227`, row at `:810` in the SVN source) with the kit's `StageCheckbox`.
    - Row value is `entry.stageState`: `true` fully staged, `null` partially staged, `false` unstaged. Clicking runs `stage`/`unstage`. Disabled while a command runs.
    - Header: all staged → true; some → null; none → false.
  - Row and selection colours use `colorScheme.primary`. In the SVN source, replace the hard-coded `0xFF58A6FF` at `:854` with the theme or status colour.
- Filters (replacing `SvnStatusFilter`): All changes, Staged, Unstaged, Untracked, Conflicted, Ignored (`--ignored=matching`), All files (`ls-files` merged).
- Context menu: Stage, Unstage, Discard changes (confirm), Stage hunks/lines…, Ignore (submenu with file / extension / folder, to `.gitignore` or `info/exclude`), Untrack (`rm --cached`), Delete, Rename/Move (`git mv`), History, Blame, Open, Reveal in file manager, Copy path, Resolve (when conflicted).
- Directory tree badges count dirty files per folder (reuse `working_copy_tree.dart`).
- Keyboard: Space toggles staging on the selection; Ctrl+A selects all.

**Tests**: port `file_status_table_layout_test.dart`. Add a widget test with a fake controller:
- checked row shows `Icons.add_rounded` in green
- partially staged shows the minus
- a header click stages all

**Exit**: in a real repo, ticking a file runs `git add` (visible in the console), and refreshes show the correct XY.

---

## Phase 9: Inspector (diff, commit, history, blame) and partial staging (UI 3/6)

- Port `lib/ui/widgets/inspector_pane.dart` with these tabs: **Diff | Commit | History | Blame**.
  - **Diff** uses the kit `DiffViewer` (side-by-side/unified). For a selected file it shows a toggle "Unstaged / Staged / Both vs HEAD". Untracked files use `diffUntracked`. Rename headers show `old → new`. Binary files show a size note, and images get a side-by-side preview through `catBlobAsBytes`.
  - **Hunk actions** in the diff gutter: Stage hunk, Unstage hunk, Discard hunk.
  - **Line selection**: port `lib/ui/dialogs/partial_commit_dialog.dart` as `stage_lines_dialog.dart`. Rewrite `lib/services/partial_commit.dart` as `services/patch_builder.dart`: build a valid patch from the selected `+`/`-` lines. Unselected `-` lines become context; unselected `+` lines are dropped. Recompute the `@@` counts. Apply with `applyPatch(cached: true)` (stage), `cached:true, reverse:true` (unstage), or `reverse:true` (discard). Unit-test the patch builder heavily.
  - **Commit**: message editor with subject/body length guides (72-char ruler), recent messages, the commit template, and options: Amend (loads the last message), Sign-off, GPG/SSH sign, Bypass hooks, Author override. Buttons: **Commit**, **Commit & Push**. A staged-files list sits above the message. An empty index triggers the prompt "Stage all and commit?".
  - **History**: commits touching the selected file (`--follow`). Clicking one shows the diff.
  - **Blame**: port the blame view, showing short SHA, author and relative date per line, with the commit subject in a tooltip. Clicking a line jumps to that commit in the log.
- Port `file_editor_view.dart`, `diff_tab_view.dart` and `state/diff_tab_state.dart` (open a diff or file in its own workspace tab).
- Port the review export: `lib/services/review_export.dart` and the `export_review_dialog`/`review_patch_viewer_dialog` dialogs. It now uses `git diff` (staged, worktree or range), and `git apply --check` is used to validate a received patch.

**Exit**: you can stage individual lines, see them staged, commit, and see the commit in History. Port `partial_commit_test.dart` as `patch_builder_test.dart` and `review_export_test.dart`.

---

## Phase 10: Log and commit graph, branches and refs sidebar (UI 4/6)

- **Log view** (a workspace view/tab, also opened by the toolbar "Graph" button and Ctrl+G).
  - A virtualised table with horizontal scroll frame and these columns: **Graph** | Subject (with ref chips: local branch green, remote grey, tag amber, HEAD bold) | Author | Date | SHA.
  - Loads 500 commits at a time, with `--skip` paging on scroll and a bottom loading indicator.
  - Filters: branch selector (current / all / specific), text (message/author/SHA), author, path, pickaxe (`-S`), date range (`since`/`until`), `--first-parent`, `--no-merges`.
  - A resizable lower details pane showing commit metadata (author/committer/dates/SHA copy), full message, parents as clickable links, changed files list, then the diff of the selected file.
- **Graph layout** in `lib/models/commit_graph.dart`. It is new and replaces the SVN `revision_graph.dart`.
  - Rows are in `--topo-order` (or `--date-order`). Keep `lanes: List<String?>` of expected SHAs. For each commit:
    1. Its column is the first lane expecting its SHA, otherwise the first free lane.
    2. Every other lane expecting the same SHA merges into it (draw edges and free those lanes).
    3. The first parent takes over the commit's lane.
    4. Each further parent reuses a lane that already expects it, otherwise it takes a new lane.
  - Emit `GraphRow { column, color index, edges: List<(fromCol, toCol, kind)> }`. Paint with a `CustomPainter` in a 20px-high row. Lane colours come from a palette whose first colour is the accent green.
  - Unit-test linear history, branch+merge, octopus merge and multiple roots.
- **Commit context menu**: Checkout (detached, with a confirm), Create branch here, Create tag here, Cherry-pick, Revert, Reset current branch to here (soft/mixed/hard dialog with a warning for hard), Interactive rebase from here, Compare with working tree, Compare with… (select two commits, then a range diff), Copy SHA/subject, Create patch, and Open on hosting service (Phase 14).
- **Refs sidebar**: the left pane gets a segmented header **Files | Refs**. The Refs tree has sections:
  - Local branches: ahead/behind badges (`↑2 ↓1`), current branch bold with a green dot
  - Remotes, then branches per remote
  - Tags, Stashes, Worktrees, Submodules
  - Double-click a branch to switch to it.
  - Branch context menu: Checkout, Merge into current, Rebase current onto, Rename, Delete, Set upstream, Push, Pull, Compare with current, Create PR (Phase 14).
- **Branch chip** in the title bar/toolbar: shows the current branch and ahead/behind; clicking opens a quick switcher with search and "Create new branch…".
- Port `revision_graph_dialog.dart` **only** if it is useful as a standalone dialog; otherwise the log view replaces it.

**Exit**: a repo with branches/merges renders a correct graph, and the branch operations work from the sidebar.

---

## Phase 11: Remote operations, progress, credentials UI, clone (UI 5/6)

**SVN source files to copy-then-adapt (do NOT stub):**
- `Smart-SVN-Client/lib/ui/dialogs/auth_dialog.dart` (128 lines) → `lib/ui/dialogs/auth_dialog.dart`
- `Smart-SVN-Client/lib/ui/dialogs/checkout_dialog.dart` (209 lines) → `lib/ui/dialogs/clone_dialog.dart`
- `Smart-SVN-Client/lib/ui/dialogs/update_options_dialog.dart` (143 lines) → reference for Fetch/Pull/Push option popovers/dialogs

**Requirements:**
- **Toolbar Fetch / Pull / Push**, each with a split dropdown:
  - Fetch: all remotes, prune
  - Pull: merge / rebase / ff-only, autostash
  - Push: set upstream automatically on first push, force-with-lease (red confirm), push tags
- **Progress dialog/strip**: driven by the runner's progress stream, showing phase, percent and a Cancel button.
- **Errors**: `nonFastForward` on push offers "Pull then push" or "Force with lease". `localChangesWouldBeOverwritten` offers "Stash and retry".
- **Auth**: port `auth_dialog.dart` (username/password or token, "Remember in credential helper") and wire the Phase 6 retry flow. Add a host-key confirmation dialog and an SSH passphrase dialog.
- **Clone dialog**: port `checkout_dialog.dart` as `clone_dialog.dart`. Fields: URL, target directory (auto-filled from the repo name), branch, shallow depth, recurse submodules, partial clone (`--filter=blob:none`). It shows progress, then opens the repo in a new tab. Leave space for a "From GitHub/GitLab" tab (Phase 14).
- **Init dialog**: directory, initial branch (default from `init.defaultBranch`, else `main`).
- **Remotes manager dialog**: list/add/edit/remove/prune.
- **Auto-fetch**: a per-repo timer (default 10 min, set in Settings). It is silent and non-interactive; failures only show a small warning icon on the branch chip.
- **Offline**: network errors show "Remote unreachable", and local features keep working.

**Tests**: port `Smart-SVN-Client/test/auth_retry_test.dart` (259 lines) adapted for Git credentials/retry flow.

**Exit**: clone from a local bare repo and from a public HTTPS repo. Push to the bare repo. Cancelling a clone mid-way works and leaves no partial directory (delete it after confirming). Parity Gate passes.

---

## Phase 12: Merge, rebase, conflicts, stash, worktrees and other features (UI 6/6)

**SVN source files to copy-then-adapt (do NOT stub):**
- `Smart-SVN-Client/lib/ui/widgets/conflict_banner.dart` (155 lines) → `lib/ui/widgets/operation_banner.dart`
- `Smart-SVN-Client/lib/ui/dialogs/branch_merge_dialog.dart` (502 lines) → `lib/ui/dialogs/merge_dialog.dart`
- `Smart-SVN-Client/lib/ui/dialogs/conflict_resolver_dialog.dart` (1,872 lines) → `lib/ui/dialogs/conflict_resolver_dialog.dart`
- `Smart-SVN-Client/lib/ui/dialogs/resolve_conflict_dialog.dart` (180 lines) → `lib/ui/dialogs/resolve_conflict_dialog.dart`
- `Smart-SVN-Client/lib/ui/dialogs/merge_tool_dialog.dart` (114 lines) → `lib/ui/dialogs/merge_tool_dialog.dart`
- `Smart-SVN-Client/lib/models/conflict_models.dart` (490 lines) → `lib/models/conflict_models.dart`
- `Smart-SVN-Client/lib/ui/dialogs/cleanup_dialog.dart` (77 lines) → `lib/ui/dialogs/clean_dialog.dart`

**Requirements:**
- **Operation banner**: port `conflict_banner.dart`. When `operationState != none`, show e.g. "Rebasing 3/7 onto main: 2 conflicts" with **Continue / Skip / Abort**. The same pattern serves merge, cherry-pick, revert, am and bisect.
- **Merge dialog**: port `branch_merge_dialog.dart` as `merge_dialog.dart`. Pick a ref. Strategy options: ff (default), `--no-ff`, `--ff-only`, `--squash`, "commit immediately". Shows a preview count of incoming commits (`log HEAD..ref`).
- **Rebase dialog** (simple), plus an **Interactive rebase editor**: a reorderable list (drag) of commits with an action dropdown (pick/reword/edit/squash/fixup/drop) and inline message editing for reword. It calls `interactiveRebase`.
- **Conflict resolver**: port `conflict_resolver_dialog.dart`, `resolve_conflict_dialog.dart`, `merge_tool_dialog.dart` and `conflict_models.dart` (with Git kinds: both modified, both added, deleted by us/them, added by us/them). Base/ours/theirs come from `conflictVersions`. The 3-way hunk picker reuses the kit `conflict_markers.dart`. Add buttons for "Use ours", "Use theirs", "Mark resolved", and "External merge tool" (kit `merge_tool.dart` presets, or `git mergetool --tool=<x> -- path`). Wire into `file_editor_view.dart`, `inspector_pane.dart`, and `file_status_table.dart`.
- **Stash**: a Stash dialog (message, include untracked, keep index, only selected files). The stashes section in the sidebar offers apply/pop/drop/show diff/branch.
- **Worktrees**: list, add (new branch or existing), open in a new tab, remove, prune.
- **Submodules**: status in the sidebar with update/init/sync actions. Double-click opens the submodule as a tab.
- **Bisect wizard**: start (bad = HEAD, pick good from the log), then Good/Bad/Skip buttons in the banner, then show the result commit, then Reset.
- **Clean dialog**: port `cleanup_dialog.dart` as `clean_dialog.dart`, with a dry-run preview list, a toggle for ignored files, and a toggle for directories.
- **Tags dialog**: create lightweight/annotated/signed, push, delete local/remote.
- **Other**: `git grep` search dialog (results open the file in the editor), Archive export, Apply patch / `am`, Format-patch export, LFS panel (only when LFS is installed), Sparse-checkout dialog, Repository config editor (user.name/email per repo and global, signing settings), `.gitignore` editor (opens in the built-in editor).
- **Menus and actions**: complete the Phase 12 menu entries (merge, rebase, conflicts, stash, worktrees, submodules, bisect, clean, tags, grep, archive, patches, LFS, sparse checkout, repo config) in the `app_menu_bar.dart` and `action_search_dialog.dart` already ported in Phase 7. Every action is reachable from Ctrl+Shift+P.

**Tests**: port `Smart-SVN-Client/test/conflict_resolver_widget_test.dart` (322 lines) and `conflict_handling_test.dart` (323 lines) adapted for Git conflicts.

**Exit**: a scripted manual run-through in a temp repo covers a merge conflict resolved in the UI, an interactive rebase squash, and stash round-trip. Parity Gate passes.

---

## Phase 13: Settings, polish and packaging

**SVN source files to copy-then-adapt (do NOT stub):**
- `Smart-SVN-Client/lib/ui/screens/settings_window_screen.dart` (1,439 lines) → `lib/ui/screens/settings_window_screen.dart` (wire into `main.dart` `--window=settings` AND `home_screen.dart` Settings button/shortcut)
- `Smart-SVN-Client/lib/ui/dialogs/shortcut_editor_dialog.dart` (299 lines) → `lib/ui/dialogs/shortcut_editor_dialog.dart`
- `Smart-SVN-Client/scripts/build_appimage.sh`, `Makefile`, `.github/workflows/build-appimage.yml`

**Requirements:**
- Port `settings_window_screen.dart` and `shortcut_editor_dialog.dart`. **Implement every tab and option in D5 exactly**, and audit the menus, toolbar and shortcuts against D6. The summary below is a reminder only:
  - **General**: git executable path plus a version check; default clone directory
  - **Appearance**: theme, fonts, toolbar placement (existing)
  - **Git**: identity (global user.name/email), default pull mode, auto-fetch interval, prune on fetch, autostash, commit signing (format, key), default branch name
  - **Diff**: ignore whitespace, context lines, word diff
  - **Editor** (existing), **Merge tool** (existing presets), **Shortcuts**
  - **Hosting**: providers, hosts, CLI paths (filled in Phase 14)
- Packaging: copy `scripts/build_appimage.sh`, the Makefile, and `.github/workflows/build-appimage.yml`, then rename to Smart-Git-Client. **Don't bundle git.** If `git` is missing, show a friendly first-run screen with install instructions per OS. Add a green app icon. Write the README (features, prerequisites: git ≥ 2.30, optional gh/glab).
- Audit for leftovers:
  - `grep -rni "svn\|subversion" lib` must return nothing user-facing.
  - `grep -rn "0xFF4C9AFF\|0xFF0969DA\|0xFF58A6FF" lib` should only hit status semantics such as "modified".

**Exit**: `make appimage` produces `dist/Smart-Git-Client-<ver>-x86_64.AppImage`, which runs. Parity Gate passes.

---

## Phase 14: Hosting abstraction and GitHub (`gh`)

**Abstraction** (`lib/hosting/`):
- `remote_url.dart`: parse `https://host[:port]/a/b(.git)`, `git@host:a/b.git`, `ssh://git@host[:port]/a/b.git` into `RemoteUrl { host, port, pathSegments (supports GitLab subgroups), owner, name, protocol }`
- `hosting_provider.dart`:
  ```dart
  abstract class HostingProvider {
    String get id;            // 'github', 'gitlab'
    String get displayName;
    ProviderCapabilities get capabilities; // prs, issues, ci, repoList, createRepo …
    bool handlesHost(String host);         // github.com + hosts from config/auth status
    Future<CliAvailability> checkCli();     // installed? version?
    Future<AuthStatus> authStatus(String host);
    Future<void> loginWithToken(String host, String token);
    Future<LoginSession> loginWeb(String host); // emits one-time code + URL
    Future<List<HostedRepo>> listRepos({String? owner, int limit = 100});
    Future<List<ChangeRequest>> listChangeRequests(RepoRef r, {CrState state, String? author});
    Future<ChangeRequestDetail> getChangeRequest(RepoRef r, int number);
    Future<String> changeRequestDiff(RepoRef r, int number);
    Future<ChangeRequest> createChangeRequest(RepoRef r, CreateCrRequest req);
    Future<void> checkoutChangeRequest(String repoPath, int number);
    Future<void> mergeChangeRequest(RepoRef r, int n, MergeMethod m, {bool deleteBranch});
    Future<void> review(RepoRef r, int n, ReviewAction a, {String? body}); // approve / request changes / comment
    Future<List<CiCheck>> checksForRef(RepoRef r, String ref);
    Future<List<Issue>> listIssues(RepoRef r, {IssueState state});
    Uri webUrl(RepoRef r, {String? branch, String? commit, String? path, int? line});
  }
  ```
  Use neutral names ("ChangeRequest" for GitHub PRs and GitLab MRs) and neutral models: `HostedRepo`, `ChangeRequest`, `CiCheck`, `Issue`, `AuthStatus`.
- `provider_registry.dart`: `providerFor(RemoteUrl)` and `register(provider)`. Self-managed hosts come from settings.
- `hosting_runner.dart`: a kit `CommandRunner` per CLI with env `GH_PROMPT_DISABLED=1`, `GH_NO_UPDATE_NOTIFIER=1`, `NO_COLOR=1`, `GLAB_NO_PROMPT=1` (or the glab equivalent), `CLICOLOR=0`.

**GitHub provider** (`hosting/github/gh_provider.dart`). Always pass `-R owner/repo` and `--hostname` where supported:
- `gh --version`
- `gh auth status --hostname H` (exit code plus parsed account)
- `gh auth login --hostname H --with-token` (token via stdin)
- web login: `gh auth login --hostname H --web --git-protocol https`. Write `\n` to stdin, parse the `one-time code: XXXX-XXXX` line, show the code and open the URL, then await exit
- `gh repo list [owner] --json name,nameWithOwner,url,sshUrl,description,isPrivate,updatedAt --limit N`
- `gh pr list --state open|closed|merged|all --json number,title,author,headRefName,baseRefName,state,isDraft,url,updatedAt,reviewDecision`
- `gh pr view N --json number,title,body,author,state,isDraft,headRefName,baseRefName,url,commits,files,comments,reviews,mergeable,statusCheckRollup`
- `gh pr diff N` (parsed by the kit diff parser and shown in the kit `DiffViewer`)
- `gh pr create --base B --head H --title T --body-file - [--draft]`
- `gh pr checkout N`
- `gh pr merge N --merge|--squash|--rebase [--delete-branch]`
- `gh pr review N --approve|--request-changes|--comment --body-file -`
- `gh pr checks N --json name,state,link,bucket`, or `gh api repos/{o}/{r}/commits/{ref}/check-runs` for a branch
- `gh issue list --json number,title,state,author,labels,url`
- Fallback for anything missing: `gh api <path>`.

**UI**:
- A status chip in the title bar shows the provider icon plus the auth state; clicking it opens the provider account dialog (CLI missing → install hint; logged out → token or web login).
- **Hosting tab** in the inspector, or a workspace tab "Pull Requests": list with filters, then details (description shown as plain/markdown-lite text, checks, reviews, files diff), with actions Checkout / Merge / Approve / Comment / Open in browser.
- **Create PR dialog**: base/head (the current branch, after pushing if it has no upstream), title/body prefilled from the commits, draft toggle. The menu and toolbar show "Create Pull Request" after a push.
- Clone dialog: a "From GitHub" tab with a searchable `listRepos`.
- CI status dot on the branch chip (the latest checks for HEAD).
- "Open on GitHub" in the commit, file and branch context menus via `webUrl`.
- **Graceful degradation**: no `gh` → the features are hidden with a hint; offline → a cached last list plus a warning.

**Tests**: `remote_url_test.dart` (all URL forms, GHE, ports, subgroups). Test `gh_provider_test.dart` with a fake runner that returns recorded JSON fixtures (no network). Run one optional real test only if `gh auth status` succeeds, behind `--tags live`.

**Exit**: with `gh` logged in, list PRs of a public repo, view a diff, and create a draft PR on a test repo.

---

## Phase 15: GitLab (`glab`) and extension points

- `hosting/gitlab/glab_provider.dart`. Use **`glab api`** for list/detail reads (stable JSON) and glab subcommands for actions:
  - auth: `glab auth status --hostname H`, `glab auth login --hostname H --stdin` (token)
  - repos: `glab api "projects?membership=true&per_page=100&order_by=last_activity_at"`
  - MRs: `glab api "projects/<url-encoded path>/merge_requests?state=opened"`, `.../merge_requests/N`, `.../merge_requests/N/changes` (convert to a unified diff for the viewer)
  - create: `glab mr create --source-branch H --target-branch B --title T --description D --yes [--draft]`
  - `glab mr checkout N`, `glab mr merge N --yes [--squash] [--remove-source-branch]`, `glab mr approve N`, `glab mr note N -m ...`
  - CI: `glab api "projects/<p>/pipelines?ref=<branch>&per_page=1"`, then its jobs
  - issues: `glab api "projects/<p>/issues?state=opened"`
- Self-managed GitLab hosts are configured in Settings → Hosting and passed with `--hostname` or `GITLAB_HOST`.
- The UI reuses Phase 14 with "Merge Request" wording driven by `displayName`/capabilities.
- Write `docs/HOSTING_PROVIDERS.md`: how to add a provider (implement the interface, register it, add settings and fixtures). Include sketches for **Gitea/Forgejo** (`tea` CLI or REST), **Bitbucket** (REST and app password) and **Azure DevOps** (`az repos pr`).

**Tests**: fixtures-based `glab_provider_test.dart`, plus subgroup URL handling.
**Exit**: with `glab` logged in, list and view MRs, and create a draft MR on a test project.

---

## Phase 16 (optional, do last, coordinate with the user first): Move the SVN app onto the kit

Only run this when the user confirms no other agent is editing Smart-SVN-Client.

**Done in a separate project:** the user asked for this work to live in `../Smart-SVN-Client-Kit`, a copy of the SVN app. `Smart-SVN-Client` stays read-only and unchanged.

1. Add the `smart_vcs_kit` path dependency to the SVN app.
2. One module group at a time (theme, then widgets, then diff, then editor, then window, then process), delete the SVN copy, point imports at the kit, and rename `SvnDiff*` to `Diff*`. Run the SVN tests after each group.
3. Pass `accent: AppAccent.svnBlue` so the SVN app looks the same as before.

## Phase 17: Built-in terminal

A **Terminal** pane in the bottom dock, next to the Console, with one shell per repository tab started in the repository root.

- Packages: `xterm2` (display) and `flutter_pty2` (pseudo-terminal), pinned to exact versions and used only from `terminal_session.dart` and `terminal_pane.dart`.
- `lib/services/terminal_session.dart`: `RepoTerminal` owns the screen and the shell. It lives on `RepoTabState`, because dock panes are destroyed when another dock tab is selected. The shell starts when the pane is first shown. AppImage paths are removed from its environment.
- `lib/ui/widgets/terminal_pane.dart`: view, copy/paste menu, Clear, Restart. The focused terminal receives all keys except Toggle Terminal, Toggle Console, Next/Previous Tab and Search Actions.
- Closing a tab or quitting asks first when a command is still running.
- When a command finishes, the repository is refreshed (polling watches only the index and HEAD).
- The toolbar's Terminal button is removed. The system terminal stays available as Repository → Open in External Terminal.
- Tests must inject a fake `TerminalLauncher`; only `terminal_session_test.dart` starts real shells.
- **Linux only for now** (`PaneLayout.unavailablePanes`). Before enabling another platform: the `terminal-check` CI job passes there and someone has tried it by hand. macOS also needs `com.apple.security.app-sandbox` turned off, since the shell inherits the sandbox.

---

## Verification (overall)

- At the end of each phase: `dart analyze <changed paths>` is clean, the phase's new and ported tests pass, and the app launches (`flutter run -d linux`) from Phase 7 on.
- After Phase 13, a manual end-to-end run in a temp repo with a local bare remote:
  1. init or clone
  2. edit files, then stage single lines with the green-plus checkbox / line dialog
  3. commit (amend, sign-off)
  4. branch, then commit, then merge with a conflict resolved in the resolver
  5. interactive rebase squash
  6. stash round trip
  7. push/pull with ahead/behind badges updating
  8. tag and push the tag
  9. log graph is correct
  10. offline remote shows a graceful error
- Visual check: the accent is green everywhere (buttons, focus rings, tabs, selection), and the table checkboxes show a **green plus** (and a green minus when partially staged). No blue tick in the table.
- Phases 14–15: live checks against GitHub/GitLab test repos when the CLIs are authenticated. Otherwise the fixture tests are the gate.
