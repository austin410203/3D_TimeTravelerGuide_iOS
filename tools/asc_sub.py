"""穿越者會員訂閱（從王牌酒保 tools/asc.py 複製）：python -I tools/asc_sub.py sub   ← 群組＋月 NT$60／年 NT$490，其他地區 Apple 等值價格，五語，送審截圖 store/member_review.png"""
import hashlib, json, os, pathlib, sys, time, urllib.error, urllib.request
import jwt

KEY_ID = os.environ.get('ASC_KEY_ID', '3P46S76L7U')
ISSUER = os.environ.get('ASC_ISSUER_ID', '69a6de98-2fa2-47e3-e053-5b8c7c11a4d1')
KEY_PATH = pathlib.Path(os.environ.get('ASC_KEY_PATH', f'keys/AuthKey_{KEY_ID}.p8'))   # gitignored
BUNDLE = os.environ.get('BUNDLE', 'com.austin410203.timetravelerguide')
ROOT = 'https://api.appstoreconnect.apple.com'
_M = pathlib.Path('store/metadata.json')
META = json.loads(_M.read_text(encoding='utf-8')) if _M.exists() else {}


def token():
    key = KEY_PATH.read_text()
    now = int(time.time())
    return jwt.encode({'iss': ISSUER, 'iat': now, 'exp': now + 1200, 'aud': 'appstoreconnect-v1'}, key,
                      algorithm='ES256', headers={'kid': KEY_ID, 'typ': 'JWT'})


