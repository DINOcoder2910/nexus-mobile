"""The crash reports the app left on this Mac while its UI tests ran: copied to crashes/ and, for each, why it quit and where, in the log.
A test that passes on its second try hides the quit of its first, and the whole result bundle is only kept when a test fails twice
(ui-check.yml), so without this the reason was gone (Dec 25 2026, PR 237).
  python3 tools/ci/crashes.py [<folder of reports>]
"""
import glob
import json
import os
import shutil
import sys

FRAMES = 45


def words(path):
    """A report's own lines: an .ips file is a line of JSON about itself, then the report as JSON."""
    head, _, body = open(path, encoding='utf-8', errors='replace').read().partition('\n')
    r = json.loads(body)
    out = [json.loads(head).get('timestamp', '') + '  ' + r.get('procName', '')]
    e = r.get('exception', {})
    out.append(' '.join(str(e[k]) for k in ('type', 'signal', 'subtype', 'message') if k in e))
    for name, lines in (r.get('asi') or {}).items():
        out += [f'{name}: {l}' for l in lines]
    images = r.get('usedImages', [])

    def frames(list_):
        for i, f in enumerate(list_[:FRAMES]):
            n = f.get('imageIndex', -1)
            image = images[n].get('name', '?') if 0 <= n < len(images) else '?'
            at = f" {f['sourceFile']}:{f.get('sourceLine', '')}" if 'sourceFile' in f else ''
            yield f"  {i:2} {image:28} {f.get('symbol', hex(f.get('imageOffset', 0)))}{at}"

    if r.get('lastExceptionBacktrace'):
        out.append('thrown from:')
        out += frames(r['lastExceptionBacktrace'])
    for t in r.get('threads', []):
        if t.get('triggered'):
            out.append(f"the thread that quit: {t.get('name') or t.get('queue') or ''}")
            out += frames(t.get('frames', []))
    return out


def main():
    where = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser('~/Library/Logs/DiagnosticReports')
    found = sorted(glob.glob(os.path.join(where, 'Nexus*.ips')), key=os.path.getmtime)
    print(f'{len(found)} crash report(s) from the app')
    os.makedirs('crashes', exist_ok=True)
    for path in found:
        shutil.copy(path, 'crashes')
        print('=================== ' + os.path.basename(path))
        try:
            print('\n'.join(l[:260] for l in words(path)))
        except (ValueError, KeyError, TypeError, AttributeError) as e:
            print(f'could not read it ({e}); its start:')
            print(open(path, encoding='utf-8', errors='replace').read()[:3000])


if __name__ == '__main__':
    main()
