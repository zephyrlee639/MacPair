#!/usr/bin/env python3
"""Allowlist-only source package: no user configuration, keys, build or validation data."""
from pathlib import Path
import hashlib, json, re, zipfile
root = Path(__file__).resolve().parent.parent
files = [root / name for name in ['Package.swift', 'README.md', '.gitignore', 'build.sh', 'SECURITY.md', 'CONTRIBUTING.md']]
for directory in ['Sources', 'Resources', 'Tests', 'IntegrationTests', 'scripts', 'docs', '.github']:
    files += [p for p in (root / directory).rglob('*') if p.is_file() and '__pycache__' not in p.parts and p.name != '.DS_Store']
files = sorted(set(files))
for p in files:
    if not p.exists(): raise SystemExit(f'Missing: {p.relative_to(root)}')
    if re.search(rb'-----BEGIN (?:OPENSSH|RSA|EC|DSA) PRIVATE KEY-----', p.read_bytes()): raise SystemExit(f'Private key: {p}')
output = root / 'dist'
output.mkdir(exist_ok=True)
manifest = {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
(output / 'source-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
with zipfile.ZipFile(output / 'MacPair-source.zip', 'w', zipfile.ZIP_DEFLATED) as z:
    for p in files: z.write(p, 'MacPair/' + str(p.relative_to(root)))
print(f'Packaged {len(files)} allowlisted files')
