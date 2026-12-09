// Writes assets/fonts/{big,main}.font with every non-ASCII character used in
// game/i18n.lua plus the full Russian alphabet. Re-run after adding strings.
//
//   node tools/gen_font.js
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const src = fs.readFileSync(path.join(ROOT, "game", "i18n.lua"), "utf8");
const set = new Set();
for (const ch of src) if (ch.codePointAt(0) > 127) set.add(ch);
for (const ch of "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдеёжзийклмнопрстуфхцчшщъыьэюя—–«»…×·") set.add(ch);
const chars = [...set].sort().join("");
const esc = [...Buffer.from(chars, "utf8")].map((b) => "\\" + b.toString(8).padStart(3, "0")).join("");

for (const [name, size, outline] of [["big", 72, 3], ["main", 34, 2]]) {
  fs.writeFileSync(path.join(ROOT, "assets", "fonts", name + ".font"),
    `font: "/assets/fonts/game_font.ttf"\nmaterial: "/builtins/fonts/font.material"\nsize: ${size}\nantialias: 1\nalpha: 1.0\n` +
    `outline_alpha: 1.0\noutline_width: ${outline}.0\nshadow_alpha: 0.6\nshadow_blur: 2\nshadow_x: 0.0\nshadow_y: -${Math.round(size / 14)}.0\n` +
    `extra_characters: "${esc}"\noutput_format: TYPE_BITMAP\nall_chars: false\n`);
}
console.log(`fonts: ${chars.length} extra characters`);
