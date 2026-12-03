#!/usr/bin/env python3
"""Refresh synthetic ZIP contracts only. Never reads user exports or credentials."""
import base64, hashlib, io, json, pathlib, re, struct, zipfile, zlib
ROOT = pathlib.Path(__file__).resolve().parents[2]
FIXTURE = ROOT / 'PersonalTranslation/Tests/ManualAITranslationTests/SyntheticImportFixtures.swift'
def encode_json(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':')).encode()
def archive(members, descriptor=False, extras=False):
    local, central = bytearray(), bytearray()
    for name, data in members:
        name = name.encode(); offset = len(local)
        packed = zlib.compress(data)[2:-4]; crc = zlib.crc32(data)
        flags, version = (0x808, 45) if descriptor else (0, 20)
        extra = struct.pack('<HHI', 0x5455, 4, 0) if extras else b''
        # Directory members remain stored, empty and descriptor-free.
        method = 8
        if name.endswith(b'/'):
            packed, flags, method = b'', 0, 0
        sizes = (0, 0, 0) if flags & 8 else (crc, len(packed), len(data))
        local += struct.pack('<IHHHHHIIIHH',0x04034b50,version,flags,method,0,0,*sizes,len(name),len(extra)) + name + extra + packed
        if flags & 8:
            local += struct.pack('<IIII',0x08074b50,crc,len(packed),len(data))
        central += struct.pack('<IHHHHHHIIIHHHHHII',0x02014b50,version,version,flags,method,0,0,crc,len(packed),len(data),len(name),len(extra),0,0,0,0,offset)+name+extra
    return bytes(local+central+struct.pack('<IHHHHIIH',0x06054b50,0,0,len(members),len(members),len(central),len(local),0))
def manifest(members, version=3, **updates):
    value = dict(format='kelivo-backup',formatVersion=version,payloadKind='settings-only',secretsIncluded=True,
                 minimumReadableFormatVersion=3, entries={n:dict(bytes=len(d),sha256=hashlib.sha256(d).hexdigest()) for n,d in members if not n.endswith('/')})
    value.update(updates)
    return value
if __name__ == '__main__':
    text = FIXTURE.read_text()
    for name in ['good','reuseContracts','descriptor45','extendedZIP']:
        raw = base64.b64decode(re.search(r'static let '+name+r' = "([^"]+)"',text)[1])
        with zipfile.ZipFile(io.BytesIO(raw)) as z:
            members = [(n,z.read(n)) for n in z.namelist() if n != 'manifest.json']
        value = manifest(members)
        raw = archive(members+[('manifest.json',encode_json(value))],descriptor=name in ['descriptor45','extendedZIP'],extras=name=='extendedZIP')
        text = re.sub(r'(static let '+name+r' = ")[^"]+("\n)',lambda m:m[1]+base64.b64encode(raw).decode()+m[2],text)
    FIXTURE.write_text(text)
