# Coding with Pi WezTerm

[README](../README.md) · [First failing test](../README.md#fix-a-failing-test) · [Parallel changes](#make-two-changes-in-parallel) · [Two reviewers](#ask-for-two-independent-reviews) · [25 skill prompts](#coding-prompts-for-all-25-skills)

For the sandbox exercises, run `piw` commands in **Windows PowerShell**. Run Git, compilers and tests in **sandbox Bash**. Send requests to **Pi**. From a Pi tab, **Ctrl+Alt+→** opens Bash alongside the conversation and **Ctrl+Alt+H** opens PowerShell in another tab. To work entirely on Windows, try the [local two-pane review](windows-terminal.md#try-a-two-pane-code-review-in-a-windows-repository).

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
Check git status --short --branch in this checkout. Read guest/search.js,
guest/radius.js and tests/search.test.mjs. Trace an automatic search
when Jev picks Brave and Brave returns HTTP 429. Compare it with HTTP 403.
Distinguish the Jev routing request from a Radius web search. Which calls
reach Radius in each case? Verify each citation with grep -n or nl -ba.
Name the relevant tests. Leave files unchanged.
```

With both providers available, the automatic search first asks Jev through Radius to choose a provider. If Jev chooses Brave, a 429 can trigger one fallback to Radius web search. A Brave 403 stops the search after the routing decision, without calling Radius web search. **Ctrl+click** a cited path to inspect the branch in VS Code.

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

From the checkout, press **Ctrl+Alt+P** → **Review current files**. Use this tab for a first look because it exposes inspection tools and blocks shell commands. A writer can run a test while looking for the command, which may create files or start services. Replace “incoming HTTP requests” with the part of your codebase you want to explore.

```text
Inspect the repository instructions, manifests, lockfiles and CI workflows.
Find the smallest test command for the module that handles incoming HTTP
requests. Identify its working directory, declared runtime and services.
Report anything the files don’t establish. Use only read, ls, find and
grep. Don’t run commands, tests or install steps. Leave files unchanged.
```

Check the scripts and [project toolchain](guide.md#project-tools-with-mise) before running them. Return to your writer or Bash to run the tests. For example, in a trusted Python checkout with a locked mise environment and pytest installed, `MISE_LOCKED=1 mise exec -- python -m pytest -x` stops at the first failure.

## Make two changes in parallel

Use the `harness` checkout above. The first task adds coverage for search permissions. The second covers a VS Code window that closes mid-request. They touch different files and have separate test commands.

**Pi 1** · Stay on `lab/search` and send this request.

```text
In tests/search.test.mjs, simulate two automatic searches. Have Brave
return "HTTP 403 quota exceeded" on the first and succeed on the next.
Prove that the first search rejects without fallback and the second
can still pick Brave. Use the existing fixture and check the call order.
Run node --test tests/search.test.mjs. Leave the patch uncommitted.
Check git status --short --branch and use nl -ba tests/search.test.mjs
to cite the lines that prove the rejection and the second provider.
```

**Pi 2** · Focus the original Pi pane and press **Ctrl+Alt+N**. The new writer starts at the committed HEAD in its own worktree. It won’t see Pi 1’s pending test.

```text
In tests/editor.test.mjs, test openTarget on a file inside one of two
connected workspaces. List the unrelated window first. Give each window
a distinct CLI path and socket. The matching window’s CLI exits zero but
writes "closed" to stderr. The other succeeds. Assert "reused" and the
exact CLI, socket and file arguments on both attempts, matching window
first. Use the existing mocks. Run node --test tests/editor.test.mjs.
Leave the patch uncommitted. Check git status --short --branch and use
nl -ba tests/editor.test.mjs to cite the assertion that proves the order.
```

**Check the isolation.** Run `piw sessions harness` in PowerShell. Look for `Branch` and `Changes` on both writers. Each should show a separate branch and `dirty` until the new tests are committed. The launcher reads Git on demand, so rerun the command to refresh it. Open a Bash split from each writer and run these commands in each split.

```bash
git rev-parse --show-toplevel
git branch --show-current
git status --short
git diff --check
```

For this fresh project, check the following before either writer commits.

| Writer | Checkout | Branch | Only pending file |
| --- | --- | --- | --- |
| Pi 1 | `/work` | `lab/search` | `tests/search.test.mjs` |
| Pi 2 | `/piw-trees/pi-2` | `piw/pi-2` | `tests/editor.test.mjs` |

If both writers show the same checkout, stop and check the session modes. With Pi WezTerm v0.1.5 or later, `piw sessions harness` should show `checkout` for Pi 1 and `task` for Pi 2 in this exercise. The v0.1.4 tag pins only the sample code. The first two Git commands above show the actual checkout and branch. [How worktrees start and what they share](guide.md#two-writers-or-a-shared-review)

**Combine the work locally.** Review each diff first. If you want both changes on one branch, ask each writer to commit only its test locally and give you the full commit ID. Before committing, run `git var GIT_AUTHOR_IDENT` in Bash. If Git has inferred a sandbox identity, use `git config --local user.name` and `git config --local user.email` with your preferred values in this clone. Then give Pi 1 the actual ID from Pi 2 in place of `EDITOR_COMMIT`.

```text
Check that we’re on lab/search with a clean tree. Inspect EDITOR_COMMIT
and confirm it changes only tests/editor.test.mjs. If either check fails,
stop. Otherwise cherry-pick that commit, run both test files together and
show the two commits. Keep everything local.
```

## Ask for two independent reviews

For a quick look at uncommitted changes, save your files and use **Ctrl+Alt+P** → **Review current files** from the relevant writer. That tab can read the files and use `piw_diff`.

For two Tintin reviewers, use a **writer tab**. The writer can delegate and run Git. Each reviewer has its own `piw_diff` tool for inspecting the comparison. The writer won't find that tool in Code Mode. After combining the changes above, send this to Pi 1.

```text
/skill:team Review the changes since v0.1.4. Make exactly two parallel
Agent calls to read-only Tintin reviewers, one per assignment below.
Set run_in_background: true for both. Send both in the same batch before
waiting for either result. Wait for both reviews before summarising.
As the writer, use Git to get the full commit IDs for v0.1.4 and HEAD
and give both IDs to each reviewer. Only the reviewers need piw_diff.
They have no shell. Ask each to pass the base ID to piw_diff and compare
the HEAD in its output with your HEAD. Stop on a mismatch. Copy the
assigned faults verbatim. Let each reviewer find the lines independently.

1. Search reviewer. Send A and B together. Normally a Brave 403 rejects
   the request and leaves Brave available. Imagine each fault separately
   with normal 429 handling intact.
   A. After a Brave 403, the first search incorrectly succeeds via Radius.
   B. After a Brave 403, the first search rejects but incorrectly puts
      Brave on cooldown, so the next search skips Brave.
2. Editor reviewer. Send C only. Check which CLI and socket the new test
   expects first and how it proves the order.
   C. The sort is removed, so the unrelated window is tried first.

For each fault, assume only the new test in that file runs. Ask for the
first failing assertion with file, line and expression, or an explanation
of why the test would pass. Separate predictions from observed results.
Leave the checkout unchanged.
```

Check the activity from **PowerShell**. The second command inspects Pi 2, assuming you used a fresh project with two writers.

```powershell
piw activity harness
piw activity harness -PiSession 2
```

Check Pi 1’s `team` request for **two Agent calls**, **two completed `piw-reviewer` workers** and **`Reviewer timing: overlapping`**. Two completed reviews can also run sequentially. The search reviewer covers both 403 faults. The editor reviewer covers the sort. The writer runs the tests.

If you check while the reviews are running, look for `2 piw-reviewer running`. Run the command again after both finish to see the timing. If you sent another message in the meantime, look under **Earlier request** for the original `team` command.

To try a second round, ask Pi to `Resume both reviewers in parallel in the background. Have each one verify the first failing assertion against the numbered source lines. Keep the checkout read-only.` Check the follow-up request for its own pair of completed reviews and timing. The first round keeps its original timing while it remains in the last five requests.

To verify those predictions, send this follow-up to **Pi 1**. Check the first failing assertion because a test can stop before it reaches the line a reviewer cited.

```text
As the writer, check the reviewers’ predictions in disposable copies of HEAD
outside the checkout. First confirm both test files pass. Then introduce
one fault per copy. Allow fallback on a Brave 403, set a cooldown on a Brave
403 without fallback, and remove the editor sort. Run the relevant new test
alone in each copy. Compare its first failing assertion with the prediction.
Cite the assertion line from the stack trace.
Remove your copies. Leave the checkout unchanged.
```

If a test unexpectedly passes, check the edit in the disposable copy. In the sample, `quotaError` rules out HTTP 403 before checking for quota messages. Changing only the later check can leave the original behaviour intact.

In **Bash** in the integrated checkout, check the citations against the numbered source, look for unexpected edits and rerun both files.

```bash
nl -ba tests/search.test.mjs
nl -ba tests/editor.test.mjs
git status --short
node --test tests/search.test.mjs tests/editor.test.mjs
```

Expect a clean checkout and **31 passing tests**. Check the socket order assertion in particular. Both a premature return on the closed socket and a successful retry can report `"reused"`. Listing the unrelated window first makes the test fail if the sort disappears. Check that each attempt pairs the right CLI with its socket and keeps the same file target.

## Coding prompts for all 25 skills

These are independent prompts for your own codebase. The events API, CLI and migration examples assume you have the corresponding code or fixtures. Paste the command and request together in a **Pi writer**. Use a writer for `handoff` too, so Pi can run Git to verify the branch and pending files. For work that should stay on your machine, add “keep this local”. For a patch you want to inspect before committing, add “leave it uncommitted”.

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
| `/skill:challenge` | Can an ID repeat across two `GET /events` pages with offset pagination and timestamp-only sorting? Keep the same rows and timestamps for both requests. No inserts, updates or deletes. Show two legal tie orders, the offsets, page sizes and IDs returned. Distinguish a possible ordering from one you actually observed. |

### Plan the change

| Command | Request |
| --- | --- |
| `/skill:solve` | Older clients can only send page numbers. Find a reversible way to introduce cursors and tell me how to detect skipped events. |
| `/skill:prototype` | Use a disposable SQLite database to check whether a composite index removes the sort. Show both query plans. Leave project files alone. |
| `/skill:spec` | Draft a contract for a stable feed ordered by timestamp and ID. Include equal timestamps, an invalid cursor and an empty final page. |
| `/skill:tickets` | Split cursor pagination for GET /events into local tickets for the SQL query, HTTP handler and client. Sort by timestamp and ID. Cover tied timestamps, invalid cursors and the last page. Include dependencies and acceptance tests. Keep the tracker unchanged. |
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
| `/skill:handoff` | Prepare a handoff for the next Pi tab. Check Git status, record the branch and full commit ID, list pending files, and give the exact failing command and the first unverified assumption. Keep the handoff in this reply. |
| `/skill:reflect` | Look back at the escaped pagination bug. Which test passed despite the missing ID? Propose one regression check that would have caught it. |

## Keep a large failure log out of the conversation

Use a **writer** with Code Mode. For example, capture a Node test run in Bash from the `harness` checkout.

```bash
node --test --test-reporter=tap tests/search.test.mjs tests/editor.test.mjs > /tmp/harness.tap 2>&1
```

For a quick check, use the [README prompt](../README.md#code-mode) with `/tmp/harness.tap`. For repeatable results, give **Pi** the script below. It checks the same flat Node TAP format on every run. Only the summary leaves Code Mode.

```text
Run this JavaScript unchanged in one Code Mode call. Return only its JSON.

const path = "/tmp/harness.tap"
const incomplete = reason => ({ status: "Incomplete report", reason })
const lines = []
for (let offset = 1; ; ) {
  const chunk = await tools.read({ path, offset })
  if (typeof chunk !== "string") return incomplete("Could not read text")
  const more = chunk.match(/\r?\n\r?\n\[[^\n]*Use offset=(\d+) to continue\.\]\s*$/)
  if (!more) {
    lines.push(...chunk.split(/\r?\n/))
    break
  }
  const part = chunk.slice(0, more.index).split(/\r?\n/)
  if (offset + part.length !== Number(more[1])) return incomplete("Gap between chunks")
  lines.push(...part)
  offset += part.length
}

if (lines.at(-1) !== "") return incomplete("Unfinished final line")
while (lines.at(-1) === "") lines.pop()
if (!/^# duration_ms \d+(\.\d+)?$/.test(lines.at(-1))) return incomplete("Missing final duration")
const text = lines.join("\n")
const results = [...text.matchAll(/^(ok|not ok) (\d+) - (.+)$/gm)]
const n = results.length
if (!n || results.some((r, i) => Number(r[2]) !== i + 1)) return incomplete("Result numbering")
const failures = []
for (const [i, result] of results.entries()) {
  if (result[1] === "ok") continue
  const block = text.slice(result.index, results[i + 1]?.index)
  const stack = block.split("\n  stack:")[1] ?? ""
  const frame = stack.match(/(?:file:\/\/|[ (])(\/.+:\d+):\d+\)?$/m)
  failures.push({ name: result[3], frame: frame?.[1] ?? null })
}
const fail = failures.length
const pass = n - fail
const summary = lines.filter(line => /^(\d+\.\.|# (tests|pass|fail|duration_ms)\b)/.test(line))
const expected = ["1.." + n, "# tests " + n, "# pass " + pass, "# fail " + fail, lines.at(-1)]
if (summary.length !== expected.length) return incomplete("Missing or duplicate plan or summary field")
if (expected.some((line, i) => summary[i] !== line)) return incomplete("Inconsistent plan or counts")
return { status: "Complete", pass, fail, failures }
```

After integration, expect **31 passes**. For a failing test, `frame` gives the file and line from the stack, including paths such as `src/(orders)/page.test.mjs:6`. If the stack has no file location, `frame` is `null`. The test totals still count.

In Bash, make three copies to simulate interruptions at different points.

```bash
sed '/^# pass /,$d' /tmp/harness.tap > /tmp/partial.tap
sed '/^# duration_ms /,$d' /tmp/harness.tap > /tmp/no-duration.tap
head -c -2 /tmp/harness.tap > /tmp/cut-duration.tap
```

Repeat the script for each copy, changing only `path`. All three should return **Incomplete report**.

- `/tmp/partial.tap` still has all 31 results and the plan. The pass and fail counts are missing.
- `/tmp/no-duration.tap` has matching counts. Only the final `# duration_ms` line is missing. The indented `duration_ms` values belong to individual tests.
- `/tmp/cut-duration.tap` loses the last digit and the newline. The remaining digits can still look like a valid duration. Node ends the line with a newline, so the script checks for it before discarding blank lines.

These checks apply to the Node reports in this walkthrough. For a different CI log, [copy it into the sandbox](guide.md#shortcuts) and tell Pi what marks a completed run. Use Pi’s `tools.read` to inspect files in Code Mode. Importing Node’s `node:fs` inside the script fails.
