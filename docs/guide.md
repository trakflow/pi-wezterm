# Pi WezTerm field guide

[Home](../README.md) · [Coding examples](coding-examples.md) · [Installation](#install) · [Project tools](#project-tools-with-mise) · [Radius and Jev](#one-key-for-jev-and-chat) · [Skills and MCP](#mcp-connections-and-trakflow-daily-skills) · [Projects and recovery](#daily-use-and-recovery) · [Keyboard shortcuts](#shortcuts) · [Updates](#updates-and-checks)

Run `piw` for your preferred start action or `piw open` for the picker. One WezTerm window can hold Windows tabs and multiple projects. Each Pi project owns one named, local [Docker Sandbox](https://docs.docker.com/sandboxes-cli/usage/) with a private Linux filesystem. Pi, its extensions and all commands it runs execute as **root inside the guest**. The launcher mounts no Windows workspace, Docker Desktop socket or Windows home directory.

Model inference still uses the network. A local sandbox keeps execution on this machine. It cannot continue computing while Windows is off.

## Install

### Windows terminal only

On Windows 11 x64, extract the distribution and double-click **Install-Terminal.cmd**. Alternatively run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -TerminalOnly`. A first install uses WinGet for missing PowerShell 7 and Git. It skips Docker and guest tool downloads. Open a new terminal and run `piw doctor -HostOnly` and `piw host`. [Windows workflows, preferences and recovery](windows-terminal.md)

Run `piw enable-pi` later to install the remaining dependencies. Restart the managed window and continue at step 3 below. Existing files, projects and settings stay in place. Run `piw open` for the picker regardless of your preference.

### Full installation with Pi

1. Use Windows 11 x64 with hardware virtualization enabled, Windows PowerShell 5.1 and [WinGet](https://learn.microsoft.com/windows/package-manager/winget/). Docker Sandboxes requires Docker sign-in and access to local sandboxes. It has a standalone CLI. Docker Desktop, WSL, host Node and host Pi are unnecessary.
2. [Download the Windows release ZIP](https://github.com/trakflow/pi-wezterm/releases/latest/download/Pi-WezTerm-Windows.zip) and extract the entire folder. Double-click **Install.cmd**, or run the following from the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

3. If the installer reports that Windows Hypervisor Platform is disabled, run this once in **Windows PowerShell as administrator**, save your work and restart Windows. The installer never elevates or restarts the PC.

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All -NoRestart
```

4. In a **new, normal terminal**, sign in and create a project in the picker. Have your [Radius inference key](https://radius.earendil.com/o/-/api-keys) ready. If Docker asks for a network policy, Balanced is a reasonable starting point. See [Docker's Windows installation guide](https://docs.docker.com/ai/sandboxes/install/).

```powershell
piw login
piw doctor
piw open
```

Setup creates a mountless sandbox, configures its Radius proxy, installs the guest tools, checks the model catalog and opens Pi. When the guest lacks Node 24 or newer and npm, setup downloads the official Node 24 Linux x64 bundle from `nodejs.org`, checks its SHA-256 digest and installs it inside the sandbox. Allow a few minutes for the first image and packages. Setup shows the Node download progress, package versions and catalog check. If you open another Pi or Bash tab for the same project during setup, it waits until the first tab finishes installing. Pick the unfinished project again to finish an interrupted install. For another project, use `piw setup billing`. Profile names start with a letter and use up to 36 lowercase letters, digits or hyphens.

The installer adds `%LOCALAPPDATA%\PiWezTerm\app` to your user PATH. It uses WinGet for missing Docker.sbx, stable PowerShell 7 and Git. It verifies the WezTerm nightly ZIP against GitHub's SHA-256 digest and checks the bundled ConPTY files, build date and key bindings. It also caches verified Windows and Linux x64 releases of Starship, zoxide and fzf. `install.ps1 -Plan` previews the steps. After one online install, `-Offline` can reuse the shell cache and a compatible WezTerm build. Sandbox setup still needs network access.

## Project tools with mise

Setup installs [mise](https://mise.jdx.dev/) inside each x64 Linux sandbox. Pi, Tintin and the sandbox Bash shell use it for project tools such as Node, Python, uv and .NET. Pi keeps its own Node 24 runtime. Windows needs no project toolchain. Opening a checkout leaves its configuration inactive.

In the project's sandbox Bash tab, inspect the repository's tool definitions, lockfile, hooks, downloads and any scripts they reference. For a reviewed project with `mise.toml` and `mise.lock`, run these commands from the checkout.

```bash
mise trust --show
mise trust ./mise.toml
mise lock --check
mise install --locked
mise current
MISE_LOCKED=1 mise exec -- node --version
MISE_LOCKED=1 mise exec -- npm test
```

Use the project's actual config filename, package manager and test command. With no lockfile, `mise exec -- <command>` can install missing configured tools on first use. For a new project, pin versions in `mise.toml` and generate and review `mise.lock` with `mise lock`. Keep the project’s ordinary dependency lockfiles and a local Python virtual environment in each worktree. Leave secrets out of both mise files.

Managed Pi and Bash sessions set `MISE_PARANOID=config,env_files`. Each checkout needs its own trust decision and changed content requires review again. Pi writers and Tintin implementers can review and trust known files within the task. Read-only agents leave setup alone. The [agent guide](https://mise.jdx.dev/agents.html), [trust reference](https://mise.jdx.dev/cli/trust.html) and [lockfile guide](https://mise.jdx.dev/dev-tools/mise-lock.html) explain the underlying behaviour.

### Starting an application in an empty folder

Opening a Pi tab leaves an empty folder untouched. When you ask Pi to build a new project, the [writer instructions](../guest/pi-instructions.md) call for a local Git repository where permitted, a runtime pin in `mise.toml` and a reviewed `mise.lock`. Pi should commit the shared setup before splitting implementation work. A Tintin worktree starts from a commit, so it cannot see setup files left uncommitted in the parent.

Pi decides whether to use workers. For independent features the coordinator can own shared files and assign separate modules and tests. Each worker checks trust in its own checkout and runs the locked commands above. The coordinator repeats the checks after integration. For a new clone, follow the project's README and inspect the files before granting trust. [Checking the lock](https://mise.jdx.dev/dev-tools/mise-lock.html) verifies that it still matches the requested tools.

### A repository without mise files

Pi and Tintin check the repository’s native version files, manifests and CI instructions. When the installed tool fits, they can use it directly. When a required tool is absent or incompatible, writers can use [mise exec with a version](https://mise.jdx.dev/cli/exec.html) to fetch it in the sandbox. For example, in a checkout whose `global.json` requests SDK 10.0.405, run the following from the directory that contains that file.

```bash
mise exec dotnet@10.0.405 -- dotnet --version
mise exec dotnet@10.0.405 -- dotnet test accounts/Accounts.Tests/Accounts.Tests.csproj
```

Use the version and project path from your repository. The download stays in the sandbox’s tool cache. Repeat the prefix for each command in each worktree. For an ordinary feature, the guidance keeps tool selection local to the command. For a new project or a requested toolchain change, the coordinator can add the shared `mise.toml`, run `mise lock` and review both files before committing them.

### Python and .NET in one checkout

The sandbox keeps its system Python for launcher scripts. In a trusted, locked repository, use `MISE_LOCKED=1 mise exec -- python -c "import sys; print(sys.executable)"` to see the interpreter selected for the project. For an isolated Python environment, create `.venv` from that interpreter in the current checkout. Follow the repository’s dependency manager if it already creates one.

For .NET, check `MISE_LOCKED=1 mise exec -- dotnet --version` in the project directory. By default [mise shares the .NET SDK installation root](https://mise.jdx.dev/lang/dotnet.html). Keep the project’s `global.json` aligned with the SDK requested in `mise.toml` when exact selection matters. The launcher installs the Debian ICU runtime for globalization. The SDK and project dependencies download only when needed. On a sandbox created before this change, run `piw update NAME` after closing its Pi sessions to pick up the runtime library and scoped network rules.

Pi, Tintin and `piw shell` default `VSTEST_ARTIFACTS_BASE_DIRECTORY` to `/tmp` for [private VSTest session files](https://learn.microsoft.com/en-us/dotnet/core/compatibility/containers/11/vstest-artifacts-base-directory). This preserves coverage attachment handling in containers without `/run/user/0`. An existing nonempty setting takes precedence.

## One key for Jev and chat

[Radius is built into Pi](https://docs.pi.dev/latest/providers). Create an [inference-only API key](https://radius.earendil.com/docs/service-accounts.md) with an appropriate budget. Enter it once at the hidden prompt in `piw setup` or run `piw key` in Windows. The launcher checks Radius catalog access before saving the key. Future Pi WezTerm projects reuse it automatically, including projects created in the picker.

Windows PowerShell protects the shared copy with [current-user DPAPI](https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.dataprotectionscope) in `%LOCALAPPDATA%\PiWezTerm\radius.dpapi`. Processes running as your Windows user can decrypt it. Keep this file out of backups you intend to distribute. Every linked project can use the same Radius budget. Docker receives a separate scoped proxy binding for each project. Other Docker sandboxes get no access through this launcher.

| Windows command | Radius key behavior |
|---|---|
| `piw key` | Save or rotate the shared key and apply it to profiles explicitly linked to it |
| `piw setup client -PrivateKey` | Create a new project with its own key from the outset |
| `piw key client` | Give an existing project a separate key and exclude it from shared rotation |
| `piw key client -UseShared` | Link that project to the saved shared key |
| `piw key -UseShared` | Retry applying the saved key to linked projects without retyping it |
| `piw doctor client` | Check the project's key mode and Radius access without running inference |

**Private projects.** A failed or cancelled private-key prompt leaves the project in private mode. Choose **finish setup** to try again. Use `piw key NAME` to make a shared project private. This controls Radius only. If a rotation reports a project failure, fix its Docker connection and retry with `piw key -UseShared`. Check access before revoking the previous key in Radius.

* Radius serves [Jev as a decision model](https://radius.earendil.com/docs/decision-models.md). No separate TypeSafe credential or package is needed. Both decision calls and chat calls can incur charges.
* Owners and admins with an active membership or pay-as-you-go credit can add supported provider API keys on the [Providers page](https://radius.earendil.com/o/-/providers). See [BYOK formats and billing](https://radius.earendil.com/docs/byok.md). The harness also works with Radius-hosted models. Docker, Git and unrelated tool credentials stay separate.
* The launcher sends the key to `sbx secret set-custom` via standard input. The [Docker proxy](https://docs.docker.com/ai/sandboxes/configuration/credentials/) substitutes a sandbox-scoped placeholder for HTTPS requests to `radius.pi.dev` in the Authorization header. The guest sees the placeholder and can **use the key's permissions**. Keep the key scoped to inference. Do not paste real keys into a Pi conversation or sign in to Radius again inside the guest. Custom secrets are experimental. Review any global credentials or forwarding you already configured in Docker Sandboxes.

### Routing and Code Mode

When the sandbox proxy briefly loses DNS or returns a temporary gateway error, the router retries Jev’s model or search-provider decision. It makes at most five attempts within 45 seconds, with increasing delays and a little random variation so workers retry at different times. Cancellation, authentication failures, credit limits and HTTP 429 bypass this retry loop. These retries happen before dispatch and never repeat a chat, tool action or search. Persistent failures still need a working connection to `radius.pi.dev`.

The selected [Pi virtual model](https://docs.pi.dev/latest/virtual-models) is `jev/auto`. Before each request the router checks the available Radius targets. It estimates input size locally, reserves up to 4,096 output tokens and excludes models with a known context window too small for that estimate. When Pi requests a retry, the router can exclude the model that overflowed. A timeout, temporary outage or rate limit puts the affected model on a one-minute cooldown in that session. This changes the choices on a retry. The router never replays a command or starts a second chat by itself. If one eligible choice remains after these checks, the router selects it directly. Otherwise Jev chooses among the candidates. It sees a bounded excerpt of the latest user request, image presence and limited request metadata. The router omits tool outputs and system instructions from the classification. The answering model receives Pi's ordinary conversation context. Model switching can reduce prompt caching. Routing usage is recorded for `/session`.

**Automatic model discovery is on by default.** The router reads Pi's available Radius chat models for every decision. It excludes disabled entries, duplicates, virtual models and other providers. Jev also skips `recursive/flint` in both automatic and pinned routes because of repeated timeouts. You can still select it manually with `/model` when Radius offers it. If the conversation includes an image, including a screenshot from a tool, only models that accept image input qualify. Jev gets model IDs and the available input and output prices, context sizes, output limits and reasoning capabilities. More choices can increase the cost of the routing request. Use a Radius budget to control spend.

The first automatic request refreshes Pi's Radius catalog. The next request after 24 hours refreshes it again, even in a long-running tmux session. If a refresh fails, Pi's current snapshot remains available and the router retries on the first request after five minutes. New eligible models join automatically and removed models drop out on refresh. Run `piw doctor NAME` to see the current account list and image count without sending a prompt. Use `/reload` in Pi to refresh on the next automatic request.

**Optional fixed choices.** An existing `/root/.pi/agent/piw-routes.json` restricts routing to three roles. To use this mode, open `piw shell NAME` and save model IDs from `piw doctor NAME` in that file. The example shows the defaults for omitted roles. To return to automatic discovery, rename the file and run `/reload` in Pi.

```json
{
  "quick": "gpt-6-luna",
  "standard": "gpt-6.1-terra",
  "complex": "gpt-6.2-sol"
}
```

At least two distinct compatible chat models and `jev` must be enabled. On classification failure the request stops. Use `/model` for a manual choice. Each fresh harness launch selects `jev/auto` again. Native [Code Mode](https://docs.pi.dev/latest/codemode) is enabled with `--tools +codemode` alongside regular tools.

## MCP connections and Trakflow Daily Skills

New projects get four [Pi MCP](https://docs.pi.dev/latest/mcp) presets in `/root/.pi/agent/mcp.json`. They apply to every Pi tab in that sandbox. After upgrading an existing project, run `piw mcp NAME` in Windows to add missing entries and list the connections. Add the project name for another sandbox, for example `piw mcp reports`. Existing definitions, including disabled ones, are preserved. Use `/reload` in each already-open Pi conversation, then `/mcp` to inspect the tools.

| Connection | Default | What it can do |
|---|---|---|
| [Microsoft Learn](https://learn.microsoft.com/en-us/training/support/mcp-developer-reference) | On | Search and fetch Microsoft documentation and find code samples. Requires HTTPS to `learn.microsoft.com` |
| [Radius web search](https://radius.earendil.com/docs/web-search.md) | Configured with the project's Radius binding | Only `tools_webSearch_run` is exposed to Code Mode. An owner or admin must enable search on the [organisation page](https://radius.earendil.com/o/-/web-search). A connected server can still reject searches |
| [GitHub](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md) | Off until configured | Read-only remote MCP endpoint. Use a fine-grained, read-only personal access token restricted to the repositories you intend to share |
| [Brave](https://github.com/brave/brave-search-mcp-server) | Enabled for new projects after `piw brave` | Official server in the guest, limited to `brave_web_search`. Requires a Brave Search API key and uses the Brave account's quota |

Run `piw brave` in Windows to save a shared Brave key. A hidden prompt checks it with one real search for WezTerm, then saves it with current-user DPAPI. New projects reuse it. After replacing the shared Brave key, run `piw mcp NAME -Brave` for each existing project you want to link. Without a saved Brave key that command prompts for a project-only key. GitHub always prompts per project.

```powershell
piw brave
piw mcp billing -GitHub
piw mcp billing -Brave
```

The launcher binds each optional token to a single sandbox through the Docker proxy. GitHub uses the Authorization header at `api.githubcopilot.com`. Brave uses X-Subscription-Token at `api.search.brave.com`. Pi's configuration contains placeholders. The optional keys stay separate from the shared Radius key. Every process in the sandbox can use the permissions of its bindings. Tool visibility and GitHub's read-only endpoint do not reduce the underlying token's permissions. Keep credentials out of prompts and project files. A server listing checks discovery. Verify access with a read or a search before relying on it.

### How Pi searches

For public queries the [web_search tool](../guest/search.js) asks Jev to choose between configured engines. Technical references favour Radius Fast and recent news favours Brave. Jev sees the search query for this decision. It makes a separate decision about the chat model. If only one search engine is configured, the tool skips the search decision.

* **Automatic search** uses the callable MCP tools. It tries the other available engine once on a recognised credit, quota or rate-limit error and skips the limited engine for a minute. Explicit provider pins bypass this pause. Both attempts can see the public query. The result identifies the provider and any fallback. Authentication, permission and unknown errors stop the search.
* **Pinned search** stays on one engine. Ask Pi to “use web_search with provider radius only” if the query must stay on Radius. The organisation’s Radius zero-retention setting does not extend to Brave. Keep private data out of web queries.
* **Both engines limited** means the tool reports a search failure. It cannot supply live sources. If the Radius account also blocks inference, Jev and the answering models stop until access returns. Brave supplies search results only. [Brave documents its 402 and 429 responses](https://api-dashboard.search.brave.com/documentation/guides/rate-limiting).

After upgrading, exit each running Pi with `/quit` and reopen it to pick up the new extension. Run `/reload` after changing MCP configuration in a running session.

### Daily Skills in every Pi session

Setup installs [Trakflow Daily Skills](https://github.com/trakflow/daily-skills) in `/root/.pi/agent/skills/daily-skills`. The launcher checks the default branch again on the first attachment after 24 hours. Use `piw skills NAME` for an immediate refresh, even with live sessions. `piw update NAME` also checks for updates. Use `/reload` in each running Pi tab. `piw doctor NAME` reports the source revision and skill count. Run `piw skills-status NAME` to compare the installed revision against GitHub, inspect missing or modified skills and see when the last online refresh succeeded. That command leaves the skill installation untouched.

During a `team` or `review` turn, Pi sees numbered text from `read`. A partial read starting at line 42 keeps line 42. When combining Tintin reports, Pi is asked to verify each citation against the source. The numbers appear only in model context. The files and saved tool results stay unchanged.

For `improve`, give each timing series a label and use one unit throughout. For example, `Baseline: 12/10/11 ms. Batch: 9/8/10 ms.` gives means of 11.00 and 9.00 ms and a saving of 2.00 ms. The helper recognises slash-separated samples in ns, us, µs, ms or s. It subtracts before rounding. Pi still needs to check that the faster version does the same work and meets your target.

The [updater](../guest/skills.mjs) stages the skill Markdown and upstream notices, requires all 25 named skills and checks each file against a SHA-256 manifest before switching the managed link. Each attach checks the local files. A missing or changed managed skill triggers a fresh download even within the 24-hour window and even if the upstream revision is unchanged. It then removes only the previous launcher-managed link. Personal folders and links are preserved. If GitHub is unavailable, a first install can use the bundled 25 skills. Later download failures keep the working Git revision. Daily Skills can update independently of Pi and Tintin.

Describe the outcome in plain language. Pi chooses the skills. For two or more substantial features with separate files and independent checks, the coordinating writer now defaults to assigning implementation work to Tintin before coding. Each implementer works in its own Git worktree, tests its changes and returns a commit. The coordinator keeps shared files and records, checks the commits, integrates them in sequence and tests the combined result. Exploration and review are separate decisions.

Pi normally handles a small fix or closely coupled change itself. It can also work alone when isolation is unavailable or coordination would cost more than it saves. These are defaults. You can ask Pi to work alone or restrict what it delegates.

To see what happened, run `piw activity NAME` in Windows. It shows up to five requests from the latest saved conversation for Pi 1. Add `-PiSession 2` to inspect Pi 2. It shows expanded skill commands, successful Daily Skills reads, Tintin calls and recorded workers, and the first 16 tool names per request. It prints no prompts, tool arguments or responses and makes no model request. It counts only the parent’s direct `read` calls for skills. Shell access, worker reads and skills already in context can go unreported. Opening a skill does not establish that Pi followed its instructions. See [the Field Day delegation comparison](daily-skills-verification.md#field-day-with-optional-delegation-guidance) and [the Studio Desk experiment](daily-skills-verification.md#studio-desk-and-daily-skills-013).

For a request with at least two completed Tintin reviewers, **Reviewer timing** compares the recorded start and finish times. `overlapping` means at least two reviewer lifetimes overlapped. `sequential` means they ran one at a time. `unknown` means a timestamp was missing or invalid.

Background results stay with the request that launched the reviewers, even if you send more messages while they work. Once that request drops out of the five most recent requests, its results drop out too. If you ask the same reviewers to resume for another check, look under the follow-up request for the new results and timing.

Two foreground reviews can overlap. To let Pi continue working while reviewers run, ask for `run_in_background: true` on both Agent calls. The stock reviewer honours that choice. If you customised the role, check its `run_in_background` setting in `/agents`. A value in the role takes priority over the call.

For a failing test, use `/skill:debug` to isolate the cause. For a new behaviour, ask `/skill:tdd` to demonstrate the failure first. To check a patch against the public interface, ask `/skill:prove` to exercise the CLI or endpoint. [See coding prompts for all 25 skills](coding-examples.md#coding-prompts-for-all-25-skills).

### What Pi knows at startup

The launcher installs [shared instructions](../guest/pi-instructions.md) in `/root/.pi/agent/AGENTS.md` inside each sandbox. It refreshes the marked section on setup, attach, updates and agent or skill repair. Keep personal notes outside those markers. If another supported global context file already takes precedence, the launcher updates that file instead. Repository instructions stay untouched. Check the active path with `piw doctor NAME` and use `/reload` in running tabs after changes.

The coordinating writer has standing permission to commit, push and merge completed work within the task’s scope. It checks the diff, target branch, tests and repository rules first. It can open a PR and use auto-merge where supported. Git or `gh` needs write access. Required reviews and checks still apply. Ask for “review only” or “keep this local” to narrow a task. These are instructions for Pi. The launcher never pushes changes by itself. In a disposable sandbox, Pi fixed a failing test, committed, fast-forwarded `main` and pushed to a local bare Git repository without a follow-up prompt. A clean clone passed the test.

### Tintin subagents

[Pi Subagents by Tintin](https://github.com/tintinweb/pi-subagents) is installed once per sandbox from `npm:@tintinweb/pi-subagents`. On setup and attachment the launcher checks the package, adds missing roles and upgrades unmodified copies of the managed reviewer and implementer roles. It preserves personal edits. Use `piw agents NAME` to repair it and `/reload` in a running Pi conversation. Open `/agents` to see roles and settings. The normal daily package check picks up releases when no Pi sessions are running. To update immediately, exit every Pi process in the project, then run `piw update NAME`. An explicit package version pin is respected.

The defaults in `/root/.pi/agent/subagents.json` allow three background and two foreground workers per Pi session, keep history per parent and show model, cost and usage. Existing settings and edited role files are preserved. The active Pi pane reports the running count in WezTerm when space permits. Each role starts with a fresh context, access to the installed skills and `jev/auto`. Give it a task, file paths and acceptance criteria. Jev can choose the same model independently for several workers.

For Pi’s Bash tool in a linked Git worktree, the launcher puts that checkout’s `src/` directory (when present) and root first on `PYTHONPATH`. Each command gets its own setting. The `python` and `python3` commands restore that order even for `PYTHONPATH=.. python tests/runtests.py`. This keeps tests from picking up a parent checkout installed with `pip install -e .`. An absolute interpreter path bypasses the wrappers, and isolated Python ignores `PYTHONPATH`. To check a Django import, compare `python -c "import django; print(django.__file__)"` with `git rev-parse --show-toplevel`.

- Ask `/skill:team` to split a review across requirements, coding standards and regression risks. The stock `piw-reviewer` has `read`, `grep`, `find`, `ls` and `piw_diff`. Give it the base commit ID for committed changes. The stock reviewer skips MCP startup to keep Code Mode out of the review. The writer can use MCP and Code Mode to run tests and experiments. Reviewers share the sandbox and can read its files. Personalised role files keep their existing tool settings.
- Ask a `piw-implementer` to read the `tdd` skill and fix one issue in its Git worktree. Start from a Git repository with a commit. The coordinating writer reviews and integrates the resulting `pi-agent-*` branch, runs checks and handles publication. Uncommitted parent edits are outside the worktree.

In the WezTerm tests, two Tintin reviewers found separate problems and an implementer read `build` and `tdd` in its own worktree. A separate `team` request assigned three reviewers without naming Tintin. Each worker consumes Radius budget. The worker history survives an ordinary sandbox stop, but work in progress can be interrupted.

## Daily use and recovery

### Projects and Pi tabs

Press **Ctrl+Shift+O** to search projects, switch to an open Pi tab or choose **Create project**. Setup runs in that tab and attaches Pi there. Each project has its own sandbox, files, proxy bindings and sign-in setting. `piw pick` gives you a numbered list in Windows.

Press **Ctrl+Alt+N** in a sandbox to start another writer. **Ctrl+Shift+T** and **+** do the same from Pi. In Bash and PowerShell those last two open another shell. **Ctrl+Alt+R** names the tab. **Ctrl+Alt+P** switches or resumes sessions by name or number. Session numbers stay put when tabs move.

### Two writers or a shared review

| What you want | What to do |
|---|---|
| Make a separate change | Press **Ctrl+Alt+N** in a Git checkout. A new writer starts at the focused checkout’s committed `HEAD`, in a separate Git worktree. |
| Inspect uncommitted edits | Focus the writer’s tab or its Bash pane. Press **Ctrl+Alt+P** and choose **Review current files**. |
| Reopen an existing task | Pick it with **Ctrl+Alt+P**. Reconnect uses its saved directory and mode. |
| Check assignments | Run `piw sessions NAME` in Windows to see each session’s folder, mode, status and claims. |

Pi 1 starts in `/work`. The launcher reserves primary checkouts for the original work and puts new writers in `/piw-trees/pi-N` on branch `piw/pi-N`. It adds a suffix if the branch name is taken. Committed subfolders carry over. Uncommitted files, installed dependencies and ignored settings stay in the source checkout. New tasks from an existing task use that task’s current commit. To start two siblings, open both from the same base. A manually created linked worktree can be used directly by its first writer.

At `/work`, a single immediate Git repository is selected automatically. For multiple repositories, open Bash, change into the desired checkout and press **Ctrl+Alt+N**. Make the first commit before opening a second Git writer. Outside Git, a new session uses the shared folder. Existing conversations stay in their original directories. The status bar shows the branch and task or review mode when there is room.

Review sessions expose inspection tools and `piw_diff`. It shows Git status, tracked changes against `HEAD` and bounded previews of untracked text files. To review a finished branch, ask Pi to compare with a specific commit. The optional `base` accepts an unambiguous local commit or annotated tag hash of at least seven hexadecimal digits. A tag must resolve to a commit. The result compares that commit with the current files, including any pending edits. Before the first commit it shows staged and unstaged changes separately. It skips ignored files, symbolic links and binary previews. Review tabs exclude shell, edit, write, Code Mode and delegation tools. These limits apply to model tools. Every session still shares one root sandbox, network permissions, ports, databases and credentials. Use separate projects for different trust boundaries.

Writers receive coordination instructions and the `piw_claim` tool. Pi is instructed to claim records such as `ticket:42`, `spec:refunds` or `adr:17` before editing. One owner per key across the sandbox. The tool rejects duplicate claims, including simultaneous requests, and reserves the key through a restart. The coordinator releases claims after integration or handoff. Archiving a stopped session releases its claims and keeps its files, history and branch. Claims are cooperative. They cannot block direct file edits or update GitHub tickets automatically. See the [implementation and verification plan](pi-session-worktrees.md).

The writer can run `piw_integrate` to hold one lock across a target check, merge, tests and push. Competing writers in linked worktrees get a busy response. In a managed writer’s PATH, individual Git merge, push, pull, rebase, cherry-pick and revert commands and `gh pr create` or `gh pr merge` also take the lock. An independent clone, explicit binary path, Git alias or separate Bash tab can bypass this coordination. Run integration from the target repository and keep commands in the foreground. When a Bash step fails, the tool reports the exit status, a recovery ID and, for failures caught by the shell error trap, the script line. Verify the actual Git state before retrying.

Pi’s instructions tell the writer to keep Git hooks enabled, fix a failed check and retry the commit or push. This is guidance. Use protected branches and required checks on the remote for rules that need enforcement.

On a fresh Pi process, a notice flags outstanding claims and interrupted or failed Tintin workers and integrations. Ask Pi to list them with `piw_recovery`, check the working tree, worker histories and remote, then resolve each verified ID. Resolving an entry neither repeats an operation nor releases a claim. In Windows, `piw sessions NAME` shows an **Unfinished** count for stopped sessions. To pick up the new writer tools in a running session, use `/quit` after the work finishes, then reopen the same session.

| Windows command | Result |
|---|---|
| `piw` / `piw open` | Use the preferred start action / explicitly open the picker. On a cold start choose **Restore last tabs** for the mixed workspace |
| `piw pick` | Pick a project by number or enter a name to open or create it |
| `piw open billing` | Reconnect to the `billing` profile |
| `piw list` | Show projects including interrupted setup and their Docker sandbox names |
| `piw setup NAME -NoOpen` | Finish installation without opening a terminal |
| `piw sessions [name]` | List each conversation’s number, title, folder, mode, state, clients, branch, changes, claims and unfinished work. Git runs on demand inside the sandbox |
| `piw activity [name] [-PiSession N]` | Inspect recent skill commands, direct reads, tool calls and Tintin workers for an existing session. Defaults to Pi 1. |
| `piw stop NAME -PiSession 2` | Type `STOP 2` to end a session. Unsaved input and work in progress can be lost |
| `piw archive NAME -PiSession 2` | Hide a stopped session from restoration and the picker. Use `unarchive` to bring it back |
| `piw relocate NAME -PiSession 2 -Directory /piw-trees/pi-2` | Point a stopped session at an existing guest folder. Writers cannot take Pi 1’s primary checkout or another writer’s worktree |
| `piw rollback NAME` | Switch back to the previous staged Pi core while all Pi sessions are stopped |
| `piw host` | Open PowerShell in the current drive-letter folder. Use `piw host -HostPath "C:\Work Space"` for an existing folder |
| `piw resume` | Resume Windows tabs independently of Pi |
| `piw preferences` | Show settings. [Choose the startup, appearance and shortcuts](windows-terminal.md#preferences) |
| `piw explorer enable` / `piw explorer disable` | Add or remove the current user’s Explorer context menu entry |
| `piw doctor -HostOnly` | Check WezTerm, shortcuts, PowerShell, Git and shell tools without Docker |
| `piw quick` | Show or minimize Pi WezTerm from anywhere with **Ctrl+Alt+T** |
| `piw fresh NAME` | Start with Pi 1 and skip saved tabs. Close that project's tabs first. Pi history is preserved |
| `piw shell NAME` | Open a root shell in the named guest at `/work` |
| `piw code [name]` | Open the live `/work` folder from Windows in VS Code |
| `piw agents [name]` | Install or repair Tintin and seed missing roles |
| `piw skills [name]` | Refresh Daily Skills, then use `/reload` in running tabs |
| `piw skills-status [name]` | Show installed and upstream revisions, local integrity and the last successful online refresh |
| `piw doctor [NAME]` | Check host prerequisites. Include NAME to check the guest, session and Radius models |
| `piw nostartup NAME` / `piw startup NAME` | Disable or enable automatic reconnect at sign-in |
| `piw update NAME` | Force a guest update after exiting Pi |
| `piw purge NAME -Preview` | Show which project and sandbox would be deleted |
| `piw purge NAME` | Preview, then type `PURGE NAME` with the actual lowercase project name. Permanently deletes the sandbox including files, histories, scoped keys and local project records. Shared Windows keys survive |
| `piw upgrade` | Check WezTerm, Docker Sandboxes, Starship, zoxide and fzf for upgrades |

Supply the name for guest commands when multiple projects exist. On first setup you can use `piw shell billing` and `git clone https://github.com/OWNER/REPOSITORY.git .` in the empty guest workspace. Use a dedicated, scoped Git credential for private work. Connecting an account leaves your repositories untouched. The [writer instructions](../guest/pi-instructions.md) let Pi commit, merge and push requested changes with the permissions you provide. Say “keep this local” to limit a task.

**Closing the terminal.** Close the whole window to retain its tabs. Docker runs the sandbox detached. Each Pi conversation runs in a separate tmux session. Run `piw open` and choose **Restore last tabs** to reopen the window. Closing a tab or pressing Ctrl+B, then D detaches that client. Use **Ctrl+Alt+P** to return. To stop a Pi process, use `/quit` in that session. Reattaching takes over the selected conversation’s terminal connection. A second client for that same session is detached. Use separate session numbers for independent tabs.

**Open here or resume.** `piw host` opens a new local tab. When it would replace a previous Windows group, the launcher keeps that group separately for **Resume Windows tabs** or `piw resume`. This retains an earlier layout across folder changes and splits. Once resumed, those tabs become part of the current window. Use **Ctrl+Alt+L** to keep several [named layouts](windows-terminal.md#save-a-layout).

**Layout recovery.** The managed window keeps its mixed layout in `%LOCALAPPDATA%\PiWezTerm\layouts`. The launcher keeps per-project snapshots and preserves other projects when you launch only one project or the Windows shell. It restores tab order, split orientation and proportions, active tab, focused pane and shell folders.

WezTerm samples changes about every 1.5 seconds. When you close a tab or pane, it checks the smaller layout again after two seconds, even if the window is idle. This delay protects your last layout as the window shuts down. A sudden crash can still lose the latest change. The previous valid snapshot is a fallback. The sandbox ID prevents stale tabs from attaching to a new project with the same name.

Snapshots contain paths, pane metadata and manually assigned tab names. Keep secrets out of tab names. Automatic titles, model labels, command lines, terminal output, environment variables and clipboard contents stay out of these files. Windows restores drive-letter directories and falls back to your home folder. Bash restores absolute guest directories and falls back to `/work`. Shell tabs start new processes. Shell variables, running shell commands, screen contents and unsent drafts are outside the snapshot. No saved command is replayed.

**Reboot or crash.** Successful setup creates a per-profile shortcut in your Windows Startup folder. At the next sign-in, the first launcher restores the last window with Windows tabs and eligible projects. It retries startup up to three times if Docker is still initializing. Run `piw startup [name]` to refresh an older shortcut. For an enabled project missing from the last window, the launcher tries its saved project layout and falls back to Pi 1. A local VM cannot keep running while the PC is off.

When a Pi process is gone, `pi --continue` restores that session's most recent saved conversation. Pi 1 retains `/root/piw-history`. Pi 2 uses `/root/piw-history-2`, and so on. Windows keeps the session numbers, starting directories and custom labels alongside the profile records. If the saved folder has disappeared, recreate it or use `piw relocate` for that session. If a persisted run marker shows unfinished work, the extension offers a continuation draft for review. Press Enter to submit it. Unsaved input, in-flight output and process memory may be lost. Use `/resume` to choose older work. Docker sign-in or a locked credential store may require manual reconnection.

**Storage.** The guest disk retains packages, files and history across ordinary stops. Deleting, pruning or resetting the sandbox can destroy them. Keep independent backups of important work. Preserve `%LOCALAPPDATA%\PiWezTerm\profiles`, which maps profiles to sandbox names. A missing sandbox isn't silently replaced. To stop consuming resources, exit all Pi sessions, run `piw nostartup [name]` and use `sbx --cloud=false stop NAME` with the name shown by `piw list`.

### Back up and restore a project

Quit every Pi session and stop other writes. These commands create a local archive, set up a separate empty sandbox and restore into it.

```powershell
$archive = piw backup billing | Select-Object -Last 1
piw setup recovered -NoOpen
piw restore recovered -BackupFile $archive
piw open recovered
```

Keep the `.tgz` and its matching `.tgz.json` together. They are **unencrypted** in `%LOCALAPPDATA%\PiWezTerm\backups` and can contain sensitive files, history and prompts. Purging a project leaves these backups in place. Copy both files to protected independent storage. Only restore your own trusted backups. The checksum detects data corruption.

The archive covers `/work`, `/piw-trees`, Pi histories, working modes, claims, starting paths, session names and archive flags. Other external worktrees, live processes, application settings, SSH configuration and credentials stored outside these directories are excluded. Reconnect GitHub for the new sandbox. Restore rejects a nonempty workspace or history. Links that point outside the archive can prevent extraction.

### Use GitHub from Pi

[Start with a repository](coding-examples.md#start-with-a-repository) walks through cloning a checkout, tracing a request and running the first tests. The public example works without connecting a GitHub account.

```powershell
piw github login
piw github connect billing
piw github status billing
piw github disconnect billing
```

Run the last command only when you want to remove access. Login installs GitHub CLI on Windows if needed and opens its browser sign-in. Connect shows the account and asks you to type the project name. Docker resolves the credential for that account on Windows. The launcher checks the account in the guest and configures Git over HTTPS. Status reports a scoped binding, which is separate from the optional read-only GitHub MCP token.

Git and GitHub CLI run inside the sandbox. You can reuse a Windows GitHub login or supply a repository-specific token, then clone or create a private repo from Pi. Use `piw list` to find the full sandbox name and keep the Docker GitHub credential scoped with `--sandbox`. Every Pi tab, Bash shell and subagent in that sandbox can use the granted permissions. Recreating the sandbox gives it a new ID and requires a new binding.

The optional `piw mcp NAME -GitHub` connection is read-only and separate. To check the CLI account directly from the Pi prompt, run `!!gh api user --jq .login`. Keep tokens out of the prompt.

### Open the project in VS Code on Windows

In Windows PowerShell, **Ctrl+Alt+E** opens the current Windows drive folder locally. **Ctrl+click** on a Windows file path opens an existing file with optional line and column. [Local editor examples](windows-terminal.md#open-code-in-vs-code)

In a sandbox press **Ctrl+Alt+E** to open the focused pane’s directory in VS Code. In Bash, run `cd /work/billing` and wait for the prompt. The shortcut now opens `/work/billing`. In Pi it opens the session’s working directory. For a new writer, **Ctrl+Alt+N** carries the selected subfolder into a task worktree. To inspect this checkout directly, use **Ctrl+Alt+P → Review current files**. A temporary `cd` inside one of Pi’s tool calls leaves the session directory unchanged.

The shortcut reuses a connected VS Code window in that sandbox. If several are connected to the same sandbox, the launcher prefers a matching remote extension host working directory and uses the newest host to break ties. When no connected editor is available, it opens a new window. Windows projects and other sandboxes keep their own windows. Changing folders can reload the VS Code workspace. Your Pi session stays running in WezTerm. You can also press **Ctrl+Alt+Space** and choose **Open current directory in VS Code**.

In Pi, **Ctrl+click** a file reference to open the file in the connected VS Code window. For example, `src/export.ts:42:7` jumps to line 42, column 7. A line alone defaults to column 1. Links such as `README.md#L12` and `Export.cs(42,7)` work too. Quote paths with spaces, as in `"src/My Export.ts":42`. Relative paths start at the Pi session’s working directory. An absolute path such as `/work/billing/src/export.ts:42` identifies the file directly.

Hold **Ctrl** until you release the left mouse button. WezTerm briefly shows the file and position in the status bar while the sandbox checks the path. Drag without Ctrl to select and copy text.

File links keep the current VS Code workspace open. If the project has no connected editor, the launcher opens a window with the Pi session folder and the requested file. Windows can keep an existing editor in the background if you switch apps during the request. In that case, switch to the connected VS Code window to see the file.

**Ctrl+click** also opens web links. The destination determines which app handles the click.

| Text in Pi | Opens in |
|---|---|
| `src/check.ts:42:7` | VS Code at line 42, column 7, relative to the Pi directory |
| `/work/demo/src/check.ts#L42` | VS Code at line 42 in the sandbox |
| `https://example.com/#src/check.ts:42:7` | Your default browser, with the full URL |
| `http://localhost:5173/src/check.ts` | Your Windows browser, which needs access to that port |

Include `https://` or `http://` for web addresses. A bare name like `example.com` can also be a filename. For a Markdown link, the destination behind the label determines where it opens.

From Windows PowerShell, run `piw code reports` to open the project root at `/work`. With one project, `piw code` is enough. Use **Ctrl+Shift+E** for Explorer in VS Code. A new sandbox starts with an empty `/work`. Check with `pwd` and `ls -la` in a guest shell. For another guest folder or worktree, use **File → Open Folder** from the connected window.

Install [VS Code for Windows](https://code.visualstudio.com/) with `code.cmd` on PATH and the Windows OpenSSH Client optional feature. First use installs [Microsoft Remote - SSH](https://code.visualstudio.com/docs/remote/ssh) and guest OpenSSH tools. VS Code installs its server in the guest. The first download can take several minutes. Choose **Linux** if asked. Review any workspace trust prompt yourself. A delayed first connection can time out while waiting for your decision. Retry after answering the prompt.

The launcher adds one include to your Windows `~/.ssh/config` and stores the project key pair, pinned host key and connection settings beside its record in `%LOCALAPPDATA%\PiWezTerm\profiles`. The private key stays on Windows. The connection uses [local `sbx exec -i`](https://docs.docker.com/reference/cli/sbx/exec/) with one guest SSH process per connection. No Windows folder is mounted and no SSH port is published. Closing VS Code leaves the Pi sessions running. Run the command again after a reboot.

The editor has guest root access. Changes are immediately visible to Pi and other tabs once saved. Coordinate concurrent edits and back up important work. Purging the project destroys the guest checkout and removes that project's Windows editor keys and settings.

## Starship prompts and navigation

* **Windows** — `piw host` launches a labeled PowerShell 7 session. The default `starship-host.toml` shows the current folder, Git branch and changes, and project icons based on local files. PowerShell starts with `-NoProfile`. Your profiles are preserved and their aliases and imports are skipped. The host tab never transfers attachments to a sandbox.
* **Sandbox** — Press **Ctrl+Shift+S** in the Pi window to open a root Bash tab in that sandbox. You can also run `piw shell [name]` from a terminal. The default `starship.toml` shows Git status, command duration and detected runtime versions for .NET, Node, Python, Rust, Go and Java. Pi keeps its own full-screen interface.
* **Both** — Visit a directory, then use `z name` to jump back or `zi` to select a remembered directory with fzf. Windows and each guest maintain separate histories. Personal Starship configuration takes precedence.

To turn off Starship persistently in Windows, run `piw preferences -Prompt off` and restart the managed window. `-Prompt default` respects the `PIW_PROMPT` environment setting again. In a sandbox, add `export PIW_PROMPT=off` to `/root/.bashrc` and open a new Bash tab. Directory navigation stays available in both shells.

The installer checks both tool archives against the release digests. The next `piw setup` for a new sandbox, `piw shell NAME`, or `piw update NAME` transfers any changed Linux tools and verifies all three checksums again before switching the guest to them. An existing Pi session stays running. You can use `piw host` without enabling virtualization.

## Terminal shortcuts and feedback

See the [Windows guide](windows-terminal.md) for a two-pane code review and examples using only PowerShell. The table below uses the default key assignments.

Pi WezTerm uses a private configuration and leaves personal WezTerm files untouched. It uses Nightfox, 19 pt JetBrains Mono with fallback fonts, 95% opacity and 6 px of padding on each side. A steady bar shows the insertion point without blinking. Full-screen programs can select their own cursor. Inactive panes dim slightly.

### Reading the tab bar

The Powerline segments on the right identify **WINDOWS** or **SANDBOX** and the profile. A sandbox starts with **START**. **ROOT** appears when the guest startup script reports that its root check passed. This is an indicator of how the session started. It cannot track later user changes inside a shell. Narrow windows use **SBX** and shorten long labels.

When Pi is attached, **Jev Auto** means no choice has been reported yet. **Jev …** appears during classification. A label such as **Jev → gpt-6.1-terra** shows the model chosen for the active Pi session, including tool continuations and retries. Bash shows a model only when a single Pi session is open in that project. A failed classification replaces the previous choice with **Jev failed**. Choosing a physical model with `/model` shows **Manual**. The model label indicates a selection and does not guarantee the request succeeded.

Reconnecting reads the last model label from the guest, for example `/opt/piw/pi-model` for Pi 1 or `/opt/piw/pi-2-model` for Pi 2. A cold Pi start clears that session's label before routing again. Existing Pi processes keep their running version. For `piw update NAME`, exit all Pi sessions in the project, including detached ones.

Numbered tabs show the current folder or Pi. While a shell command runs, the tab can also show its program name and any progress the program reports. Compatible PowerShell versions enable progress reporting inside this host tab. Bash preserves existing DEBUG hooks, which can limit program detection. A custom name replaces the automatic title while preserving activity and progress. Crowded tabs shorten to numbers and colored indicators.

### Shortcuts

| Shortcut | Action |
|---|---|
| Ctrl+Shift+1 through 9 | Go directly to the matching tab. 9 selects the ninth tab |
| Ctrl+Alt+R | Rename the current tab. Submit a blank name to restore automatic titles, or press Escape to cancel |
| Ctrl+Alt+T | Show or minimise Pi WezTerm. Starts with your preference when closed |
| Ctrl+Alt+B / Ctrl+Alt+F | Find an open tab across environments / choose a recent Windows directory |
| Ctrl+Alt+L | Save, replace, open or remove a named layout |
| Ctrl+Shift+N | Add a PowerShell tab in the managed window |
| Ctrl+Alt+H | Open a Windows PowerShell 7 tab |
| Ctrl+Tab / Ctrl+Shift+Tab | Switch to the next or previous tab |
| Ctrl+Shift+W | Close the active tab |
| Ctrl+Shift+O | Search, open or create projects |
| Ctrl+Shift+T or **+** | Open another tab of the same kind. From Pi, start a new writer |
| Ctrl+Alt+N | Start a new writer with automatic Git worktree allocation |
| Ctrl+Alt+P | Find or resume a session, or review current files in place |
| Ctrl+Alt+E | Open the focused folder in VS Code. PowerShell uses local files. Pi and sandbox Bash use Remote SSH |
| Ctrl+click a file in Pi or PowerShell | Open the remote or local file at the indicated line and column |
| Ctrl+Shift+S | Open Bash in the same sandbox |
| Ctrl+Alt+Right / Ctrl+Alt+Down | Split to the right / below with a shell in the current folder. From Pi, open the guest workspace |
| Ctrl+Shift+Arrow / Ctrl+Alt+Shift+Arrow | Focus / resize a pane |
| Ctrl+Shift+Z | Zoom one pane or return to the split |
| Ctrl+Shift+F / Ctrl+Shift+X | Search scrollback / enter keyboard copy mode |
| Ctrl+Shift+Space | Quick Select a path, Git hash or URL |
| Ctrl+Shift+PageUp / PageDown | Move the active tab left or right |
| Ctrl+= / Ctrl+Shift+Minus / Ctrl+0 | Increase, decrease or reset the font size |
| Ctrl+Alt+PageUp / PageDown | Jump to the previous / next shell prompt |
| Drag / double-click / triple-click in fullscreen Pi | Copy a selection, word or line to Windows. The wheel still scrolls Pi |
| Triple-click in a shell | Select and copy a marked prompt, command or output block |
| Ctrl+Alt+C | Copy the most recent nonempty marked command output |
| Ctrl+Alt+Space | Open the command palette |
| Ctrl+V, Ctrl+Shift+V, Shift+Insert or right-click | Paste text. Pi keeps native paste for dictation. PowerShell and Bash ask before pasting line breaks and reject unsafe control characters |
| Ctrl+Alt+V | In a sandbox, copy selected regular files or a PNG screenshot to `/root/piw-inbox` and paste their guest paths. In Windows, paste only text |
| F11 | Toggle full screen |

Shell integration marks commands, prompts and output in managed PowerShell and Bash tabs. Full-screen applications control their own screen. Tab titles show Windows or the sandbox profile, the folder or Pi, and activity. WezTerm notifies you when a background shell command taking at least ten seconds finishes, or when a background Pi turn finishes or needs input. Idle tabs can close immediately. Running commands, working Pi turns, waiting prompts and unrecognized processes ask for confirmation. Alerts depend on Windows notification settings.

The global hotkey uses the **Pi WezTerm Quick** shortcut in your Start menu. Change or clear its shortcut key in Properties if another app uses Ctrl+Alt+T. The installer preserves a customized shortcut. `piw quick` remains available independently.

WezTerm handles left-button selection in the active Pi pane. It does not require a graphical clipboard in Linux. If an application grabs the mouse, use **Shift+drag** to select and **Shift+right-click** to paste. File transfer rejects directories and links. Windows drag-and-drop paths have no meaning in the guest.

### Configuration files

The launcher loads `app/wezterm.lua`. The private configuration separates `appearance.lua` for fonts and colors, `keys.lua` for shortcuts and paste, `pickers.lua` for projects and Pi sessions, `navigation.lua` for tab search, recent folders and layouts, `status.lua` for titles, notifications and the cached status bar, and `layout.lua` for recovery. The status bar uses metadata already in WezTerm and skips unchanged redraws. It never polls Docker or Radius. The installer refreshes the managed files, so use `piw preferences` for persistent customisation.

## Updates and checks

Run `piw version` in Windows to see the installed launcher release. Run `piw doctor NAME` to check the launcher, host tools and the project’s guest tools together. To install a newer **launcher**, extract the [latest Windows ZIP](https://github.com/trakflow/pi-wezterm/releases/latest/download/Pi-WezTerm-Windows.zip) and run `Install.cmd` again. `piw upgrade` uses the already installed launcher to refresh host dependencies.

The [mise updater](../guest/mise.sh) follows stable Linux x64 releases. It checks the archive SHA-256 against the publisher's release list and runs the staged binary to verify its version before replacing the current one. The idle daily update and `piw update NAME` check mise itself. Neither changes the project’s tool pins. `piw doctor NAME` reports the installed version. An existing sandbox picks up a missing mise installation on the next Pi or shell launch. Reopen pre-upgrade sessions to inherit the new environment. Allow GitHub release downloads and the download hosts needed by the project's tools.

When all Pi sessions in a project have stopped, the next launch checks npm's latest stable Pi tag, installed Pi packages and model catalogs when the previous successful check is at least 24 hours old. Core updates are staged and version-checked before switching. The previous core stays available for rollback. A rollback postpones normal package checks for 24 hours and leaves extensions unchanged. A manual update while Pi is running queues a check for the next launch after all Pi sessions exit. Managed Node 24 is checked at idle refresh. Successful refreshes can clear unused managed stages over seven days old. A failed download leaves the previous version usable. Active Pi sessions are never restarted for updates. Package updates follow [Pi's rules](https://docs.pi.dev/latest/packages), including explicit version pins and project trust. Install extensions from trusted sources only. They run as guest root. Rerun the newest installer to refresh the bundled router and launcher.

If setup cannot download packages, check `sbx --cloud=false policy log` and your organization's restrictions. The launcher adds sandbox-scoped allowances for `radius.pi.dev`, `pi.dev`, `registry.npmjs.org` and HTTPS on `learn.microsoft.com`, `builds.dotnet.microsoft.com` and `api.nuget.org`. The shell image also needs access to its Linux package mirrors. Docker policies can block requests even when the launcher requests an allowance.

Source checks require Node 24 and Git Bash only on a developer machine. They use test doubles for model and guest commands. They do not run Pi on Windows.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\windows.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\desktop.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\layout.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\purge.ps1
node --test tests/*.test.mjs
& 'C:\Program Files\Git\bin\bash.exe' tests/guest.sh
```

Inside a disposable, configured sandbox, run `python3 -B -m unittest discover -s tests` for the worktree, locking, recovery and behaviour checks. Run `node --test tests/*.test.mjs` on Linux to include the updater’s filesystem tests. `bash tests/pi-skills.sh` checks each slash command, writer tools and a recovery notice with Pi’s actual loader and exits before inference. The optional `python3 tests/daily-examples.py --live` runs additional cases through Jev with real Radius charges. Review the generated responses against the [Daily Skills behaviour checks](https://github.com/trakflow/daily-skills/blob/main/tests/cases.md). Written questions run with tools disabled so Pi cannot search neighbouring examples for answers. The coding and review exercises keep their tools. The runner checks responses, changed files, worker histories and selected code outcomes. It writes `checks.json` and exits unsuccessfully when a check fails. The text checks cover specific examples and still need human judgement. They handle straight and typographic apostrophes identically. For `improve`, the checker calculates the difference between the baseline and candidate B arithmetic means from the timings in the prompt. It looks for the saving in milliseconds to at least one decimal place, with rounding at the reported precision. A correct recommendation alone cannot pass this check.

In the live suite, written answers have a 210-second budget. If a tool-free turn stalls for 90 seconds after Jev selects a model, the runner saves the incomplete history under `timed-out/` and allows one more attempt of up to 120 seconds. The second attempt starts from the original brief and any earlier completed turn. It asks Jev to choose again with the stalled model excluded. Other written cases in that run avoid the last stalled model for five minutes. The runner reports the retry and it may incur another charge. It leaves the installed model catalogue and route settings untouched.

To measure the first attempt, run `python3 -B tests/daily-examples.py --live --single-attempt`. This keeps the 90-second deadline for written answers and disables the runner’s second attempt. It leaves the prompts, checks and normal Pi session settings unchanged.

The runner never retries an answer for missing evidence. Tool-using exercises, including the initial read for `spec` and `tickets`, run once per invocation. Their timeout is 210 seconds per turn. To check individual examples in a disposable sandbox, run `python3 -B tests/daily-examples.py --live challenge guide solve tickets`.

`bash tests/pi-queue.sh` exercises the installed Pi and Tintin extensions with a scripted local model in a fresh sandbox with the default roles. In a temporary profile it checks that both workers receive their own test guidance, that Pi reports a queued instruction as undelivered and that the running worker receives one retry. It uses no Radius credits.

The [Crate Count exercise](daily-skills-verification.md#crate-count-and-daily-skills-012) covers two Pi sessions, four Tintin workers, a sandbox restart and a 50,000-row command-line test.

To update the offline copy for a release, run `node guest/skills.mjs bundle PATH_TO_DAILY_SKILLS` against a clean checkout, run the tests and rebuild the ZIP. The snapshot includes skill Markdown and upstream notices.

For live acceptance, run `piw doctor NAME`, confirm `!id -u` returns `0` in Pi, and ask Pi to run a small Code Mode calculation. Check the selected and dispatched models in the footer. Close and reopen during an operation, then reboot after saving a conversation and verify the same profile, files and history. Live prompts cost money. No Windows-only test can prove a successful inference or reboot recovery.
