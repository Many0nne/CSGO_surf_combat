// rbxm.js
// Lecture des .rbxm (format binaire de Roblox) et cinématique d'un viewmodel : même fichier de piste que celui publié
// vers Roblox (KeyframeSequence), même rig que celui du jeu (Motor6D, soudures). Module partagé par la visionneuse
// (viewer.js) et par les contrôles en ligne de commande (measure.mjs). Voir docs/animations.md, « Visionneuse three.js ».

import { decompress as zstdDecompress } from "fzstd";

const MAGIC = [0x3c, 0x72, 0x6f, 0x62, 0x6c, 0x6f, 0x78, 0x21, 0x89, 0xff, 0x0d, 0x0a, 0x1a, 0x0a];

// ---------------------------------------------------------------------------------------------------------------------
// Décompression

// Cette méthode permet de décompresser un bloc LZ4 brut lorsqu'un morceau du fichier est compressé ainsi (Lune, Rojo).
function lz4(src, size) {
	const out = new Uint8Array(size);
	let i = 0, o = 0;
	while (i < src.length) {
		const token = src[i++];
		let n = token >> 4;
		if (n === 15) { let b; do { b = src[i++]; n += b; } while (b === 255); }
		out.set(src.subarray(i, i + n), o);
		i += n; o += n;
		if (i >= src.length) break;
		const offset = src[i] | (src[i + 1] << 8);
		i += 2;
		n = token & 15;
		if (n === 15) { let b; do { b = src[i++]; n += b; } while (b === 255); }
		for (n += 4; n > 0; n--) { out[o] = out[o - offset]; o++; }
	}
	return out;
}

// ---------------------------------------------------------------------------------------------------------------------
// Lecture du format

const NORMALS = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [-1, 0, 0], [0, -1, 0], [0, 0, -1]];

// Cette méthode permet de retrouver la matrice (lignes) d'une rotation droite écrite sur un octet par Roblox.
function shortRotation(id) {
	const x = NORMALS[Math.floor((id - 1) / 6)], y = NORMALS[(id - 1) % 6];
	const z = [x[1] * y[2] - x[2] * y[1], x[2] * y[0] - x[0] * y[2], x[0] * y[1] - x[1] * y[0]];
	return [x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2]];
}

class Reader {
	constructor(u8) { this.u8 = u8; this.view = new DataView(u8.buffer, u8.byteOffset, u8.byteLength); this.p = 0; }
	byte() { return this.u8[this.p++]; }
	u32() { const v = this.view.getUint32(this.p, true); this.p += 4; return v; }
	f32() { const v = this.view.getFloat32(this.p, true); this.p += 4; return v; }
	string() { const n = this.u32(); const s = this.u8.subarray(this.p, this.p + n); this.p += n; return s; }
	text() { return new TextDecoder().decode(this.string()); }
	// entiers de 32 bits gros-boutistes dont les octets sont rangés par colonnes
	columns(n) {
		const out = new Uint32Array(n), a = this.u8, p = this.p;
		for (let i = 0; i < n; i++) out[i] = ((a[p + i] << 24) | (a[p + n + i] << 16) | (a[p + 2 * n + i] << 8) | a[p + 3 * n + i]) >>> 0;
		this.p += 4 * n;
		return out;
	}
	ints(n) { return Array.from(this.columns(n), (v) => (v >>> 1) ^ -(v & 1)); }
	floats(n) {
		const raw = this.columns(n), bits = new Uint32Array(n);
		for (let i = 0; i < n; i++) bits[i] = ((raw[i] >>> 1) | ((raw[i] & 1) << 31)) >>> 0;
		return Array.from(new Float32Array(bits.buffer));
	}
	refs(n) { let sum = 0; return this.ints(n).map((d) => (sum += d)); }
	vectors(n) { const x = this.floats(n), y = this.floats(n), z = this.floats(n); return x.map((v, i) => [v, y[i], z[i]]); }
}

