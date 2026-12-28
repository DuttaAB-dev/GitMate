# Code Map

Where to look for what. Paths marked **kit** are in `../Smart-VCS-Kit`. No line numbers on purpose, because they go stale; search for the class name.

## App shell and layout
| Area | File |
|---|---|
| Startup, theme, settings window entry | `lib/main.dart` |
| Main window: which view shows, dialogs, shortcuts, expanded diff | `lib/ui/screens/home_screen.dart` |
| Docks: tab pills, splitters, dragging, status bar controls | **kit** `lib/src/layout/dock_layout.dart` |
| Dock rules and saved layout: which pane is where, minimized, sizes | **kit** `lib/src/layout/pane_layout_model.dart` |
| This app's panes and their default places | `lib/models/dock_panes.dart` |
| Status bar text | `lib/ui/widgets/status_info.dart`, **kit** `lib/src/diff/diff_status_bar.dart` |
| Workspace tabs (repo, editor, diff) | **kit** `lib/src/widgets/workspace_tab_strip.dart`, connected in `lib/ui/widgets/workspace_tab_bar.dart` |
| Title bar and window buttons | **kit** `lib/src/window/app_title_bar.dart`, `lib/src/window/window_buttons.dart`. Connected in `lib/ui/widgets/window_title_bar.dart` |
| Icon of the button that hides or shows a dock | **kit** `lib/src/layout/dock_toggle.dart` |
| Menus; menu entry classes | `lib/ui/widgets/app_menu_bar.dart`; **kit** `lib/src/widgets/app_menu_model.dart` |
| Toolbar: this app's buttons and menus; look and overflow | `lib/ui/widgets/top_toolbar.dart`, `lib/models/toolbar_models.dart`; **kit** `lib/src/widgets/app_toolbar.dart` |
| Shortcuts: this app's commands; overrides and conflicts; edit dialog | `lib/models/shortcut_models.dart`; **kit** `lib/src/shortcuts/shortcut_bindings.dart`; `lib/src/shortcuts/key_binding_editor_dialog.dart` |
| Welcome view | `lib/ui/widgets/welcome_view.dart` |
| Settings window; page layout and Shortcuts page | `lib/ui/screens/settings_window_screen.dart`; **kit** `lib/src/widgets/app_settings_page.dart` |
| Theme, accent colours, fonts | **kit** `lib/src/theme/app_theme.dart` |

## Panes and views
| Area | File |
|---|---|
| File table: columns, status badge, clicks, search | `lib/ui/widgets/file_status_table.dart` |
| Project tree | `lib/ui/widgets/directory_tree_pane.dart`, `lib/state/repo_tree.dart` |
| Refs: branches, remotes, tags, stashes | `lib/ui/widgets/refs_sidebar_pane.dart` |
| Branch switcher | `lib/ui/widgets/branch_chip.dart` |
| Diff, Commit, History and Blame panes | `lib/ui/widgets/inspector_pane.dart` |
| Diff tab | `lib/ui/widgets/diff_tab_view.dart` |
| Diff toolbar, unified and side-by-side views | **kit** `lib/src/diff/diff_viewer.dart`, `lib/src/diff/side_by_side_diff_view.dart` |
| Commit graph | `lib/ui/widgets/log_graph_view.dart`, `lib/models/commit_graph.dart` |
| Rows, column handles and scrolling shared by the file table and the graph | **kit** `lib/src/table/table_parts.dart` |
| Console | **kit** `lib/src/process/command_console.dart`, connected in `lib/ui/widgets/console_pane.dart` |
| Terminal: look and colours; shell process | **kit** `lib/src/terminal/terminal_panel.dart`; `lib/src/terminal/terminal_session.dart`. Connected in `lib/ui/widgets/terminal_pane.dart` |
| Text editor | **kit** `lib/src/editor/text_editor_view.dart`, `lib/src/editor/file_editor_state.dart`. Connected in `lib/ui/widgets/file_editor_view.dart` |
| Editor scrollbar with overview marks | **kit** `lib/src/editor/editor_overview_scrollbar.dart` |
| Editor minimap, change colours | **kit** `lib/src/editor/editor_decorations.dart` |
| Merge, rebase and bisect banner | `lib/ui/widgets/operation_banner.dart` |
| Pull requests and issues | `lib/ui/widgets/pull_requests_view.dart` |
| Scrolling helpers | **kit** `lib/src/table/min_width_scroll.dart`, `lib/src/table/pinned_vertical_scrollbar.dart` |

