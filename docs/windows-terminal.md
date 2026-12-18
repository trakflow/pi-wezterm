# Your everyday Windows terminal

[Home](../README.md) · [Preferences](#preferences) · [Saved layouts](#save-a-layout) · [Keyboard shortcuts](guide.md#shortcuts) · [Troubleshooting](#troubleshooting)

Run **Install-Terminal.cmd** for a Windows-only setup, or **Install.cmd** for Windows plus local Pi sandboxes. Open a new terminal and run `piw doctor -HostOnly`. On a terminal-only installation, `piw doctor` runs the same checks. Both use PowerShell 7 under your Windows account. Local commands can change your real files.

## Choose how to start

| What you want | What to do |
| --- | --- |
| Work in a Windows repository | In that folder run `piw host`. Or launch **Pi WezTerm PowerShell** from Start. |
| Continue yesterday’s Windows work | Run `piw resume`. A cold start without a saved group opens a new PowerShell. Existing Pi tabs stay independent. |
| Restore the last mixed window | With the window closed, run `piw open` and choose **Restore last tabs**. |
| Switch to a tab you already have | **Ctrl+Alt+B** searches Windows, Pi and Bash by name, project and folder. |
| Find a Windows folder | **Ctrl+Alt+F** shows up to 80 drive-letter paths from zoxide. Choosing one opens a PowerShell tab. |
| Open a Pi project | Run `piw enable-pi` once if needed, restart the window and follow the [full setup](guide.md#full-installation-with-pi). **Ctrl+Shift+O** opens the picker. |
| Hide or show your window | **Ctrl+Alt+T** toggles it. With the window closed it uses your preferred start action. |

**From Explorer.** Run `piw explorer enable` once. Right-click a folder or its background, choose **Show more options** if necessary, then **Open in Pi WezTerm**. This adds two menu entries for your Windows user. Run `piw explorer disable` to remove them. You can also run `piw host -HostPath "C:\Work Space"` for an existing folder.

**Navigation.** Visit a folder, then use `z billing` with a fragment of its name, or `zi` to search your history in the same pane. Windows and each sandbox maintain separate histories. The recent-folders menu reads Windows history only when requested.

## Try a two-pane code review in a Windows repository

1. In a Windows terminal, change to an existing local Git checkout. Run `piw host`. If you restored your window instead, pick a Windows tab and change to your checkout there.
2. In the managed PowerShell tab, run the following. Check the path, branch and changed files.

```powershell
Get-Location
git status --short --branch
git diff --stat
```

3. Press **Ctrl+Alt+→**. The new PowerShell pane starts in the same drive-letter folder. Run `git diff` here and leave the first pane free for commands. If your diff is empty, try `git log -5 --oneline`. Press **Q** to leave the Git pager if it opens.
4. Use **Ctrl+Shift+←** to move left. If VS Code is installed and `code` is on PATH, pick a tracked file with fzf and open it locally.

```powershell
$file = git -c core.quotePath=false ls-files | fzf
if ($file) { code ".\$file" }
```

5. Press **Ctrl+Alt+R** and name the tab after your task. To close just the extra PowerShell pane, focus it and type `exit` at its prompt. **Ctrl+Shift+W** closes the whole tab, including its splits.

## Open code in VS Code

Press **Ctrl+Alt+E** for the current local drive folder. **Ctrl+click** a file such as `src\parser.ts:42:7` or `"C:\Work Space\app.ts":8:3` to open an existing file. Wait for the next prompt after changing directories. A relative path uses the focused shell’s current directory. Direct UNC paths, device paths and alternate data streams are unsupported. URLs still go to your browser.

Use `code .` for the folder, or `code --goto "src/app.ts:42:7"` with a real file and position. The [VS Code CLI](https://code.visualstudio.com/docs/configure/command-line) handles these locally. In Pi or sandbox Bash, **Ctrl+Alt+E** opens the connected remote folder instead. **Ctrl+click** on a Pi file reference uses the remote editor. [Remote SSH prerequisites](guide.md#open-the-project-in-vs-code-on-windows)

## Use the scrollback instead of running a command twice

Run `git log -5 --oneline` in a repository with commits. If the pager gets in the way, use `git --no-pager log -5 --oneline`.

| When you need to… | Use |
| --- | --- |
| Copy one hash, path or URL | **Ctrl+Shift+Space** and type the highlighted lowercase label. Uppercase also pastes. [Quick Select](https://wezterm.org/quickselect.html) |
| Find an error in the current pane | **Ctrl+Shift+F**, then type the text. **Esc** leaves search. |
| Select with the keyboard | **Ctrl+Shift+X** opens copy mode. |
| Go straight to a command boundary | **Ctrl+Alt+PageUp** or **Ctrl+Alt+PageDown** moves between marked prompts. |
| Copy the last nonempty marked result | **Ctrl+Alt+C**. Triple-click a marked shell block for an earlier command or result. |
| Paste | **Ctrl+V** or right-click. Managed shells ask before a multiline paste. Read it before confirming. |

Prompt and output shortcuts depend on [shell integration](https://wezterm.org/shell-integration.html). A full-screen editor, pager or remote shell may handle the screen itself. Check copied output for sensitive data before sharing it.

## Three other ways to use the window

- **Build and inspect.** In a trusted .NET checkout with a Windows SDK, run `dotnet test` in one pane and inspect `git diff` in the other. Zoom the test pane with **Ctrl+Shift+Z**, then press it again to return. A project icon in Starship indicates files it recognises. It says nothing about which runtimes are installed on Windows.
- **Watch a log.** In a project with an existing log, run `Get-Content -LiteralPath '.\logs\app.log' -Tail 40 -Wait`. Work in the adjacent pane and use **Ctrl+C** in the watching pane to stop following the file. Rename the tab **Logs**.
- **Check another environment.** From PowerShell, run `wsl.exe` if you already have a distribution, or `ssh user@host` for an authorised destination with OpenSSH installed. Treat these as nested sessions. The bar identifies the launching Windows pane. Check the destination inside the shell. The launcher does not replay the connection on restore.

## Arrange the window

| Action | Keys |
| --- | --- |
| Another tab of the same kind | **Ctrl+Shift+T** or **+**. From Pi this starts a writer. From PowerShell it opens PowerShell. |
| Switch tabs | **Ctrl+Tab** / **Ctrl+Shift+Tab** or **Ctrl+Shift+1…9** |
| Move a tab left or right | **Ctrl+Shift+PageUp** / **Ctrl+Shift+PageDown** |
| Split right or below | **Ctrl+Alt+→** / **Ctrl+Alt+↓** |
| Focus or resize a pane | **Ctrl+Shift+Arrow** / **Ctrl+Alt+Shift+Arrow** |
| Zoom one pane or toggle full screen | **Ctrl+Shift+Z** / **F11** |
| Increase, decrease or reset font size | **Ctrl+=** / **Ctrl+Shift+Minus** / **Ctrl+0** |
| Find a command | **Ctrl+Alt+Space** |

A different keyboard layout or a system hotkey can affect which combinations reach WezTerm.

## Save a layout

1. Arrange tabs and splits in one managed window. Wait for each prompt. Use **Ctrl+Alt+R** to label tabs such as **API**, **Tests** and **Logs**.
2. Press **Ctrl+Alt+L** and choose **Save current window**. Name it `api-tests`. Names start with a letter and use up to 36 letters, digits or hyphens. Names are stored in lowercase.
3. Select the name later to add its tabs to the current window. A mixed layout can reopen Pi sessions. If you already ran `piw resume`, the layout adds another copy of any Windows tabs you restored. To open only the saved layout, run `piw open` with the managed window closed and choose **Saved layouts** → your layout name.
4. To update a layout, save under the same name and confirm replacement. **Remove a saved layout** deletes the saved definition after confirmation. Open tabs and project files remain.

A named layout records the visible tabs, split geometry, focused pane, folders, titles and project/session identifiers. It excludes deferred projects, output, shell command lines, credentials and clipboard contents. Keep secrets out of titles. Files live in `%LOCALAPPDATA%\PiWezTerm\layouts`.

If a Pi session is already attached in that window, archived or belongs to a missing or replaced sandbox, the launcher refuses the named layout. It also checks the saved folder record for each numbered session after Pi 1. A missing or invalid record blocks the whole named layout. Automatic recovery skips the affected tab and restores the others. Use `piw sessions NAME` to check which sessions are available, then save the working tabs under the same layout name to replace it. Purging a project removes its tabs from saved layouts.

**Automatic recovery.** Close the whole window to preserve its layout. A fresh `piw host` launch keeps the previous Windows group separately, even after you split a pane or change directories. **Resume Windows tabs** adds that group to a running window once. Save a named layout to retain several alternatives. Shell processes restart. Relaunch servers and reconnect SSH or WSL manually. Missing Windows folders fall back to home. Project sign-in shortcuts apply to the full installation. A Windows-only install has no automatic sign-in task. [What happens after a crash](guide.md#daily-use-and-recovery)

## Preferences

Run `piw preferences` to see the current values. Change just the options you want. Close and reopen the managed window for all changes to take effect. Your settings are stored in `%LOCALAPPDATA%\PiWezTerm\preferences.json` outside the managed application files and survive reinstalling.

```powershell
piw preferences -Start windows
piw preferences -Recent off
piw preferences -TabsKey j -FoldersKey f -LayoutsKey l
```

| Setting | Values and effect |
| --- | --- |
| `-Start` | `picker` opens the chooser, `windows` resumes local tabs, `host` starts a new PowerShell and `all` restores the mixed window at launch. Full installs default to `picker`. Terminal-only installs default to `windows`. |
| `-Recent` | `on` or `off`. Hiding the picker entry leaves the local zoxide database and shell commands intact. |
| `-Prompt` | `on`, `off` or `default`. The default honours `PIW_PROMPT`. Your existing Starship configuration takes precedence over the bundled theme. |
| `-FontSize`, `-Opacity`, `-Padding` | 8–48 points, 50–100 percent and 0–40 pixels. Defaults are 19, 95 and 6. |
| `-TabsKey`, `-FoldersKey`, `-LayoutsKey` | Choose three distinct Ctrl+Alt letters from B, F, G, J, K, L, U and Y. Defaults are B, F and L. |

To return to the standard full-install settings, run this command. Use `-Start windows` for the terminal-only default.

```powershell
piw preferences -Start picker -Recent on -Prompt default -FontSize 19 -Opacity 95 -Padding 6 -TabsKey b -FoldersKey f -LayoutsKey l
```

## Check the download

Download the ZIP and its matching `.sha256` file from the [same release](https://github.com/trakflow/pi-wezterm/releases). In their folder, compare the digest before extraction.

```powershell
$zip = 'Pi-WezTerm-Windows.zip'
$expected = ((Get-Content -Raw -LiteralPath "$zip.sha256").Trim() -split '\s+')[0]
if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expected) {
    throw 'ZIP checksum mismatch'
}
```

## Troubleshooting

| Symptom | First check |
| --- | --- |
| New commands are missing | Run `Get-Command piw -All` and `piw version` in a new terminal. Rerun the relevant installer from the updated distribution. `piw upgrade` refreshes dependencies. |
| A personal alias is missing | PowerShell starts with `-NoProfile`. The launcher leaves your profiles untouched. Import any trusted module you need explicitly. |
| Tabs seem to be missing | Try `piw resume` for Windows, or cold-start `piw open` and choose **Restore last tabs**. Check saved layouts with **Ctrl+Alt+L**. `piw restore` is for project backups. |
| A local link does nothing | Verify `Get-Command code.cmd` and the file path. Try `code .`. Guest editing uses [a separate connection](guide.md#open-the-project-in-vs-code-on-windows). |
| Docker or the hypervisor is unavailable | Run `piw doctor -HostOnly` to check Windows independently. For Pi, follow the [hypervisor steps](guide.md#full-installation-with-pi), sign in and run `piw doctor`. |
| Missing models or exhausted credits | Use `piw doctor NAME`. Check the [Radius key and enabled models](guide.md#one-key-for-jev-and-chat). [Search quotas](guide.md#how-pi-searches) are separate from chat. |
| A service is blocked | Check its hostname and the sandbox’s network policy. Review the specific request before allowing it. [MCP setup](guide.md#mcp-connections-and-trakflow-daily-skills) |

## Remove the launcher and keep projects

1. Back up important work using the [project backup guide](guide.md#back-up-and-restore-a-project). Store both archive files securely. Keep the original sandbox and its profile if you want to reconnect.
2. On a full installation, use `piw list` and `piw nostartup NAME` for each project. Disable any Explorer menu with `piw explorer disable`. Close Pi and the managed window.
3. Remove the **Pi WezTerm Quick** and **Pi WezTerm PowerShell** shortcuts from your Start menu and remove only `%LOCALAPPDATA%\PiWezTerm\app` from your user PATH. Remove the managed `app` directory if desired.
4. Preserve the rest of `%LOCALAPPDATA%\PiWezTerm`, especially profiles, layouts, backup files and protected keys. Reinstall to reconnect. `piw purge` permanently deletes a project. It is unnecessary for removing the launcher.