// Cette méthode permet de lire les valeurs d'une propriété pour les `n` instances d'une classe, selon son type ;
// renvoie null pour un type inutile à la visionneuse (la propriété est ignorée).
function readValues(r, type, n) {
	const each = (f) => Array.from({ length: n }, f);
	switch (type) {
		case 0x01: return each(() => r.text());
		case 0x02: return each(() => r.byte() !== 0);
		case 0x03: return r.ints(n);
		case 0x04: return r.floats(n);
		case 0x05: return each(() => { const v = r.view.getFloat64(r.p, true); r.p += 8; return v; });
		case 0x0c: case 0x0e: return r.vectors(n);
		case 0x10: {
			const rot = each(() => { const id = r.byte(); return id ? shortRotation(id) : Array.from({ length: 9 }, () => r.f32()); });
			return r.vectors(n).map((p, i) => ({ p, r: rot[i] }));
		}
		case 0x12: return Array.from(r.columns(n));
		case 0x13: return r.refs(n);
		case 0x1a: { const a = r.u8.subarray(r.p, r.p + 3 * n); r.p += 3 * n; return each((_, i) => [a[i] / 255, a[n + i] / 255, a[2 * n + i] / 255]); }
		case 0x22: {
			const kinds = r.ints(n), uris = Array.from({ length: r.u32() }, () => r.text());
			let k = 0;
			return kinds.map((kind) => (kind === 1 ? uris[k++] : ""));
		}
		default: return null;
	}
}

// Cette méthode permet de lire un .rbxm et de rendre ses instances racines ({ className, name, props, parent, children }),
// les propriétés de type Ref pointant directement vers l'instance visée.
export function parseRbxm(bytes) {
	const u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
	if (!MAGIC.every((b, i) => u8[i] === b)) throw new Error("ce fichier n'est pas un .rbxm binaire");
	const file = new Reader(u8);
	file.p = 32;
	const classes = new Map(), byRef = new Map(), refProps = [], roots = [];
	while (file.p < u8.length) {
		const name = String.fromCharCode(...u8.subarray(file.p, file.p + 4)).replace(/\0/g, "");
		file.p += 4;
		const packed = file.u32(), size = file.u32();
		file.p += 4;
		const body = u8.subarray(file.p, file.p + (packed || size));
		file.p += packed || size;
		if (name === "END") break;
		if (name !== "INST" && name !== "PROP" && name !== "PRNT") continue;
		const zstd = packed && body[0] === 0x28 && body[1] === 0xb5 && body[2] === 0x2f && body[3] === 0xfd;
		const r = new Reader(!packed ? body : zstd ? zstdDecompress(body) : lz4(body, size));
		if (name === "INST") {
			const id = r.u32(), className = r.text();
			r.byte();
			const list = r.refs(r.u32()).map((ref) => {
				const inst = { className, name: className, props: {}, parent: null, children: [] };
				byRef.set(ref, inst);
				return inst;
			});
			classes.set(id, list);
		} else if (name === "PROP") {
			const list = classes.get(r.u32()), prop = r.text(), type = r.byte();
			const values = readValues(r, type, list.length);
			if (!values) continue;
			list.forEach((inst, i) => { inst.props[prop] = values[i]; });
			if (prop === "Name") list.forEach((inst, i) => { inst.name = values[i]; });
			if (type === 0x13) refProps.push([list, prop]);
		} else {
			r.byte();
			const n = r.u32(), children = r.refs(n), parents = r.refs(n);
			children.forEach((ref, i) => {
				const inst = byRef.get(ref), parent = byRef.get(parents[i]);
				if (parent) { inst.parent = parent; parent.children.push(inst); } else roots.push(inst);
			});
		}
	}
	for (const [list, prop] of refProps) for (const inst of list) inst.props[prop] = byRef.get(inst.props[prop]) || null;
	return roots;
}

// Cette méthode permet de lister une instance et tous ses descendants.
export function descendants(inst, out = []) {
	out.push(inst);
	for (const c of inst.children) descendants(c, out);
	return out;
}

// ---------------------------------------------------------------------------------------------------------------------
// CFrames ({ p: [x, y, z], r: 9 nombres par lignes })

export const IDENTITY = { p: [0, 0, 0], r: [1, 0, 0, 0, 1, 0, 0, 0, 1] };

export function apply(a, v) {
	const { p, r } = a;
	return [
		p[0] + r[0] * v[0] + r[1] * v[1] + r[2] * v[2],
		p[1] + r[3] * v[0] + r[4] * v[1] + r[5] * v[2],
		p[2] + r[6] * v[0] + r[7] * v[1] + r[8] * v[2],
	];
}

export function mul(a, b) {
	const x = a.r, y = b.r, r = new Array(9);
	for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) r[3 * i + j] = x[3 * i] * y[j] + x[3 * i + 1] * y[3 + j] + x[3 * i + 2] * y[6 + j];
	return { p: apply(a, b.p), r };
}

