#!/usr/bin/env python3
"""Publish one release package to the FluxLog site (delta upload).

Why a delta upload: the site already serves the whole study/ library
(~900 MB, 122 files). Publishing a new installer changes exactly three
things:

    version.json                                   (root manifest)
    study/software/version.json                    (same bytes as root copy)
    study/software/fluxlog-Setup_<v>_x64-setup.exe (the package itself)

download.php on both levels needs no change: it scans the directory for
fluxlog-Setup_<v>_x64-setup.exe and redirects to the highest version it
finds, so dropping the new file in is enough.

B88 (2026-12-14) adds the Android channel:

    version.json                                   (root manifest, now also
                                                    carries platforms.android-arm64)
    study/software/version.json                    (same bytes as root copy)
    study/software/fluxlog-Setup_<v>_x64-setup.exe (Windows package)
    study/software/fluxlog-android_<v>_arm64.apk    (Android arm64 package)

The APK is published as a plain file under study/software/ and is referenced
from version.json -> platforms['android-arm64'].url. That single URL is what
the in-app Android updater reads, so the app needs no second manifest.

B89 (2026-12-14) hardens the Android channel:
  * platforms['android-arm64'] carries its OWN 'version' field, so the phone
    compares against the Android version instead of the top-level (Windows)
    version -- a Windows release can no longer raise a bogus "new version"
    prompt on the phone, and an Android-only release still gets offered.
  * A Windows-only publish (no --apk) now KEEPS the previous android-arm64
    block instead of dropping it. Before this fix the platforms map was
    rebuilt from scratch on every run, so the next Windows-only release
    would silently kill the in-app update channel (the client sees the key
    missing and quietly stops offering updates).

Both version.json copies are written from ONE byte string, because
reports/b53-site-version-check.py requires them to be byte-identical.

The SFTP password is read from the config file and never printed. Every
uploaded file is verified server-side by size AND md5.

Usage:
    python tools/publish/publish_site_delta.py \
        --release-exe release/fluxlog-Setup-1.2.17.exe \
        --version 1.2.17 \
        --notes tools/publish/release-notes-1.2.17.txt \
        [--dry-run]

    # B88: Windows package + Android APK + an extra site file (e.g. the
    # install page that must carry the APK download link).
    python tools/publish/publish_site_delta.py \
        --release-exe release/fluxlog-Setup-1.2.22.exe \
        --apk release/fluxlog-android-1.2.22-arm64.apk \
        --version 1.2.22 \
        --notes tools/publish/release-notes-1.2.22.txt \
        --extra study/software/index.html=E:/path/to/index.html

Exit codes: 0 = published, 1 = failed, 2 = staged only (--dry-run).
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import sys

SFTP_CONFIG_PATH = ('E:\\' + '\u529e\u516c\u6587\u4ef6' + '\\L1'
                   + '\u7f51\u7ad9' + '\\.vscode\\sftp.json')
STAGING_DEFAULT = ('E:\\' + '\u529e\u516c\u6587\u4ef6' + '\\L1'
                   + '\u7f51\u7ad9' + '\\fluxlog')
REMOTE_BASE = '/var/www/wordpress/fluxlog'
PUBLIC_BASE = 'https://www.aiec.fun/fluxlog'


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def md5_of(path):
    h = hashlib.md5()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(65536), b''):
            h.update(chunk)
    return h.hexdigest()


# The APK file name carries the Android version: fluxlog-android_<v>_arm64.apk
APK_NAME_RE = re.compile(r'fluxlog-android_(\d+(?:\.\d+)*)_arm64\.apk')


def android_version_from_url(url):
    """Read the Android version out of an APK file name; None if not readable.

    The published APK name is version stamped, so it is the fallback source
    when an old manifest's android-arm64 block predates the per-platform
    'version' field (B89).
    """
    if not isinstance(url, str):
        return None
    match = APK_NAME_RE.search(url)
    return match.group(1) if match else None


def android_version_of(old_doc):
    """The Android version the old manifest describes (None if there is none).

    Order: the platform block's own 'version' field -> the version in the APK
    file name inside its URL. Never falls back to the top-level version: that
    one is the Windows version and must not be mistaken for an Android one.
    """
    platforms = old_doc.get('platforms')
    if not isinstance(platforms, dict):
        return None
    block = platforms.get('android-arm64')
    if not isinstance(block, dict) or not block:
        return None
    version = block.get('version')
    if isinstance(version, str) and version.strip():
        return version.strip()
    return android_version_from_url(block.get('url'))


def keep_android_platform(old_doc, platforms):
    """Carry the previous android-arm64 block into the new manifest.

    A Windows-only publish (no --apk) must not drop the Android channel:
    the phone reads platforms['android-arm64'] from this very manifest, so
    dropping the key would silently turn the in-app update off.

    The block is copied verbatim; a missing 'version' field is filled in
    from the APK file name so the phone always has a version to compare.
    Returns the version that was kept, or None when there was no block.
    """
    platforms_old = old_doc.get('platforms')
    if not isinstance(platforms_old, dict):
        return None
    block = platforms_old.get('android-arm64')
    if not isinstance(block, dict) or not block:
        return None
    kept = dict(block)
    version = kept.get('version')
    if not (isinstance(version, str) and version.strip()):
        derived = android_version_from_url(kept.get('url'))
        if derived:
            kept['version'] = derived
            version = derived
    platforms['android-arm64'] = kept
    return version if isinstance(version, str) and version.strip() else None


def load_sftp_config(path):
    if not os.path.exists(path):
        print('[ERR] SFTP config missing: %s' % path)
        sys.exit(1)
    with open(path, 'r', encoding='utf-8') as f:
        cfg = json.load(f)
    for k in ('host', 'port', 'username', 'password', 'protocol'):
        if k not in cfg:
            print('[ERR] SFTP config lacks field: %s' % k)
            sys.exit(1)
    if cfg['password'] in ('', 'PLACEHOLDER', 'TODO'):
        print('[ERR] SFTP password is still a placeholder')
        sys.exit(1)
    return cfg


def fix_version_label(notes, version):
    """The published notes carry a 'FluxLog vX.Y.Z' label; keep it honest."""
    return re.sub(r'FluxLog\s+v[0-9][0-9.]*', 'FluxLog v%s' % version, notes, count=1)


def build_manifest(old_doc, version, sha256, nbytes, pub_date, notes, apk=None):
    old_version = old_doc.get('version', '')
    old_history = list(old_doc.get('history') or [])
    # B88 (2026-12-14): a dry run advances the staged manifest to the new
    # version before the live run starts, so the live run must not push that
    # same version into the history a second time. Drop every history entry
    # that already carries the version being published, and only prepend the
    # previous version when it actually differs. This makes the script
    # idempotent: re-running it for the same version never duplicates.
    history = [h for h in old_history if h.get('version') != version]
    if old_version and old_version != version:
        history.insert(0, {
            'version': old_version,
            'pub_date': old_doc.get('pub_date', ''),
            'notes': fix_version_label(old_doc.get('notes', ''), old_version),
            'bytes': old_doc.get('bytes'),
            'sha256': (old_doc.get('sha256') or '').lower(),
        })
    platforms = {
        'windows-x86_64': {
            'url': '%s/study/software/fluxlog-Setup_%s_x64-setup.exe'
                   % (PUBLIC_BASE, version),
            'signature': '',
        },
    }
    if apk:
        platforms['android-arm64'] = {
            # B89: the Android version travels with the Android package, so
            # the phone compares against the Android version and never against
            # the top-level (Windows) version.
            'version': version,
            'url': '%s/study/software/%s' % (PUBLIC_BASE, apk['name']),
            'bytes': apk['bytes'],
            'sha256': apk['sha256'],
            'signature': '',
        }
    else:
        # B89: a Windows-only publish must not drop the Android channel.
        keep_android_platform(old_doc, platforms)
    return {
        'version': version,
        'sha256': sha256,
        'bytes': nbytes,
        'pub_date': pub_date,
        'release_url': PUBLIC_BASE + '/study/software/',
        'notes': notes,
        'platforms': platforms,
        'history': history,
    }


def upload(cfg, pairs):
    """pairs: [(local_path, relative_path)] -> upload + size/md5 verify."""
    import paramiko

    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.WarningPolicy())
    try:
        client.connect(cfg['host'], cfg['port'], cfg['username'], cfg['password'],
                       timeout=30)
    except Exception as exc:
        print('[ERR] SFTP connect failed: %s' % exc)
        sys.exit(1)
    print('  SFTP connected: host=%s port=%s user=%s'
          % (cfg['host'], cfg['port'], cfg['username']))
    sftp = client.open_sftp()
    ok = True
    for local, rel in pairs:
        remote = '%s/%s' % (REMOTE_BASE, rel)
        print('  upload %s ...' % rel, end='', flush=True)
        try:
            sftp.put(local, remote)
        except Exception as exc:
            print('FAIL: %s' % exc)
            ok = False
            continue
        local_size = os.path.getsize(local)
        out = client.exec_command("stat -c %%s '%s'" % remote)[1].read()
        remote_size = int(out.decode('utf-8', 'ignore').strip())
        out = client.exec_command("md5sum '%s'" % remote)[1].read()
        parts = out.decode('utf-8', 'ignore').strip().split()
        server_md5 = parts[0].lower() if parts else ''
        local_md5 = md5_of(local)
        size_ok = remote_size == local_size
        md5_ok = server_md5 == local_md5
        if size_ok and md5_ok:
            print('OK  %d B  md5=%s' % (remote_size, server_md5))
        else:
            print('MISMATCH size %d/%d md5 %s/%s'
                  % (remote_size, local_size, server_md5, local_md5))
            ok = False
    sftp.close()
    client.close()
    return ok


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--release-exe', required=True)
    ap.add_argument('--version', required=True)
    ap.add_argument('--notes', required=True)
    ap.add_argument('--apk', default='',
                    help='Android arm64 APK to publish alongside the Windows package.')
    ap.add_argument('--extra', action='append', default=[],
                    help='Extra site file to upload: <remote-rel-path>=<local-path>.')
    ap.add_argument('--staging', default=STAGING_DEFAULT)
    ap.add_argument('--config', default=SFTP_CONFIG_PATH)
    ap.add_argument('--remote-base', default=REMOTE_BASE)
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--no-archive', action='store_true')
    args = ap.parse_args()

    if not os.path.isfile(args.release_exe):
        print('[ERR] release package missing: %s' % args.release_exe)
        sys.exit(1)
    staging = args.staging
    if not os.path.isdir(staging):
        print('[ERR] staging dir missing: %s' % staging)
        sys.exit(1)

    sha = sha256_of(args.release_exe)
    nbytes = os.path.getsize(args.release_exe)
    print('=== [1/4] package ===')
    print('  file   : %s' % args.release_exe)
    print('  version: %s' % args.version)
    print('  bytes  : %d' % nbytes)
    print('  sha256 : %s' % sha)

    apk_info = None
    if args.apk:
        if not os.path.isfile(args.apk):
            print('[ERR] apk missing: %s' % args.apk)
            sys.exit(1)
        apk_info = {
            'name': 'fluxlog-android_%s_arm64.apk' % args.version,
            'bytes': os.path.getsize(args.apk),
            'sha256': sha256_of(args.apk),
        }
        print('  apk    : %s' % args.apk)
        print('  apk    : %s  %d B  sha256=%s'
              % (apk_info['name'], apk_info['bytes'], apk_info['sha256']))

    root_vj = os.path.join(staging, 'version.json')
    soft_vj = os.path.join(staging, 'study', 'software', 'version.json')
    with open(root_vj, 'r', encoding='utf-8') as f:
        old_doc = json.load(f)
    print('  site was at version %s' % old_doc.get('version'))

    with open(args.notes, 'r', encoding='utf-8') as f:
        notes = f.read().strip()

    pub_date = datetime.datetime.now(datetime.timezone.utc).strftime(
        '%Y-%m-%dT%H:%M:%SZ')
    doc = build_manifest(old_doc, args.version, sha, nbytes, pub_date, notes,
                         apk=apk_info)
    blob = (json.dumps(doc, ensure_ascii=False, indent=2) + '\n').encode('utf-8')

    print('=== [2/4] stage locally ===')
    with open(root_vj, 'wb') as f:
        f.write(blob)
    with open(soft_vj, 'wb') as f:
        f.write(blob)
    print('  version.json          %d B' % len(blob))
    print('  study/software/version.json %d B (identical bytes: %s)'
          % (len(blob), open(root_vj, 'rb').read() == blob))

    exe_name = 'fluxlog-Setup_%s_x64-setup.exe' % args.version
    staged_exe = os.path.join(staging, 'study', 'software', exe_name)
    shutil.copy2(args.release_exe, staged_exe)
    print('  %s  %d B' % (exe_name, os.path.getsize(staged_exe)))

    pairs = [
        (root_vj, 'version.json'),
        (soft_vj, 'study/software/version.json'),
        (staged_exe, 'study/software/' + exe_name),
    ]

    if apk_info:
        staged_apk = os.path.join(staging, 'study', 'software', apk_info['name'])
        shutil.copy2(args.apk, staged_apk)
        print('  %s  %d B' % (apk_info['name'], os.path.getsize(staged_apk)))
        pairs.append((staged_apk, 'study/software/' + apk_info['name']))

    for item in args.extra:
        if '=' not in item:
            print('[ERR] --extra expects <remote-rel-path>=<local-path>: %s' % item)
            sys.exit(1)
        rel, local = item.split('=', 1)
        if not os.path.isfile(local):
            print('[ERR] extra file missing: %s' % local)
            sys.exit(1)
        pairs.append((local, rel.replace('\\', '/')))
        print('  extra %s  <- %s  %d B' % (rel, local, os.path.getsize(local)))

    if not args.no_archive:
        old_name = 'fluxlog-Setup_%s_x64-setup.exe' % old_doc.get('version', '')
        old_path = os.path.join(staging, 'study', 'software', old_name)
        if old_doc.get('version') and old_doc.get('version') != args.version \
                and os.path.isfile(old_path):
            stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
            archived = old_path + '.superseded-' + stamp
            os.rename(old_path, archived)
            print('  archived outgoing: %s' % os.path.basename(archived))
        if apk_info:
            # B89: the outgoing APK is named after the ANDROID version, which
            # can lag the top-level (Windows) version after a Windows-only
            # release -- so it is read from the old manifest's android block,
            # not from the top-level version.
            old_android_version = android_version_of(old_doc)
            if old_android_version and old_android_version != args.version:
                old_apk = os.path.join(
                    staging, 'study', 'software',
                    'fluxlog-android_%s_arm64.apk' % old_android_version)
                if os.path.isfile(old_apk):
                    stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
                    archived_apk = old_apk + '.superseded-' + stamp
                    os.rename(old_apk, archived_apk)
                    print('  archived outgoing apk: %s'
                          % os.path.basename(archived_apk))

    if args.dry_run:
        print('=== [3/4] dry run: not uploading ===')
        for _local, rel in pairs:
            print('  would upload %s' % rel)
        print('=== [4/4] done (dry run) ===')
        return 2

    print('=== [3/4] upload ===')
    cfg = load_sftp_config(args.config)
    ok = upload(cfg, pairs)

    print('=== [4/4] verify ===')
    if not ok:
        print('[FAIL] upload verification failed, do not announce the release')
        sys.exit(1)
    print('  read back with a cache-busting URL:')
    print('    %s/version.json?_=%d' % (PUBLIC_BASE, int(datetime.datetime.now().timestamp())))
    print('    %s/study/software/version.json?_=%d'
          % (PUBLIC_BASE, int(datetime.datetime.now().timestamp())))
    if apk_info:
        print('    %s/study/software/%s'
              % (PUBLIC_BASE, apk_info['name']))
    print('[DONE] %s published' % args.version)
    return 0


if __name__ == '__main__':
    sys.exit(main())
