import sys, pefile
def info(p):
    pe = pefile.PE(p); oh = pe.OPTIONAL_HEADER
    imps = {e.dll.decode().lower(): {i.name.decode() for i in e.imports if i.name} for e in pe.DIRECTORY_ENTRY_IMPORT}
    return pe, oh, imps
po, oo, io = info(sys.argv[1]); pm, om, im = info(sys.argv[2])
print('flags official=%s mine=%s (ASLR/DEP/HEVA %s / %s)' % (hex(oo.DllCharacteristics), hex(om.DllCharacteristics),
      [bool(oo.DllCharacteristics & b) for b in (0x40, 0x100, 0x20)], [bool(om.DllCharacteristics & b) for b in (0x40, 0x100, 0x20)]))
print('subsystem official=%d mine=%d' % (oo.Subsystem, om.Subsystem))
print('DLLs only in official:', sorted(set(io) - set(im)))
print('DLLs only in mine:', sorted(set(im) - set(io)))
allo = {f for s in io.values() for f in s}; allm = {f for s in im.values() for f in s}
print('functions only in official (%d):' % len(allo - allm), sorted(allo - allm)[:40])
print('functions only in mine (%d):' % len(allm - allo), sorted(allm - allo)[:40])
