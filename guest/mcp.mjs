// Only Docker proxy placeholders belong in this file and Pi's server configuration.
import { existsSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { isDeepStrictEqual } from "node:util";

function presets(box) {
  return {
    learn: { url: "https://learn.microsoft.com/api/mcp" },
    radius: {
      url: "https://radius.pi.dev/mcp",
      headers: { Authorization: "Bearer ${RADIUS_API_KEY}" },
      exposure: "hidden",
      toolExposure: { tools_webSearch_run: "codemode" },
    },
    github: {
      url: "https://api.githubcopilot.com/mcp/readonly",
      headers: { Authorization: "Bearer piw-github-" + box },
      enabled: false,
    },
    brave: {
      command: "/opt/piw/brave/node_modules/.bin/brave-search-mcp-server",
      env: { BRAVE_API_KEY: "piw-brave-" + box, BRAVE_MCP_ENABLED_TOOLS: "brave_web_search" },
      enabled: false,
    },
  };
}

function object(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

export function configure(dir, box, service, checkOnly = false) {
  if (!/^piw-[a-z][a-z0-9-]{0,35}-[a-f0-9]{12}$/.test(box)) throw Error("Invalid project sandbox.");
  if (service && !["github", "brave"].includes(service)) throw Error("Invalid MCP service.");
  const path = join(dir, "mcp.json");
  let config = {};
  if (existsSync(path)) {
    try { config = JSON.parse(readFileSync(path, "utf8")); }
    catch { throw Error("Could not read mcp.json. Fix the file and retry piw mcp."); }
  }
  if (!object(config) || ("mcpServers" in config && !object(config.mcpServers))) {
    throw Error("Expected an object with mcpServers in mcp.json. No changes made.");
  }
  const servers = config.mcpServers ??= {};
  let changed = false;
  for (const [name, preset] of Object.entries(presets(box))) {
    if (!Object.hasOwn(servers, name)) {
      servers[name] = preset;
      changed = true;
    }
    if (service !== name) continue;
    // Never enable or send credentials to an existing user-defined endpoint.
    if (!isDeepStrictEqual({ ...servers[name], enabled: false }, preset)) {
      throw Error("Custom " + name + " configuration found. Rename it before using the managed preset.");
    }
    if (servers[name].enabled !== true) {
      servers[name].enabled = true;
      changed = true;
    }
  }
  if (changed && !checkOnly) {
    const tmp = path + "." + process.pid + ".tmp";
    writeFileSync(tmp, JSON.stringify(config, null, 2) + "\n", { flag: "wx", mode: 0o600 });
    renameSync(tmp, path);
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [, , box, service, flag] = process.argv;
  configure(process.env.PI_CODING_AGENT_DIR, box, service, flag === "--check");
}
