// viewer.js
// Page de la visionneuse d'animations de viewmodel : rejoue les pistes .rbxm sur le rig du jeu (rbxm.js), au FOV du jeu,
// à côté de la vidéo de référence synchronisée. Assemblée en un seul HTML par make_viewer.py ; ne contient aucune donnée.
// Voir docs/animations.md, « Visionneuse three.js ».

import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js";
import { parseRbxm, readRig, readTrack, pose } from "./rbxm.js";

const DATA = JSON.parse(document.getElementById("data").textContent);
const $ = (id) => document.getElementById(id);
const bytes = (b64) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
const GAME_FOV = 90; // CameraConfig.DEFAULT_FOV (vertical), image 16:9
const STEP = 1 / 60;

// Cette méthode permet d'afficher une erreur dans la page lorsqu'un fichier est illisible ou une image impossible.
function fail(message) {
	const box = $("err");
	box.textContent = message;
	box.hidden = !message;
}
window.addEventListener("error", (e) => fail(e.message));

// ---------------------------------------------------------------------------------------------------------------------
// Scène : pièces du viewmodel, posées à chaque image par la cinématique (three.js n'a aucune hiérarchie à connaître)

const renderer = new THREE.WebGLRenderer({ canvas: $("gl"), antialias: true, preserveDrawingBuffer: true });
renderer.toneMapping = THREE.NoToneMapping;
const scene = new THREE.Scene();
scene.background = new THREE.Color(DATA.background || "#a9c6d6");
scene.environment = new THREE.PMREMGenerator(renderer).fromScene(new RoomEnvironment(), 0.04).texture;
scene.environmentIntensity = 0.36;
const sun = new THREE.DirectionalLight(0xffffff, 1.1);
sun.position.set(-0.5, 1, 0.6);
scene.add(sun, new THREE.HemisphereLight(0xe6eeff, 0x8a8078, 0.45));

const gameCamera = new THREE.PerspectiveCamera(GAME_FOV, 16 / 9, 0.05, 200);
const freeCamera = new THREE.PerspectiveCamera(45, 16 / 9, 0.02, 200);
const orbit = new OrbitControls(freeCamera, $("gl"));
const helper = new THREE.CameraHelper(new THREE.PerspectiveCamera(GAME_FOV, 16 / 9, 0.3, 6));
helper.visible = false;
scene.add(helper);

// Cette méthode permet de placer la caméra libre à côté du bras, dirigée vers le couteau, lorsqu'on l'active.
function resetFree() {
	freeCamera.position.set(6, 2.5, 2);
	orbit.target.set(0.3, -0.6, -2.6);
	orbit.update();
}
resetFree();

const textures = new Map(), loading = [];
// Cette méthode permet de charger une carte embarquée (sRGB pour la couleur, UV non retournées comme dans Roblox).
function texture(id, srgb) {
	let t;
	loading.push(new Promise((ok, ko) => { t = new THREE.TextureLoader().load(DATA.textures[id], () => { requestDraw(); ok(); }, undefined, () => ko(new Error("carte illisible : " + id))); }));
	t.flipY = false;
	t.colorSpace = srgb ? THREE.SRGBColorSpace : THREE.NoColorSpace;
	t.wrapS = t.wrapT = THREE.RepeatWrapping;
	t.anisotropy = 8;
	return t;
}

// Cette méthode permet de construire la géométrie d'un mesh publié (boîte du mesh étirée à la taille de la pièce).
function geometry(id) {
	const m = DATA.meshes[id], g = new THREE.BufferGeometry();
	const f32 = (b) => new Float32Array(bytes(b).buffer);
	g.setAttribute("position", new THREE.BufferAttribute(f32(m.pos), 3));
	g.setAttribute("normal", new THREE.BufferAttribute(f32(m.nrm), 3));
	g.setAttribute("uv", new THREE.BufferAttribute(f32(m.uv), 2));
	g.setIndex(new THREE.BufferAttribute(new Uint32Array(bytes(m.idx).buffer), 1));
	return g;
}

