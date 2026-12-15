#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
exe=dist/PulseUpdate.app/Contents/MacOS/PulseUpdate
cli=dist/pulseupdate
version=$(cat VERSION)
[[ "$("$cli" --version)" == "$version" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' dist/PulseUpdate.app/Contents/Info.plist)" == "$version" ]]
codesign --verify --strict --deep dist/PulseUpdate.app
tmp=$(mktemp -d "$PWD/.build/smoke.XXXXXXXX")
"$cli" doctor --data-dir "$tmp/user" > "$tmp/doctor.json"
"$cli" scan --data-dir "$tmp/user" --json > "$tmp/scan.json"
"$cli" subscribe --app gh:swiftlang/swift --data-dir "$tmp/user"
"$cli" export --data-dir "$tmp/user" > "$tmp/settings.json"
"$cli" import --file "$tmp/settings.json" --data-dir "$tmp/other"
"$cli" scan --data-dir "$tmp/other" --json > "$tmp/imported.json"
"$cli" unsubscribe --app gh:swiftlang/swift --data-dir "$tmp/other"
"$cli" history --data-dir "$tmp/other" > "$tmp/history.json"
python3 - "$tmp" <<'PY'
from pathlib import Path
import json,sys
path=Path(sys.argv[1])
read=lambda name:json.loads((path/(name+'.json')).read_text())
assert read('doctor')['database']=='ok'
assert any(row['app']['bundle']=='gh:swiftlang/swift' for row in read('imported'))
assert not any(row['sources'] for row in read('scan'))
assert read('settings')['automatic'] is False
print('CLI OK',len(read('scan')),len(read('history')))
PY
if [[ "${1:-}" == --online ]]; then
  "$cli" verify-recipes --data-dir "$tmp/user" > "$tmp/health.tsv"
  "$cli" check --early --data-dir "$tmp/other" --json > "$tmp/check.json"
  "$cli" watch --once --data-dir "$tmp/other" --json > "$tmp/watch.json"
  "$cli" upgrade --dry-run --app notion.id --data-dir "$tmp/other" --json > "$tmp/plan.json"
  python3 - "$tmp" <<'PY'
import json,sys,pathlib
p=pathlib.Path(sys.argv[1])
rows=json.loads((p/"check.json").read_text())
assert all("action" in r and "canStage" in r for r in rows)
assert all(not r['canStage'] for r in rows if r['app']['owner']!='independent')
assert not any(r["status"]=="current" and not r.get("release") for r in rows)
assert len(json.loads((p/"watch.json").read_text()))==len(rows)
plan=json.loads((p/"plan.json").read_text())
assert len(plan)==1 and plan[0]["app"]["bundle"]=="notion.id"
print("METADATA OK",len(rows),sum(r['status']=='available' for r in rows))
PY
  "$exe" --self-test --online --output "$tmp/ui"
else
  "$exe" --self-test --output "$tmp/ui"
fi
printf 'Evidence %s\n' "$tmp"
