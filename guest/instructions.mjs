// Called under the sandbox launch lock. Never write inside a project checkout.
import { lstatSync, mkdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } from "node:fs";
import { randomUUID } from "node:crypto";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const start = "<!-- pi-wezterm:begin (managed, keep personal instructions outside) -->";
const end = "<!-- pi-wezterm:end -->";
const template = readFileSync(new URL("./pi-instructions.md", import.meta.url), "utf8").trim();

// Use the same global file as Pi. Creating a new AGENTS.md could hide CLAUDE.md.
const names = ["AGENTS.override.md", "AGENTS.md", "AGENTS.MD", "CLAUDE.md", "CLAUDE.MD"];

function render(original) {
  const newline = original.includes("\r\n") ? "\r\n" : "\n";
  const block = [start, template.replace(/\r?\n/g, newline), end].join(newline);
  const first = original.indexOf(start);
  const last = original.indexOf(end);
  if (first === -1 && last === -1 && !original.includes("<!-- pi-wezterm:")) {
    const gap = !original ? "" : original.endsWith("\n") ? newline : newline + newline;
    return original + gap + block + newline;
  }
  if (first < 0 || last < first || original.split("<!-- pi-wezterm:").length !== 3 ||
      (first > 0 && original[first - 1] !== "\n") || !/^(?:\r?\n|$)/.test(original.slice(last + end.length))) {
    throw Error("Unexpected Pi WezTerm markers. Keeping the original instructions.");
  }
  return original.slice(0, first) + block + original.slice(last + end.length);
}

export function syncInstructions(dir, check = false) {
  if (!check) mkdirSync(dir, { recursive: true, mode: 0o700 });
  if (!lstatSync(dir).isDirectory()) throw Error("Expected a regular Pi agent directory.");
  let file = join(dir, "AGENTS.md");
  let original = "";
  for (const name of names) {
    const candidate = join(dir, name);
    const stat = lstatSync(candidate, { throwIfNoEntry: false });
    if (!stat) continue;
    if (!stat.isFile() || stat.nlink !== 1 || stat.size > 1024 * 1024) {
      throw Error("Skipping linked, oversized or non-regular file " + candidate);
    }
    file = candidate;
    original = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(readFileSync(file));
    break;
  }
  const next = render(original);
  if (next === original) return { file, changed: false };
  if (check) throw Error("Missing or outdated Pi WezTerm guidance in " + file);
  const tmp = file + "." + randomUUID() + ".tmp";
  try {
    writeFileSync(tmp, next, { flag: "wx", mode: 0o600 });
    renameSync(tmp, file);
  } finally {
    try { unlinkSync(tmp); } catch (e) { if (e.code !== "ENOENT") throw e; }
  }
  return { file, changed: true };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const check = process.argv[2] === "check";
    const { file, changed } = syncInstructions(process.env.PI_CODING_AGENT_DIR, check);
    if (changed) console.log("Updated " + file + ". Use /reload in running Pi sessions.");
    if (check) console.log("Pi WezTerm guidance current in " + file);
  } catch (error) {
    console.error("Pi instructions: " + error.message);
    process.exitCode = 1;
  }
}
