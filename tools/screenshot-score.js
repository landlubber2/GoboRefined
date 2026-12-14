#!/usr/bin/env node
// Release Gate Layer C: zero-dependency PNG decoder + desktop screenshot sanity & baseline diff scorer.
// Usage: node tools/screenshot-score.js <shots_dir> [baseline_dir]
'use strict';

const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const shotsDir = process.argv[2];
const baseDir = process.argv[3] || '';
if (!shotsDir) {
  console.error('usage: node tools/screenshot-score.js <shots_dir> [baseline_dir]');
  process.exit(2);
}

function paeth(a, b, c) {
  const p = a + b - c;
  const pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

function decodePng(filePath) {
  const buf = fs.readFileSync(filePath);
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  if (!buf.subarray(0, 8).equals(sig)) throw new Error('not a PNG: ' + filePath);
  let off = 8, width = 0, height = 0, bitDepth = 0, colorType = 0;
  const idat = [];
  while (off < buf.length) {
    const len = buf.readUInt32BE(off);
    const type = buf.subarray(off + 4, off + 8).toString('ascii');
    const data = buf.subarray(off + 8, off + 8 + len);
    off += 12 + len;
    if (type === 'IHDR') {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      bitDepth = data[8];
      colorType = data[9];
    } else if (type === 'IDAT') {
      idat.push(data);
    } else if (type === 'IEND') {
      break;
    }
  }
  if (bitDepth !== 8 || (colorType !== 2 && colorType !== 6)) {
    throw new Error(`unsupported PNG format (depth=${bitDepth}, colorType=${colorType})`);
  }
  const bpp = colorType === 6 ? 4 : 3;
  const stride = width * bpp;
  const raw = zlib.inflateSync(Buffer.concat(idat));
  const rgb = Buffer.alloc(width * height * 3);
  const prev = Buffer.alloc(stride);
  const cur = Buffer.alloc(stride);
  let rpos = 0;
  for (let y = 0; y < height; y++) {
    const ftype = raw[rpos++];
    for (let i = 0; i < stride; i++) {
      const x = raw[rpos++];
      const a = i >= bpp ? cur[i - bpp] : 0;
      const b = prev[i];
      const c = i >= bpp ? prev[i - bpp] : 0;
      let v;
      if (ftype === 0) v = x;
      else if (ftype === 1) v = (x + a) & 0xff;
      else if (ftype === 2) v = (x + b) & 0xff;
      else if (ftype === 3) v = (x + ((a + b) >> 1)) & 0xff;
      else if (ftype === 4) v = (x + paeth(a, b, c)) & 0xff;
      else throw new Error('unknown PNG filter ' + ftype);
      cur[i] = v;
    }
    for (let x = 0; x < width; x++) {
      const si = x * bpp, di = (y * width + x) * 3;
      rgb[di] = cur[si];
      rgb[di + 1] = cur[si + 1];
      rgb[di + 2] = cur[si + 2];
    }
    cur.copy(prev);
  }
  return { width, height, rgb };
}

function analyzeSanity(img) {
  const { width, height, rgb } = img;
  let sumLum = 0, sumSq = 0, n = width * height;
  for (let i = 0; i < rgb.length; i += 3) {
    const lum = 0.299 * rgb[i] + 0.587 * rgb[i + 1] + 0.114 * rgb[i + 2];
    sumLum += lum;
    sumSq += lum * lum;
  }
  const meanLum = sumLum / n;
  const stdLum = Math.sqrt(Math.max(0, sumSq / n - meanLum * meanLum));

  // Count vivid/colorful icon pixels in bottom taskbar strip (excluding right 160px clock/tray)
  let colorfulTaskbar = 0;
  const y0 = Math.max(0, height - 48);
  const x1 = Math.max(0, width - 160);
  for (let y = y0; y < height; y++) {
    for (let x = 0; x < x1; x++) {
      const idx = (y * width + x) * 3;
      const r = rgb[idx], g = rgb[idx + 1], b = rgb[idx + 2];
      const sat = Math.max(r, g, b) - Math.min(r, g, b);
      if (sat >= 40) colorfulTaskbar++;
    }
  }
  return { meanLum, stdLum, colorfulTaskbar };
}

function compareImages(a, b) {
  if (a.width !== b.width || a.height !== b.height) {
    return { sizeMismatch: true, pctChanged: 100, mae: 255 };
  }
  const { width, height } = a;
  let changed = 0, sumAbs = 0, total = 0;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      // Mask out bottom-right clock/date region on the taskbar
      if (x >= width - 170 && y >= height - 52) continue;
      const idx = (y * width + x) * 3;
      const dr = Math.abs(a.rgb[idx] - b.rgb[idx]);
      const dg = Math.abs(a.rgb[idx + 1] - b.rgb[idx + 1]);
      const db = Math.abs(a.rgb[idx + 2] - b.rgb[idx + 2]);
      const m = Math.max(dr, dg, db);
      if (m > 18) changed++;
      sumAbs += (dr + dg + db) / 3;
      total++;
    }
  }
  return {
    sizeMismatch: false,
    pctChanged: (changed * 100) / total,
    mae: sumAbs / total,
  };
}

