// capture.mjs
// Pilote la visionneuse dans un navigateur sans interface (Edge ou Chrome du poste) : images d'une piste, copie d'écran de
// la page, vidéo « référence | nous ». Aucun Studio requis. Lancer d'abord make_viewer.py une fois (il installe
// playwright-core dans %LOCALAPPDATA%/csgo-anim-viewer).
//
//   node tools/anim/viewer/capture.mjs shots <visionneuse.html> <dossier> <Piste>@<t>[,<t>…] [...] [--fond=#rrggbb]   images 1920 x 1080
//   node tools/anim/viewer/capture.mjs page  <visionneuse.html> <sortie.png> <largeur>x<hauteur> [<Piste>@<t>] [vue] [disposition]
//   node tools/anim/viewer/capture.mjs video <visionneuse.html> <sortie.mp4> <Piste>[+<Piste>…][:<référence>] [...]
// « Ancienne+Nouvelle:ref » : un volet par piste à droite de la référence. La vidéo montre chaque piste à x1 (60 i/s) puis à x0,25 (240 instants par seconde réelle, tous différents).

import { spawn } from "node:child_process";
import fs from "node:fs";
import { createRequire } from "node:module";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";

const CACHE = path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), ".cache"), "csgo-anim-viewer");
const { chromium } = createRequire(path.join(CACHE, "package.json"))("playwright-core");
const BROWSERS = [
	"C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
	"C:/Program Files/Google/Chrome/Application/chrome.exe",
	"/usr/bin/google-chrome",
];

const args = process.argv.slice(2), fond = (args.find((a) => a.startsWith("--fond=")) || "").slice(7) || null;
const [mode, html, out, ...rest] = args.filter((a) => !a.startsWith("--"));
if (!mode || !html || !out) {
	console.error("usage : node capture.mjs shots|page|video <visionneuse.html> <sortie> ...");
	process.exit(2);
}

// Cette méthode permet d'ouvrir la visionneuse dans un navigateur sans interface et d'attendre ses cartes et son clip.
async function open(width, height) {
	const browser = await chromium.launch({
		executablePath: BROWSERS.find((p) => fs.existsSync(p)),
		args: ["--use-angle=default", "--enable-gpu", "--ignore-gpu-blocklist", "--allow-file-access-from-files"],
	});
	const page = await browser.newPage({ viewport: { width, height } });
	page.on("pageerror", (e) => console.error("[page]", e.message));
	page.on("console", (m) => { if (m.type() === "error") console.error("[page]", m.text()); });
	await page.goto(pathToFileURL(path.resolve(html)).href);
	await page.waitForFunction(() => window.viewer && window.viewer.video.readyState >= 2, null, { timeout: 60000 });
	await page.evaluate(() => window.viewer.ready);
	await page.waitForTimeout(300);
	return { browser, page };
}

const parse = (spec) => { const [id, list] = spec.split("@"); return { id, times: (list || "0").split(",").map(Number) }; };
const save = (file, url) => fs.writeFileSync(file, Buffer.from(url.split(",")[1], "base64"));

if (mode === "shots") {
	fs.mkdirSync(out, { recursive: true });
	const { browser, page } = await open(1200, 800);
	const frames = {};
	for (const spec of rest) {
		const { id, times } = parse(spec);
		for (const t of times) {
			const name = `${id}_${t.toFixed(3)}`;
			save(path.join(out, name + ".png"), await page.evaluate(([i, x, f]) => window.viewer.shot(i, x, 1920, 1080, f), [id, t, fond]));
			frames[name] = await page.evaluate(([i, x]) => window.viewer.cframes(i, x), [id, t]);
		}
	}
	fs.writeFileSync(path.join(out, "cframes.json"), JSON.stringify(frames));
	fs.writeFileSync(path.join(out, "sizes.json"), JSON.stringify(await page.evaluate(() => window.viewer.sizes())));
	await browser.close();
	console.log(Object.keys(frames).length, "images ->", out);
} else if (mode === "page") {
	const [width, height] = (rest[0] || "1280x800").split("x").map(Number);
	const { browser, page } = await open(width, height);
	if (rest[1]) {
		const { id, times } = parse(rest[1]);
		const index = await page.evaluate((i) => window.viewer.tracks().findIndex((d) => d.id === i), id);
		await page.locator("#tracks button").nth(index).click();
		for (const value of rest.slice(2)) await page.locator(`button[value="${value}"]`).click();
		await page.waitForTimeout(400);
		await page.evaluate((t) => window.viewer.seek(t), times[0]);
		await page.waitForTimeout(600);
	}
	await page.screenshot({ path: out });
	const over = await page.evaluate(() => [document.documentElement.scrollWidth - innerWidth, document.documentElement.scrollHeight - innerHeight]);
	await browser.close();
	console.log(out, "débordement horizontal / vertical (px) :", over.join(" / "));
} else if (mode === "video") {
	const { browser, page } = await open(1200, 800);
	const panes = Math.max(...rest.map((s) => s.split(":")[0].split("+").length)), [W, H] = panes > 1 ? [800, 450] : [960, 540];
	const ffmpeg = spawn("ffmpeg", ["-v", "error", "-y", "-f", "image2pipe", "-c:v", "mjpeg", "-framerate", "60", "-i", "-", "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out], { stdio: ["pipe", "inherit", "inherit"] });
	const done = new Promise((ok, ko) => ffmpeg.on("close", (c) => (c ? ko(new Error("ffmpeg " + c)) : ok())));
	let total = 0;
	for (const spec of rest) {
		const [id, ref] = spec.split(":");
		const span = await page.evaluate(([i, r]) => window.compose.start(i, r), [id, ref || null]);
		for (const [speed, rate] of [["×1", 60], ["×0,25", 240]]) {
			const n = Math.ceil((span.b - span.a) * rate);
			for (let k = 0; k < n; k += 24) {
				// par paquets : l'aller-retour avec la page coûte plus que le rendu
				const list = await page.evaluate(([k0, k1, a, r, s, w, h]) => window.compose.batch(k0, k1, a, r, s, w, h), [k, Math.min(n, k + 24), span.a, rate, speed, W, H]);
				for (const url of list) if (!ffmpeg.stdin.write(Buffer.from(url.split(",")[1], "base64"))) await new Promise((ok) => ffmpeg.stdin.once("drain", ok));
				total += list.length;
			}
		}
	}
	ffmpeg.stdin.end();
	await done;
	await browser.close();
	console.log(out, total, "images,", (total / 60).toFixed(1), "s");
} else {
	console.error("mode inconnu : " + mode);
	process.exit(2);
}
