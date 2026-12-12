import hashlib
import json
import plistlib
import sys
import zipfile
from pathlib import Path

ipa = Path(sys.argv[1])
with zipfile.ZipFile(ipa) as archive:
    assert archive.testzip() is None, 'ZIP integrity failure'
    roots = [name for name in archive.namelist() if name.startswith('Payload/') and name.count('/') == 2 and name.endswith('/Info.plist')]
    assert len(roots) == 1, roots
    info = plistlib.loads(archive.read(roots[0]))
    root = roots[0].rsplit('/', 1)[0] + '/'
    assert info['CFBundleShortVersionString'] == '2.9.4', info
    assert str(info['CFBundleVersion']).isdigit(), 'Build number must be numeric'
    assert info['CFBundleIdentifier'] == 'thewonderofyou.Feather', 'Launcher identity changed'
    assert info['CFBundleDisplayName'] == 'RYO Launcher', 'Branding missing'
    assert 'rosmobile' in info.get('LSApplicationQueriesSchemes', []), 'Installed-game fallback unavailable'
    binary = archive.read(root + info['CFBundleExecutable'])
    assert binary[:4] in (bytes.fromhex('cffaedfe'), bytes.fromhex('cafebabe')), 'Missing Mach-O executable'
    for marker in [b'LauncherInstallFlow', b'LauncherHomeView', b'LauncherSplashView',
                   b'applicationProxyForIdentifier:', b'openApplicationWithBundleID:']:
        assert marker in binary, f'Updated component missing: {marker}'
    assert not any('RYOLauncherPatch.dylib' in name for name in archive.namelist()), 'Old binary patch unexpectedly included'
    assert root + 'Assets.car' in archive.namelist(), 'Compiled artwork missing'
    assert b'LauncherBackdrop' in binary, 'Cinema artwork reference missing'
    assert b'https://api.rosryo.com/launcher/local-manifest.plist' in binary, 'RYO installation service missing'
    assert b'api.palera.in' not in binary, 'Retired external installer unexpectedly included'
    assert root + 'server.crt' not in archive.namelist(), 'Legacy local TLS certificate unexpectedly bundled'
    assert root + 'server.pem' not in archive.namelist(), 'Legacy TLS key unexpectedly bundled'
    for name in archive.namelist():
        assert not name.lower().endswith('.p12'), 'User signing identity unexpectedly bundled'
        assert not name.lower().endswith('.pem') or name == root + 'server.pem', 'Unexpected private key bundled'
receipt = {'file': ipa.name, 'version': info['CFBundleShortVersionString'], 'build': info['CFBundleVersion'],
           'bundleID': info['CFBundleIdentifier'], 'size': ipa.stat().st_size, 'sha256': hashlib.sha256(ipa.read_bytes()).hexdigest(),
           'result': 'package checks passed; device install/signing not tested'}
ipa.with_suffix('.verification.json').write_text(json.dumps(receipt, indent=2) + '\n')
print(json.dumps(receipt, indent=2))