export function inverse(a) {
	const m = a.r, r = [m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8]];
	const q = apply({ p: [0, 0, 0], r }, a.p);
	return { p: [-q[0], -q[1], -q[2]], r };
}

function toQuaternion(m) {
	const t = m[0] + m[4] + m[8];
	let q;
	if (t > 0) { const s = Math.sqrt(t + 1) * 2; q = [(m[7] - m[5]) / s, (m[2] - m[6]) / s, (m[3] - m[1]) / s, s / 4]; }
	else if (m[0] > m[4] && m[0] > m[8]) { const s = Math.sqrt(1 + m[0] - m[4] - m[8]) * 2; q = [s / 4, (m[1] + m[3]) / s, (m[2] + m[6]) / s, (m[7] - m[5]) / s]; }
	else if (m[4] > m[8]) { const s = Math.sqrt(1 + m[4] - m[0] - m[8]) * 2; q = [(m[1] + m[3]) / s, s / 4, (m[5] + m[7]) / s, (m[2] - m[6]) / s]; }
	else { const s = Math.sqrt(1 + m[8] - m[0] - m[4]) * 2; q = [(m[2] + m[6]) / s, (m[5] + m[7]) / s, s / 4, (m[3] - m[1]) / s]; }
	const n = Math.hypot(...q);
	return q.map((v) => v / n);
}

function fromQuaternion([x, y, z, w]) {
	return [
		1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w),
		2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w),
		2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y),
	];
}

// Cette méthode permet d'interpoler deux CFrames comme l'Animator (position linéaire, rotation par le plus court arc).
export function lerp(a, b, u) {
	const qa = toQuaternion(a.r);
	let qb = toQuaternion(b.r), d = qa[0] * qb[0] + qa[1] * qb[1] + qa[2] * qb[2] + qa[3] * qb[3];
	if (d < 0) { qb = qb.map((v) => -v); d = -d; }
	let wa = 1 - u, wb = u;
	if (d < 0.99999) { const th = Math.acos(Math.min(1, d)); wa = Math.sin((1 - u) * th) / Math.sin(th); wb = Math.sin(u * th) / Math.sin(th); }
	const q = qa.map((v, i) => v * wa + qb[i] * wb), n = Math.hypot(...q);
	return { p: a.p.map((v, i) => v + (b.p[i] - v) * u), r: fromQuaternion(q.map((v) => v / n)) };
}

// Cette méthode permet de mesurer l'angle (degrés) entre deux orientations, lorsqu'on contrôle une pose.
export function angleBetween(a, b) {
	const r = mul({ p: [0, 0, 0], r: inverse({ p: [0, 0, 0], r: a.r }).r }, { p: [0, 0, 0], r: b.r }).r;
	const s = Math.hypot(r[7] - r[5], r[2] - r[6], r[3] - r[1]) / 2;
	return (Math.atan2(s, (r[0] + r[4] + r[8] - 1) / 2) * 180) / Math.PI;
}

// ---------------------------------------------------------------------------------------------------------------------
// Rig et piste

const PART_CLASSES = new Set(["Part", "MeshPart", "UnionOperation"]);

// Cette méthode permet d'extraire le rig d'un viewmodel : pièces visibles et articulations rangées de la caméra
// (PrimaryPart) vers le bout, soudures comprises.
export function readRig(root) {
	const all = descendants(root), camera = root.props.PrimaryPart;
	if (!camera) throw new Error("viewmodel sans PrimaryPart");
	const parts = all.filter((d) => PART_CLASSES.has(d.className)).map((d) => ({
		name: d.name,
		mesh: d.className === "MeshPart",
		size: d.props.size || d.props.Size,
		color: d.props.Color3uint8 || d.props.Color || [0.64, 0.64, 0.64],
		transparency: d.props.Transparency || 0,
		inst: d,
	}));
	const links = [];
	for (const d of all) {
		if (d.className === "Motor6D" || d.className === "Weld") {
			const { Part0: a, Part1: b, C0, C1 } = d.props;
			if (a && b) links.push({ a, b, C0, C1, motor: d.className === "Motor6D" });
		} else if (d.className === "WeldConstraint") {
			const a = d.props.Part0Internal, b = d.props.Part1Internal;
			if (a && b) links.push({ a, b, C0: mul(inverse(a.props.CFrame), b.props.CFrame), C1: IDENTITY, motor: false });
		}
	}
	// ordre de résolution : chaque articulation part d'une pièce déjà placée
	const placed = new Set([camera]), order = [], left = [...links];
	for (let moved = true; moved; ) {
		moved = false;
		for (let i = 0; i < left.length; i++) {
			const l = left[i];
			if (placed.has(l.a) === placed.has(l.b)) continue;
			const forward = placed.has(l.a);
			order.push({ from: forward ? l.a : l.b, to: forward ? l.b : l.a, forward, C0: l.C0, C1: l.C1, C1i: inverse(l.C1), C0i: inverse(l.C0), pose: l.motor ? l.b.name : null });
			placed.add(l.a); placed.add(l.b);
			left.splice(i--, 1);
			moved = true;
		}
	}
	return { name: root.name, camera, parts, order, scale: root.props.ScaleFactor || 1 };
}

