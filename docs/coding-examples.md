# Coding with Pi WezTerm

[README](../README.md) · [First failing test](../README.md#fix-a-failing-test) · [Parallel changes](#make-two-changes-in-parallel) · [Two reviewers](#ask-for-two-independent-reviews) · [25 skill prompts](#coding-prompts-for-all-25-skills)

Run `piw` commands in **Windows PowerShell**. Run Git, compilers and tests in **sandbox Bash**. Send requests to **Pi**. From a Pi tab, **Ctrl+Alt+→** opens Bash alongside the conversation and **Ctrl+Alt+H** opens PowerShell in another tab.

## Start with a repository

Choose either the public example or [your own repository](#use-your-own-repository). A project name identifies the sandbox. You choose which repository to clone into it.

### Try this repository

Create a fresh project named `harness` in the **Ctrl+Shift+O** picker. In **Bash**, check that `pwd` prints `/work` and `ls -A` prints nothing. The commands below use the public v0.1.4 source so the examples have a stable starting point.

```bash
git clone --branch v0.1.4 https://github.com/trakflow/pi-wezterm.git .
git switch -c lab/search
node --test tests/search.test.mjs tests/editor.test.mjs
```

Expect **29 passing tests**. The tag initially gives you a detached HEAD. The second command creates a local branch. Both test files use Node’s built-in runner. They simulate the search providers and VS Code, so the tests need no API keys or live editor. If cloning is blocked, check the sandbox’s network policy for `github.com`.

In **Pi**, trace a real decision before making a change.

```text
Read guest/search.js and tests/search.test.mjs. Trace an automatic search
when Jev picks Brave and Brave returns HTTP 429. Compare it with HTTP 403.
Which calls reach Radius in each case? Cite the lines and tests. Leave files unchanged.
```

Jev can pick Brave for the first search. With both providers available, a 429 can trigger one fallback to Radius. A 403 stops the search. **Ctrl+click** a cited path to inspect the branch in VS Code.

### Use your own repository

Use a separate empty project for this path. For a private GitHub repository, connect the account from **Windows PowerShell**. Replace `client` with your project name.

```powershell
piw github login
piw github connect client
piw github status client
```

Every process in that sandbox can use the granted account permissions. For narrower access, see [GitHub credentials and read-only MCP](guide.md#use-github-from-pi).

In its **Bash** pane, replace `OWNER/REPO` with your GitHub repository. The final dot puts the checkout directly in the empty `/work` folder.

```bash
git clone https://github.com/OWNER/REPO.git .
git status --short --branch
```

Give **Pi** a first task that establishes what you can run locally.

```text
Read the repository instructions, manifests, lockfiles and CI workflows.
Find the smallest test command for the module that handles incoming HTTP
requests. Show me the working directory, runtime version and any services
it needs. Flag missing setup. Don’t install anything or edit files yet.
```

Check the scripts and [project toolchain](guide.md#project-tools-with-mise) before running them. For example, in a trusted Python checkout with a locked mise environment and pytest installed, `MISE_LOCKED=1 mise exec -- python -m pytest -x` stops at the first failure.

## Make two changes in parallel

Use the `harness` checkout above. The first task adds coverage for search permissions. The second covers a VS Code window that closes mid-request. They touch different files and have separate test commands.

**Pi 1** · Stay on `lab/search` and send this request.

```text
In tests/search.test.mjs, simulate two automatic searches. Have Brave
return "HTTP 403 quota exceeded" on the first and succeed on the next.
Prove that the first search rejects without fallback and the second
can still pick Brave. Use the existing fixture and check the call order.
Run node --test tests/search.test.mjs. Leave the patch uncommitted.
```

**Pi 2** · Focus the original Pi pane and press **Ctrl+Alt+N**. The new writer starts at the committed HEAD in its own worktree. It won’t see Pi 1’s pending test.

```text
In tests/editor.test.mjs, simulate two connected VS Code windows.
The preferred window’s CLI exits zero but writes "closed" to stderr.
Verify that openTarget tries the other window and reports "reused".
Check the socket order using the existing mocks. Run node --test
tests/editor.test.mjs. Leave the patch uncommitted.
```

**Check the isolation.** Run `piw sessions harness` in PowerShell. Open a Bash split from each writer and run these commands in each split.

```bash
git rev-parse --show-toplevel
git branch --show-current
git status --short
git diff --check
```

Expect different checkout paths and branches. Pi 1 should show only `tests/search.test.mjs` and Pi 2 only `tests/editor.test.mjs`. If the same path appears twice, stop and check the session modes before editing. [How worktrees start and what they share](guide.md#two-writers-or-a-shared-review)

**Combine the work locally.** Review each diff first. If you want both changes on one branch, ask each writer to commit only its test locally and give you the full commit ID. Git needs a configured author identity. Then give Pi 1 the actual ID from Pi 2 in place of `EDITOR_COMMIT`.

```text
Check that we’re on lab/search with a clean tree. Inspect EDITOR_COMMIT
and confirm it changes only tests/editor.test.mjs. If either check fails,
stop. Otherwise cherry-pick that commit, run both test files together and
show the two commits. Keep everything local.
```

## Ask for two independent reviews

For a quick look at uncommitted changes, save your files and use **Ctrl+Alt+P** → **Review current files** from the relevant writer. That tab can read the files and use `piw_diff`.

For two Tintin reviewers, use a **writer tab**. The restricted review tab cannot delegate. After combining the changes above, send this to Pi 1.

```text
/skill:team Review the changes since v0.1.4 with two read-only Tintin
reviewers. Have one check whether the search test catches an unwanted
fallback or cooldown after a 403. Have the other check whether the
editor test proves which socket was used. Cite each file and line.
Report missing coverage and leave the checkout unchanged.
```

Check the activity from **PowerShell**. The second command inspects Pi 2, assuming you used a fresh project with two writers.

```powershell
piw activity harness
piw activity harness -PiSession 2
```

The activity log shows recent skill reads, tool calls and worker records. To verify the resulting code yourself, run `node --test tests/search.test.mjs tests/editor.test.mjs` in the **integrated checkout**.

## Coding prompts for all 25 skills

Use these individually. Paste the command and the request together in a Pi writer. Adapt the filenames and API names to your repository. For work that should stay on your machine, add “keep this local”. For a patch you want to inspect before committing, add “leave it uncommitted”.

### Understand a codebase

| Command | Request |
| --- | --- |
| `/skill:what` | Explain what an opaque cursor means to a client of our events API. Show one valid next-page request. |
| `/skill:why` | Check Git history and the ADRs for why we switched from offset pagination to cursors. Separate recorded reasons from guesses. |
| `/skill:how` | Trace one `GET /events?limit=2` from the route through the SQL query to the response. Cite the files and lines. |
| `/skill:teach` | Teach me to read a query plan using this endpoint. Walk through one scan, then give me a second plan to interpret. |
| `/skill:guide` | Help me bisect the pagination regression with Git. Give me one step at a time and wait for my test result. |

### Design an API

| Command | Request |
| --- | --- |
| `/skill:grill` | Interview me about the contract for `GET /events`. Start with what clients should see when an event arrives between requests. |
| `/skill:survey` | Draft questions for the mobile and backend teams about resuming an interrupted sync. Use the same lost connection example for both. |
| `/skill:map` | Map which decisions about ordering, cursor expiry and offline clients must come before we can freeze the response schema. |
| `/skill:compare` | Compare offsets and keyset pagination for a million events. Evaluate inserts, backwards navigation and index cost for each. |
| `/skill:challenge` | Try to break the claim that sorting by timestamp alone prevents duplicates. Show two requests and the exact IDs returned. |

### Plan the change

| Command | Request |
| --- | --- |
| `/skill:solve` | Older clients can only send page numbers. Find a reversible way to introduce cursors and tell me how to detect skipped events. |
| `/skill:prototype` | Use a disposable SQLite database to check whether a composite index removes the sort. Show both query plans. Leave project files alone. |
| `/skill:spec` | Draft a contract for a stable feed ordered by timestamp and ID. Include equal timestamps, an invalid cursor and an empty final page. |
| `/skill:tickets` | Split the feed change into local tickets for the query, HTTP handler and client. Include acceptance tests and dependencies. Keep the tracker unchanged. |
| `/skill:triage` | Prioritise three issues for release day. Sync skips events, the list flashes on refresh, and the API docs show an old parameter. Identify what needs reproduction first. |

### Implement and test

| Command | Request |
| --- | --- |
| `/skill:build` | Add `--json` to the CLI. Keep default output unchanged, write errors to stderr and test both modes as subprocesses. |
| `/skill:tdd` | First write a failing test for a page size of zero. Require a `RangeError`, then make the smallest fix and run the whole suite. |
| `/skill:debug` | The Python tests pass alone but fail together. Run them in both orders and find which fixture leaks state before changing the code. |
| `/skill:refactor` | Extract duplicated retry logic from the two HTTP clients. Preserve cancellation, timeout and backoff behaviour. Run the same tests before and after. |
| `/skill:improve` | Reduce CSV parse time by 15% on the same fixture. Measure a baseline, try at most two changes and compare every output row before keeping a change. |

### Verify and hand off

| Command | Request |
| --- | --- |
| `/skill:prove` | Run the built CLI against a fixture with duplicate timestamps. Follow every page and compare the ordered IDs with the input. Report skips and duplicates. |
| `/skill:review` | Review the pending migration. Check whether an old client can still read rows during rollout. Cite the relevant SQL and any gaps in the tests. |
| `/skill:team` | Assign separate Tintin workers to the JSON and CSV exporters and their tests. Keep the shared CLI parser with the coordinator. Integrate locally and run both formats end to end. |
| `/skill:handoff` | Prepare a handoff for the next Pi tab. Include the branch, commit, pending files, exact failing command and the first unverified assumption. |
| `/skill:reflect` | Look back at the escaped pagination bug. Which test passed despite the missing ID? Propose one regression check that would have caught it. |

## Keep a large failure log out of the conversation

Use a **writer** with Code Mode. For example, capture a Node test run in Bash from the `harness` checkout.

```bash
node --test --test-reporter=tap tests/search.test.mjs tests/editor.test.mjs > /tmp/harness.tap 2>&1
```

Then ask **Pi** to reduce the output before it enters the conversation.

```text
Use Code Mode to inspect /tmp/harness.tap. Return the pass and fail
counts. For each failure, include the test name and first relevant
source location. If the report is incomplete, say what is missing.
Skip the raw log.
```

The unmodified example should have no failures. Use the same approach on a long CI log by [copying it into the sandbox](guide.md#shortcuts) and substituting the pasted Linux path.
