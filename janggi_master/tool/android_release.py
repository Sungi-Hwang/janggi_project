"""Preflight or explicitly build a signed Janggi AAB on the existing release PC.

Run from janggi_master using Python 3.10+, Flutter 3.41.9, JDK 17/21 and
the existing Android SDK, accepted licenses and android/key.properties.
Example (PowerShell, replace paths and the public upload certificate hash):
  python tool/android_release.py --defines C:/private/release.json --bundletool C:/tools/bundletool.jar --upload-sha256 $env:UPLOAD_SHA256
Add --build to sign with the existing key after the checks. No Play upload.
Use the upload certificate SHA-256 from Play Console, not the app signing hash.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = ROOT / 'build/app/outputs/bundle/release/app-release.aab'
ANDROID = '{http://schemas.android.com/apk/res/android}'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(command, *, private=False, env=None):
    # Flutter diagnostics can include encoded Dart defines. Do not echo them.
    result = subprocess.run(command, cwd=ROOT, env=env, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE if private else None,
                            stderr=subprocess.STDOUT, timeout=1800)
    require(result.returncode == 0, f'{Path(command[0]).name} failed ({result.returncode}). No upload.')
    return (result.stdout or b'').decode('utf-8', 'replace')


def verify_manifest(xml, version, code):
    root = ET.fromstring(xml)
    require(root.get('package') == 'com.nightsynclabs.janggihansu', 'Unexpected package')
    require(root.get(ANDROID+'versionName') == version and root.get(ANDROID+'versionCode') == code,
            'AAB version mismatch')
    require(any(n.get(ANDROID+'name') == 'com.android.vending.BILLING'
                for n in root.findall('uses-permission')), 'Billing permission missing')
    versions = [n.get(ANDROID+'value','') for n in root.findall('application/meta-data')
                if n.get(ANDROID+'name') == 'com.google.android.play.billingclient.version']
    require(len(versions) == 1 and re.fullmatch(r'\d+\.\d+\.\d+', versions[0])
            and int(versions[0].split('.')[0]) >= 8, 'Billing 8+ required in final manifest')
    print('AAB package and version verified. Billing', versions[0])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--defines', type=Path)
    parser.add_argument('--bundletool', type=Path)
    parser.add_argument('--upload-sha256', default='')
    parser.add_argument('--build', action='store_true')
    args = parser.parse_args()
    match = re.search(r'^version: (\d+\.\d+\.\d+)\+(\d+)\s*$',(ROOT/'pubspec.yaml').read_text('utf8'),re.M)
    require(match,'Expected version name and version code in pubspec.yaml')
    print('Release candidate', match[1], 'code', match[2])
    digest = args.upload_sha256.replace(':','').strip().lower()
    sdk = os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT')
    missing = [tool for tool in ('flutter','java','jarsigner','keytool') if not shutil.which(tool)]
    if not sdk or not (Path(sdk)/'platforms/android-36/android.jar').is_file():
        missing.append('Android SDK 36 via ANDROID_HOME')
    if not (ROOT/'android/key.properties').is_file():
        missing.append('existing android/key.properties')
    if not re.fullmatch('[a-f0-9]{64}',digest):
        missing.append('--upload-sha256')
    if not args.bundletool or not args.bundletool.is_file():
        missing.append('--bundletool')
    if not args.defines or not args.defines.is_file() or args.defines.suffix.lower() != '.json':
        missing.append('--defines JSON')
    else:
        try:
            values = json.loads(args.defines.read_text('utf-8-sig'))
        except (ValueError,OSError):
            sys.exit('Invalid private defines JSON')
        require(isinstance(values,dict),'Expected a JSON object')
        required = ('SUPABASE_URL','SUPABASE_ANON_KEY','GOOGLE_WEB_CLIENT_ID')
        missing.extend(k for k in required if not isinstance(values.get(k),str) or not values[k].strip())
        require(not any(re.search(r'(?i)service.role|private.key|password|client.secret',k) for k in values),
                'Do not package private service credentials in an app')
    require(not missing, 'Missing: '+', '.join(missing))
    print('Preflight inputs present. Signing and manifest verification require --build.')
    if not args.build:
        return
    flutter = shutil.which('flutter')
    run([flutter,'pub','get','--enforce-lockfile'])
    run([flutter,'analyze','--no-pub'])
    run([flutter,'test','--no-pub'])
    env = dict(os.environ,JANGGI_EXPECTED_UPLOAD_SHA256=digest)
    print('Building with existing signing configuration. Build output withheld to protect defines.',flush=True)
    run([flutter,'build','appbundle','--release','--no-pub',
         '--dart-define-from-file='+str(args.defines.resolve())],private=True,env=env)
    require(BUNDLE.is_file(),'Release AAB missing')
    bt = ['java','-jar',str(args.bundletool.resolve())]
    run(bt+['validate','--bundle='+str(BUNDLE)],private=True)
    xml = run(bt+['dump','manifest','--bundle='+str(BUNDLE),'--module=base'],private=True)
    verify_manifest(xml,match[1],match[2])
    locale = ['-J-Duser.language=en','-J-Duser.country=US']
    verified = run(['jarsigner',*locale,'-verify',str(BUNDLE)],private=True).lower()
    require('jar verified.' in verified and 'unsigned entries' not in verified, 'Incomplete JAR signature')
    cert = run(['keytool',*locale,'-printcert','-jarfile',str(BUNDLE)],private=True)
    fingerprint = re.search(r'SHA256:\s*([A-Fa-f0-9:]+)',cert)
    require(fingerprint and fingerprint[1].replace(':','').lower()==digest, 'Unexpected upload certificate')
    run([sys.executable,'tool/check_native_alignment.py',str(BUNDLE)])
    print('Verified locally. No upload. AAB SHA-256:',hashlib.sha256(BUNDLE.read_bytes()).hexdigest())


if __name__=='__main__':
    main()
