// Render native launch assets from the canonical BTHWANI brand geometry and colors.
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { brandMark } = require('../../packages/design-system/src/brand/mark.ts');
const { themes } = require('../../packages/design-system/src/tokens/colors.ts');
const directory = path.resolve(__dirname, '../../packages/design-system/src/brand/assets');
const rgb = hex => [1, 3, 5].map(i => Number.parseInt(hex.slice(i, i + 2), 16));
const colors = { background: rgb(themes.light.brand), foreground: rgb(themes.light.onBrand),
  accent: rgb(themes.light.brandHighlight) };

function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return (crc ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const name = Buffer.from(type), length = Buffer.alloc(4), checksum = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  checksum.writeUInt32BE(crc32(Buffer.concat([name, data])));
  return Buffer.concat([length, name, data, checksum]);
}
function contains(bar, x, y) {
  const cx = Math.max(bar.x + bar.radius, Math.min(x, bar.x + bar.width - bar.radius));
  const cy = Math.max(bar.y + bar.radius, Math.min(y, bar.y + bar.height - bar.radius));
  return (x - cx) ** 2 + (y - cy) ** 2 <= bar.radius ** 2;
}
function render(size, transparent, scale) {
  const channels = transparent ? 4 : 3;
  const rows = Buffer.alloc((size * channels + 1) * size);
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const offset = y * (size * channels + 1) + 1 + x * channels;
    const counts = [0, 0];
    for (const dy of [0.25, 0.75]) for (const dx of [0.25, 0.75]) {
      const bx = (((x + dx) / size - 0.5) / scale + 0.5) * 40;
      const by = (((y + dy) / size - 0.5) / scale + 0.5) * 40;
      const bar = brandMark.find(b => contains(b, bx, by));
      if (bar) counts[bar.accent ? 1 : 0]++;
    }
    const coverage = counts[0] + counts[1];
    const alpha = transparent ? coverage / 4 : 1;
    for (let c = 0; c < 3; c++) {
      const foreground = counts[0] * colors.foreground[c] + counts[1] * colors.accent[c];
      rows[offset + c] = transparent ? (coverage ? Math.round(foreground / coverage) : 0)
        : Math.round((foreground + (4 - coverage) * colors.background[c]) / 4);
    }
    if (transparent) rows[offset + 3] = Math.round(alpha * 255);
  }
  const header = Buffer.alloc(13);
  header.writeUInt32BE(size, 0); header.writeUInt32BE(size, 4); header[8] = 8; header[9] = transparent ? 6 : 2;
  return Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]), chunk('IHDR', header),
    chunk('IDAT', zlib.deflateSync(rows, { level: 9 })), chunk('IEND', Buffer.alloc(0))]);
}
fs.mkdirSync(directory, { recursive: true });
for (const [name, size, transparent, scale] of [
  ['native-icon.png', 1024, false, 0.85],
  ['adaptive-foreground.png', 1024, true, 0.72],
  ['splash-mark.png', 512, true, 0.9],
]) {
  const output = render(size, transparent, scale), file = path.join(directory, name);
  if (process.argv.includes('--check')) {
    if (!fs.existsSync(file) || !fs.readFileSync(file).equals(output)) throw new Error(`Stale asset: ${name}`);
  } else fs.writeFileSync(file, output);
}

// PWA icons use the same mark and palette as the native launch assets.
for (const app of ['customer','merchant','captain','operator']) {
  const pwa = path.resolve(__dirname, '../../apps', app, 'public/pwa');
  for (const size of [192,512]) {
    const file = path.join(pwa, `icon-${size}.png`), output = render(size,false,0.85);
    if (process.argv.includes('--check')) {
      if (!fs.existsSync(file) || !fs.readFileSync(file).equals(output)) throw new Error(`Stale asset: ${file}`);
    } else fs.writeFileSync(file,output);
  }
}
