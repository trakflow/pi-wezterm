# Pi WezTerm for Windows

**Use PowerShell on Windows and run [Pi](https://pi.dev/) in a local Linux sandbox, side by side in [WezTerm](https://wezterm.org/).** Keep a Windows repository, a test runner and several Pi projects open in one window. Reopen the folders and conversations you need after a restart.

[Quick start](#quick-start) · [Windows terminal](docs/windows-terminal.md) · [Coding examples](docs/coding-examples.md) · [Shortcuts](#keyboard-shortcuts) · [Recovery](#pick-up-where-you-left-off) · [Field guide](docs/guide.md) · [Changes](CHANGELOG.md)

## The mission

Move between projects without losing your place. Keep each Pi checkout, toolchain and conversation together, and give local Windows work the same keyboard controls and layout recovery.

## Quick start

On **Windows 11 x64**, with WinGet available, extract the entire distribution. Choose one installer. Both preserve personal WezTerm and PowerShell profiles.

| I want to… | Run | Then open a new Windows terminal |
| --- | --- | --- |
| Work in local Windows folders | **Install-Terminal.cmd** | Run `piw doctor -HostOnly`, then `piw host` from a folder you use |
| Use Pi and Windows together | **Install.cmd** | Run `piw login` if Docker needs sign-in, then `piw doctor` and `piw open` |

[Download the latest published ZIP](https://github.com/trakflow/pi-wezterm/releases/latest/download/Pi-WezTerm-Windows.zip) · [Check the download](docs/windows-terminal.md#check-the-download) · [Installation and virtualization](docs/guide.md#install)

**Upgrading?** Extract the new ZIP and rerun the installer for the setup you want. If you already use Pi, choose **Install.cmd**. Restart the managed window and run `piw version` to check the launcher. `piw upgrade` updates dependencies only.

### A Windows terminal for everyday work

The Windows installer sets up WezTerm, PowerShell 7, Git, Starship, zoxide and fzf. It skips the sandbox CLI, hypervisor checks and Linux downloads. No model account is required. Run `piw enable-pi` whenever you want to add sandbox support.

In an existing **Windows Git checkout**, run `piw host`. Check the **WINDOWS** label. Run `git status --short --branch`, press **Ctrl+Alt+→** and run `git diff` in the second PowerShell pane. Use **Ctrl+Shift+Z** to zoom the diff and **Ctrl+Alt+E** to open the local folder in VS Code.

![Illustrated Windows tab with two local PowerShell panes for status and diff](docs/windows-panes.svg)

Use **Ctrl+Alt+B** to find an open tab, **Ctrl+Alt+F** for recent Windows folders and **Ctrl+Alt+L** to save this layout. [Set your preferred startup, enable Explorer integration or customise the keys](docs/windows-terminal.md#preferences).

### Your first Pi project

For local Pi projects you also need hardware virtualization, Windows Hypervisor Platform, a Docker account with access to [local Sandboxes](https://docs.docker.com/sandboxes-cli/install/) and a [Radius inference key](https://radius.earendil.com/o/-/api-keys). Choose **Create project** in `piw open`, name it `pager` and enter the key at the hidden prompt. Pi opens in an empty `/work` directory. The launcher installs Node and Pi inside the sandbox.

> **Where commands run matters.** PowerShell can change your real Windows files. Pi and Bash run as **root in the chosen sandbox**, with no Windows workspace mounted. Radius receives model requests and can charge for them. Windows protects the shared key for this user. New projects reuse it unless you choose a [separate key](docs/guide.md#one-key-for-jev-and-chat).

| Focused pane | **Ctrl+Shift+T** or **+** | **Ctrl+Alt+→** | **Ctrl+Alt+E** |
| --- | --- | --- | --- |
| Windows PowerShell | Another PowerShell tab | Local PowerShell split | Local VS Code folder |
| Pi writer | Another writer | Bash in that checkout | Remote checkout |
| Sandbox Bash | Another Bash tab | Bash in the current folder | Remote folder |
| Pi review | A new writer | Writable Bash | Remote folder |

A reviewer has inspection tools only. A shell, editor or writer you open from that tab can still change files. **Ctrl+Alt+H** always opens Windows PowerShell. Use **Ctrl+Shift+O** to change projects.

**Already have code?** [Clone it into the sandbox](docs/coding-examples.md#use-your-own-repository) or [try this repository’s search and editor tests](docs/coding-examples.md#try-this-repository).

## Fix a failing test

In a **new, empty project**, press **Ctrl+Alt+→** in Pi. A Bash pane opens on the right. Paste this example there. It uses Node’s built-in test runner and needs no packages.

```bash
cat > page.mjs <<'JS'
export function page(items, number, size) {
  const start = number * size
  return items.slice(start, start + size)
}
JS

cat > page.test.mjs <<'JS'
import test from 'node:test'
import assert from 'node:assert/strict'
import { page } from './page.mjs'

test('page 1 starts with the first item', () => {
  assert.deepEqual(page([10, 20, 30], 1, 2), [10, 20])
})
JS

node --test page.test.mjs
```

The test fails. Page 1 returns `[30]` instead of `[10, 20]`. Click back into the **Pi pane** and give it this task.

```text
Fix page.mjs so page numbers start at 1. Keep the existing assertion.
Add tests for the last partial page and a page past the end.
Run node --test page.test.mjs. Use nl -ba page.mjs after editing and
cite the line with the corrected calculation.
Leave the edits uncommitted and keep this local.
```

Run `node --test page.test.mjs` again in **Bash**. With the same input, pages 1, 2 and 3 should return `[10, 20]`, `[30]` and `[]`. **Ctrl+click** the file reference in Pi to inspect the fix, or press **Ctrl+Alt+E** to [open the folder in VS Code](docs/guide.md#open-the-project-in-vs-code-on-windows).

## Pick up where you left off

| What you want back | How to reopen it |
| --- | --- |
| Just the Windows tabs | `piw resume` restores saved Windows folders, splits and focus without attaching Pi. With no saved layout on a cold start it opens PowerShell. |
| The last mixed window | With the window closed, run `piw open` and choose **Restore last tabs**. |
| A named setup | **Ctrl+Alt+L** opens saved layouts. Choose **Save current window** to make one. |
| A running Pi conversation | In that project press **Ctrl+Alt+P**. Closing a Pi tab detaches the client. Type `/quit` in Pi to stop the process. |
| Project files from a backup | Follow the [backup and restore procedure](docs/guide.md#back-up-and-restore-a-project). `piw restore` imports an archive. |

Close the **whole window** to preserve its layout. The launcher starts new shells and never replays your commands. After a restart, enabled project shortcuts can reconnect at sign-in. Pi can reload a saved conversation. Work pauses while the computer is off, and unsent drafts or running commands can be lost.

[Change the default start action](docs/windows-terminal.md#preferences) · [How recovery works](docs/guide.md#daily-use-and-recovery) · [Troubleshooting](docs/windows-terminal.md#troubleshooting)

## Why this setup is bespoke

### Two writers or a reviewer

![Illustrated sandbox tab with Pi, its routed model and Bash checking the same checkout](docs/pi-panes.svg)

Suppose you’re fixing pagination while a second session adds a CSV writer. The choice of tab determines which files Pi sees.

| Open from the current checkout | What the new session sees |
| --- | --- |
| **Ctrl+Alt+N** for another writer | A separate Git branch and worktree starting at the current commit. Uncommitted edits stay in the original checkout |
| **Ctrl+Alt+P** → **Review current files** | The current files, including pending changes. Pi can inspect the diff and cite lines. Editing, shell commands and delegation are disabled in this tab |
| **Ctrl+Alt+→** for a Bash split | A shell where you can run `pwd`, `git status --short` and the tests yourself |

Make the first Git commit before opening a second writer. Outside Git, writers share the folder. Worktrees in one sandbox also share ports, databases and credentials. [Try two independent changes](docs/coding-examples.md#make-two-changes-in-parallel) · [Worktrees and review tabs](docs/guide.md#two-writers-or-a-shared-review)

**mise** pins the runtimes used by your project and its workers. [Python and .NET in one checkout](docs/guide.md#python-and-net-in-one-checkout)

### Your Windows editor on the live checkout

**Ctrl+Alt+E** opens the focused folder. Windows uses the local VS Code installation. Pi and sandbox Bash use Remote SSH and reuse a connected project window. In a shell, change folders first and wait for the prompt. **Ctrl+click** a file path such as `src/parser.ts:42:7` in Pi or `src\parser.ts:42:7` in PowerShell to jump to the line and column. A web URL opens in your browser.

Select text in Pi to copy it to Windows. Right-click to paste. For a screenshot of a broken layout or a failing JSON fixture, copy the image or file in Windows and press **Ctrl+Alt+V** in a sandbox tab. The launcher transfers it to `/root/piw-inbox` and pastes the Linux path.

The [terminal configuration](app/appearance.lua) pairs Nightfox with 19 pt JetBrains Mono, a steady bar cursor and 6 px of padding. PowerShell and Bash get Starship prompts, zoxide for jumping between folders and fzf for fuzzy searches.

## How Pi picks a model

Pi starts in **`jev/auto`**. On a disposable copy of the failing example, ask “Why does page 1 return `[30]`?” and then “Redesign pagination so concurrent inserts can’t skip items.” The second request can change the API and tests. Jev can pick a different model for each request or keep the same one.

[**Radius**](https://radius.earendil.com/) gives Pi access to multiple models through one account. Automatic routing needs **Jev** and at least two compatible chat models enabled. Jev’s decision and the selected model’s response use the same Radius key. Each call can incur charges.

1. **The [router](guest/router.js) builds a shortlist inside the sandbox.** It checks the Radius catalogue, estimates how much conversation history must fit and leaves room for the answer. If you attach a screenshot, only models that accept images qualify. Automatic routing skips `recursive/flint`. On a retry, it sets aside a model that timed out or hit a rate limit for one minute.
2. **Jev picks from that shortlist.** Jev is a classifier served by Radius. The router asks it to choose the most economical model capable of the task, favouring stronger reasoning for complex changes and continuity after tool calls. If the context and retry checks leave one model, the router skips the Jev call.
3. **The selected model does the work.** It receives Pi’s conversation context and can call tools. The WezTerm bar shows **Jev → model name**. Pi can route again after a tool call or on a retry. Tintin workers get their own routing decisions.

**What goes to Jev?** For model selection, the router sends up to 8,000 characters of your latest message, a size estimate, whether images are present and a few details such as the previous model and last tool name. It leaves out the images themselves, system instructions and raw tool results. Text you paste into the prompt can still reach Jev.

- **In Pi**, use `/model` to pick a model yourself or return to `jev/auto`. Use `/session` to see usage for Jev and the chat models. In a long conversation, `/compact` summarises older messages while keeping recent ones. If Pi says “Nothing to compact (session too small)”, you can keep working.
- **In PowerShell**, run `piw doctor pager` to list eligible models. The router refreshes the catalogue on the first automatic request and again on the next request after 24 hours. [Routing settings and retries](docs/guide.md#routing-and-code-mode)

## Code Mode

**Code Mode** is enabled alongside Pi’s regular tools. Describe the result you want in plain English. Pi can write and run a short JavaScript program that calls tools and filters the results inside the sandbox. A test run can produce thousands of lines while only the failures take up space in the model’s context.

Try it with the [pagination example](#fix-a-failing-test). In **sandbox Bash**, save Node’s test report in TAP format. The command writes the results to a file, so the terminal stays quiet even when a test fails.

```bash
node --test --test-reporter=tap page.test.mjs > /tmp/pager.tap 2>&1
```

Then ask the **Pi writer** in the same project.

```text
Use one Code Mode call to validate /tmp/pager.tap. No preview calls.
Inside the script, tools.read({path, offset}) returns text. Start at
line 1 and follow any “Use offset=N” notices. Keep all log text inside
the script. First check that the file ends with a newline. A cut through
the duration can leave a plausible number. Then ignore trailing blank lines.

Require numbered results 1 through N and exactly one matching 1..N plan.
Read summary fields only from lines starting with "# " in column one.
Check that # tests, # pass and # fail each appear once and match the results.
The last non-empty line must match /^# duration_ms \d+(\.\d+)?$/.
Ignore indented duration_ms: values. Those belong to individual tests.

Return only the script's JSON for this file as it is now.
If a check fails, return {status: "Incomplete report", reason}.
Otherwise return {status: "Complete", pass, fail, failures}. For each
failure return only {name, file, line}. Take file and line from the first
file:/// frame under "stack:", even outside the report directory. Skip
"location:" and "failureType:". Use null for a missing file or line.
```

Before the fix, expect one failure. In the original example the test starts on line 5 and the assertion fails on line 6. After the fix, rerun the Bash command to refresh the file and expect three passes.

For repeatable checks, use the [tested Code Mode script](docs/coding-examples.md#keep-a-large-failure-log-out-of-the-conversation) and change `path` to `"/tmp/pager.tap"`. The guide also shows how to cut a report short in three places.

## Connect your tools

**MCP (Model Context Protocol)** lets Pi call tools provided by other services. For example, Microsoft Learn can fetch documentation, and Code Mode can filter the results before they enter the conversation. Use a **Pi writer** for these requests. Review tabs and the default Tintin reviewers are limited to inspection tools.

Each project has its own connections, shared by its Pi tabs. Run the setup commands in **PowerShell**, replacing `pager` with your project name.

| Connection | How to enable it | What to ask Pi |
| --- | --- | --- |
| Microsoft Learn | Enabled by default | “Use Code Mode to call the Microsoft Learn MCP tool `microsoft_docs_search` for a C# example of cancelling an HTTP request. Cite the API docs. Skip `web_search`. If the MCP call fails, report the error.” |
| Radius web search | Uses the project’s Radius key. An admin must [enable web search](https://radius.earendil.com/o/-/web-search) for the organisation | “Use `web_search` with provider `radius` only to find the Node.js test reporter docs.” |
| Brave Search | `piw brave` tests and saves a shared key for new projects. Link an existing project with `piw mcp pager -Brave` | “Use `web_search` with provider `brave` only to find recent posts on testing cursor pagination.” |
| Read-only GitHub MCP | Run `piw mcp pager -GitHub` and enter a read-only token scoped to the repositories you need | “Use GitHub MCP to read issue 42 in OWNER/REPO and turn its acceptance criteria into test cases.” |

**Check a connection.** Run `piw mcp pager` to add missing presets and list connections. After changes, run `/reload` in each open Pi tab, then `/mcp` to inspect the tools. Try a lookup to verify access. For GitHub, substitute your repository and issue number.

### How Jev chooses a search provider

Choosing a search engine is separate from choosing the chat model. Ask Pi to “use `web_search` to find recent Node.js test runner changes and link the sources.” In the default `auto` mode, [`web_search`](guest/search.js) sends the query to Jev when both engines are available. Its instructions favour Radius for technical references and Brave for recent news or independent sources. With one available engine, Pi uses it directly.

On a recognised credit, quota or rate limit, automatic search can try the other engine once. Both can receive the query, so use public terms only. A 401 or 403 stops the search. Pinning the provider to `radius` or `brave` disables switching. Brave supplies search results only. If Radius inference is unavailable, Brave cannot keep the chat running.

**Git access is separate.** For Git and the GitHub CLI, run `piw github login` once on Windows and `piw github connect pager` for each sandbox that needs the account.

> [!NOTE]
> Every process in a connected sandbox can use the permissions you grant. Keep tokens out of prompts and project files. The [writer instructions](guest/pi-instructions.md) allow Pi to commit, merge and push requested changes. Say **“keep this local”** when you want the work to stay in the sandbox.

[MCP setup](docs/guide.md#mcp-connections-and-trakflow-daily-skills) · [Search, quotas and fallback](docs/guide.md#how-pi-searches) · [GitHub access](docs/guide.md#use-github-from-pi)

## Daily Skills

Describe a change in your own words and Pi can choose a [Trakflow Daily Skill](https://github.com/trakflow/daily-skills). To try three skills in sequence, start with the [failing example](#fix-a-failing-test) in a Git checkout. Commit the two original files locally before the fix so the review has a baseline. Send one prompt at a time in a Pi writer.

```text
/skill:debug Trace why page 1 skips the first two items. Reproduce it before fixing it. Leave the edits uncommitted and local.
/skill:tdd Make page 0 throw a RangeError. Show the failing test before fixing page.mjs. Leave all edits uncommitted and local.
/skill:review Check the pending diff for skipped or repeated items. Cite file and line. Leave the checkout unchanged.
```

| Coding task | Skills |
| --- | --- |
| Trace a request through an unfamiliar codebase | `what` · `why` · `how` · `teach` · `guide` |
| Decide how an API should behave | `grill` · `survey` · `map` · `compare` · `challenge` |
| Turn a design into implementable changes | `solve` · `prototype` · `spec` · `tickets` · `triage` |
| Implement, debug or optimise a change | `build` · `tdd` · `debug` · `refactor` · `improve` |
| Verify a patch, coordinate workers or hand off a branch | `prove` · `review` · `team` · `handoff` · `reflect` |

[Browse one coding prompt for each of the 25 skills](docs/coding-examples.md#coding-prompts-for-all-25-skills). The launcher checks for upstream changes daily. Run `piw skills pager` in PowerShell for an immediate refresh, then `/reload` in open Pi tabs.

**Tintin** lets a Pi writer delegate independent changes. Each implementer gets fresh context, a Git worktree and its own Jev routing. The coordinator reviews the commits, integrates them and runs the combined tests. Small fixes usually stay in one session. [See a two-reviewer example](docs/coding-examples.md#ask-for-two-independent-reviews)

Run these in **Windows PowerShell**, replacing `pager` with your project name. Use `piw open` if you forget it.

```powershell
piw open pager       # Focus the project
piw sessions pager   # See the folder, branch, clean/dirty state, mode and claims
piw activity pager   # See recent skills, tool calls and workers for Pi 1
```

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| **Ctrl+Alt+T** | Toggle the window or start it with your preference |
| **Ctrl+Alt+B** / **Ctrl+Alt+F** | Search open tabs / recent Windows folders |
| **Ctrl+Alt+L** | Save, open, replace or remove a named layout |
| **Ctrl+Shift+F** / **Ctrl+Shift+Space** | Search scrollback / Quick Select a path, hash or URL |
| **Ctrl+Shift+Z** / **Ctrl+Alt+Shift+Arrow** | Zoom or restore a pane / resize it |
| **Ctrl+Shift+O** | Find, open or create a project |
| **Ctrl+Alt+H** / **Ctrl+Shift+S** | Open PowerShell 7 on Windows / Bash in the current sandbox |
| **Ctrl+Shift+T** or **+** | Open another tab of the same kind. In Pi, start a new writer |
| **Ctrl+Alt+N** / **Ctrl+Alt+P** | Start a writer / pick a session or review current files |
| **Ctrl+Tab** / **Ctrl+Shift+Tab** | Go to the next / previous tab |
| **Ctrl+Shift+1** … **9** | Jump to a numbered tab |
| **Ctrl+Alt+R** / **Ctrl+Shift+W** | Rename / close the active tab |
| **Ctrl+Alt+→** / **Ctrl+Alt+↓** | Split the pane with a shell to the right / below |
| **Ctrl+Shift+Arrow** | Move between panes |
| **Ctrl+Alt+E** / **Ctrl+click** | Open the local or remote folder in VS Code / follow a file or URL |
| **Ctrl+V** or **right-click** | Paste text |
| **Ctrl+Alt+V** | Transfer files or a screenshot into the sandbox |
| **Ctrl+Alt+C** | Copy the last marked shell command’s output |
| **Ctrl+Alt+Space** / **F11** | Open the command palette / toggle full screen |

[Full keymap and mouse behaviour](docs/guide.md#shortcuts) · [Reading the tab bar](docs/guide.md#reading-the-tab-bar) · [VS Code setup](docs/guide.md#open-the-project-in-vs-code-on-windows)


## Keep it current

Run `piw version` to identify your launcher release and `piw doctor pager` to check a project. Pi and its packages check for updates on an idle launch after 24 hours. Active sessions stay running.

| What to update | Windows command or action |
| --- | --- |
| Pi, extensions, model catalogue and guest tools | `piw update pager` after quitting the project’s Pi sessions |
| WezTerm, Docker Sandboxes and shell tools | `piw upgrade` |
| The Pi WezTerm launcher itself | Extract the [latest release](https://github.com/trakflow/pi-wezterm/releases/latest) and rerun the installer for your chosen mode |

Run `piw help` for all commands. The [field guide](docs/guide.md) covers setup, credentials, recovery and maintenance. For development, see the [test commands](docs/guide.md#updates-and-checks) and [worktree design](docs/pi-session-worktrees.md).