const rig = readRig(parseRbxm(bytes(DATA.viewmodel))[0]);
const meshes = [];
for (const part of rig.parts) {
	const look = DATA.parts[part.name];
	if (!look || part.transparency >= 1) continue;
	const material = new THREE.MeshStandardMaterial({ roughness: 0.75, metalness: 0 });
	if (look.maps && look.maps.Color) {
		const key = JSON.stringify(look.maps);
		if (!textures.has(key)) {
			textures.set(key, { map: texture(look.maps.Color, true), normalMap: texture(look.maps.Normal, false), rm: texture(look.maps.RoughMetal, false) });
		}
		const maps = textures.get(key);
		Object.assign(material, { map: maps.map, normalMap: maps.normalMap, roughnessMap: maps.rm, metalnessMap: maps.rm, roughness: 1, metalness: 1 });
		material.normalScale.set(1, -1);
	} else {
		material.color.setRGB(...part.color, THREE.SRGBColorSpace);
	}
	const mesh = new THREE.Mesh(geometry(look.mesh), material);
	mesh.name = part.name;
	mesh.matrixAutoUpdate = false;
	mesh.frustumCulled = false;
	scene.add(mesh);
	meshes.push({ mesh, part, scale: new THREE.Matrix4().makeScale(...part.size) });
}

const matrix = new THREE.Matrix4();
// Cette méthode permet de poser toutes les pièces à l'instant `t` de la piste courante, espace caméra = espace three.js
// (repères droits, Y en haut, -Z devant, comme Roblox).
function applyPose(track, t) {
	const cf = pose(rig, track, t);
	for (const { mesh, part, scale } of meshes) {
		const { p, r } = cf.get(part.inst);
		matrix.set(r[0], r[1], r[2], p[0], r[3], r[4], r[5], p[1], r[6], r[7], r[8], p[2], 0, 0, 0, 1);
		mesh.matrix.multiplyMatrices(matrix, scale);
		mesh.matrixWorldNeedsUpdate = true;
	}
	return cf;
}

// ---------------------------------------------------------------------------------------------------------------------
// État, horloge et vidéo

const tracks = DATA.tracks.map((d) => ({ ...d, track: readTrack(parseRbxm(bytes(d.file))[0]) }));
const refs = DATA.refs;
const video = $("ref");
const state = { track: 0, ref: 0, t: 0, playing: false, speed: 1, loop: true, view: "jeu", layout: "auto", offset: 0 };
const current = () => tracks[state.track];
const reference = () => refs[state.ref] || null;
const bounds = () => {
	const r = reference();
	return { a: Math.min(0, r ? r.start + state.offset : 0), b: Math.max(current().track.length, r ? r.end + state.offset : 0) };
};

// Cette méthode permet de charger le clip d'une référence en Blob (repli sur l'URI de données si la page refuse les Blob).
const clipUrls = new Map();
function clipUrl(r) {
	if (!clipUrls.has(r.id)) clipUrls.set(r.id, URL.createObjectURL(new Blob([bytes(r.clip)], { type: "video/mp4" })));
	return clipUrls.get(r.id);
}
video.addEventListener("error", () => {
	const r = reference();
	if (r && !video.src.startsWith("data:")) video.src = "data:video/mp4;base64," + r.clip;
	else fail("La vidéo de référence ne se lit pas dans ce navigateur (H.264).");
});

// Le clip est à cadence constante : `rate` images par seconde réelle du geste, rejouées à `fps` images par seconde de clip.
// Instant du clip au milieu de l'image voulue, pour tomber sur la bonne image à coup sûr.
const clipTime = (r, t) => (Math.max(0, Math.min(r.frames - 1, Math.floor((t - state.offset - r.start) * r.rate + 1e-6))) + 0.5) / r.fps;
const realTime = (r, c) => c * (r.fps / r.rate) + r.start + state.offset;

let seeking = false, wanted = null;
// Cette méthode permet de placer la vidéo sur l'image de l'instant `t` sans empiler les recherches (la dernière gagne).
function seekVideo(t) {
	const r = reference();
	if (!r) return;
	const c = clipTime(r, t);
	if (seeking) { wanted = c; return; }
	if (Math.abs(video.currentTime - c) < 1e-4) return;
	seeking = true;
	video.currentTime = c;
}
video.addEventListener("seeked", () => {
	seeking = false;
	if (wanted !== null) { const c = wanted; wanted = null; if (Math.abs(video.currentTime - c) > 1e-4) { seeking = true; video.currentTime = c; } }
});
video.addEventListener("loadeddata", () => { seeking = false; wanted = null; seekVideo(state.t); });

let last = 0, needsDraw = true;
function requestDraw() { needsDraw = true; }

