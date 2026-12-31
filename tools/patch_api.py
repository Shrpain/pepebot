import re, shutil, time, sys
p = "/opt/vn169/api.js"
s = open(p, encoding="utf-8").read()
bak = p + ".bak-" + time.strftime("%Y%m%d-app")
if "GET /extra-status" not in s:
    shutil.copy2(p, bak)
    anchor_cmd = '    if (typeof body.dryRun === "boolean") st.control.dryRun = body.dryRun;\n'
    assert s.count(anchor_cmd) == 1, ("cmd anchor", s.count(anchor_cmd))
    s = s.replace(anchor_cmd, anchor_cmd + '    if (body.cmd === "login" || body.cmd === "logout") st.cmd = { action: body.cmd, at: Date.now() };\n')
    extra = r'''
  // Trang thai he thong + bot phu (chi doc) cho app di dong.
  if (route === "GET /extra-status") {
    const os = (await import("node:os")).default;
    const run = (cmd, args, timeout = 2500) => new Promise((resolve) => {
      execFile(cmd, args, { timeout }, (err, stdout) => resolve(err ? "" : String(stdout || "").trim()));
    });
    const svcNames = ["coinvid-bot", "coinvid-games", "vn169", "vn169-api", "vn169-signals", "cloudflared-pepper"];
    const svcStates = await Promise.all(svcNames.map((s) => run("systemctl", ["is-active", s + ".service"])));
    const pg = await run("pgrep", ["-af", "htnr_farm.py|nro.server.ServerManager|NgocRongOnline.jar"]);
    const pgLines = pg ? pg.split("\n") : [];
    let signalsOk = false;
    try {
      const r = await fetch("http://127.0.0.1:8701/health", { signal: AbortSignal.timeout(1500) });
      signalsOk = r.ok;
    } catch {}
    let disk = null;
    try {
      const st = fs.statfsSync("/");
      disk = { total: st.blocks * st.bsize, free: st.bavail * st.bsize };
    } catch {}
    let tunnelUrl = null;
    try {
      const raw = fs.readFileSync("/opt/pepper-tunnel/cloudflared.log", "utf8");
      const m = raw.match(/https:\/\/[a-z0-9-]+\.trycloudflare\.com/g);
      if (m && m.length) tunnelUrl = m[m.length - 1];
    } catch {}
    const svc = {};
    svcNames.forEach((n, i) => { svc[n] = svcStates[i]; });
    return send(res, 200, {
      now: new Date().toISOString(),
      host: {
        hostname: os.hostname(),
        uptimeSec: Math.round(os.uptime()),
        load: os.loadavg().map((x) => Math.round(x * 100) / 100),
        cpus: os.cpus().length,
        memTotal: os.totalmem(),
        memFree: os.freemem(),
        diskTotal: disk ? disk.total : null,
        diskFree: disk ? disk.free : null,
      },
      services: svc,
      processes: {
        htnrFarm: pgLines.some((l) => l.includes("htnr_farm.py")),
        nroServer: pgLines.some((l) => l.includes("nro.server.ServerManager") || l.includes("NgocRongOnline.jar")),
        signalsOk,
      },
      tunnelUrl,
    });
  }

'''
    anchor_404 = '  return send(res, 404, { status: "not_found" });\n});'
    assert s.count(anchor_404) == 1, ("404 anchor", s.count(anchor_404))
    s = s.replace(anchor_404, extra + anchor_404)
    open(p, "w", encoding="utf-8").write(s)
    print("PATCHED, backup:", bak)
else:
    print("already patched")
