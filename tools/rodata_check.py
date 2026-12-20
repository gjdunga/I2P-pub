import sys, pefile
pe = pefile.PE(sys.argv[1])
ro = next(s for s in pe.sections if s.Name.rstrip(b'\0') == b'.rodata')
d = ro.get_data()
p = 2**256 - 2**224 + 2**192 + 2**96 - 1          # NIST P-256 prime
Gx = 0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296
Gy = 0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5
mx = (Gx << 256) % p; my = (Gy << 256) % p           # Montgomery form, as OpenSSL ecp_nistz256 stores it
needle = mx.to_bytes(32, 'little') + my.to_bytes(32, 'little')
off = d.find(needle)
print('.rodata size:', len(d))
print('P-256 generator (Montgomery form) found at .rodata offset:', off)
TABLE = 37 * 64 * 64                                  # ecp_nistz256_precomputed: 37 windows x 64 points x 64 bytes
if off >= 0:
    print('table span %d..%d = %d bytes, i.e. %.0f%% of .rodata' % (off, off + TABLE, TABLE, 100 * TABLE / len(d)))