const EASING = { 0: "Linear", 1: "Constant", 2: "Elastic", 3: "Cubic", 4: "Bounce", 5: "CubicV2" };

// Cette méthode permet de lire une KeyframeSequence : par articulation (nom de la Pose), ses clés rangées dans le temps.
// Refuse les courbes que la visionneuse ne rejoue pas exactement (elles donneraient une image fausse sans le dire).
export function readTrack(root) {
	if (root.className !== "KeyframeSequence") throw new Error(`KeyframeSequence attendue, reçu ${root.className}`);
	const joints = new Map(), times = new Set(), markers = [];
	for (const kf of root.children) {
		if (kf.className !== "Keyframe") continue;
		const t = kf.props.Time;
		times.add(t);
		for (const d of descendants(kf)) {
			if (d.className === "KeyframeMarker") markers.push({ t, name: d.name });
			if (d.className !== "Pose" || d.props.Weight === 0) continue;
			const style = EASING[d.props.EasingStyle] || String(d.props.EasingStyle);
			if (style !== "Linear" && style !== "Constant") throw new Error(`courbe ${style} non prise en charge (Pose ${d.name} à ${t.toFixed(3)} s)`);
			if (!joints.has(d.name)) joints.set(d.name, []);
			joints.get(d.name).push({ t, cf: d.props.CFrame, constant: style === "Constant" });
		}
	}
	for (const list of joints.values()) list.sort((a, b) => a.t - b.t);
	const sorted = [...times].sort((a, b) => a - b);
	markers.sort((a, b) => a.t - b.t);
	return { name: root.name, loop: !!root.props.Loop, times: sorted, length: sorted[sorted.length - 1], joints, markers };
}

// Cette méthode permet de rendre la Transform d'une articulation à l'instant `t`, tenue sur la première et la dernière clé.
function sample(keys, t) {
	if (t <= keys[0].t) return keys[0].cf;
	let lo = 0, hi = keys.length - 1;
	if (t >= keys[hi].t) return keys[hi].cf;
	while (hi - lo > 1) { const mid = (lo + hi) >> 1; if (keys[mid].t <= t) lo = mid; else hi = mid; }
	if (keys[lo].constant) return keys[lo].cf;
	return lerp(keys[lo].cf, keys[hi].cf, (t - keys[lo].t) / (keys[hi].t - keys[lo].t));
}

// Cette méthode permet de poser le rig à l'instant `t` d'une piste : CFrame de chaque pièce dans l'espace caméra (la
// caméra du jeu est sur la PrimaryPart), par Part1 = Part0 · C0 · T · C1⁻¹. `track` null : pose de repos du rig.
export function pose(rig, track, t) {
	const cf = new Map([[rig.camera, IDENTITY]]);
	for (const l of rig.order) {
		const keys = track && l.pose && track.joints.get(l.pose);
		let T = keys ? sample(keys, t) : IDENTITY;
		if (rig.scale !== 1) T = { p: T.p.map((v) => v * rig.scale), r: T.r };
		cf.set(l.to, l.forward ? mul(mul(mul(cf.get(l.from), l.C0), T), l.C1i) : mul(mul(mul(cf.get(l.from), l.C1), inverse(T)), l.C0i));
	}
	return cf;
}

// Cette méthode permet de projeter un point de l'espace caméra en pixels d'une image de hauteur `h` (largeur `w`) au FOV
// vertical donné ; null derrière la caméra.
export function project(v, w, h, fov = 90) {
	if (v[2] > -0.05) return null;
	const f = h / 2 / Math.tan((fov * Math.PI) / 360);
	return [w / 2 + (f * v[0]) / -v[2], h / 2 - (f * v[1]) / -v[2]];
}
