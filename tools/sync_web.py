"""把網頁版（正本）的遊戲資料、翻譯、角色圖複製進 App 的 Resources/。改了網頁版的內容就重跑：
    node ../TimeTravelerGuide/tools/export_i18n.mjs（在網頁版資料夾跑）→ python tools/sync_web.py
"""
import pathlib, shutil, json, sys
HERE = pathlib.Path(__file__).resolve().parent.parent
WEB = HERE.parent / 'TimeTravelerGuide' / 'public'
RES = HERE / 'Resources'
(RES / 'data').mkdir(parents=True, exist_ok=True)
(RES / 'i18n').mkdir(parents=True, exist_ok=True)
(RES / 'Art').mkdir(parents=True, exist_ok=True)
shutil.copy2(WEB / 'data' / 'game.json', RES / 'data' / 'game.json')
for lang in ['zh', 'en', 'ja', 'ko', 'es']:
    src = WEB / 'i18n' / f'{lang}.json'
    if not src.exists(): sys.exit(f'missing {src}')
    json.loads(src.read_text(encoding='utf-8'))
    shutil.copy2(src, RES / 'i18n' / f'{lang}.json')
ids = [t['id'] for t in json.loads((WEB / 'data' / 'game.json').read_text(encoding='utf-8'))['travelers']]
n = 0
for f in (WEB / 'img').glob('*.webp'):
    if f.name.split('_')[0] in ids:
        shutil.copy2(f, RES / 'Art' / f.name); n += 1
print(f'synced game.json, 5 languages, {n} images')