## Dialogs
All are in `lib/ui/dialogs/`, named after what they do. Less obvious ones:
| Area | File |
|---|---|
| Push and pull preview | `lib/ui/dialogs/sync_preview_dialog.dart` |
| Progress and cancel | `lib/ui/dialogs/git_progress_dialog.dart` |
| Three-way conflict resolver | `lib/ui/dialogs/conflict_resolver_dialog.dart` |
| Fetch, pull and push options | `lib/ui/dialogs/remote_options_dialog.dart` |
| Search Actions (Ctrl+Shift+P) | **kit** `lib/src/widgets/action_search_dialog.dart` |
| What Search Actions lists besides the menus | `lib/ui/dialogs/search_extra_actions.dart` |
| Rename, delete, discard and stage-lines prompts for files | `lib/ui/dialogs/file_action_dialogs.dart` |
| Folder actions: project tree menu and Search Actions | `lib/ui/dialogs/folder_actions.dart` |
| Smaller tools | `lib/ui/dialogs/tools_dialogs.dart` |
| Review export: contents; patch, HTML and Markdown | `lib/services/review_export.dart`; **kit** `lib/src/review/review_document.dart` |

## State and Git
| Area | File |
|---|---|
| App state and actions (`GitController`), per-repo state (`RepoTabState`) | `lib/state/git_controller.dart` |
| Refs actions | `lib/state/git_controller_refs_ext.dart` |
| Git commands: core; advanced | `lib/services/git_service.dart`; `lib/services/git_service_advanced.dart` |
| Running git: environment, cancel, logging | `lib/services/git_runner.dart`, **kit** `lib/src/process/command_runner.dart` |
| Parsing git output | `lib/services/git_parsers.dart` |
| Stage or discard hunks and lines | `lib/services/patch_builder.dart` |
| Login prompts and credentials | `lib/services/git_credentials.dart`, `lib/ui/dialogs/auth_dialog.dart` |
| Friendly error messages | `lib/services/git_exception.dart`, **kit** `lib/src/process/error_details.dart` |
| Saved preferences; session | `lib/services/preferences_service.dart`; `lib/models/session_models.dart` |
| GitHub; GitLab (see `docs/HOSTING_PROVIDERS.md`) | `lib/hosting/github/gh_provider.dart`; `lib/hosting/gitlab/glab_provider.dart` |

## Tests
Most files in `test/` match a source file or feature by name.
| Area | File |
|---|---|
| Docks | `test/pane_layout_model_test.dart`, `test/dock_layout_widget_test.dart`, `test/dock_toggle_test.dart`; **kit** `test/dock_layout_test.dart` |
| Status bar, console, expanded diff, table scrollbar | `test/status_bar_dock_test.dart` |
| Text editor scrollbar and context menu | `test/file_editor_view_test.dart` |
| Search Actions: entries; dialog | `test/action_search_dialog_test.dart`; **kit** `test/action_search_dialog_test.dart` |
| Terminal | `test/terminal_pane_test.dart`, `test/terminal_restore_test.dart`; **kit** `test/terminal_session_test.dart` |
| Commit graph view | `test/log_graph_view_test.dart` |
| Git commands on real temporary repos | `test/git_service_test.dart`, `test/git_service_advanced_test.dart` |
