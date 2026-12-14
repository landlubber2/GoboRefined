#!/usr/bin/env python3
"""Read-only unlock of a BitLocker volume whose VMK is protected by a *clear key*
(BitLocker "waiting for activation"), for cryptsetup versions that skip clear keys.

Usage (root):  bitlk_clearkey.py DEVICE MAPNAME MOUNTPOINT UID GID [--dry-run]

Nothing is ever written to DEVICE: it is opened O_RDONLY, the device-mapper table is
created with --readonly, and NTFS is mounted with -o ro. Before any mapping is created the
derived key is checked: the decrypted boot sector must say "NTFS" and the decrypted MFT
record 0 must start with "FILE".
"""
import ctypes, os, struct, subprocess, sys

SECTOR = 512

# ---- OpenSSL (libcrypto 1.1) via ctypes ------------------------------------------
lc = ctypes.CDLL("libcrypto.so.1.1")
for fn in ("EVP_CIPHER_CTX_new", "EVP_aes_256_ccm", "EVP_aes_128_ccm",
           "EVP_aes_128_xts", "EVP_aes_256_xts"):
    getattr(lc, fn).restype = ctypes.c_void_p
lc.EVP_CIPHER_CTX_new.argtypes = []
lc.EVP_CIPHER_CTX_free.argtypes = [ctypes.c_void_p]
lc.EVP_DecryptInit_ex.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                                  ctypes.c_char_p, ctypes.c_char_p]
lc.EVP_CIPHER_CTX_ctrl.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_void_p]
lc.EVP_DecryptUpdate.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_int),
                                 ctypes.c_char_p, ctypes.c_int]
EVP_CTRL_AEAD_SET_IVLEN, EVP_CTRL_AEAD_SET_TAG = 0x9, 0x11


def aes_ccm_decrypt(key, nonce, tag, data):
    cipher = {32: lc.EVP_aes_256_ccm, 16: lc.EVP_aes_128_ccm}[len(key)]()
    ctx = lc.EVP_CIPHER_CTX_new()
    try:
        assert lc.EVP_DecryptInit_ex(ctx, cipher, None, None, None) == 1
        assert lc.EVP_CIPHER_CTX_ctrl(ctx, EVP_CTRL_AEAD_SET_IVLEN, len(nonce), None) == 1
        tagbuf = ctypes.create_string_buffer(tag, len(tag))
        assert lc.EVP_CIPHER_CTX_ctrl(ctx, EVP_CTRL_AEAD_SET_TAG, len(tag), tagbuf) == 1
        assert lc.EVP_DecryptInit_ex(ctx, None, None, key, nonce) == 1
        outl = ctypes.c_int(0)
        assert lc.EVP_DecryptUpdate(ctx, None, ctypes.byref(outl), None, len(data)) == 1
        out = ctypes.create_string_buffer(len(data) + 16)
        if lc.EVP_DecryptUpdate(ctx, out, ctypes.byref(outl), data, len(data)) != 1:
            raise ValueError("AES-CCM authentication failed")
        return out.raw[:outl.value]
    finally:
        lc.EVP_CIPHER_CTX_free(ctx)


def aes_xts_decrypt_sector(key, sector_no, data):
    cipher = {32: lc.EVP_aes_128_xts, 64: lc.EVP_aes_256_xts}[len(key)]()
    ctx = lc.EVP_CIPHER_CTX_new()
    try:
        tweak = struct.pack("<QQ", sector_no, 0)
        assert lc.EVP_DecryptInit_ex(ctx, cipher, None, key, tweak) == 1
        out = ctypes.create_string_buffer(len(data) + 16)
        outl = ctypes.c_int(0)
        assert lc.EVP_DecryptUpdate(ctx, out, ctypes.byref(outl), data, len(data)) == 1
        return out.raw[:outl.value]
    finally:
        lc.EVP_CIPHER_CTX_free(ctx)


# ---- BitLocker metadata ----------------------------------------------------------
def entries(buf, off, end):
    while off + 8 <= end:
        size, etype, vtype, ver = struct.unpack_from("<HHHH", buf, off)
        if size < 8 or off + size > end:
            break
        yield etype, vtype, buf[off:off + size]
        off += size


def decrypt_key_datum(key, datum):
    # value type 5 (AES-CCM encrypted key): header 8, nonce 12, MAC 16, ciphertext
    nonce, tag, ct = datum[8:20], datum[20:36], datum[36:]
    plain = aes_ccm_decrypt(key, nonce, tag, ct)
    size = struct.unpack_from("<H", plain, 0)[0]
    return plain[12:size]  # key datum: header 8 + method 2 + unknown 2, then the key


