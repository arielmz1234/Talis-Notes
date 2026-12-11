"""Revokes the throwaway "Created via API" signing certificates CI made. Each CI upload runs on a
fresh Mac, so Xcode makes a new certificate there whose private key is gone when the Mac is, and
Apple's limit is soon reached ("Your account has reached the maximum number of certificates").
Certificates made on the owner's own Mac ("Ariel ...") are left alone.
Usage: python3 revoke_ci_certs.py KEY_PATH KEY_ID ISSUER_ID"""
import base64, json, subprocess, sys, time, urllib.request
key_path, key_id, issuer = sys.argv[1:4]
b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b'=')
head = b64(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
now = int(time.time())
body = b64(json.dumps({"iss": issuer, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}).encode())
der = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', key_path], input=head + b'.' + body, capture_output=True, check=True).stdout
# DER ECDSA signature -> raw r||s (32 bytes each), as JWT wants
i = 4 if der[1] < 0x80 else 5
rl = der[i - 1]; r = der[i:i + rl]; sl = der[i + rl + 1]; s = der[i + rl + 2:i + rl + 2 + sl]
raw = r.lstrip(b'\0').rjust(32, b'\0') + s.lstrip(b'\0').rjust(32, b'\0')
token = (head + b'.' + body + b'.' + b64(raw)).decode()
def call(method, path):
    req = urllib.request.Request('https://api.appstoreconnect.apple.com' + path, method=method, headers={'Authorization': 'Bearer ' + token})
    with urllib.request.urlopen(req) as res:
        t = res.read(); return json.loads(t) if t else {}
n = 0
for c in call('GET', '/v1/certificates?limit=200&fields[certificates]=displayName')['data']:
    if c['attributes'].get('displayName') == 'Created via API':
        call('DELETE', '/v1/certificates/' + c['id']); n += 1
print(f'Revoked {n} throwaway CI certificate(s).')
