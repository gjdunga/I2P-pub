import re, sys, hashlib
src = open(sys.argv[1]).read()
def arr(name, start=0):
    m = re.search(name + r'\s*\[\d*\]\s*=\s*\{(.*?)\}', src[start:], re.S)
    return bytes(int(x, 16) for x in re.findall(r'0x([0-9a-fA-F]{2})', m.group(1))), start + m.end()
# pi to 2100 bits via Machin
def pi_fixed(bits):
    one = 1 << (bits + 32)
    def atan_inv(x):
        s = t = one // x; n = 1; x2 = x * x; sign = -1
        while t:
            t //= x2; n += 2; s += sign * (t // n); sign = -sign
        return s
    return (16 * atan_inv(5) - 4 * atan_inv(239)) >> 32
p = 2**2048 - 2**1984 - 1 + 2**64 * ((pi_fixed(1918)) + 124476)  # RFC 3526 2048-bit MODP
elg, _ = arr('elgp_')
print('ElGamal prime == RFC 3526 2048-bit MODP group:', int.from_bytes(elg, 'big') == p)
hh, pos = arr('hh')
print('Noise_N hh == SHA256(name||0):', hh == hashlib.sha256(b'Noise_N_25519_ChaChaPoly_SHA256\x00').digest())
ph, _ = arr('protocolNameHash', pos)
print('Noise XK name hash correct:', ph == hashlib.sha256(b'Noise_XKaesobfse+hs2+hs3_25519_ChaChaPoly_SHA256').digest())
