import sys, math, collections, pefile
pe = pefile.PE(sys.argv[1])
print('Machine:', hex(pe.FILE_HEADER.Machine), 'TimeDateStamp:', pe.FILE_HEADER.TimeDateStamp)
oh = pe.OPTIONAL_HEADER
print('Subsystem:', oh.Subsystem, 'DllCharacteristics:', hex(oh.DllCharacteristics),
      '(ASLR=%s DEP=%s HighEntropyVA=%s)' % (bool(oh.DllCharacteristics & 0x40), bool(oh.DllCharacteristics & 0x100), bool(oh.DllCharacteristics & 0x20)))
sec_dir = oh.DATA_DIRECTORY[pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_SECURITY']]
print('Authenticode signature present:', sec_dir.Size > 0)
print('Sections:')
for s in pe.sections:
    d = s.get_data(); c = collections.Counter(d)
    ent = -sum(v/len(d)*math.log2(v/len(d)) for v in c.values()) if d else 0
    print('  %-8s raw=%9d virt=%9d entropy=%.2f flags=%s' % (s.Name.rstrip(b'\0').decode(errors='replace'), s.SizeOfRawData, s.Misc_VirtualSize, ent, hex(s.Characteristics)))
print('Overlay bytes after last section:', len(pe.__data__) - pe.get_overlay_data_start_offset() if pe.get_overlay_data_start_offset() else 0)
print('Imports:')
for e in pe.DIRECTORY_ENTRY_IMPORT:
    names = [i.name.decode() if i.name else 'ord%d' % i.ordinal for i in e.imports]
    print('  %s (%d): %s' % (e.dll.decode(), len(names), ' '.join(sorted(names))))
if hasattr(pe, 'DIRECTORY_ENTRY_RESOURCE'):
    print('Resources:', [ (str(r.name) if r.name else pefile.RESOURCE_TYPE.get(r.struct.Id, r.struct.Id)) for r in pe.DIRECTORY_ENTRY_RESOURCE.entries])
