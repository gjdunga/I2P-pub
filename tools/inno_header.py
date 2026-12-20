# Decompress the Inno Setup 6 setup header block and dump UTF-16 strings plus markers.
import sys, struct, zlib, lzma, re
data = open(sys.argv[1], 'rb').read()
marker = b'Inno Setup Setup Data (6.1.0) (u)'
pos = [m.start() for m in re.finditer(re.escape(marker), data)]
# The real header follows a 64-byte version field; pick the occurrence whose next bytes parse.
def read_block(off):
    crc, size, comp = struct.unpack_from('<IIB', data, off)
    if zlib.crc32(data[off+4:off+9]) & 0xffffffff != crc:
        return None, off
    off += 9; out = bytearray(); remaining = size
    while remaining > 0:
        ccrc = struct.unpack_from('<I', data, off)[0]; off += 4; remaining -= 4
        n = min(4096, remaining); chunk = data[off:off+n]
        assert zlib.crc32(chunk) & 0xffffffff == ccrc, 'chunk crc'
        out += chunk; off += n; remaining -= n
    if comp:
        props = out[0]; dict_size = struct.unpack_from('<I', out, 1)[0]
        lc = props % 9; props //= 9; lp = props % 5; pb = props // 5
        d = lzma.LZMADecompressor(format=lzma.FORMAT_RAW, filters=[{'id': lzma.FILTER_LZMA1, 'lc': lc, 'lp': lp, 'pb': pb, 'dict_size': dict_size}])
        out = d.decompress(bytes(out[5:]))
    return bytes(out), off
for p in pos:
    blk, end = read_block(p + 64)
    if blk is None: continue
    blk2, _ = read_block(end)
    print(f'header block: {len(blk)} bytes; file-location block: {len(blk2) if blk2 else 0} bytes')
    open(sys.argv[2], 'wb').write(blk)
    print('IFPS (compiled [Code] script) present:', b'IFPS' in blk)
    strs = [m.group().decode('utf-16le') for m in re.finditer(rb'(?:[\x20-\x7e]\x00){4,}', blk)]
    for s in strs: print(repr(s))
    break
