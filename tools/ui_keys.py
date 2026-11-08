"""掃 Sources/ 裡所有 L("…") 的繁中 key，和 Resources/ui.json 比對：列出缺翻譯的、刪掉沒用到的。
用法：python tools/ui_keys.py          → 印出缺的 key（ui.json 不動）
      python tools/ui_keys.py --prune  → 順便刪掉程式裡已經沒用到的 key
"""
import json, pathlib, re, sys
HERE = pathlib.Path(__file__).resolve().parent.parent
keys = []
for p in sorted((HERE / 'Sources').rglob('*.swift')):
    for k in re.findall(r'\bL\("((?:[^"\\]|\\.)*)"', p.read_text(encoding='utf-8')):
        if k not in keys: keys.append(k)
ui_path = HERE / 'Resources' / 'ui.json'
ui = json.loads(ui_path.read_text(encoding='utf-8')) if ui_path.exists() else {}
missing = [k for k in keys if any(not ui.get(k, {}).get(l) for l in ('en', 'ja', 'ko', 'es'))]
unused = [k for k in ui if k not in keys]
# 佔位符數量要一樣
bad = [k for k in keys if k in ui for l in ('en', 'ja', 'ko', 'es') if l in ui[k] and sorted(re.findall(r'%[@d]', ui[k][l])) != sorted(re.findall(r'%[@d]', k))]
print(f'{len(keys)} keys, {len(missing)} missing, {len(unused)} unused, {len(bad)} placeholder mismatch')
for k in missing: print('MISSING', k)
for k in bad: print('PLACEHOLDER', k)
if '--prune' in sys.argv and unused:
    for k in unused: del ui[k]
    ui_path.write_text(json.dumps(ui, ensure_ascii=False, indent=1), encoding='utf-8')
    print('pruned', len(unused))
sys.exit(1 if missing or bad else 0)
