# UI Decisions

Settled with the user. Don't change these without asking. Where this file and `docs/PLAN.md` differ, this file wins. Anything not listed should match `../Smart-SVN-Client`.

## Docks
- Project, refs, diff, commit, history, blame, console and terminal are separate panes. Each can move to the left, right or bottom dock and be minimized on its own.
- Docks stay as they are in every repo view, including the commit graph and pull requests.
- **Expanded diff and diff tabs show only the diff** and a diff-specific status bar: no docks, no console.
- The text editor and Welcome have a plain status bar: no docks, no console.
- Each dock has its own toggle, not grouped in one place: left and right at the top outer corner of their dock, bottom at the far right of the status bar. It stays in the same spot whether the dock is open or hidden. Its icon is filled on that side while the dock is open. Showing a dock again restores the tabs it had open.
- A dock is open while at least one of its tabs is open and hides when the last one is minimized. The strip of icons at the window edge always stays, even with every tab open.
- The strip has an icon for every pane of its dock, green while that pane is open. Clicking an icon opens the pane, brings it to the front, or minimizes it if it is already in front. A thin separator divides the icons from the dock's toggle, which is as large and bold as they are.
- The overflow dropdown for tabs that don't fit sits at the right edge of its panel.
- The minimize button on a selected tab uses the accent colour. Unselected tabs have a hover effect.

## Status bar
- The bottom dock's toggle is at its far right, with the pane icons to the left of it.
- Status info stays visible on the left at all times, even with every bottom pane open.

## Console and terminal
- Each repository has its own console log and its own shell.
- Both start minimized in the bottom dock.
- The terminal uses the workspace tab bar's background, darker than the dock around it.

## File table
- The status column is a two-letter `XY` badge (index, worktree). The SVN client's single letter was offered and declined.
- Double-click expands the diff in place, as in the SVN client. It does not open a new tab.
- Columns resize independently. The vertical scrollbar spans only the rows, not the header.

## Diff
- The expanded diff has an "open in new tab" button.
- The diff toolbar has an Edit button (pencil, "Edit in new tab") when the diff is of one file that can be edited. Commit, stash and combined diffs have none.
- In narrow panes, toolbar and hunk buttons shrink to icons instead of being clipped.

## Text editor
- Right-click opens the same context menu as everywhere else (`ContextMenuHost`), not Flutter's text toolbar.
- There is one vertical scrollbar, left of the minimap, between it and the text. As in VS Code it is also the overview ruler: change, find, conflict and caret marks are drawn in its track, under a see-through thumb.
- Git changes are highlighted sections inside the minimap, not a strip beside its text.

## Search Actions
- It finds everything the app can do, like the search in macOS apps: menu commands, context menu and toolbar dropdown actions, and every setting. A new setting needs an entry; a test checks this.
- Actions that are not in the menu bar are listed only in the search. Don't add them to the menus.
- Each row has three columns: name, menu path (left-justified, starting near the middle) and shortcut (right-aligned at the edge).

## Shortcuts
- Ctrl+L opens the History pane and Ctrl+G the commit graph.

## Look
- Search and filter boxes use the darker window background (`scaffoldBackgroundColor`), not the default field colour.
- The accent is green (`AppAccent.gitGreen`). Blue is only for the "modified" status.
- Use `StageCheckbox` wherever a tick means "stage" or "include".
- Code, paths and output use the user's monospace font through `AppTheme.monoStyle`.
- Destructive actions ask first, with a red button. Force push always uses `--force-with-lease`.