// La vidéo est copiée dans un canevas en même temps que la 3D est posée : affichée directement, elle a deux images
// d'écran d'avance (mesuré : 35 ms à ×1). `shown` = instant du geste de l'image copiée, et moment où elle est arrivée.
const refCanvas = $("refView"), refDraw = refCanvas.getContext("2d");
const shown = { t: null, at: 0 };
function copyFrame(clip) {
	const r = reference();
	if (!r || !video.videoWidth) return;
	if (refCanvas.width !== video.videoWidth) { refCanvas.width = video.videoWidth; refCanvas.height = video.videoHeight; }
	refDraw.drawImage(video, 0, 0);
	shown.t = realTime(r, clip);
	shown.at = performance.now();
	requestDraw();
}
if (video.requestVideoFrameCallback) {
	const onFrame = (_, m) => { copyFrame(m.mediaTime + 0.5 / (reference() || { fps: 50 }).fps); video.requestVideoFrameCallback(onFrame); };
	video.requestVideoFrameCallback(onFrame);
}
video.addEventListener("seeked", () => copyFrame(video.currentTime));

// Cette méthode permet d'avancer l'horloge pendant la lecture : la vidéo joue à la vitesse voulue et l'horloge se recale
// sur l'image copiée dans la page ; hors du clip, l'horloge avance seule.
function advance(now) {
	const dt = Math.min(0.1, (now - last) / 1000);
	last = now;
	if (!state.playing) return;
	const { a, b } = bounds(), r = reference();
	state.t += dt * state.speed;
	const inside = r && state.t >= r.start + state.offset && state.t < r.end + state.offset;
	if (inside && !seeking) {
		const rate = state.speed * (r.rate / r.fps);
		if (video.playbackRate !== rate) video.playbackRate = rate;
		if (video.paused) { seekVideo(state.t); video.play().catch(() => {}); }
		else {
			if (!video.requestVideoFrameCallback) copyFrame(video.currentTime);
			const target = shown.t + Math.min(0.05, (now - shown.at) / 1000) * state.speed, gap = target - state.t;
			if (Math.abs(gap) > 0.25) seekVideo(state.t);
			else state.t += gap * 0.3;
		}
	} else if (!inside && !video.paused) video.pause();
	if (state.t >= b) {
		if (state.loop) { state.t = a; video.pause(); seekVideo(a); } else { state.t = b; setPlaying(false); }
	}
	requestDraw();
}

function setPlaying(on) {
	state.playing = on;
	last = performance.now();
	if (!on) { video.pause(); seekVideo(state.t); }
	$("play").textContent = on ? "Pause" : "Lecture";
	requestDraw();
}

// Cette méthode permet de placer tout (3D, vidéo, barre) à l'instant `t`, borné à la durée affichée.
function seek(t) {
	const { a, b } = bounds();
	state.t = Math.max(a, Math.min(b, t));
	seekVideo(state.t);
	requestDraw();
}

// ---------------------------------------------------------------------------------------------------------------------
// Dessin

function draw() {
	const free = state.view === "libre";
	applyPose(current().track, state.t);
	helper.visible = free;
	renderer.render(scene, free ? freeCamera : gameCamera);
	const { a, b } = bounds(), t = state.t, len = current().track.length, r = reference();
	$("bar").value = String(t);
	$("cursor").style.left = `${((t - a) / (b - a)) * 100}%`;
	$("time").textContent = `${t.toFixed(3)} s · image ${Math.round(t * 60)} (60 i/s)`;
	$("usNote").textContent = t < 0 ? "avant le départ" : t > len ? "piste finie (dernière pose)" : `${t.toFixed(2)} / ${len.toFixed(2)} s`;
	if (r) {
		const rt = t - state.offset, phase = (r.phases || []).find((p) => rt >= p[0] && rt < p[1]);
		$("refNote").textContent = rt < r.start || rt > r.end ? "hors du clip" : `${rt.toFixed(2)} s`;
		$("phase").textContent = phase ? phase[2] : "";
	}
}

function loop(now) {
	advance(now);
	if (state.view === "libre" && orbit.update()) requestDraw();
	if (needsDraw) { needsDraw = false; draw(); }
	requestAnimationFrame(loop);
}

// Cette méthode permet de disposer les deux images 16:9 (côte à côte, empilées ou superposées) aussi grandes que possible.
function layout() {
	const stage = $("stage"), w = stage.clientWidth;
	const room = Math.max(200, window.innerHeight - $("top").offsetHeight - $("controls").offsetHeight - 24);
	const side = Math.min((w - 6) / 2, (room * 16) / 9), stack = Math.min(w, (((room - 6) / 2) * 16) / 9);
	let mode = state.layout;
	if (!reference()) mode = "seul";
	else if (mode === "auto") mode = side >= stack ? "cote" : "pile";
	const width = Math.floor(mode === "cote" ? side : mode === "pile" ? stack : Math.min(w, (room * 16) / 9));
	stage.dataset.mode = mode;
	stage.style.setProperty("--w", width + "px");
	const height = Math.round((width * 9) / 16);
	renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
	renderer.setSize(width, height, false);
	refCanvas.style.opacity = mode === "superpose" ? $("mix").value : "1";
	$("mixBox").hidden = state.layout !== "superpose";
	requestDraw();
}

