"""Verify both archives without installing or altering the default project library."""
import hashlib
from pathlib import Path
import sys
import zipfile
from xml.etree import ElementTree as ET

root = Path(__file__).resolve().parents[1]
out = Path(sys.argv[2]).resolve() if len(sys.argv)>2 else root / 'Dist'
payload = out / 'APlus Project'
msifiles = Path(sys.argv[1]) / 'File'
tree = ET.parse(root / 'Setup' / 'obj' / 'APlus.wxs')

def sha(file):
    return hashlib.sha256(Path(file).read_bytes()).hexdigest()

icon = Path(sys.argv[1]) / 'Icon' / 'App.ico'
assert sha(icon) == sha(root.parent / 'Shared' / 'APlusProject.ico'), 'Stale MSI icon'
assert tree.find(".//{*}Property[@Id='ARPPRODUCTICON']").get('Value') == icon.name
assert tree.find(".//{*}Shortcut[@Id='LaunchAPlus']").get('Icon') == icon.name

index = {Path(node.get('Source')).relative_to(payload): node.get('Id')
         for node in tree.findall('.//{*}File')}
assert set(index) == {f.relative_to(payload) for f in payload.rglob('*') if f.is_file()}
assert len(list(msifiles.iterdir())) == len(index)
manifest = (out / 'SHA256.txt').read_text().splitlines()
[portable] = [out / line.split('  ', 1)[1] for line in manifest if line.endswith('-portable.zip')]
with zipfile.ZipFile(portable) as archive:
    assert archive.testzip() is None
    assert len(archive.namelist()) == len(index)
    for rel, key in index.items():
        expected = sha(payload / rel)
        assert sha(msifiles / key) == expected, rel
        assert hashlib.sha256(archive.read('APlus Project/'+rel.as_posix())).hexdigest() == expected, rel
for line in (out / 'SHA256.txt').read_text().splitlines():
    expected, file = line.split('  ', 1)
    assert sha(out / file) == expected
print(len(index), 'payload files match folder, extracted MSI and portable ZIP. Both archive hashes match.')
