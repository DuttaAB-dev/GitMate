# Smart Git Client: Agent Instructions

Flutter desktop Git client. All planned phases are done, so work now is fixes and small features.

## What to read
- **`docs/CODEMAP.md`**: find the file to change. Start here instead of searching.
- **`docs/UI_DECISIONS.md`**: read before any UI change. These are the user's decisions; don't undo them.
- `docs/PLAN.md` (D1–D7) and `docs/PROGRESS.md` are long and mostly history. Search them only when you need the original spec or the reason behind something.

## Rules
1. **Do only what was asked.** If something else looks wrong, report it instead of changing it.
2. **`../Smart-SVN-Client` is read-only.** It is the reference for look and behaviour and is not under git. `../Smart-SVN-Client-Kit` is a separate project; leave it alone unless asked.
3. **If the SVN client already has it, copy the file and adapt it.** Don't write a shorter lookalike. No stubs, empty handlers or "coming soon".
4. **Reuse `../Smart-VCS-Kit`** (own git repo, see its README). Never duplicate its widgets here. Nothing in it may depend on Git or SVN commands, and changes there also affect the SVN app.
5. **Read a constructor or method before calling it.** Known traps:
   - `AppDialog` takes `child:` (not `content:`), placed last.
   - `AppDropdown<T>` takes `List<AppDropdownItem<T>>`, a non-null `onChanged`, and `dense: true`.
   - `FileEditorState.text` is an `EditorTextController`; the string is `text.text`.
   - Menu bar buttons are at most 26px high; never set a larger `minimumSize`.
   - Use `GitVersion.parse(...)` and `WindowControlService.close()`.
   - Starting real processes in `initState()` leaves pending timers in widget tests. Inject a fake `GitRunner` or use `tester.runAsync`.
6. **Never weaken or delete a test to make it pass.** A bug fix needs a test when the behaviour can be tested.
7. **Never drive the user's live desktop.** GUI checks run only on a private Xvfb display.

## Checking
Run `scripts/check.sh` before committing. It covers docs, analysis, kit tests, all app tests and the Linux build, prints one line per check, and works on a copy, so it is safe while the user is building.
- While iterating: `dart analyze lib test` (never `flutter analyze`) and `flutter test test/<file>`.
- If everything fails at once, run `flutter pub get` here and in the kit before suspecting the code.
- On a Fedora immutable host, run these inside `toolbox run -c fedora-toolbox-44`.

## Finishing
- If you moved, added or removed a file, update `docs/CODEMAP.md`. If the user settled a UI question, add a line to `docs/UI_DECISIONS.md`.
- Commit in each repo you changed, on `master`, with a short message saying what changed.
- Report what you checked and what you did not. Say so if you haven't looked at a UI change in the running app.
- To hand work to another agent, fill in `docs/AGENT_BRIEF.md`.