// Cette méthode permet de redessiner les repères de la barre de temps : durée de la piste, clip et phases du relevé.
function marks() {
	const { a, b } = bounds(), r = reference(), pct = (t) => ((t - a) / (b - a)) * 100;
	const bar = $("bar");
	bar.min = String(a); bar.max = String(b); bar.step = "any";
	const html = [`<i class="us" style="left:${pct(0)}%;width:${pct(current().track.length) - pct(0)}%"></i>`];
	for (const p of (r && r.phases) || []) {
		html.push(`<i class="ph" style="left:${pct(p[0] + state.offset)}%;width:${pct(p[1] + state.offset) - pct(p[0] + state.offset)}%"></i>`);
	}
	$("marks").innerHTML = html.join("");
	$("offsetOut").textContent = `${state.offset >= 0 ? "+" : "−"}${Math.abs(state.offset).toFixed(3)} s`;
}

function selectRef(i) {
	state.ref = i;
	const r = reference();
	$("refSel").value = String(i);
	$("refTitle").textContent = r ? r.label : "aucune référence";
	video.pause();
	seeking = false; wanted = null;
	if (r) { video.src = clipUrl(r); video.load(); } else { video.removeAttribute("src"); video.load(); }
	marks(); layout(); seek(state.t);
}

function selectTrack(i) {
	state.track = i;
	const d = current();
	for (const [k, b] of [...$("tracks").children].entries()) b.setAttribute("aria-pressed", String(k === i));
	$("usTitle").textContent = d.label;
	state.offset = d.offset || 0;
	state.t = 0;
	selectRef(refs.findIndex((r) => r.id === d.ref));
	seek(bounds().a);
}

function trackButtons() {
	$("tracks").replaceChildren(...tracks.map((d, i) => {
		const b = document.createElement("button");
		b.textContent = d.short || d.label;
		b.onclick = () => selectTrack(i);
		return b;
	}));
}

// Cette méthode permet d'ajouter une piste .rbxm choisie ou déposée dans la page, sans régénérer la visionneuse.
async function addFile(file) {
	try {
		const root = parseRbxm(new Uint8Array(await file.arrayBuffer()))[0];
		tracks.push({ id: file.name, label: file.name, short: file.name.replace(/\.rbxm$/, ""), ref: (reference() || {}).id, offset: state.offset, track: readTrack(root) });
		fail("");
		trackButtons();
		selectTrack(tracks.length - 1);
	} catch (e) { fail(`${file.name} : ${e.message}`); }
}

// ---------------------------------------------------------------------------------------------------------------------
// Commandes

for (const [i, r] of [...refs.entries(), [-1, { label: "aucune" }]]) $("refSel").add(new Option(r.label, String(i)));
$("refSel").onchange = (e) => selectRef(Number(e.target.value));
const group = (id, key, after) => {
	for (const b of $(id).children) b.onclick = () => {
		state[key] = key === "speed" ? Number(b.value) : b.value;
		for (const o of $(id).children) o.setAttribute("aria-pressed", String(o === b));
		after();
	};
};
group("speeds", "speed", requestDraw);
group("views", "view", () => { if (state.view === "libre") resetFree(); orbit.enabled = state.view === "libre"; requestDraw(); });
group("layouts", "layout", layout);
orbit.enabled = false;
orbit.addEventListener("change", requestDraw);
$("play").onclick = () => setPlaying(!state.playing);
const step = (n) => { setPlaying(false); seek((Math.round(state.t / STEP) + n) * STEP); };
$("prev").onclick = () => step(-1);
$("next").onclick = () => step(1);
$("loop").onchange = (e) => { state.loop = e.target.checked; };
$("bar").oninput = (e) => { if (state.playing) setPlaying(false); seek(Number(e.target.value)); };
$("mix").oninput = layout;
const nudge = (d) => { state.offset = Math.round((state.offset + d) * 1000) / 1000; marks(); seek(state.t); };
$("offMinus").onclick = () => nudge(-1 / 60);
$("offPlus").onclick = () => nudge(1 / 60);
$("file").onchange = (e) => { for (const f of e.target.files) addFile(f); e.target.value = ""; };
document.addEventListener("dragover", (e) => e.preventDefault());
document.addEventListener("drop", (e) => { e.preventDefault(); for (const f of e.dataTransfer.files) addFile(f); });
document.addEventListener("keydown", (e) => {
	if (e.target.matches("select")) return;
	if (e.key === " ") { e.preventDefault(); if (document.activeElement && document.activeElement !== document.body) document.activeElement.blur(); setPlaying(!state.playing); }
	else if (e.key === "ArrowLeft" || e.key === "ArrowRight") { e.preventDefault(); step((e.key === "ArrowLeft" ? -1 : 1) * (e.shiftKey ? 6 : 1)); }
});
// disposition reportée à l'image suivante : la refaire dans l'observateur le rappelle en boucle
new ResizeObserver(() => requestAnimationFrame(layout)).observe($("stage"));
window.addEventListener("resize", layout);