def call(method, path, body=None, ok_fail=False):
    req = urllib.request.Request(path if path.startswith('http') else ROOT + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        msg = f'{method} {path} -> {e.code}: {e.read().decode()[:1500]}'
        if ok_fail:
            print('  ! ' + msg); return None
        sys.exit(msg)


def get_all(path):
    out, url = [], path
    while url:
        r = call('GET', url)
        out += r.get('data', [])
        url = r.get('links', {}).get('next')
    return out


def status():
    for a in get_all('/v1/apps?limit=200'):
        at = a['attributes']
        vs = call('GET', f"/v1/apps/{a['id']}/appStoreVersions?limit=3&fields[appStoreVersions]=versionString,appStoreState,createdDate")['data']
        st = ', '.join(f"{v['attributes']['versionString']}={v['attributes']['appStoreState']}" for v in vs) or '(no version)'
        subs = call('GET', f"/v1/reviewSubmissions?filter[app]={a['id']}&limit=3", ok_fail=True) or {'data': []}
        ss = ', '.join(f"{s['attributes'].get('state')}@{(s['attributes'].get('submittedDate') or '')[:16]}" for s in subs['data'])
        print(f"{at['name']} [{at['bundleId']}] {a['id']}: {st} | submissions: {ss or '-'}")
        if at['bundleId'] == BUNDLE:
            for p in (call('GET', f"/v1/apps/{a['id']}/inAppPurchasesV2?limit=20", ok_fail=True) or {'data': []})['data']:
                print('   IAP', p['attributes'].get('productId'), p['attributes'].get('state'))


def app_id():
    return call('GET', f'/v1/apps?filter[bundleId]={BUNDLE}')['data'][0]['id']


def editable_version(app):
    vs = call('GET', f'/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=5')['data']
    for v in vs:
        if v['attributes']['appStoreState'] in ('PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'):
            if META.get('version') and v['attributes']['versionString'] != META['version']:   # 被退的 1.0 直接改成 2.0（原生版）
                call('PATCH', f"/v1/appStoreVersions/{v['id']}", {'data': {'type': 'appStoreVersions', 'id': v['id'],
                    'attributes': {'versionString': META['version']}}})
                print('  version renamed', v['attributes']['versionString'], '->', META['version'])
                v['attributes']['versionString'] = META['version']
            return v
    return call('POST', '/v1/appStoreVersions', {'data': {'type': 'appStoreVersions',
        'attributes': {'platform': 'IOS', 'versionString': META['version']},
        'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}})['data']


def upload_shot(set_id, path):
    img = path.read_bytes()
    r = call('POST', '/v1/appScreenshots', {'data': {'type': 'appScreenshots', 'attributes': {'fileName': path.name, 'fileSize': len(img)},
        'relationships': {'appScreenshotSet': {'data': {'type': 'appScreenshotSets', 'id': set_id}}}}})
    for op in r['data']['attributes']['uploadOperations']:
        req = urllib.request.Request(op['url'], data=img[op['offset']:op['offset'] + op['length']], method=op['method'],
                                     headers={h['name']: h['value'] for h in op['requestHeaders']})
        urllib.request.urlopen(req).read()
    call('PATCH', f"/v1/appScreenshots/{r['data']['id']}", {'data': {'type': 'appScreenshots', 'id': r['data']['id'],
        'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(img).hexdigest()}}})


def prepare():
    app = app_id(); print('app', app)
    # App 資訊：名稱、副標題、隱私權政策網址（每個語言）、類別
    info = [i for i in call('GET', f'/v1/apps/{app}/appInfos')['data'] if i['attributes'].get('appStoreState') != 'READY_FOR_SALE'][0]
    call('PATCH', f"/v1/appInfos/{info['id']}", {'data': {'type': 'appInfos', 'id': info['id'], 'relationships': {
        'primaryCategory': {'data': {'type': 'appCategories', 'id': META['primaryCategory']}},
        'secondaryCategory': {'data': {'type': 'appCategories', 'id': META['secondaryCategory']}}}}}, ok_fail=True)
    have = {l['attributes']['locale']: l['id'] for l in call('GET', f"/v1/appInfos/{info['id']}/appInfoLocalizations")['data']}
    for loc, L in META['locales'].items():
        attrs = {'name': L['name'], 'subtitle': L['subtitle'], 'privacyPolicyUrl': L['privacyUrl']}
        if loc in have:
            call('PATCH', f'/v1/appInfoLocalizations/{have[loc]}', {'data': {'type': 'appInfoLocalizations', 'id': have[loc], 'attributes': attrs}}, ok_fail=True)
        else:
            call('POST', '/v1/appInfoLocalizations', {'data': {'type': 'appInfoLocalizations', 'attributes': {'locale': loc, **attrs},
                'relationships': {'appInfo': {'data': {'type': 'appInfos', 'id': info['id']}}}}}, ok_fail=True)
        print('  app info', loc)

    # 價格：免費（台灣為基準）；地區：全部（不含中國大陸）
    pts = get_all(f'/v1/apps/{app}/appPricePoints?filter[territory]=TWN&limit=200')
    free = next(p for p in pts if float(p['attributes']['customerPrice']) == 0)
    call('POST', '/v1/appPriceSchedules', {'data': {'type': 'appPriceSchedules', 'relationships': {
        'app': {'data': {'type': 'apps', 'id': app}}, 'baseTerritory': {'data': {'type': 'territories', 'id': 'TWN'}},
        'manualPrices': {'data': [{'type': 'appPrices', 'id': '${p0}'}]}}},
        'included': [{'type': 'appPrices', 'id': '${p0}', 'attributes': {'startDate': None},
                      'relationships': {'appPricePoint': {'data': {'type': 'appPricePoints', 'id': free['id']}}}}]}, ok_fail=True)
    print('  price free')
    terr = [t['id'] for t in get_all('/v1/territories?limit=200')]   # 全部列出，中國大陸設成不上架
    if not call('GET', f'/v1/apps/{app}/appAvailabilityV2', ok_fail=True):
        call('POST', '/v2/appAvailabilities', {'data': {'type': 'appAvailabilities', 'attributes': {'availableInNewTerritories': True},
            'relationships': {'app': {'data': {'type': 'apps', 'id': app}}, 'territoryAvailabilities': {'data': [
                {'type': 'territoryAvailabilities', 'id': f'${{t{k}}}'} for k in range(len(terr))]}}},
            'included': [{'type': 'territoryAvailabilities', 'id': f'${{t{k}}}', 'attributes': {'available': t != 'CHN'},
                          'relationships': {'territory': {'data': {'type': 'territories', 'id': t}}}} for k, t in enumerate(terr)]}, ok_fail=True)
        print('  availability', len(terr))

    # 版本：版權、build、各語言描述與截圖
    v = editable_version(app); vid = v['id']; print('  version', v['attributes']['versionString'], v['attributes']['appStoreState'])
    call('PATCH', f'/v1/appStoreVersions/{vid}', {'data': {'type': 'appStoreVersions', 'id': vid,
        'attributes': {'copyright': META['copyright'], 'releaseType': 'MANUAL', 'usesIdfa': False}}}, ok_fail=True)
    builds = call('GET', f'/v1/builds?filter[app]={app}&sort=-uploadedDate&limit=5&fields[builds]=version,processingState,uploadedDate')['data']
    vb = [x for x in builds if x['attributes']['processingState'] == 'VALID']
    pre = call('GET', f"/v1/builds?filter[app]={app}&filter[preReleaseVersion.version]={META['version']}&sort=-uploadedDate&limit=5&fields[builds]=version,processingState", ok_fail=True)
    b = next((x for x in (pre or {}).get('data', []) if x['attributes']['processingState'] == 'VALID'), None) or vb[0]
    call('PATCH', f'/v1/appStoreVersions/{vid}/relationships/build', {'data': {'type': 'builds', 'id': b['id']}}, ok_fail=True)
    print('  build', b['attributes']['version'])
    vl = {l['attributes']['locale']: l['id'] for l in call('GET', f'/v1/appStoreVersions/{vid}/appStoreVersionLocalizations')['data']}
    for loc, L in META['locales'].items():
        attrs = {k: L[k] for k in ('description', 'keywords', 'promotionalText', 'supportUrl', 'marketingUrl')}
        if loc in vl:
            call('PATCH', f'/v1/appStoreVersionLocalizations/{vl[loc]}', {'data': {'type': 'appStoreVersionLocalizations', 'id': vl[loc], 'attributes': attrs}}, ok_fail=True)
        else:
            vl[loc] = call('POST', '/v1/appStoreVersionLocalizations', {'data': {'type': 'appStoreVersionLocalizations', 'attributes': {'locale': loc, **attrs},
                'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': vid}}}}})['data']['id']
        sets = {s['attributes']['screenshotDisplayType']: s['id'] for s in call('GET', f'/v1/appStoreVersionLocalizations/{vl[loc]}/appScreenshotSets')['data']}
        files = sorted(pathlib.Path(f'store/screenshots/{L["shots"]}').glob('*.png'))
        sid = sets.get('APP_IPHONE_67') or call('POST', '/v1/appScreenshotSets', {'data': {'type': 'appScreenshotSets', 'attributes': {'screenshotDisplayType': 'APP_IPHONE_67'},
            'relationships': {'appStoreVersionLocalization': {'data': {'type': 'appStoreVersionLocalizations', 'id': vl[loc]}}}}})['data']['id']
        old = call('GET', f'/v1/appScreenshotSets/{sid}/appScreenshots')['data']
        if old and os.environ.get('REPLACE_SHOTS') == '1':
            for o in old: call('DELETE', f"/v1/appScreenshots/{o['id']}", ok_fail=True)
            old = []
        if not old:
            for f in files: upload_shot(sid, f)
        print('  version text + screenshots', loc, len(files))

    # 審核聯絡人與備註
    R = META.get('review') or {}
    if not R.get('email') and META.get('copyReviewContactFrom'):   # 沿用老闆在別的 App 填過的審核聯絡人
        other = call('GET', f"/v1/apps?filter[bundleId]={META['copyReviewContactFrom']}")['data'][0]['id']
        for ov in call('GET', f'/v1/apps/{other}/appStoreVersions?limit=3')['data']:
            od = call('GET', f"/v1/appStoreVersions/{ov['id']}/appStoreReviewDetail", ok_fail=True)
            if od and od.get('data') and od['data']['attributes'].get('contactEmail'):
                a = od['data']['attributes']
                R = {'firstName': a['contactFirstName'], 'lastName': a['contactLastName'], 'email': a['contactEmail'], 'phone': a['contactPhone']}
                break
    attrs = {'contactFirstName': R['firstName'], 'contactLastName': R['lastName'], 'contactEmail': R['email'], 'contactPhone': R['phone'],
             'demoAccountRequired': False, 'notes': pathlib.Path('store/review-notes.md').read_text(encoding='utf-8')[:3900]}
    rd = call('GET', f'/v1/appStoreVersions/{vid}/appStoreReviewDetail', ok_fail=True)
    if rd and rd.get('data'):
        call('PATCH', f"/v1/appStoreReviewDetails/{rd['data']['id']}", {'data': {'type': 'appStoreReviewDetails', 'id': rd['data']['id'], 'attributes': attrs}}, ok_fail=True)
    else:
        call('POST', '/v1/appStoreReviewDetails', {'data': {'type': 'appStoreReviewDetails', 'attributes': attrs,
            'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': vid}}}}}, ok_fail=True)
    print('  review details')
    print('prepared', vid)



def upload(create_path, rel, rel_id, path, attr_type):
    img = path.read_bytes()
    r = call('POST', create_path, {'data': {'type': attr_type, 'attributes': {'fileName': path.name, 'fileSize': len(img)},
        'relationships': {rel[0]: {'data': {'type': rel[1], 'id': rel_id}}}}}, ok_fail=True)
    if not r:
        return
    for op in r['data']['attributes']['uploadOperations']:
        req = urllib.request.Request(op['url'], data=img[op['offset']:op['offset'] + op['length']], method=op['method'],
                                     headers={h['name']: h['value'] for h in op['requestHeaders']})
        urllib.request.urlopen(req).read()
    call('PATCH', f"{create_path}/{r['data']['id']}", {'data': {'type': attr_type, 'id': r['data']['id'],
        'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(img).hexdigest()}}}, ok_fail=True)
    print('  uploaded', path.name)


def sub():
    S = META['subscription']; app = app_id(); print('app', app)
    groups = call('GET', f'/v1/apps/{app}/subscriptionGroups?limit=20')
    g = next((x for x in groups['data'] if x['attributes']['referenceName'] == S['group']), None)
    gid = g['id'] if g else call('POST', '/v1/subscriptionGroups', {'data': {'type': 'subscriptionGroups', 'attributes': {'referenceName': S['group']},
        'relationships': {'app': {'data': {'type': 'apps', 'id': app}}}}})['data']['id']
    print('group', gid)
    have = {l['attributes']['locale'] for l in call('GET', f'/v1/subscriptionGroups/{gid}/subscriptionGroupLocalizations')['data']}
    for loc, name in S['groupLocales'].items():
        if loc not in have:
            call('POST', '/v1/subscriptionGroupLocalizations', {'data': {'type': 'subscriptionGroupLocalizations', 'attributes': {'locale': loc, 'name': name},
                'relationships': {'subscriptionGroup': {'data': {'type': 'subscriptionGroups', 'id': gid}}}}}, ok_fail=True)
            print('  group name', loc)
    for P in S['plans']:
        plan(gid, S, P)


def plan(gid, S, P):
    subs = call('GET', f'/v1/subscriptionGroups/{gid}/subscriptions')['data']
    s = next((x for x in subs if x['attributes']['productId'] == P['productId']), None)
    if s:
        sid = s['id']; print('subscription exists', sid, s['attributes'].get('state'))
    else:
        sid = call('POST', '/v1/subscriptions', {'data': {'type': 'subscriptions', 'attributes': {
            'name': P['referenceName'], 'productId': P['productId'], 'subscriptionPeriod': P['period'], 'familySharable': False,
            'reviewNote': S['reviewNote'], 'groupLevel': P['level']},
            'relationships': {'group': {'data': {'type': 'subscriptionGroups', 'id': gid}}}}})['data']['id']
        print('subscription created', sid)
    have = {l['attributes']['locale'] for l in call('GET', f'/v1/subscriptions/{sid}/subscriptionLocalizations')['data']}
    for loc, L in P['locales'].items():
        if loc not in have:
            call('POST', '/v1/subscriptionLocalizations', {'data': {'type': 'subscriptionLocalizations',
                'attributes': {'locale': loc, 'name': L['name'], 'description': L['description']},
                'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sid}}}}}, ok_fail=True)
            print('  name', loc)
    # availability: every territory except mainland China
    av = call('GET', f'/v1/subscriptions/{sid}/subscriptionAvailability', ok_fail=True)
    if not (av and av.get('data')):
        terr = [t['id'] for t in get_all('/v1/territories?limit=200') if t['id'] != 'CHN']
        call('POST', '/v1/subscriptionAvailabilities', {'data': {'type': 'subscriptionAvailabilities', 'attributes': {'availableInNewTerritories': True},
            'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sid}},
                              'availableTerritories': {'data': [{'type': 'territories', 'id': t} for t in terr]}}}}, ok_fail=True)
        print('  availability', len(terr))
    # price: NT$60 in Taiwan, Apple's equalized price in every other territory
    done = set()
    for p in get_all(f'/v1/subscriptions/{sid}/prices?include=territory&limit=200'):
        t = ((p.get('relationships') or {}).get('territory') or {}).get('data')
        if t: done.add(t['id'])
    if 'TWN' not in done or len(done) < 100:
        pts = get_all(f'/v1/subscriptions/{sid}/pricePoints?filter[territory]=TWN&limit=200')
        base = next(p for p in pts if float(p['attributes']['customerPrice']) == float(P['priceTWD']))
        eq = get_all(f"/v1/subscriptionPricePoints/{base['id']}/equalizations?include=territory&limit=200")
        allp = [('TWN', base['id'])] + [(e['relationships']['territory']['data']['id'], e['id']) for e in eq]
        n = 0
        for terr, pp in allp:
            if terr in done or terr == 'CHN':
                continue
            r = call('POST', '/v1/subscriptionPrices', {'data': {'type': 'subscriptionPrices', 'attributes': {'startDate': None, 'preserveCurrentPrice': False},
                'relationships': {'subscription': {'data': {'type': 'subscriptions', 'id': sid}},
                                  'subscriptionPricePoint': {'data': {'type': 'subscriptionPricePoints', 'id': pp}},
                                  'territory': {'data': {'type': 'territories', 'id': terr}}}}}, ok_fail=True)
            n += bool(r)
        print('  prices set', n, 'of', len(allp))
    shot = call('GET', f'/v1/subscriptions/{sid}/appStoreReviewScreenshot', ok_fail=True)
    rs = pathlib.Path(S['reviewScreenshot'])
    if not (shot and shot.get('data')) and rs.exists():
        upload('/v1/subscriptionAppStoreReviewScreenshots', ('subscription', 'subscriptions'), sid, rs, 'subscriptionAppStoreReviewScreenshots')
    print('  state', call('GET', f'/v1/subscriptions/{sid}')['data']['attributes'].get('state'))


def legal():
    """年齡分級：酒類頻繁（教調酒）＋有廣告，其他都沒有；內容版權：沒有第三方內容。"""
    app = app_id()
    info = call('GET', f'/v1/apps/{app}/appInfos')['data'][0]['id']
    ar = call('GET', f'/v1/appInfos/{info}/ageRatingDeclaration')['data']['id']
    NONE = ['contests', 'gamblingSimulated', 'gunsOrOtherWeapons', 'medicalOrTreatmentInformation',
            'profanityOrCrudeHumor', 'sexualContentGraphicAndNudity', 'sexualContentOrNudity', 'horrorOrFearThemes', 'matureOrSuggestiveThemes',
            'violenceCartoonOrFantasy', 'violenceRealisticProlongedGraphicOrSadistic', 'violenceRealistic']
    NO = ['gambling', 'healthOrWellnessTopics', 'lootBox', 'messagingAndChat', 'parentalControls', 'ageAssurance',
          'unrestrictedWebAccess', 'userGeneratedContent', 'socialMedia']
    attrs = {**{k: 'NONE' for k in NONE}, **{k: False for k in NO}, 'alcoholTobaccoOrDrugUseOrReferences': 'FREQUENT_OR_INTENSE', 'advertising': True}
    r = call('PATCH', f'/v1/ageRatingDeclarations/{ar}', {'data': {'type': 'ageRatingDeclarations', 'id': ar, 'attributes': attrs}}, ok_fail=True)
    print('age rating', 'ok' if r else 'FAILED')
    r = call('PATCH', f'/v1/apps/{app}', {'data': {'type': 'apps', 'id': app, 'attributes': {'contentRightsDeclaration': 'DOES_NOT_USE_THIRD_PARTY_CONTENT'}}}, ok_fail=True)
    print('content rights', 'ok' if r else 'FAILED')
    print('rating', call('GET', f'/v1/appInfos/{info}')['data']['attributes'].get('appStoreAgeRating'))


cmd = sys.argv[1] if len(sys.argv) > 1 else 'status'
{'status': status, 'prepare': prepare, 'sub': sub, 'legal': legal}[cmd]()
