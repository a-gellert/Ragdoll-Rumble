#!/usr/bin/env node
// Procedural sound for Ragdoll Rumble: 16 kHz mono 16-bit WAV, no samples, no
// dependencies. Writes assets/sfx/<name>.wav + .sound and rebuilds main/audio.go.
// DSP helpers come from D_Projects/Dumpster-Brawl/tools/gen_sfx.js.
//
//   node tools/gen_sfx.js [--report]
//
// Deterministic: seeded noise, same input -> same bytes.

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const OUT = path.join(ROOT, "assets", "sfx");
const GO = path.join(ROOT, "main", "audio.go");
// 16 kHz: every partial here stays below 7 kHz, and the bundle must stay under 5 MB.
const SR = 16000;
const TAU = Math.PI * 2;
fs.mkdirSync(OUT, { recursive: true });

// ---------------------------------------------------------------- DSP helpers
function rng(seed) {
	let s = seed % 2147483647;
	if (s <= 0) s += 2147483646;
	return () => {
		s = (s * 16807) % 2147483647;
		return (s / 2147483647) * 2 - 1;
	};
}
const buf = (sec) => new Float32Array(Math.round(sec * SR));
const exp = (t, k) => Math.exp(-t * k);

// Sine with a pitch glide f0 -> f1 (exponential, over `glide` seconds).
function tone(out, { t0 = 0, dur, f0, f1 = f0, glide = dur, amp = 1, decay = 0, attack = 0.002, shape = "sine", vib = 0, vibHz = 6 }) {
	let ph = 0;
	const i0 = Math.round(t0 * SR), n = Math.round(dur * SR);
	for (let i = 0; i < n && i0 + i < out.length; i++) {
		const t = i / SR;
		const k = Math.min(1, t / glide);
		const f = f0 * Math.pow(f1 / f0, k) * (1 + vib * Math.sin(TAU * vibHz * t));
		ph += (TAU * f) / SR;
		let v;
		if (shape === "tri") v = (2 / Math.PI) * Math.asin(Math.sin(ph));
		else if (shape === "saw") v = ((ph / Math.PI) % 2) - 1;
		else if (shape === "square") v = Math.tanh(Math.sin(ph) * 3);
		else v = Math.sin(ph);
		const env = Math.min(1, t / attack) * exp(t, decay) * (i > n - 40 ? (n - i) / 40 : 1);
		out[i0 + i] += v * env * amp;
	}
}

// Filtered noise burst. lp/hp in Hz (null = off); lp may glide lp -> lp1.
function noise(out, { t0 = 0, dur, amp = 1, decay = 0, attack = 0.001, lp = null, lp1 = null, hp = null, seed = 1, shape = null }) {
	const r = rng(seed);
	const i0 = Math.round(t0 * SR), n = Math.round(dur * SR);
	let y1 = 0, y2 = 0, h = 0;
	for (let i = 0; i < n && i0 + i < out.length; i++) {
		const t = i / SR;
		let x = r();
		if (lp) {
			const fc = lp1 ? lp * Math.pow(lp1 / lp, t / dur) : lp;
			const a = 1 - Math.exp((-TAU * fc) / SR);
			y1 += a * (x - y1);
			y2 += a * (y1 - y2);
			x = y2 * 1.6;
		}
		if (hp) {
			const a = 1 - Math.exp((-TAU * hp) / SR);
			h += a * (x - h);
			x = x - h;
		}
		const env = shape ? shape(t / dur) : Math.min(1, t / attack) * exp(t, decay);
		out[i0 + i] += x * env * amp * (i > n - 40 ? (n - i) / 40 : 1);
	}
}

// Inharmonic struck partials: bells, clangs, glass.
function strike(out, { t0 = 0, dur, f, ratios, decays, amps, amp = 1 }) {
	ratios.forEach((r, k) => tone(out, { t0, dur, f0: f * r, amp: amp * amps[k], decay: decays[k], attack: 0.001 }));
}

