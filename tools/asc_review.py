# App Review contact + notes: copies the contact from another of our apps' review details, notes from store/review-notes.md.
import sys, re
exec(open('tools/asc_listing.py', encoding='utf-8').read().split('info_ids =')[0])
contact = None
for a in api('GET', '/v1/apps?limit=50&fields[apps]=name')['data']:
    if a['id'] == APP: continue
    vs = api('GET', f"/v1/apps/{a['id']}/appStoreVersions?limit=3&include=appStoreReviewDetail") or {}
    for d in vs.get('included', []):
        at = d['attributes']
        if at.get('contactEmail') and at.get('contactPhone'):
            contact = {k: at[k] for k in ['contactFirstName', 'contactLastName', 'contactPhone', 'contactEmail']}
            break
    if contact: break
if not contact: print('no contact found'); sys.exit(1)
notes = open('store/review-notes.md', encoding='utf-8').read().split('\n', 2)[2].strip()
attrs = dict(contact, notes=notes, demoAccountRequired=False)
cur = api('GET', f'/v1/appStoreVersions/{VER}/appStoreReviewDetail')
if cur and cur.get('data'):
    r = api('PATCH', f"/v1/appStoreReviewDetails/{cur['data']['id']}", {'data': {'type': 'appStoreReviewDetails', 'id': cur['data']['id'], 'attributes': attrs}})
else:
    r = api('POST', '/v1/appStoreReviewDetails', {'data': {'type': 'appStoreReviewDetails', 'attributes': attrs,
        'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': VER}}}}})
print('review details', 'ok' if r else 'FAIL', '(contact copied from another app)')
r = api('PATCH', f'/v1/appStoreVersions/{VER}', {'data': {'type': 'appStoreVersions', 'id': VER, 'attributes': {'copyright': '2026 Empty Office'}}})
print('copyright', 'ok' if r else 'FAIL')
