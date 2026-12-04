#!/usr/bin/env node
const net = require("net");
const v = process.argv[2] || "help";
const c = net.createConnection("/run/netrepair/netrepair.sock");
c.on("error", e => { console.error("cannot reach netrepaird: " + e.message); process.exit(1); });
c.setTimeout(150000); c.on("connect", () => c.end(v)); c.pipe(process.stdout);