// Small Schroeder-style room: three feedback combs, mixed in.
function room(out, mix = 0.2, size = 1) {
	const delays = [0.0297, 0.0371, 0.0411].map((d) => Math.round(d * size * SR));
	const wet = new Float32Array(out.length);
	for (const d of delays) {
		const line = new Float32Array(out.length);
		for (let i = 0; i < out.length; i++) {
			line[i] = out[i] + (i >= d ? line[i - d] * 0.72 : 0);
			wet[i] += line[i] / delays.length;
		}
	}
	for (let i = 0; i < out.length; i++) out[i] = out[i] * (1 - mix) + wet[i] * mix;
}

function finish(out, peak) {
	let m = 0;
	for (const v of out) m = Math.max(m, Math.abs(v));
	const k = m > 0 ? peak / m : 1;
	const fade = Math.min(out.length, Math.round(0.006 * SR));
	for (let i = 0; i < out.length; i++) {
		let v = out[i] * k;
		if (i >= out.length - fade) v *= (out.length - i) / fade;
		out[i] = Math.tanh(v * 1.1) / Math.tanh(1.1);
	}
	return out;
}


// ---------------------------------------------------------------- sounds
// group: sfx, ui, music. gain = mix level in the .sound file. loop = looping component.
const SOUNDS = {};
const def = (name, group, gain, peak, make, loop = false) => { SOUNDS[name] = { group, gain, peak, make, loop }; };

// Meaty cartoon punches: three takes so repeats do not sound like a loop.
[[118, 11], [138, 23], [104, 37]].forEach(([f, seed], k) => def(`punch${k + 1}`, "sfx", 0.95, 0.95, () => {
	const o = buf(0.3);
	tone(o, { dur: 0.26, f0: f, f1: 44, glide: 0.14, amp: 1, decay: 11 });
	noise(o, { dur: 0.1, amp: 0.85, decay: 45, lp: 2200, seed });
	noise(o, { dur: 0.04, amp: 0.5, decay: 120, lp: 5000, hp: 1400, seed: seed + 1 });
	return o;
}));

// Body hitting the roof: low, dull, a bit of gravel.
def("thud", "sfx", 0.9, 0.95, () => {
	const o = buf(0.35);
	tone(o, { dur: 0.32, f0: 92, f1: 38, glide: 0.2, amp: 1, decay: 9 });
	noise(o, { dur: 0.2, amp: 0.55, decay: 22, lp: 900, seed: 51 });
	noise(o, { t0: 0.01, dur: 0.12, amp: 0.25, decay: 30, lp: 3200, hp: 900, seed: 52 });
	return o;
});

def("whoosh", "sfx", 0.6, 0.85, () => {
	const o = buf(0.24);
	noise(o, { dur: 0.24, amp: 1, lp: 700, lp1: 3200, hp: 250, seed: 61, shape: (x) => Math.sin(Math.PI * x) ** 2 });
	return o;
});

def("jump", "sfx", 0.55, 0.85, () => {
	const o = buf(0.2);
	tone(o, { dur: 0.18, f0: 220, f1: 520, glide: 0.16, amp: 0.7, decay: 10, shape: "tri" });
	noise(o, { dur: 0.08, amp: 0.3, decay: 40, lp: 1800, seed: 71 });
	return o;
});

def("land", "sfx", 0.7, 0.9, () => {
	const o = buf(0.22);
	tone(o, { dur: 0.2, f0: 110, f1: 55, glide: 0.1, amp: 0.9, decay: 18 });
	noise(o, { dur: 0.12, amp: 0.5, decay: 35, lp: 1500, seed: 81 });
	return o;
});

def("grab", "sfx", 0.75, 0.9, () => {
	const o = buf(0.2);
	noise(o, { dur: 0.09, amp: 0.8, decay: 50, lp: 2600, hp: 400, seed: 91 });
	tone(o, { dur: 0.14, f0: 330, f1: 260, amp: 0.4, decay: 22, shape: "tri" });
	return o;
});