const shots = [
  ['01-desktop-taskbar.png', 'Desktop & taskbar', 150],
  ['02-start-menu.png',      'Start menu',        150],
  ['03-pcmanfm.png',         'PCManFM explorer',  150],
  ['04-settings.png',        'Settings app',      150],
];

let pass = 0, fail = 0;
const rows = [];
for (const [file, label, minTaskbarColor] of shots) {
  const full = path.join(shotsDir, file);
  if (!fs.existsSync(full)) {
    console.log(`FAIL ${file}: missing screenshot`);
    fail++;
    rows.push(`| ${file} | ${label} | **FAIL** | missing | - |`);
    continue;
  }
  const img = decodePng(full);
  const san = analyzeSanity(img);
  let status = 'PASS';
  let detail = `${img.width}x${img.height}, lum=${san.meanLum.toFixed(1)}±${san.stdLum.toFixed(1)}, taskbarColorPx=${san.colorfulTaskbar}`;
  if (img.width < 800 || img.height < 600 || san.stdLum < 5) {
    status = 'FAIL';
    detail = `blank/bad frame (${detail})`;
  } else if (san.colorfulTaskbar < minTaskbarColor) {
    status = 'FAIL';
    detail = `taskbar icons likely missing (${detail})`;
  }

  let diffCol = 'no baseline';
  const baseFull = baseDir ? path.join(baseDir, file) : '';
  if (baseFull && fs.existsSync(baseFull)) {
    const baseImg = decodePng(baseFull);
    const baseSan = analyzeSanity(baseImg);
    const cmp = compareImages(img, baseImg);
    const tbRatio = baseSan.colorfulTaskbar > 0 ? (san.colorfulTaskbar / baseSan.colorfulTaskbar) : 1;
    diffCol = cmp.sizeMismatch
      ? `size mismatch (${img.width}x${img.height} vs ${baseImg.width}x${baseImg.height})`
      : `${cmp.pctChanged.toFixed(2)}% changed (MAE ${cmp.mae.toFixed(2)}, taskbarIcons=${Math.round(tbRatio * 100)}%)`;
    if (cmp.sizeMismatch || cmp.pctChanged > 2.5 || tbRatio < 0.65) {
      status = 'FAIL';
    } else if ((cmp.pctChanged > 0.8 || tbRatio < 0.85) && status === 'PASS') {
      status = 'WARN';
    }
  }

  if (status === 'FAIL') {
    console.log(`FAIL ${file} (${label}): ${detail}; diff=${diffCol}`);
    fail++;
  } else {
    console.log(`PASS ${file} (${label}): ${status} (${detail}; diff=${diffCol})`);
    pass++;
  }
  rows.push(`| \`${file}\` | ${label} | **${status}** | ${detail} | ${diffCol} |`);
}

console.log('');
console.log('### Visual Screenshot Score');
console.log('');
console.log('| File | View | Result | Sanity | Baseline Diff |');
console.log('|---|---|---|---|---|');
for (const r of rows) console.log(r);
console.log('');
console.log(`passed ${pass}, failed ${fail}`);
process.exit(fail === 0 ? 0 : 1);
