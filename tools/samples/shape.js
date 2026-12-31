const fs = require("fs"), path = require("path");
const dir = process.argv[2];
const shape = (v, depth = 0) => {
  if (v === null) return "null";
  if (Array.isArray(v)) return `[${v.length}]` + (v.length ? " " + shape(v[0], depth + 1) : "");
  if (typeof v === "object") {
    if (depth > 2) return "{...}";
    return "{" + Object.keys(v).map(k => `${k}:${shape(v[k], depth + 1)}`).join(", ") + "}";
  }
  if (typeof v === "string") return `"${v.slice(0, 60).replace(/\n/g, "\\n")}"`;
  return String(v);
};
for (const f of ["status","control","config","log","signals","risk","coinvid-bot","coinvid-games","coinvid-demo"]) {
  const raw = fs.readFileSync(path.join(dir, f + ".json"), "utf8");
  let j; try { j = JSON.parse(raw); } catch (e) { console.log("=== " + f + " === INVALID JSON: " + raw.slice(0, 200)); continue; }
  console.log("=== " + f + " ===\n" + shape(j));
}
const games = JSON.parse(fs.readFileSync(path.join(dir, "coinvid-games.json"), "utf8"));
console.log("--- games keys:", Object.keys(games.state.games), "RG1M:", JSON.stringify(games.state.games.RG1M).slice(0, 600));
console.log("--- log sample:", JSON.stringify(JSON.parse(fs.readFileSync(path.join(dir, "log.json"), "utf8")).lines.slice(-3), null, 1));