def("throw", "sfx", 0.85, 0.9, () => {
	const o = buf(0.5);
	noise(o, { dur: 0.45, amp: 1, lp: 500, lp1: 4200, hp: 200, seed: 101, shape: (x) => Math.sin(Math.PI * Math.min(1, x * 1.3)) ** 2 });
	tone(o, { dur: 0.3, f0: 180, f1: 90, glide: 0.25, amp: 0.4, decay: 6 });
	return o;
});

// Knockout: heavy punch plus a cartoon "bonk" and ringing.
def("ko", "sfx", 0.95, 0.95, () => {
	const o = buf(1.1);
	tone(o, { dur: 0.4, f0: 95, f1: 36, glide: 0.25, amp: 1, decay: 7 });
	noise(o, { dur: 0.15, amp: 0.9, decay: 28, lp: 2400, seed: 111 });
	strike(o, { t0: 0.03, dur: 1.0, f: 880, ratios: [1, 2.02, 2.99], decays: [3.5, 5, 7], amps: [0.25, 0.14, 0.08] });
	tone(o, { t0: 0.05, dur: 0.5, f0: 640, f1: 320, glide: 0.45, amp: 0.25, decay: 4, shape: "tri", vib: 0.03, vibHz: 9 });
	room(o, 0.15);
	return o;
});

// Falling off the roof: a slide whistle going down, fading with distance.
def("fall", "sfx", 0.7, 0.9, () => {
	const o = buf(1.3);
	tone(o, { dur: 1.25, f0: 1500, f1: 260, glide: 1.2, amp: 0.6, attack: 0.04, shape: "sine", vib: 0.02, vibHz: 7 });
	tone(o, { dur: 1.25, f0: 3000, f1: 520, glide: 1.2, amp: 0.12, attack: 0.04 });
	for (let i = 0; i < o.length; i++) o[i] *= 1 - (i / o.length) * 0.7;
	return o;
});

// Far-away crash: the street swallowed someone.
def("splat", "sfx", 0.7, 0.9, () => {
	const o = buf(0.7);
	tone(o, { t0: 0.02, dur: 0.4, f0: 70, f1: 34, glide: 0.3, amp: 0.8, decay: 7 });
	noise(o, { t0: 0.02, dur: 0.5, amp: 0.6, decay: 9, lp: 700, seed: 121 });
	strike(o, { t0: 0.06, dur: 0.6, f: 410, ratios: [1, 2.7, 4.4], decays: [9, 12, 16], amps: [0.2, 0.12, 0.08] });
	room(o, 0.35, 1.6);
	return o;
});

// Crowd cheer from the street: band-limited noise swells with a few whistles.
def("cheer", "sfx", 0.55, 0.85, () => {
	const o = buf(1.8);
	for (let k = 0; k < 6; k++) {
		noise(o, { t0: k * 0.05, dur: 1.6, amp: 0.4, lp: 900 + k * 260, hp: 240, seed: 131 + k, shape: (x) => Math.min(1, x * 5) * (1 - x) ** 1.4 });
	}
	tone(o, { t0: 0.2, dur: 0.5, f0: 1700, f1: 2300, glide: 0.25, amp: 0.12, attack: 0.03, decay: 2 });
	tone(o, { t0: 0.75, dur: 0.6, f0: 2100, f1: 1500, glide: 0.5, amp: 0.1, attack: 0.03, decay: 2 });
	room(o, 0.3, 1.4);
	return o;
});

// Boxing bell: two strikes.
def("bell", "sfx", 0.7, 0.9, () => {
	const o = buf(1.4);
	for (const t0 of [0, 0.26]) strike(o, { t0, dur: 1.1, f: 1180, ratios: [1, 2.32, 3.97, 5.4], decays: [3, 4.5, 7, 10], amps: [0.5, 0.3, 0.2, 0.1] });
	return o;
});

