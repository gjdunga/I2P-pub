# Analysis tools

Small scripts used for [docs/REVIEW.md](../docs/REVIEW.md), so each claim there can be checked again. They only read files.

Setup (the PE tools need `pefile`):

```bash
python3 -m venv ~/.venv-i2pd-review
```

```bash
~/.venv-i2pd-review/bin/pip install pefile
```

Run them with `-I` (isolated mode), especially on files extracted from downloads, so Python does not pick up modules from the current folder.

| Script | Checks | Usage |
|---|---|---|
| `verify_consts.py` | Recomputes the RFC 3526 2048-bit MODP prime and the Noise protocol name hashes, and compares them with the constants in i2pd's `libi2pd/Crypto.cpp`. Expected: three lines ending in `True`. | `python3 -I verify_consts.py i2pd/libi2pd/Crypto.cpp` |
| `inno_header.py` | Decompresses the Inno Setup 6.1.0 setup header block (LZMA, CRC-checked chunks), writes it to a file, and lists its UTF-16 strings and whether a compiled `[Code]` script (IFPS) is present. | `python3 -I inno_header.py setup_i2pd_v3.0.0.exe header.bin` |
| `pe_report.py` | Sections with entropy, overlay size, imports, resource types, security flags (ASLR, DEP, high-entropy VA), and whether an Authenticode signature is present. | `~/.venv-i2pd-review/bin/python -I pe_report.py i2pd.exe` |
| `rodata_check.py` | Finds OpenSSL's precomputed P-256 table in `.rodata` (the generator in Montgomery form) and reports how much of `.rodata` it fills. Explains the high entropy of that section. | `~/.venv-i2pd-review/bin/python -I rodata_check.py i2pd.exe` |
| `pe_compare.py` | Compares two PE files: security flags, subsystem, and DLLs and functions imported by only one of them. Used to compare the official exe with a local build. | `~/.venv-i2pd-review/bin/python -I pe_compare.py official.exe local.exe` |

To get the installer's files out for the comparisons, `innoextract` (from apt) unpacks Inno Setup packages without running them.
