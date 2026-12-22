// poses.mjs
// Écrit les CFrames (espace caméra) de toutes les pièces du viewmodel pendant des pistes .rbxm, lues par rbxm.js comme dans
// la visionneuse. Lancer d'abord make_viewer.py une fois (il installe esbuild et fzstd dans %LOCALAPPDATA%/csgo-anim-viewer).
//
//   node tools/anim/viewer/poses.mjs <viewmodel.rbxm> <sortie.json> <images par seconde> <Id>=<piste.rbxm> [...]

import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const [vm, out, fps, ...specs] = process.argv.slice(2);
if (!specs.length) {
	console.error("usage : node poses.mjs <viewmodel.rbxm> <sortie.json> <images par seconde> <Id>=<piste.rbxm> [...]");
	process.exit(2);
}
const here = path.dirname(fileURLToPath(import.meta.url));
const modules = path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), ".cache"), "csgo-anim-viewer", "node_modules");
const bundle = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "csgo-poses-")), "rbxm.mjs");
execFileSync("node", [path.join(modules, "esbuild", "bin", "esbuild"), path.join(here, "rbxm.js"), "--bundle", "--format=esm", `--outfile=${bundle}`, "--log-level=warning"], { env: { ...process.env, NODE_PATH: modules } });
const { parseRbxm, readRig, readTrack, pose } = await import(pathToFileURL(bundle).href);

const load = (file) => parseRbxm(new Uint8Array(fs.readFileSync(file)))[0];
const rig = readRig(load(vm));
const result = { sizes: Object.fromEntries(rig.parts.map((p) => [p.name, p.size])), tracks: {} };
for (const spec of specs) {
	const cut = spec.indexOf("="), track = readTrack(load(spec.slice(cut + 1))), frames = [];
	for (let k = 0; k <= Math.round(track.length * fps); k++) {
		const t = Math.min(k / fps, track.length), frame = { t };
		for (const [inst, cf] of pose(rig, track, t)) frame[inst.name] = [...cf.p, ...cf.r];
		frames.push(frame);
	}
	result.tracks[spec.slice(0, cut)] = { length: track.length, frames };
}
fs.writeFileSync(out, JSON.stringify(result));
console.log(out, Object.keys(result.tracks).join(", "));
