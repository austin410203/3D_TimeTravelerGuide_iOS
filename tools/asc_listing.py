# Fill the App Store listing (5 languages) from store/metadata/*.md via the ASC API. Never submits.
# Usage (from repo root): python tools/asc_listing.py
import jwt, time, json, re, urllib.request, glob, os
APP, INFO, VER = '6832147404', '2215d4bc-2463-46c9-963e-d597dbddcacc', 'f2e8e625-8d32-4248-8bb4-34e40f136c1a'
key = open('keys/AuthKey_3P46S76L7U.p8').read()
tok = jwt.encode({'iss': '69a6de98-2fa2-47e3-e053-5b8c7c11a4d1', 'iat': int(time.time()), 'exp': int(time.time()) + 1200, 'aud': 'appstoreconnect-v1'}, key, algorithm='ES256', headers={'kid': '3P46S76L7U'})
def api(method, path, body=None):
    r = urllib.request.Request('https://api.appstoreconnect.apple.com' + path, method=method,
        data=json.dumps(body).encode() if body else None, headers={'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'})
    try:
        raw = urllib.request.urlopen(r).read()
        return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e: print(method, path, e.code, e.read().decode()[:400]); return None
PRIV = 'https://emptyoffice.app/legal/traveler/privacy.html'
SUP = 'https://emptyoffice.app/legal/traveler/support.html'
def sections(f):
    parts = re.split(r'^## .*$', open(f, encoding='utf-8').read(), flags=re.M)[1:]
    return [p.strip() for p in parts]
info_ids = {d['attributes']['locale']: d['id'] for d in api('GET', f'/v1/appInfos/{INFO}/appInfoLocalizations')['data']}
ver_ids = {d['attributes']['locale']: d['id'] for d in api('GET', f'/v1/appStoreVersions/{VER}/appStoreVersionLocalizations')['data']}
for f in sorted(glob.glob('store/metadata/*.md')):
    loc = os.path.basename(f)[:-3]
    s = sections(f)
    name, sub, promo, desc, kw = s[0], s[1], s[2], s[3], s[4]
    ia = {'name': name, 'subtitle': sub, 'privacyPolicyUrl': PRIV}
    if loc in info_ids: api('PATCH', f'/v1/appInfoLocalizations/{info_ids[loc]}', {'data': {'type': 'appInfoLocalizations', 'id': info_ids[loc], 'attributes': ia}})
    else: api('POST', '/v1/appInfoLocalizations', {'data': {'type': 'appInfoLocalizations', 'attributes': dict(ia, locale=loc), 'relationships': {'appInfo': {'data': {'type': 'appInfos', 'id': INFO}}}}})
    va = {'description': desc, 'keywords': kw, 'promotionalText': promo, 'supportUrl': SUP, 'marketingUrl': 'https://emptyoffice.app'}
    if loc in ver_ids: api('PATCH', f'/v1/appStoreVersionLocalizations/{ver_ids[loc]}', {'data': {'type': 'appStoreVersionLocalizations', 'id': ver_ids[loc], 'attributes': va}})
    else: api('POST', '/v1/appStoreVersionLocalizations', {'data': {'type': 'appStoreVersionLocalizations', 'attributes': dict(va, locale=loc), 'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': VER}}}}})
    print('listing', loc, len(desc), len(kw))
# category: Games → Simulation, sub Casual; no third-party content
api('PATCH', f'/v1/appInfos/{INFO}', {'data': {'type': 'appInfos', 'id': INFO, 'relationships': {
    'primaryCategory': {'data': {'type': 'appCategories', 'id': 'GAMES'}},
    'primarySubcategoryOne': {'data': {'type': 'appCategories', 'id': 'GAMES_SIMULATION'}},
    'primarySubcategoryTwo': {'data': {'type': 'appCategories', 'id': 'GAMES_CASUAL'}}}}})
api('PATCH', f'/v1/apps/{APP}', {'data': {'type': 'apps', 'id': APP, 'attributes': {'contentRightsDeclaration': 'DOES_NOT_USE_THIRD_PARTY_CONTENT'}}})
print('done')
