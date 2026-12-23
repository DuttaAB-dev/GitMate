# Agent Brief Template

For handing a task to another agent, such as Gemini through Antigravity. It suits large, mechanical, well-defined work: ports, repetitive edits, bulk tests. For a small fix, writing and reviewing the brief costs more than the fix.

Copy the block below, fill in every line, and delete the hints in brackets.

```markdown
Work in: <absolute path of this agent's own git worktree, beside Smart-VCS-Kit>
Read first: AGENTS.md, docs/UI_DECISIONS.md, and the rows of docs/CODEMAP.md for your files.

## Goal
<One or two sentences: what the user will see or be able to do afterwards.>

## Tasks
1. <Concrete change, with file and class name. For a bug: steps, actual result, expected result.>

## Files
- You may edit: <exact list>
- Copy from: <SVN client file, or "nothing">
- Do not touch anything else. If another file needs a change, report it and stop.

## Already known
<Causes found, approaches ruled out, user decisions that apply.>

## Done when
- <Something observable for each task, and the test that proves it.>
- `scripts/check.sh` exits 0. Do not weaken or delete tests.
- The work is committed on your branch.

## Report (short)
For each task: DONE, PARTIAL or NOT DONE, with files changed and the test that proves it.
Then the output of `scripts/check.sh`, and anything you did not check.
```

## Reviewing the result
1. Read `git diff master...<branch>`; don't rely on the agent's report.
2. Check for files outside the list, stubs, removed or loosened tests, and conflicts with `docs/UI_DECISIONS.md`.
3. Run `scripts/check.sh` yourself, and look at UI changes in the running app.
4. Merge, then remove the worktree and branch.
