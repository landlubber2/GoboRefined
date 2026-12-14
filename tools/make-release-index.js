#!/usr/bin/env node
// GoboRefined P4: generate and sign index.json (+ index.json.sig) for Settings > Software > Updates.
// Usage:
//   node tools/make-release-index.js --version 0.10.11 [--dist dist] [--key vm/keys/update-signing.pem]
//                                    [--base-url https://files.goborefined.org] [--notes "..."] [--out dist]
'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');

const repo = path.resolve(__dirname, '..');
const args = process.argv.slice(2);
const opts = {
   version: '',
   dist: path.join(repo, 'dist'),
   key: path.join(repo, 'vm', 'keys', 'update-signing.pem'),
   baseUrl: 'https://files.goborefined.org',
   notes: '',
   out: path.join(repo, 'dist'),
};

for (let i = 0; i < args.length; i++) {
   const a = args[i];
   if (a === '--version') opts.version = args[++i] || '';
   else if (a === '--dist') opts.dist = path.resolve(args[++i] || '');
   else if (a === '--key') opts.key = path.resolve(args[++i] || '');
   else if (a === '--base-url') opts.baseUrl = (args[++i] || '').replace(/\/+$/, '');
   else if (a === '--notes') opts.notes = args[++i] || '';
   else if (a === '--out') opts.out = path.resolve(args[++i] || '');
   else if (a === '-h' || a === '--help') {
      console.log('Usage: make-release-index --version VER [--dist DIR] [--key PEM] [--base-url URL] [--notes TEXT] [--out DIR]');
      process.exit(0);
   } else {
      console.error('Unknown option:', a);
      process.exit(1);
   }
}

if (!opts.version || !/^[0-9A-Za-z.-]+$/.test(opts.version)) {
   console.error('ERROR: --version is required (e.g. --version 0.10.11)');
   process.exit(1);
}
if (!fs.existsSync(opts.key)) {
   console.error('ERROR: signing key not found:', opts.key);
   process.exit(1);
}

function readSha256(filePath) {
   const shaFile = filePath + '.sha256';
   if (fs.existsSync(shaFile)) {
      const m = fs.readFileSync(shaFile, 'utf8').trim().match(/^([0-9a-f]{64})\b/i);
      if (m) return m[1].toLowerCase();
   }
   const h = crypto.createHash('sha256');
   const fd = fs.openSync(filePath, 'r');
   const buf = Buffer.alloc(1024 * 1024);
   try {
      let n;
      while ((n = fs.readSync(fd, buf, 0, buf.length, null)) > 0) {
         h.update(buf.subarray(0, n));
      }
   } finally {
      fs.closeSync(fd);
   }
   return h.digest('hex');
}

const updName = `GoboRefined-${opts.version}.update`;
const isoName = `GoboRefined-${opts.version}.iso`;
const updPath = path.join(opts.dist, updName);
const isoPath = path.join(opts.dist, isoName);
if (!fs.existsSync(updPath)) {
   console.error('ERROR: update file not found:', updPath);
   process.exit(1);
}

const updBytes = fs.statSync(updPath).size;
const updSha = readSha256(updPath);
const isoExists = fs.existsSync(isoPath);
const isoBytes = isoExists ? fs.statSync(isoPath).size : 0;
const isoSha = isoExists ? readSha256(isoPath) : '';

const kver = fs.readFileSync(path.join(repo, 'spin', 'kernel-version'), 'utf8').trim().split(/\r?\n/)[0].trim();
const kseries = kver.split('.').slice(0, 2).join('.');
const keolPath = path.join(repo, 'spin', 'kernel-eol');
const keol = fs.existsSync(keolPath) ? fs.readFileSync(keolPath, 'utf8').trim().split(/\r?\n/)[0].trim() : '';

const now = new Date();
const isoNow = now.toISOString().replace(/\.\d{3}Z$/, 'Z');
const today = isoNow.slice(0, 10);

const doc = {
   schema: 1,
   generated: isoNow,
   system: {
      version: opts.version,
      released: today,
      update_url: `${opts.baseUrl}/${opts.version}/${updName}`,
      update_sha256: updSha,
      update_bytes: updBytes,
      ...(isoExists ? {
         iso_url: `${opts.baseUrl}/${opts.version}/${isoName}`,
         iso_sha256: isoSha,
         iso_bytes: isoBytes,
      } : {}),
      notes: opts.notes || `GoboRefined ${opts.version}`,
   },
   kernel: {
      series: kseries,
      version: kver,
      eol: keol,
   },
};

fs.mkdirSync(opts.out, { recursive: true });
const outJson = path.join(opts.out, 'index.json');
const outSig = path.join(opts.out, 'index.json.sig');
const jsonBytes = Buffer.from(JSON.stringify(doc, null, 2) + '\n', 'utf8');
fs.writeFileSync(outJson, jsonBytes);

// Sign with Node crypto (exact SHA-256 signature compatible with `openssl dgst -sha256 -verify`)
const privPem = fs.readFileSync(opts.key, 'utf8');
const signer = crypto.createSign('SHA256');
signer.update(jsonBytes);
signer.end();
const sigBuf = signer.sign(privPem);
fs.writeFileSync(outSig, sigBuf.toString('base64') + '\n', 'utf8');

// Self-verify using derived public key
const pubKey = crypto.createPublicKey(privPem);
const verifier = crypto.createVerify('SHA256');
verifier.update(jsonBytes);
verifier.end();
if (!verifier.verify(pubKey, sigBuf)) {
   console.error('ERROR: self-verification of index.json.sig failed!');
   process.exit(1);
}

console.log(`Wrote ${outJson} (${jsonBytes.length} bytes)`);
console.log(`Wrote ${outSig} (verified OK)`);
