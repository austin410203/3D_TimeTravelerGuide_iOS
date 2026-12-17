# Age rating + free price (base territory Taiwan). Never submits.
import json, sys
sys.argv = [sys.argv[0]]
exec(open('tools/asc_listing.py', encoding='utf-8').read().split('info_ids =')[0])   # reuse token + api()
ID = INFO
F = {'alcoholTobaccoOrDrugUseOrReferences': 'INFREQUENT_OR_MILD',   # Li Bai and wine
     'profanityOrCrudeHumor': 'INFREQUENT_OR_MILD',                  # comedy / black humour
     'violenceCartoonOrFantasy': 'INFREQUENT_OR_MILD',               # Three Kingdoms generals talk about battles
     'contests': 'NONE', 'gamblingSimulated': 'NONE', 'horrorOrFearThemes': 'NONE', 'matureOrSuggestiveThemes': 'NONE',
     'medicalOrTreatmentInformation': 'NONE', 'sexualContentGraphicAndNudity': 'NONE', 'sexualContentOrNudity': 'NONE',
     'violenceRealistic': 'NONE', 'violenceRealisticProlongedGraphicOrSadistic': 'NONE', 'gunsOrOtherWeapons': 'NONE'}
B = ['gambling', 'lootBox', 'messagingAndChat', 'parentalControls', 'ageAssurance', 'healthOrWellnessTopics',
     'unrestrictedWebAccess', 'userGeneratedContent', 'socialMedia', 'sharedLocation', 'datingAndRelationships']
attrs = dict(F, **{k: False for k in B}, advertising=True)   # 2026-12-17 起免費版有 AdMob 廣告
r = api('PATCH', f'/v1/ageRatingDeclarations/{ID}', {'data': {'type': 'ageRatingDeclarations', 'id': ID, 'attributes': attrs}})
print('age rating', 'ok' if r else 'FAIL')
FREE = 'eyJzIjoiNjgzMjE0NzQwNCIsInQiOiJUV04iLCJwIjoiMTAwMDAifQ'
r = api('POST', '/v1/appPriceSchedules', {'data': {'type': 'appPriceSchedules', 'relationships': {
    'app': {'data': {'type': 'apps', 'id': APP}}, 'baseTerritory': {'data': {'type': 'territories', 'id': 'TWN'}},
    'manualPrices': {'data': [{'type': 'appPrices', 'id': '${p0}'}]}}},
    'included': [{'type': 'appPrices', 'id': '${p0}', 'attributes': {'startDate': None},
                  'relationships': {'appPricePoint': {'data': {'type': 'appPricePoints', 'id': FREE}}}}]})
print('price free', 'ok' if r else 'FAIL')

# Availability: every territory except China mainland (AIGC filing / security assessment not done)
ts = [t['id'] for t in api('GET', '/v1/territories?limit=200')['data']]
inc = [{'type': 'territoryAvailabilities', 'id': f'${{t{i}}}', 'attributes': {'available': t != 'CHN'},
        'relationships': {'territory': {'data': {'type': 'territories', 'id': t}}}} for i, t in enumerate(ts)]
r = api('POST', '/v2/appAvailabilities', {'data': {'type': 'appAvailabilities', 'attributes': {'availableInNewTerritories': False},
    'relationships': {'app': {'data': {'type': 'apps', 'id': APP}},
                      'territoryAvailabilities': {'data': [{'type': 'territoryAvailabilities', 'id': x['id']} for x in inc]}}}, 'included': inc})
print('availability', len(ts), 'territories (no CHN)', 'ok' if r else 'FAIL')