// Round intro: a short drum roll into a hit.
def("round", "sfx", 0.7, 0.9, () => {
	const o = buf(1.0);
	for (let i = 0; i < 10; i++) noise(o, { t0: i * 0.055, dur: 0.06, amp: 0.25 + i * 0.05, decay: 60, lp: 2200, hp: 300, seed: 141 + i });
	tone(o, { t0: 0.56, dur: 0.4, f0: 120, f1: 50, glide: 0.2, amp: 1, decay: 8 });
	noise(o, { t0: 0.56, dur: 0.3, amp: 0.7, decay: 14, lp: 5000, hp: 1500, seed: 160 });
	room(o, 0.2);
	return o;
});

def("click", "ui", 0.6, 0.8, () => {
	const o = buf(0.07);
	tone(o, { dur: 0.06, f0: 1300, f1: 900, amp: 0.8, decay: 60, shape: "tri" });
	return o;
});

def("win", "ui", 0.75, 0.9, () => {
	const o = buf(1.9);
	const lead = [[0, 523], [0.13, 659], [0.26, 784], [0.39, 1047], [0.65, 988], [0.78, 1047]];
	lead.forEach(([t0, f], k) => tone(o, { t0, dur: k === lead.length - 1 ? 1.0 : 0.2, f0: f, amp: 0.45, decay: k === lead.length - 1 ? 2.5 : 9, shape: "square" }));
	[[0, 131], [0.39, 196], [0.78, 262]].forEach(([t0, f]) => tone(o, { t0, dur: 0.7, f0: f, amp: 0.5, decay: 4, shape: "tri" }));
	room(o, 0.2);
	return o;
});

def("lose", "ui", 0.55, 0.9, () => {
	const o = buf(2.0);
	[[0, 392, 0.32], [0.34, 370, 0.32], [0.68, 349, 0.32], [1.02, 330, 0.9]].forEach(([t0, f, d], k) => {
		const last = k === 3;
		tone(o, { t0, dur: d, f0: f, f1: last ? f * 0.94 : f, glide: d, amp: 0.55, decay: last ? 2.2 : 3, attack: 0.03, shape: "saw", vib: last ? 0.025 : 0.004 });
	});
	let y = 0;
	const a = 1 - Math.exp((-TAU * 1400) / SR);
	for (let i = 0; i < o.length; i++) { y += a * (o[i] - y); o[i] = y; }
	room(o, 0.15);
	return o;
});

// City wind on the roof: slow filtered noise, seamless loop (crossfaded ends).
def("wind", "music", 0.35, 0.6, () => {
	const n = Math.round(6 * SR);
	const o = new Float32Array(n + Math.round(SR));
	noise(o, { dur: o.length / SR, amp: 1, lp: 380, hp: 60, seed: 171, shape: (x) => 0.7 + 0.3 * Math.sin(x * TAU * 3.5) });
	noise(o, { dur: o.length / SR, amp: 0.25, lp: 1600, hp: 700, seed: 172, shape: (x) => 0.5 + 0.5 * Math.sin(x * TAU * 5 + 1) });
	const out = o.slice(0, n);
	const xf = SR;
	for (let i = 0; i < xf; i++) out[i] = out[i] * (i / xf) + o[n + i] * (1 - i / xf);
	return out;
}, true);