// Accès pour les outils (capture.mjs) : pose, image rendue et CFrames, sans passer par l'interface.
window.viewer = {
	tracks: () => tracks.map((d) => ({ id: d.id, length: d.track.length })),
	refs: () => refs.map(({ id, start, end }) => ({ id, start, end })),
	// Cette méthode permet de rendre une image de la piste à la taille voulue (PNG en URI de données) en vue de jeu.
	shot(id, t, width = 1920, height = 1080, background = null) {
		const saved = scene.background;
		if (background) scene.background = new THREE.Color(background);
		applyPose(tracks.find((d) => d.id === id).track, t);
		helper.visible = false;
		renderer.setPixelRatio(1);
		renderer.setSize(width, height, false);
		renderer.render(scene, gameCamera);
		const url = $("gl").toDataURL("image/png");
		scene.background = saved;
		layout();
		return url;
	},
	cframes(id, t) {
		const cf = pose(rig, tracks.find((d) => d.id === id).track, t);
		return Object.fromEntries([...cf].map(([k, v]) => [k.name, [...v.p, ...v.r]]));
	},
	ready: Promise.all(loading).then(() => true), // toutes les cartes chargées
	sizes: () => Object.fromEntries(rig.parts.map((p) => [p.name, p.size])),
	state,
	seek,
	setPlaying,
	video,
	shown,
};

// Composition « référence | nous » pour capture.mjs video : une image par instant, vidéo attendue à chaque fois.
const sheet = document.createElement("canvas");
window.compose = {
	// Cette méthode permet de choisir la piste et la référence d'une vidéo ; rend l'intervalle de temps à couvrir.
	async start(id, refId) {
		// « a+b » : plusieurs pistes côte à côte ; la première donne le décalage et la référence
		setPlaying(false);
		this.panes = id.split("+").map((i) => tracks.find((d) => d.id === i));
		selectTrack(tracks.indexOf(this.panes[0]));
		if (refId) selectRef(refs.findIndex((r) => r.id === refId));
		if (reference() && video.readyState < 2) await new Promise((ok) => video.addEventListener("loadeddata", ok, { once: true }));
		const { a, b } = bounds();
		return { a, b: Math.max(b, ...this.panes.map((d) => d.track.length)) };
	},
	// Cette méthode permet de rendre les images k0 à k1 (cadence `rate` par seconde réelle depuis `a`), en JPEG.
	async batch(k0, k1, a, rate, speed, w, h) {
		const panes = this.panes, full = w * (panes.length + 1);
		sheet.width = full; sheet.height = h;
		const g = sheet.getContext("2d"), out = [], r = reference();
		renderer.setPixelRatio(1);
		renderer.setSize(w, h, false);
		for (let k = k0; k < k1; k++) {
			const t = a + k / rate;
			g.fillStyle = "#111"; g.fillRect(0, 0, full, h);
			if (r) {
				const c = clipTime(r, t);
				if (Math.abs(video.currentTime - c) > 1e-4) {
					await new Promise((ok) => { video.addEventListener("seeked", ok, { once: true }); video.currentTime = c; });
				}
				g.drawImage(video, 0, 0, w, h);
			}
			helper.visible = false;
			for (const [i, d] of panes.entries()) {
				applyPose(d.track, t);
				renderer.render(scene, gameCamera);
				g.drawImage($("gl"), w * (i + 1), 0, w, h);
			}
			g.fillStyle = "rgba(12,15,18,.72)"; g.fillRect(0, 0, full, 30);
			g.font = "18px system-ui, sans-serif"; g.fillStyle = "#fff";
			g.fillText(`${r ? r.label : ""}`, 8, 21);
			for (const [i, d] of panes.entries()) g.fillText(d.label, w * (i + 1) + 8, 21);
			g.textAlign = "right"; g.fillText(`${speed}   ${t.toFixed(3)} s`, full - 8, 21); g.textAlign = "left";
			out.push(sheet.toDataURL("image/jpeg", 0.93));
		}
		return out;
	},
};

trackButtons();
selectTrack(0);
requestAnimationFrame((now) => { last = now; loop(now); });
