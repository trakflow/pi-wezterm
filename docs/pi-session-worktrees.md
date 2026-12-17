# Worktrees for Pi sessions

The launcher decides where each conversation starts before Pi sees the first prompt. The model can help coordinate the work. Correct checkout selection must also work without a model call.

## Implementation and verification plan

| Step | Implementation | Evidence |
| --- | --- | --- |
| Choose a task or a review | Keep the existing new-tab keys. Put **Review current files** in the session picker. | The WezTerm configuration test checks both picker actions. The Windows launcher test checks that the returned folder and mode reach the guest. |
| Isolate parallel writers | Reserve the primary checkout, assign Git worktrees by session number and keep the selected subdirectory. | Two fresh writers edited the same file differently without changing the original. Tests also cover a manual worktree, a branch collision and an empty repository. Resume and relocation reject a second writer in Pi 1’s primary checkout, including a repository directly beneath `/work`. |
| Coordinate shared records | Give writer sessions a claim tool with a lock across the sandbox. Keep the parent responsible for claims delegated to Tintin. | Two simultaneous claims had one winner. A live Pi request reported the owner. The tests check ADR number formatting, release and archive. |
| Review the current diff | Expose file inspection and a Git diff tool. Limit the model’s active tools and reject other tool calls in review mode. | A live review reported the original uncommitted line. The tool list contained read, grep, find, ls and piw_diff. The diff tests cover staged and unstaged versions before the first commit, bounded new text and skipped links and binaries. |
| Integrate one branch at a time | `piw_integrate` holds a lock across a foreground command sequence. Managed Git and GitHub CLI commands also lock individual operations. | In a second worktree, the lock rejected a competing merge even after the supervising process died. Reads and an unrelated repository still worked. |
| Check unfinished work | Save worker and integration records under `.piw-recovery` in the conversation’s history. | A live Pi call listed a saved claim and interrupted worker. The tests verify that resolving an operation preserves the claim. |
| Keep the task through a restart | Reopen saved paths, modes and histories. Include the worktrees in the archive. | A local VM stop and restart preserved the assignments. A fresh sandbox restored both branches, the review, distinct edits and outstanding claims. |

## Ownership and recovery

- [The Windows launcher](../app/launcher.ps1) serialises session allocation under its existing project mutex. It records the actual directory returned by the guest before starting the terminal client. The layout keeps the sandbox and session IDs.
- [The guest coordinator](../guest/worktrees.py) serialises worktree allocation and claims with a file lock. Each session’s history directory holds a private `.piw-task.json` record. Git owns the branches, staging areas and working files. Reopening a session checks the saved directory and Git administrative path. A missing checkout needs repair. The launcher never rebuilds it automatically from a newer commit.
- [The Pi extension](../guest/workspace.js) tells each parent which checkout it owns. [Tintin](../guest/tintin.mjs) handles delegated workers separately. Claims use one namespace per sandbox. Agents working on multiple repositories should include the repository name in the key, such as `ticket:billing/42`.
- [Backup and restore](../guest/backup.py) preserve the absolute guest paths under `/work`, `/piw-trees` and the Pi histories. An external manual worktree must be backed up separately. A backup contains unencrypted source and session data.

[The integration helper](../guest/coordination.py) keys the lock by the resolved Git common directory. Its scope covers linked worktrees in one sandbox. Separate clones, direct executable paths and ordinary shell tabs are outside that agreement. A worker failure or stopped integration leaves a record with its ID and state. It omits prompts and command arguments. Pi checks the work and remote before resolving the ID through `piw_recovery`. The launcher never replays the command.

Run [the concurrency tests](../tests/test_coordination.py) and [worktree tests](../tests/test_worktrees.py) in a disposable Linux guest using `python3 -B -m unittest discover -s tests`.

## Boundaries

A claim prevents duplicate registration. It does not lock a file or change the external issue tracker. Review tool restrictions apply to the model. Anyone with a root shell in the sandbox can change the same files. Use separate projects where permissions differ.

Closing a tab detaches Pi. Quitting Pi stops it without releasing claims. The [global instructions](../guest/pi-instructions.md) make the coordinating writer responsible for testing, committing, pushing and merging completed work within the repository’s rules. Tintin workers hand back changes. Review tabs only inspect. The writer releases its claims after integration or handoff. Archiving a stopped session also releases its claims and preserves its worktree and branch.

The tests covered a cold sandbox restart and headless Pi sessions. A physical Windows reboot with the new task tabs and a manual click through the live picker remain desktop checks.