// Groove: 4 bars at 112 bpm, bass + drums + a little stab. Loops cleanly.
def("music", "music", 0.4, 0.8, () => {
	const bpm = 112, beat = 60 / bpm, bars = 4;
	const len = Math.round(beat * 4 * bars * SR);
	const o = new Float32Array(len);
	const notes = [55, 55, 65.4, 49];
	for (let bar = 0; bar < bars; bar++) {
		const root = notes[bar];
		const t = bar * 4 * beat;
		for (let s = 0; s < 8; s++) {
			const t0 = t + s * beat / 2;
			const f = [1, 1, 2, 1, 1.5, 1, 2, 1.335][s] * root;
			tone(o, { t0, dur: beat * 0.45, f0: f, amp: 0.55, decay: 7, shape: "saw" });
		}
		for (let b = 0; b < 4; b++) {
			const t0 = t + b * beat;
			tone(o, { t0, dur: 0.18, f0: 120, f1: 45, glide: 0.08, amp: 0.9, decay: 18 });
			noise(o, { t0: t0 + beat / 2, dur: 0.05, amp: 0.25, decay: 80, hp: 5000, seed: 200 + bar * 4 + b });
			if (b === 1 || b === 3) noise(o, { t0, dur: 0.16, amp: 0.5, decay: 22, lp: 3800, hp: 600, seed: 220 + bar * 4 + b });
		}
		for (const f of [root * 4, root * 5, root * 6]) tone(o, { t0: t + beat * 1.5, dur: 0.16, f0: f, amp: 0.12, decay: 14, shape: "square" });
	}
	let y = 0;
	const a = 1 - Math.exp((-TAU * 1800) / SR);
	for (let i = 0; i < o.length; i++) { y += a * (o[i] - y); o[i] = y; }
	return o;
}, true);

// ---------------------------------------------------------------- write
function wav(samples) {
	const data = Buffer.alloc(samples.length * 2);
	samples.forEach((v, i) => data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, v)) * 32767), i * 2));
	const h = Buffer.alloc(44);
	h.write("RIFF", 0); h.writeUInt32LE(36 + data.length, 4); h.write("WAVE", 8);
	h.write("fmt ", 12); h.writeUInt32LE(16, 16); h.writeUInt16LE(1, 20); h.writeUInt16LE(1, 22);
	h.writeUInt32LE(SR, 24); h.writeUInt32LE(SR * 2, 28); h.writeUInt16LE(2, 32); h.writeUInt16LE(16, 34);
	h.write("data", 36); h.writeUInt32LE(data.length, 40);
	return Buffer.concat([h, data]);
}

const report = [];
let total = 0;
for (const f of fs.readdirSync(OUT)) if (!SOUNDS[f.replace(/\.(wav|sound)$/, "")]) fs.unlinkSync(path.join(OUT, f));
for (const [name, s] of Object.entries(SOUNDS)) {
	const raw = s.make();
	// loops keep their ends: finish() fades the tail out
	const samples = s.loop ? raw.map((v) => v) : finish(raw, s.peak);
	if (s.loop) {
		let m = 0;
		for (const v of samples) m = Math.max(m, Math.abs(v));
		for (let i = 0; i < samples.length; i++) samples[i] = (samples[i] / (m || 1)) * s.peak;
	}
	const bytes = wav(samples);
	fs.writeFileSync(path.join(OUT, name + ".wav"), bytes);
	fs.writeFileSync(path.join(OUT, name + ".sound"),
		`sound: "/assets/sfx/${name}.wav"\nlooping: ${s.loop ? 1 : 0}\ngroup: "${s.group}"\ngain: ${s.gain.toFixed(2)}\npan: 0.0\nspeed: 1.0\n`, "utf8");
	report.push(`${name.padEnd(9)} ${s.group.padEnd(6)} ${(samples.length / SR).toFixed(2)}s  ${(bytes.length / 1024).toFixed(1)} KB`);
	total += bytes.length;
}
fs.writeFileSync(GO, Object.keys(SOUNDS)
	.map((n) => `components {\n  id: "${n}"\n  component: "/assets/sfx/${n}.sound"\n}\n`).join(""), "utf8");

if (process.argv.includes("--report")) console.log(report.join("\n"));
console.log(`sfx: ${Object.keys(SOUNDS).length} sounds, ${(total / 1024).toFixed(0)} KB -> assets/sfx, main/audio.go`);
