#!/usr/bin/env python3
"""Clean start for the accounts switch-over (docs/deploy-accounts.md, steps 1 and 13).

Run in Cloud Shell from the repository folder:

  python3 scripts/clean-start.py                  list every sign-in (read-only)
  python3 scripts/clean-start.py --mark UID UID   mark the old test accounts for deletion
  python3 scripts/clean-start.py --unmark UID UID take the marks back (before the job ran)

Listing only reads. It ends with "STOP" (exit code 2) if there are more sign-ins than
the 2 old Google test accounts.

--mark deletes nothing itself. It gives each old account an accounts/{uid} document that
looks like a sign-up left unconfirmed for years. The nightly clean-up (reconcileMapStats,
functions/accounts/cleanup.js) then deletes it with the same code as "Delete my account":
the sign-in, chats, lesson progress, photos, map entries; documents and translations
stay. It refuses unless the given accounts are exactly all the sign-ins there are, and
all of them signed in with Google.

Uses your gcloud sign-in (no key file), like scripts/add-uploader.sh. Needs only Python 3.
ISP_EMULATOR=1 points it at the local emulators instead (for the tests).
"""
import datetime
import json
import os
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

EXPECTED = 2  # the 2 old Google test accounts

if os.environ.get('ISP_EMULATOR') == '1':
    PROJECT = 'demo-ispapp'
    AUTH = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1'
    FS = 'http://127.0.0.1:8080/v1'
    TOKEN = 'owner'
else:
    PROJECT = 'ispapp-9f09d'
    AUTH = 'https://identitytoolkit.googleapis.com/v1'
    FS = 'https://firestore.googleapis.com/v1'
    TOKEN = subprocess.run(['gcloud', 'auth', 'print-access-token'], check=True,
                           capture_output=True, text=True).stdout.strip()

DOCS = f'{FS}/projects/{PROJECT}/databases/(default)/documents'


def call(method, url, body=None):
    req = urllib.request.Request(url, method=method, headers={
        'Authorization': f'Bearer {TOKEN}', 'x-goog-user-project': PROJECT,
        'Content-Type': 'application/json',
    }, data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.loads(r.read() or b'{}')
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b'{}')


def sign_ins():
    users, page = [], None
    while True:
        q = {'maxResults': 500}
        if page:
            q['nextPageToken'] = page
        status, body = call('GET', f'{AUTH}/projects/{PROJECT}/accounts:batchGet?{urllib.parse.urlencode(q)}')
        if status != 200:
            sys.exit(f'could not list sign-ins ({status}): {body}')
        users += body.get('users', [])
        page = body.get('nextPageToken')
        if not page:
            return users


def providers(u):
    return sorted({p.get('providerId', '?') for p in u.get('providerUserInfo', [])}) or ['(none)']


def when(ms):
    if not ms:
        return '-'
    return datetime.datetime.fromtimestamp(int(ms) / 1000, datetime.timezone.utc).strftime('%Y-%m-%d')


def show(users):
    print(f'{"uid":30} {"email":34} {"signs in with":16} {"created":10} {"last sign-in":10}')
    for u in sorted(users, key=lambda u: u.get('createdAt', '0')):
        print(f'{u["localId"]:30} {u.get("email", "-"):34} {",".join(providers(u)):16} '
              f'{when(u.get("createdAt")):10} {when(u.get("lastLoginAt")):10}')
    print(f'\n{len(users)} sign-in(s) in {PROJECT}.')


def list_only():
    users = sign_ins()
    show(users)
    if len(users) > EXPECTED:
        print(f'\nSTOP: more than the {EXPECTED} old Google test accounts. Change nothing; '
              'send this list to Claude.')
        sys.exit(2)
    odd = [u['localId'] for u in users if 'google.com' not in providers(u)]
    if odd:
        print(f'\nSTOP: not signed in with Google: {", ".join(odd)}. Send this list to Claude.')
        sys.exit(2)
    print(f'OK: at most {EXPECTED}, all Google. Go on with the next step.')


def mark(uids):
    users = sign_ins()
    show(users)
    everyone = {u['localId']: u for u in users}
    if not uids or len(set(uids)) != len(uids):
        sys.exit('give each old account\'s uid once')
    if set(uids) != set(everyone):
        sys.exit('refused: the uids given must be exactly all the sign-ins above (nobody else may exist)')
    if len(uids) > EXPECTED:
        sys.exit(f'refused: more than {EXPECTED}')
    for uid in uids:
        if 'google.com' not in providers(everyone[uid]):
            sys.exit(f'refused: {uid} did not sign in with Google')
    for uid in uids:
        status, _ = call('GET', f'{DOCS}/accounts/{uid}')
        if status != 404:
            sys.exit(f'refused: accounts/{uid} already exists ({status}); nothing marked')
    for uid in uids:
        email = everyone[uid].get('email', '')
        fields = {
            'status': {'stringValue': 'unverified'},
            'role': {'stringValue': 'teacher'},
            'reviewer': {'booleanValue': False},
            'email': {'stringValue': email},
            'profile': {'mapValue': {'fields': {'name': {'stringValue': 'Old test account'}}}},
            # long past the 7 days the nightly clean-up waits for
            'createdAt': {'timestampValue': '2000-01-01T00:00:00Z'},
            'claimsVersion': {'integerValue': '0'},
            'cleanStart': {'booleanValue': True},  # what --unmark checks
        }
        status, body = call('PATCH', f'{DOCS}/accounts/{uid}?currentDocument.exists=false', {'fields': fields})
        if status != 200:
            sys.exit(f'could not mark {uid} ({status}): {body}')
        print(f'marked {uid} ({email})')
    print('\nNothing is deleted yet. Run the nightly job now (next step in the checklist).')


def unmark(uids):
    for uid in uids:
        status, body = call('GET', f'{DOCS}/accounts/{uid}')
        f = body.get('fields', {}) if status == 200 else {}
        if status == 404:
            print(f'{uid}: no mark (already deleted, or never marked)')
        elif f.get('cleanStart', {}).get('booleanValue') is True:
            call('DELETE', f'{DOCS}/accounts/{uid}')
            print(f'{uid}: mark taken back')
        else:
            print(f'{uid}: a real account, not a mark: left alone')


if __name__ == '__main__':
    args = sys.argv[1:]
    if not args:
        list_only()
    elif args[0] == '--mark':
        mark(args[1:])
    elif args[0] == '--unmark':
        unmark(args[1:])
    else:
        sys.exit(__doc__)
