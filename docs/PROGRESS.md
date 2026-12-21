# Smart Git Client — Progress Log

> **Dev environment:** Run `flutter build` / `flutter test` inside the `fedora-toolbox-44` container (`toolbox run -c fedora-toolbox-44 ...`).

| Phase | Title | Status | Notes |
|---|---|---|---|
| 0 | Bootstrap both projects | done | Created `Smart-VCS-Kit` and `Smart-Git-Client`, copied configs & customized linux/macos/windows runners, `dart analyze lib` clean in both. |
| 1 | Shared kit, part 1 (theme, accent, primitives) | done | Added `AppAccent` (`svnBlue`, `gitGreen`), `AppAccentTheme`, `CheckMarkStyle`, `StageCheckbox`, ported theme/widgets/utils. `dart analyze lib test` clean; `stage_checkbox_test.dart` and `smart_vcs_kit_test.dart` pass in `fedora-toolbox-44`. |
| 2 | Shared kit, part 2 (diff, editor, conflict, window, process) | done | Added `DiffFile`/`DiffHunk`/`DiffLine`/`SideBySideRow`/`DiffViewMode`, `UnifiedDiffParser` (SVN + Git), `KeyBinding`, `CommandRunner`/`SystemCommandRunner`/`CommandCancelToken`, ported diff/editor/conflict/window modules. `dart analyze lib test` clean; all 21 kit tests pass in `fedora-toolbox-44`. |
| 3 | Git runner, errors and environment | done | Added `GitException` (network checked before auth), `GitExecutable`/`GitVersion`, `GitRunner` (base flags, diff flags, read-only/askpass env, progress parsing), and `test/git_runner_test.dart`. `dart analyze lib test` clean; all 20 tests pass in `fedora-toolbox-44`. |
| 4 | Git models and parsers | todo | |
| 5 | GitService, core commands | todo | |
| 6 | GitService, advanced commands and credentials | todo | |
| 7 | App shell, controller and repo tabs | todo | |
| 8 | File status table, staging and green-plus checkbox | todo | |
| 9 | Inspector and partial staging | todo | |
| 10 | Log and commit graph, branches and refs sidebar | todo | |
| 11 | Remote operations, progress, credentials UI, clone | todo | |
| 12 | Merge, rebase, conflicts, stash, worktrees and other features | todo | |
| 13 | Settings, polish and packaging | todo | |
| 14 | Hosting abstraction and GitHub (`gh`) | todo | |
| 15 | GitLab (`glab`) and extension points | todo | |
| 16 | Move SVN app onto the kit (optional) | todo | |
