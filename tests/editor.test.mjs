import test from "node:test";
import assert from "node:assert/strict";
import { cliSockets, openTarget } from "../guest/editor.mjs";

const editor = { cli: "/server/bin/remote-cli/code", socket: "/tmp/vscode-ipc-1234.sock" };
const uri = "vscode-remote://ssh-remote+piw-test-0123456789ab/";
const openDirectory = (folder, editors, run) => openTarget(folder, undefined, undefined, editors, run);

test("prefer matching worktree paths to a newer unrelated extension host", () => {
  const editors = ["/work", "/work-tree", "/work-tree/client"].map(cwd=>({ ...editor, cwd, socket: cwd }));
  const called = [];
  const run = (_,args,opts) => { called.push(opts.env.VSCODE_IPC_HOOK_CLI); return {status:0}; };
  const stat = () => ({isDirectory:()=>true,isFile:()=>true});
  assert.equal(openTarget(uri,uri+"work-tree/client/a.ts",null,editors,run,stat),"reused");
  assert.deepEqual(called, ["/work-tree/client"]);
});

test("retry a closed preferred window with the other window's CLI and socket", () => {
  const preferred = { ...editor, cwd: "/work/client" };
  const other = { cwd: "/elsewhere", cli: "/other/bin/remote-cli/code", socket: "/tmp/vscode-ipc-5678.sock" };
  const file = uri + "work/client/example.ts";
  const calls = [];
  const run = (cli, args, opts) => {
    const socket = opts.env.VSCODE_IPC_HOOK_CLI;
    calls.push([cli, socket, args]);
    return { status: 0, stdout: "", stderr: socket === preferred.socket ? "closed" : "" };
  };
  const stat = () => ({ isDirectory: () => true, isFile: () => true });
  assert.equal(openTarget(uri, file, "42:7", [other, preferred], run, stat), "reused");
  const args = ["--reuse-window", "--goto", "--file-uri", file + ":42:7"];
  assert.deepEqual(calls, [[preferred.cli, preferred.socket, args], [other.cli, other.socket, args]]);
});

test("select only listening VS Code CLI sockets", () => {
  const table = [
    "Num RefCount Protocol Flags Type St Inode Path",
    "0000: 00000002 00000000 00010000 0001 01 100 " + editor.socket,
    "0000: 00000002 00000000 00000000 0001 03 200 /tmp/vscode-ipc-4567.sock",
    "0000: 00000002 00000000 00010000 0001 01 300 /tmp/something-else.sock",
  ].join("\n");
  assert.deepEqual([...cliSockets(table)], [["socket:[100]", editor.socket]]);
});

test("an attached editor receives a scoped reuse request", () => {
  const result = openDirectory(uri, [editor], (file, args, opts) => {
    assert.equal(file, editor.cli);
    assert.deepEqual(args, ["--reuse-window", "--folder-uri", uri]);
    assert.equal(opts.env.VSCODE_IPC_HOOK_CLI, editor.socket);
    assert.equal(opts.env.RADIUS_API_KEY, undefined);
    assert.equal(opts.shell, undefined);
    return { status: 0, stdout: "", stderr: "" };
  });
  assert.equal(result, "reused");
});

test("a missing or disconnected editor asks Windows for a new window", () => {
  assert.equal(openDirectory(uri, []), "new");
  for (const failure of [{ status: 0, stderr: "closed" }, { status: 1 }, { status: null }]) {
    assert.equal(openDirectory(uri, [editor], () => failure), "new");
  }
});

test("a missing directory or invalid target never opens another folder", () => {
  const never = () => assert.fail("unexpected editor invocation");
  assert.equal(openDirectory(uri + "missing-piw-test-dir-0c73af5d", [editor], never), "missing");
  assert.equal(openDirectory(uri + "test%00", [editor], never), "missing");
  for (const target of ["file:///work", uri + "test#x", uri + "test?x", uri + "%zz"]) {
    assert.throws(() => openDirectory(target, [editor], never));
  }
});

test("file links reuse the sandbox window without changing its workspace", () => {
  const file = uri + "work/a%20b/%23%CF%80.ts";
  const stat = path => ({ isDirectory: () => path === "/", isFile: () => path === "/work/a b/#π.ts" });
  const calls = [];
  const run = (exe, args) => { calls.push(args); return { status: 0 }; };
  const open = (target, pos) => openTarget(uri, target, pos, [editor], run, stat);
  assert.equal(open(file, "42:7"), "reused");
  assert.equal(open(file), "reused");
  assert.equal(open(file + "x", "10:1"), "missing-file");
  assert.throws(() => open(file.replace("piw-test-", "piw-other-"), "1:1"));
  for (const bad of ["0:1", "-1:2", "3:0", "4:5&calc", "9999999999:1"]) {
    assert.throws(() => open(file, bad));
  }
  assert.deepEqual(calls, [
    ["--reuse-window", "--goto", "--file-uri", file + ":42:7"],
    ["--reuse-window", "--file-uri", file],
  ]);
  assert.equal(openTarget(uri, file, "1:1", [], run, stat), "new");
});
