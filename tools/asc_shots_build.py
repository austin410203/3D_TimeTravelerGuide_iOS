# Upload 6.9" store screenshots (title, scene, night, ending) per language and attach the newest valid build to 1.0. Never submits.
# Usage: python tools/asc_shots_build.py <shots/store dir>
import sys, os, hashlib, urllib.request
SHOTS = sys.argv[1]
sys.argv = [sys.argv[0]]
exec(open('tools/asc_listing.py', encoding='utf-8').read().split('info_ids =')[0])
LOC = {'zh-Hant': 'zh', 'en-US': 'en', 'ja': 'ja', 'ko': 'ko', 'es-ES': 'es'}
ORDER = ['title', 'scene', 'night', 'ending']
locs = {d['attributes']['locale']: d['id'] for d in api('GET', f'/v1/appStoreVersions/{VER}/appStoreVersionLocalizations')['data']}
for loc, short in LOC.items():
    lid = locs[loc]
    sets = api('GET', f'/v1/appStoreVersionLocalizations/{lid}/appScreenshotSets')['data']
    st = next((s for s in sets if s['attributes']['screenshotDisplayType'] == 'APP_IPHONE_67'), None)
    if st:   # start clean so re-runs don't duplicate
        for sc in api('GET', f"/v1/appScreenshotSets/{st['id']}/appScreenshots")['data']: api('DELETE', f"/v1/appScreenshots/{sc['id']}")
    else:
        st = api('POST', '/v1/appScreenshotSets', {'data': {'type': 'appScreenshotSets', 'attributes': {'screenshotDisplayType': 'APP_IPHONE_67'},
             'relationships': {'appStoreVersionLocalization': {'data': {'type': 'appStoreVersionLocalizations', 'id': lid}}}}})['data']
    for name in ORDER:
        p = os.path.join(SHOTS, f'{short}_{name}.png'); b = open(p, 'rb').read()
        sc = api('POST', '/v1/appScreenshots', {'data': {'type': 'appScreenshots', 'attributes': {'fileName': os.path.basename(p), 'fileSize': len(b)},
             'relationships': {'appScreenshotSet': {'data': {'type': 'appScreenshotSets', 'id': st['id']}}}}})['data']
        for op in sc['attributes']['uploadOperations']:
            chunk = b[op['offset']:op['offset'] + op['length']]
            urllib.request.urlopen(urllib.request.Request(op['url'], data=chunk, method=op['method'], headers={h['name']: h['value'] for h in op['requestHeaders']}))
        api('PATCH', f"/v1/appScreenshots/{sc['id']}", {'data': {'type': 'appScreenshots', 'id': sc['id'], 'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(b).hexdigest()}}})
    print('shots', loc, 'ok')
bl = api('GET', f'/v1/builds?filter[app]={APP}&filter[processingState]=VALID&sort=-uploadedDate&limit=1&fields[builds]=version')['data'][0]
api('PATCH', f'/v1/appStoreVersions/{VER}/relationships/build', {'data': {'type': 'builds', 'id': bl['id']}})
print('build attached', bl['attributes']['version'])
