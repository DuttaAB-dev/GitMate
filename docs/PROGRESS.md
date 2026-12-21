# Smart Git Client — Progress Log

> **Dev environment:** Run `flutter build` / `flutter test` inside the `fedora-toolbox-44` container (`toolbox run -c fedora-toolbox-44 ...`).

| Phase | Title | Status | Notes |
|---|---|---|---|
| 0 | Bootstrap both projects | done | Created `Smart-VCS-Kit` and `Smart-Git-Client`, copied configs & customized linux/macos/windows runners, `dart analyze lib` clean in both. |
| 1 | Shared kit, part 1 (theme, accent, primitives) | done | Added `AppAccent` (`svnBlue`, `gitGreen`), `AppAccentTheme`, `CheckMarkStyle`, `StageCheckbox`, ported theme/widgets/utils. All tests pass in `fedora-toolbox-44`. |
| 2 | Shared kit, part 2 (diff, editor, conflict, window, process) | done | Added `Diff*`/`DiffViewMode`, `UnifiedDiffParser` (SVN + Git), `KeyBinding`, `CommandRunner`, ported diff/editor/conflict/window modules. All 21 kit tests pass in `fedora-toolbox-44`. |
| 3 | Git runner, errors and environment | done | Added `GitException`, `GitExecutable`/`GitVersion`, `GitRunner`, `test/git_runner_test.dart`. All 20 tests pass in `fedora-toolbox-44`. |
| 4 | Git models and parsers | done | Added `git_models.dart`, `git_parsers.dart`, `test/git_parsers_test.dart`. All 8 tests pass in `fedora-toolbox-44`. |
| 5 | GitService, core commands | done | Added `git_service.dart` and `test/git_service_test.dart`. `dart analyze` clean; all 3 real-git tests pass in `fedora-toolbox-44`. |
| 6 | GitService, advanced commands and credentials | done | Added `git_credentials.dart`, `git_service_advanced.dart`, `test/git_service_advanced_test.dart`. `dart analyze` clean; all 6 tests pass in `fedora-toolbox-44`. **Backend complete.** |
| 7 | App shell, controller and repo tabs | done | Added `session_models`, `toolbar_models`, `shortcut_models`, `preferences_service` (`smart_git_*`), `repo_tree`, `git_controller`, `welcome_view`, `workspace_tab_bar`, `top_toolbar`, `window_title_bar`, `command_console_bar`, `home_screen`, `main.dart` (green accent). All 40 tests in `Smart-Git-Client` pass in `fedora-toolbox-44` (3/3 Phase 7 tests + 37/37 backend tests); `dart analyze lib test` clean. |
| 8 | File status table, staging and green-plus checkbox | done | Added `file_status_table.dart` (tri-state green-plus `StageCheckbox`, `XY` badge, filter/search/sort, context menu, keyboard Space/Ctrl+A), `directory_tree_pane.dart`, draggable splitters, and `test/file_status_table_test.dart` (passed). |
| 9 | Inspector and partial staging | done | Added `patch_builder.dart`, `stage_lines_dialog.dart`, `inspector_pane.dart` (Diff/Commit/History/Blame, hunk actions, image preview, commit options), and `test/patch_builder_test.dart` (5/5 passed). |
| 10 | Log and commit graph, branches and refs sidebar | done | Added `commit_graph.dart`, `log_graph_view.dart` (500-commit paging, filters, graph painter, ref chips, context menu, details pane), `refs_sidebar_pane.dart`, `branch_chip.dart`, and `test/commit_graph_test.dart`. `dart analyze lib test` clean; all 50 tests pass in `fedora-toolbox-44`. |
| 11 | Remote operations, progress, credentials UI, clone | todo | |
| 12 | Merge, rebase, conflicts, stash, worktrees and other features | todo | |
| 13 | Settings, polish and packaging | todo | |
| 14 | Hosting abstraction and GitHub (`gh`) | todo | |
| 15 | GitLab (`glab`) and extension points | todo | |
| 16 | Move SVN app onto the kit (optional) | todo | |
