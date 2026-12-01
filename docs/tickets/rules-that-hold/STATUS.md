# Status: where the work stopped

Date: 2026-12-01. Branch: `ai-fable` at `71f2527` before this file. Read this file first when the work starts again.

## Where the work is

- All work is on the branch `ai-fable`, a copy of `ai`. No change went to `ai`, `main` or `master`.
- No machine has this work installed. The installed setup still runs the `ai` branch.
- The plan is `docs/specs/rules-that-hold-v3.md`. Versions 1 and 2 stay as the record.

## Built and merged into `ai-fable`

| Tickets | Branch | Result |
|---|---|---|
| 01 to 13 | `rth-01-...` to `rth-12-...`, `rth-04b-...`, `rth-04c-...` | Numbers tool, gate scenarios, CI, PR text check, commit text lint, knowledge checks, no silent pass, turn-end check, fewer router rows, skills start workflows, one status line |
| 25 | `rth-25-walls-at-exec` | git and gh wrapper, protected-branch hook, `ai-wall install` and `ai-wall rescue` |
| 26 | `rth-26-reply-lint` | Stop check for the reply length and the em dash |
| 27 | `rth-27-context-diet` | Session start went from 57,110 to 42,382 tokens |
| Fix R-021 | `fix-eval-fixture-race` | The eval fixture no longer starts git maintenance |

The ticket branches are local only. Their commits are in `ai-fable`.
On `71f2527`, the full suite ended with exit 0, and the CI workflow `tests` passed.
The gate fix https://github.com/btc-fan/.dotfiles/pull/29 (`fix-gates-fail-closed`) is merged.

## Not finished: ticket 28, wire the walls

Goal of the ticket:

1. The adopt command installs the protected-branch hook in each project.
2. `ai-wall remove` takes the hook away again.
3. `ai-doctor --project` warns when the hook is missing.
4. Codex gets `AI_AGENT=1` in `shell_environment_policy.set`.

The build stopped at a usage limit. The branch `rth-28-wire-walls` has no commit.
Its changes are in 7 files of a local worktree only. They are not in git.
Not done yet: the Codex part, the ticket file, the tests for each part and the full suite run.

## Open

- Owner decisions O1 to O8: section 7 of the plan.
- Tickets not built: the rest of W1, then W2 and W4 to W9 (plan sections 6 and 12).
- Owner steps: `ai-github-wall --dry-run`, then `--apply`. Git 2.54 or later gives machine-level config hooks.
- Not tested: Codex, Linux, a project with husky, the PR flow in a trial project, and an ask pass in a real session.
- Known failure: `ai-ledger --check` fails on this repository with 25 rows. No suite or CI job runs it.

## How to continue

1. Read this file, then sections 6, 7 and 12 of the plan.
2. Finish ticket 28 on its branch, from `ai-fable`.
3. Do the next ticket of section 6, each in its own worktree. Run the full suite after each ticket.
