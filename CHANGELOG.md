# Release notes

## v0.1.18 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.18/Pi-WezTerm-Windows.zip) and extract the whole folder. Run **Install.cmd** for Pi and Windows together or **Install-Terminal.cmd** for Windows alone.

- When you [resume the same Tintin reviewers](docs/coding-examples.md#ask-for-two-independent-reviews), `piw activity` shows the new results and timing under the follow-up request. The first round keeps its own timing.
- After you close a tab or pane, WezTerm rechecks the [saved layout](docs/guide.md#daily-use-and-recovery) after two seconds, even when the window is idle. The status bar skips a refresh if a tab disappears while it reads the panes.
- Pi’s writer instructions now tell it to keep Git hooks enabled, fix failed checks and retry the commit or push.

## v0.1.17 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.17/Pi-WezTerm-Windows.zip) and extract the whole folder. Run **Install.cmd** for Pi and Windows together or **Install-Terminal.cmd** for Windows alone.

- The stock Tintin reviewer now honours the foreground or background setting on each Agent call. Customised reviewer files are preserved.
- `piw activity` keeps late results with the request that launched the reviewers, even if you send follow-ups while they work. Results leave the report with their original request after five newer requests.
- The [independent review walkthrough](docs/coding-examples.md#ask-for-two-independent-reviews) shows how to check running reviewers and find their timing after they finish.

## v0.1.16 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.16/Pi-WezTerm-Windows.zip) and extract the whole folder. Run **Install.cmd** for Pi and Windows together or **Install-Terminal.cmd** for Windows alone.

- `piw activity` now shows whether completed Tintin reviews overlapped, ran sequentially or lacked reliable timing data.
- The [independent review example](docs/coding-examples.md#ask-for-two-independent-reviews) asks Pi to launch both reviewers together in the background. Each reviewer checks the revision with `piw_diff` and finds the relevant assertions independently.
- Pi’s writer guidance and the [coding examples](docs/coding-examples.md#make-two-changes-in-parallel) now ask writers to check the current Git state and verify line references after editing.

## v0.1.15 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.15/Pi-WezTerm-Windows.zip) and extract the whole folder. Run **Install.cmd** for Pi and Windows together or **Install-Terminal.cmd** for Windows alone.

- The [independent review example](docs/coding-examples.md#ask-for-two-independent-reviews) has the writer resolve both commit IDs with Git and each Tintin reviewer check them with `piw_diff`.
- The [Windows guide](docs/windows-terminal.md#save-a-layout) explains how to reopen a mixed layout without duplicating Windows tabs.
- The workspace test now isolates Git discovery when the temporary folder is inside another checkout.

## v0.1.14 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.14/Pi-WezTerm-Windows.zip) and extract the whole folder. Run **Install.cmd** for Pi and Windows together or **Install-Terminal.cmd** for Windows alone.

- `piw host` keeps the caller’s Windows folder even when its name contains square brackets. This works for both the first window and a new tab.
- Automatic recovery skips a tab if its numbered Pi session has a missing or invalid folder record. Opening a [named layout](docs/windows-terminal.md#save-a-layout) checks every session before adding any tabs.
- The [coding walkthrough](docs/coding-examples.md#try-this-repository) distinguishes Jev’s routing request from a Radius web search when Brave returns HTTP 429 or 403.

## v0.1.13 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.13/Pi-WezTerm-Windows.zip) and extract the whole folder. Run **Install.cmd** for Pi and Windows together or **Install-Terminal.cmd** for Windows alone.

- [Use PowerShell on Windows](docs/windows-terminal.md) with **Install-Terminal.cmd**. Check the host with `piw doctor -HostOnly` and add Pi later with `piw enable-pi`.
- `piw resume` brings back the saved Windows tabs independently. Opening a fresh tab and splitting it preserves the previous group. Save reusable layouts with **Ctrl+Alt+L**.
- Find open tabs with **Ctrl+Alt+B** and recent Windows folders with **Ctrl+Alt+F**. Configure startup, appearance and shortcuts with `piw preferences`. Explorer integration is opt-in.
- Open local folders and file positions in VS Code from PowerShell. Pi and Bash retain their sandbox editor connection.
- `piw sessions` shows each checkout’s branch and current Git changes alongside its mode and claims.
- The [quick start](README.md#quick-start) and [coding examples](docs/coding-examples.md) show where commands run, which panes can edit files and how to check independent reviews.

## v0.1.12 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.12/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- The coordinator instructions now ask Pi to check the requested worker count and look for duplicate assignments before dispatching parallel Tintin calls.
- The [independent review walkthrough](docs/coding-examples.md#ask-for-two-independent-reviews) assigns both Brave 403 faults to one reviewer and the editor sort to another. It shows how to verify the assignment count with `piw activity` and check each prediction in a disposable copy.
- The [Code Mode script](docs/coding-examples.md#keep-a-large-failure-log-out-of-the-conversation) now preserves failure locations in paths with parentheses, such as `src/(orders)/page.test.mjs:6`. Regression tests cover these paths and reports with no stack trace.

## v0.1.11 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.11/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- The [Code Mode script](docs/coding-examples.md#keep-a-large-failure-log-out-of-the-conversation) now detects a report cut midway through the final duration, even when the remaining digits look valid. It also rejects duplicate plans and conflicting summary counts.
- The script handles Windows line endings across chunk boundaries. A new example shows how to reproduce a cut through the last line, and the release tests cover these cases.
- The [README walkthrough](README.md#code-mode) asks Pi to return JSON, distinguish the final duration from individual test timings and find the failing line even when the report is saved outside the project.

## v0.1.10 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.10/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- The [independent review walkthrough](docs/coding-examples.md#ask-for-two-independent-reviews) gives two read-only Tintin reviewers three specific faults. Each reviewer predicts the first failing assertion in the new test. The writer checks those predictions in disposable copies.
- The [Code Mode guide](docs/coding-examples.md#keep-a-large-failure-log-out-of-the-conversation) includes a reusable script for flat Node TAP reports. It reads large files in chunks and withholds totals if a result, count or final duration is missing. Two examples show how to reproduce interrupted runs.
- The [README prompt](README.md#code-mode) distinguishes the failed assertion from the test declaration. A regression test runs the guide’s script against complete, truncated and inconsistent reports.

## v0.1.9 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.9/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- The [Code Mode example](README.md#code-mode) asks Pi to check Node’s final test counts and duration against the TAP plan. For a failure, Pi follows the stack trace to the assertion. In the pagination example the test starts on line 5 and fails on line 6.
- The [coding guide](docs/coding-examples.md#keep-a-large-failure-log-out-of-the-conversation) shows how to simulate an interrupted run. All 31 test results remain in the copy, but the missing summary tells Pi the report is incomplete.
- The [model routing guide](README.md#how-pi-picks-a-model) explains how to inspect Jev and chat model usage with `/session` and what to expect when you run `/compact` in a short conversation.

## v0.1.8 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.8/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- **Review current files** tabs skip MCP startup. This removes the warning about unreachable tools and keeps the five inspection tools available. Writer tabs retain MCP and Code Mode.
- The [README](README.md#how-pi-picks-a-model) walks through Jev’s model choice, Radius, Code Mode and search routing. The Microsoft Learn example now calls the MCP tool directly. The Daily Skills prompts leave edits uncommitted for review.
- The [independent review walkthrough](docs/coding-examples.md#ask-for-two-independent-reviews) shows how to check two Tintin reviewers’ predictions. The writer introduces one fault per disposable copy and checks the first failing assertion against the stack trace.
- The [pagination challenge](docs/coding-examples.md#design-an-api) keeps the data fixed across requests so you can isolate the effect of tied timestamps.

## v0.1.7 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.7/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- The stock Tintin reviewer now skips MCP startup. This keeps Code Mode out of reviews from the first turn, even when an MCP server enables it for the writer. Customised reviewer files keep their existing settings.
- The [parallel coding example](docs/coding-examples.md#make-two-changes-in-parallel) lists the unrelated VS Code window first. The test now catches a missing sort and checks the executable, socket and file arguments on both attempts.
- The [independent review example](docs/coding-examples.md#ask-for-two-independent-reviews) asks both reviewers to verify the same base commit and HEAD with `piw_diff` before citing the assertions they checked.
- A local MCP test server exercises startup with real Pi and Tintin sessions. The test checks that writers retain Code Mode and reviewers have only their five inspection tools on every turn.

## v0.1.6 — 2026-12-18

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.6/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- The stock Tintin reviewer can use only `read`, `grep`, `find`, `ls` and `piw_diff`. The writer runs tests and experiments. Customised reviewer files keep their existing tool settings.
- `piw_diff` shows the current commit and accepts an annotated tag’s object ID as a comparison base. Both reviewers can inspect the same changes without Bash.
- The [independent review walkthrough](docs/coding-examples.md#ask-for-two-independent-reviews) shows how to check citations against numbered source and verify the order in which VS Code sockets were tried.
- Regression tests cover the reviewer’s actual tool list, returned and thrown HTTP 403 errors from Brave and Radius, and the executable, socket and file arguments used when retrying a closed VS Code window.

## v0.1.5 — 2026-12-17

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.5/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- `piw sessions NAME` now recognises a repository cloned into `/work` after Pi 1 starts. It keeps the `shared` warning if two writers were already using the folder. Session history and claims stay intact.
- [Fix a failing test](README.md#fix-a-failing-test), then follow the [coding examples](docs/coding-examples.md) to work in two Git worktrees, combine the changes and request two independent Tintin reviews. The walkthrough shows which branch and files to expect in each tab.
- Try coding prompts for all 25 Daily Skills and use Code Mode to summarise a test log with `tools.read`.

## v0.1.4 — 2026-12-17

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.4/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**.

- The `why` check now treats “isn’t documented” and “is not documented” alike. It still requires evidence that the original reason is unknown, along with references to midnight batching and the later change in contention.
- Regression tests cover straight and typographic apostrophes, line breaks, and answers that use an unrelated contraction. All 25 live prompts are unchanged.

## v0.1.3 — 2026-12-17

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.3/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**. Start a fresh Pi process to load the changes.

- `team` and `review` see line numbers on source excerpts, including partial reads. Pi checks each location against the source when combining Tintin findings.
- `improve` gets a calculated comparison for [labelled timing runs](docs/guide.md#daily-skills-in-every-pi-session). The launcher subtracts the two arithmetic means before rounding to two decimal places. Pi still checks the result against the workload and acceptance criteria.

## v0.1.2 — 2026-12-17

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.2/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**. Start a new Pi process for updated routing and skill guidance.

- Jev skips `recursive/flint` in automatic and pinned routes. If Radius offers Flint, you can still select it manually using `/model`.
- Pi’s `improve` guidance distinguishes arithmetic means from medians. It asks for the timing difference before rounding and checks the result against the original threshold.
- The skill checks treat straight and typographic apostrophes alike. The timing exercise now verifies the reported improvement against the supplied runs.
- Run the [live examples](docs/guide.md#updates-and-checks) with `--single-attempt` to stop a written exercise at its first timeout. Normal sessions retain their recovery settings.

## v0.1.1 — 2026-12-17

[Download the Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.1/Pi-WezTerm-Windows.zip), extract it and run **Install.cmd**. Restart idle Pi sessions to load the updated router and instructions.

- When Pi reports a model timeout, Jev avoids that model for one minute in the session.
- The live skill tests can retry a stalled written answer once with a different model. They preserve prior context, keep the incomplete attempt for inspection and never replay a tool-using task.
- Pi’s `solve` guidance calls for a small, reversible trial with an explicit failure condition. The `guide` and `challenge` instructions emphasise waiting for the user and showing a concrete sequence.
- The checks recognise a request for confirmation phrased as an instruction, a repeated result shown across two pages and numbered survey questions under role headings. They also recognise explicit page coverage and open questions about filters that match no IDs.

[How the live checks work](docs/guide.md#updates-and-checks)

## v0.1.0 — 2026-12-17

First public Windows release of Pi WezTerm. [Download the installer ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.0/Pi-WezTerm-Windows.zip) and extract it before running **Install.cmd**.

### The workspace

- Mix Windows PowerShell, sandbox Bash and Pi tabs in one WezTerm window. The project picker creates a local Docker Sandbox for each project.
- Start another writer in a separate Git worktree or open a review session on pending edits. Reconnect to running Pi sessions and restore saved conversations after a restart.
- Open a guest folder or file at a specific line in VS Code over Remote SSH. Copy Windows files and screenshots into the guest from the clipboard.

### Pi inside the sandbox

- Route requests through Radius and Jev. The status bar reports the selected model, and Code Mode can filter tool results before they enter the conversation.
- Use 25 Trakflow Daily Skills, Tintin implementers and reviewers, and project runtimes managed by mise.
- Query Microsoft Learn and Radius through MCP. Brave Search, read-only GitHub MCP and authenticated GitHub CLI access are optional.

### Installation and upgrades

- Windows PowerShell 5.1 now waits for shell tools to finish reporting their versions, preventing intermittent installation failures.
- Run `piw version` for the launcher release and `piw doctor` for the host checks. The launcher, WezTerm and Pi have independent versions.
- Existing users can run the new installer over their current setup. Keep [backups](docs/guide.md#back-up-and-restore-a-project) of important projects.

The local sandbox stops when Windows powers off. Recovery uses saved files and history. Unsent text and unfinished operations can be lost.
