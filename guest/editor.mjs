// A Remote SSH window runs its own extension host in this project's guest.
// Only that process's CLI can reuse its window without replacing a different
// project's most recently focused Windows editor.
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync, readlinkSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { pathToFileURL } from "node:url";

export function cliSockets(table) {
  const sockets = new Map();
  for (const row of table.split("\n")) {
    const [, , , flags, type, state, inode, path] = row.trim().split(/\s+/);
    if (flags === "00010000" && type === "0001" && state === "01" &&
        /^\/[^\s]*\/vscode-ipc-[0-9a-f-]+\.sock$/.test(path)) {
      sockets.set("socket:[" + inode + "]", path);
    }
  }
  return sockets;
}

export function* connectedEditors() {
  const sockets = cliSockets(readFileSync("/proc/net/unix", "utf8"));
  if (!sockets.size) return;
  const pids = readdirSync("/proc").filter(n => /^\d+$/.test(n)).sort((a,b) => b - a);
  for (const pid of pids) {
    const dir = "/proc/" + pid;
    try {
      const exe = readlinkSync(dir + "/exe");
      if (!exe.startsWith("/root/.vscode-server/") || !exe.endsWith("/node")) continue;
      const args = readFileSync(dir + "/cmdline", "utf8").split("\0");
      if (!args.includes("--type=extensionHost")) continue;
      const cli = join(dirname(exe), "bin/remote-cli/code");
      if (!existsSync(cli)) continue;
      const cwd = readlinkSync(dir + "/cwd");
      for (const fd of readdirSync(dir + "/fd")) {
        let link;
        try { link = readlinkSync(dir + "/fd/" + fd); } catch { continue; }
        const socket = sockets.get(link);
        if (socket && existsSync(socket)) yield { cli, socket, cwd };
      }
    } catch { /* A VS Code window may have just closed. */ }
  }
}

function parseTarget(uri) {
  const match = /^(vscode-remote:\/\/ssh-remote\+piw-[a-z][a-z0-9-]{0,35}-[0-9a-f]{12})(\/[^?#]*)$/.exec(uri);
  if (!match) throw Error("Invalid editor target");
  return { authority: match[1], path: decodeURIComponent(match[2]) };
}

export function openTarget(uri, file, position, editors = connectedEditors(), run = spawnSync, stat = statSync) {
  const folder = parseTarget(uri);
  if (/[\x00-\x1f\x7f]/.test(folder.path) || !stat(folder.path, { throwIfNoEntry: false })?.isDirectory()) return "missing";
  if (position && (!file || !/^[1-9]\d{0,8}:[1-9]\d{0,8}$/.test(position))) throw Error("Invalid editor position");
  let args = ["--reuse-window", "--folder-uri", uri];
  if (file) {
    const target = parseTarget(file);
    if (target.authority !== folder.authority || /[:\x00-\x1f\x7f]/.test(target.path)) throw Error("Invalid file target");
    if (!stat(target.path, { throwIfNoEntry: false })?.isFile()) return "missing-file";
    // Preserve the current workspace. Only a first launch needs both URIs.
    args = position ? ["--reuse-window", "--goto", "--file-uri", file + ":" + position]
                    : ["--reuse-window", "--file-uri", file];
  }
  // Some extension hosts start in the workspace. Prefer the longest exact
  // path component match, retaining the newest-first order for unknown roots.
  const destination = file ? parseTarget(file).path : folder.path;
  const score = ({cwd}) => cwd && cwd !== "/" && cwd !== "/root" &&
    (destination === cwd || destination.startsWith(cwd + "/")) ? cwd.length : 0;
  for (const { cli, socket } of [...editors].sort((a,b) => score(b) - score(a))) {
    const result = run(cli, args, {
      env: { HOME: "/root", PATH: "/usr/bin:/bin", VSCODE_IPC_HOOK_CLI: socket },
      encoding: "utf8", timeout: 5000, stdio: ["ignore", "pipe", "pipe"],
    });
    // The remote CLI can report a closed pipe on stderr and still exit zero.
    if (result.status === 0 && !result.stderr && !result.stdout) return "reused";
  }
  return "new";
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  console.log(openTarget(process.argv[2], process.argv[3], process.argv[4]));
}