def main():
    dev, mapname, mnt, uid, gid = sys.argv[1:6]
    dry = "--dry-run" in sys.argv
    fd = os.open(dev, os.O_RDONLY)
    rd = lambda off, n: os.pread(fd, n, off)
    devsize = os.lseek(fd, 0, os.SEEK_END)

    boot = rd(0, SECTOR)
    if boot[3:11] != b"-FVE-FS-":
        sys.exit("not a BitLocker volume")
    fve0 = struct.unpack_from("<Q", boot, 176)[0]          # first FVE metadata offset
    blk = rd(fve0, 65536)
    assert blk[0:8] == b"-FVE-FS-", "bad FVE metadata block"
    (_, _, fve_ver, cur, nxt, enc_size, _, hdr_sectors, o0, o1, o2, hdr_off) = \
        struct.unpack_from("<8sHHHHQIIQQQQ", blk, 0)
    meta_size = struct.unpack_from("<I", blk, 64)[0]
    hdr_bytes = hdr_sectors * SECTOR if hdr_sectors < 1 << 20 else hdr_sectors
    print(f"FVE v{fve_ver} state {cur}->{nxt}  encrypted size {enc_size}  partition {devsize}")
    print(f"metadata @ {o0},{o1},{o2}  volume header @ {hdr_off} ({hdr_bytes} bytes)")

    vmk = fvek_datum = None
    for etype, vtype, e in entries(blk, 64 + 48, 64 + meta_size):
        if etype == 2 and vtype == 8:                       # VMK
            protection = struct.unpack_from("<H", e, 34)[0]
            if protection != 0x0000:
                continue
            clear = enc = None
            for _, v2, sub in entries(e, 36, len(e)):
                if v2 == 1:
                    clear = sub[12:]
                elif v2 == 5:
                    enc = sub
            vmk = decrypt_key_datum(clear, enc)
        elif etype == 3 and vtype == 5:                     # FVEK
            fvek_datum = e
    if vmk is None:
        sys.exit("no clear-key VMK found")
    fvek = decrypt_key_datum(vmk, fvek_datum)
    print(f"VMK {len(vmk)} bytes, FVEK {len(fvek)} bytes: decrypted and authenticated")

    # which IV the relocated volume header uses: verify against the NTFS signature
    hdr_ct = rd(hdr_off, SECTOR)
    hdr_iv = None
    for cand in (0, hdr_off // SECTOR):
        if aes_xts_decrypt_sector(fvek, cand, hdr_ct)[3:11] == b"NTFS    ":
            hdr_iv = cand
            break
    if hdr_iv is None:
        sys.exit("key derived but the boot sector does not decrypt to NTFS: stopping")
    nb = aes_xts_decrypt_sector(fvek, hdr_iv, hdr_ct)
    bps, spc = struct.unpack_from("<HB", nb, 11)
    mft_lcn = struct.unpack_from("<Q", nb, 48)[0]
    mft_off = mft_lcn * bps * spc
    mft = aes_xts_decrypt_sector(fvek, mft_off // SECTOR, rd(mft_off, SECTOR))
    if mft[0:4] != b"FILE":
        sys.exit("boot sector OK but MFT does not decrypt: stopping")
    print(f"verified: NTFS boot sector (header IV {hdr_iv}) and MFT record 'FILE' at {mft_off}")
    os.close(fd)

    # ---- device-mapper table (512-byte sectors) ----------------------------------
    keyhex = fvek.hex()
    cipher = "aes-xts-plain64"
    total = devsize // SECTOR
    hs, hlen = hdr_off // SECTOR, hdr_bytes // SECTOR
    holes = sorted([(o // SECTOR, 65536 // SECTOR) for o in (o0, o1, o2)] + [(hs, hlen)])
    enc_end = enc_size // SECTOR if 0 < enc_size < devsize else total
    lines = [f"0 {hlen} crypt {cipher} {keyhex} {hdr_iv} {dev} {hs}"]
    pos = hlen
    for start, length in holes + [(total, 0)]:
        if start > pos:
            mid = min(start, max(pos, enc_end))
            if mid > pos:
                lines.append(f"{pos} {mid - pos} crypt {cipher} {keyhex} {pos} {dev} {pos}")
            if start > mid:
                lines.append(f"{mid} {start - mid} linear {dev} {mid}")
        if length:
            lines.append(f"{start} {length} zero")
            pos = start + length
    if dry:
        print("\n".join(l.replace(keyhex, "<key>") for l in lines))
        return
    subprocess.run(["dmsetup", "create", mapname, "--readonly"],
                   input="\n".join(lines) + "\n", text=True, check=True)
    subprocess.run(["modprobe", "ntfs3"], check=False)
    os.makedirs(mnt, exist_ok=True)
    subprocess.run(["mount", "-t", "ntfs3", "-o", f"ro,uid={uid},gid={gid},iocharset=utf8",
                    f"/dev/mapper/{mapname}", mnt], check=True)
    print(f"mounted read-only at {mnt}")


main()
