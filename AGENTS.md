# Smart Git Client — Agent Instructions

Read this file, `docs/PLAN.md`, and `docs/PROGRESS.md` **before making any edit**.

## Hard Rules (never break these)

1. **Strict phase order — never skip ahead.** Find the first phase in `docs/PROGRESS.md` that is not `done`. If asked to work on a later phase, **STOP and ask the user** before doing anything. Do one phase per session, commit, and stop unless the user explicitly approves running multiple phases.
2. **`~/MyProjects/Smart-SVN-Client` is READ-ONLY** (until optional Phase 16). Copy files out of it; never edit it.
3. **Copy, THEN adapt — never write SVN-equivalent UI from scratch.**
   - Run `cp ~/MyProjects/Smart-SVN-Client/lib/<path> lib/<path>` first, then adapt imports (`package:smart_vcs_kit/smart_vcs_kit.dart`), identifiers (`Svn*`→`Git*`, `WorkingCopy*`→`Repo*`), staging checkbox (`StageCheckbox`), accent (`AppAccent.gitGreen`), and Git behaviour.
   - Do **not** replace a 300–1,800-line SVN widget or dialog with a minimal stub.
4. **Check APIs before calling them.** Use `read_file` or `grep` on `Smart-VCS-Kit` and `Smart-Git-Client` before using unfamiliar constructors/methods. Known gotchas:
   - `AppDialog` takes `child:` (not `content:`), and put `child:` last.
   - `AppDropdown<T>` takes `List<AppDropdownItem<T>>`, non-null `onChanged: ValueChanged<T>`, and `dense: true`.
   - `FileEditorState` (from `smart_vcs_kit`) manages its own `load()`, `save(settings)`, `setBaseline(...)`, and `text` is an `EditorTextController` (use `text.text` for the `String` and listen on `editor.text`).
   - `AppTheme` sets desktop menu button `maximumSize: Size(infinity, 26)` — never set `minimumSize` height above `26` on menu bar buttons.
   - `GitVersion.parse(...)` (not `GitExecutable.parseVersion(...)`).
   - `WindowControlService.close()` (not `closeWindow()`).
   - Real-process calls inside `initState()` (like `detectGitVersion()`) trigger pending timers in widget tests unless you inject a fake `GitRunner` or run inside `tester.runAsync`.
5. **Reuse `Smart-VCS-Kit`.** Never duplicate widgets/helpers already exported by `package:smart_vcs_kit/smart_vcs_kit.dart`. Do not introduce blue chrome — blue (`#58A6FF` / `#0969DA`) is **only** for the semantic "modified" status color.
6. **Follow `docs/PLAN.md` D1–D7** for every screen, dialog, menu, toolbar button, shortcut, and setting. Use `StageCheckbox` everywhere checking means "include / stage".

## Mandatory Phase Completion Gate (before marking `done`)

Do **not** mark a phase `done` in `docs/PROGRESS.md` until all 5 pass:

1. **Line-count parity check:** run `wc -l` on every ported file vs. its `Smart-SVN-Client` counterpart. If any ported file is `< 70%` of the SVN source length, either finish porting the missing parts or explicitly document why in `PROGRESS.md` (e.g., code moved to `smart_vcs_kit` or dropped per D7).
2. **Every bullet point wired:** every file, dialog, menu entry, toolbar item, and test listed in the phase section exists and is wired into the live UI (no dead files, no stubs for current-phase features).
3. **Static analysis clean:** run `dart analyze lib test` (**never** `flutter analyze`). Must exit 0 with no errors.
4. **Tests pass:** run `toolbox run -c fedora-toolbox-44 flutter test` (never run `flutter test` on the immutable host). Record the exact pass count in `PROGRESS.md`.
5. **Linux build passes (Phases 7–15):** run `toolbox run -c fedora-toolbox-44 flutter build linux --debug` and confirm `Built build/linux/x64/debug/bundle/smart_git_client`.

## Commit Rule

At the end of each phase, update `docs/PROGRESS.md` (with ported file line counts and test results), commit in every modified repo with `git commit -m "Phase N: <title>"`, and stop.
