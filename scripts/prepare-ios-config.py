"""Create a Flutter build configuration without logging the SDK key."""
import json
import os
from pathlib import Path
import re

key = os.environ.get('KAKAO_NATIVE_APP_KEY', '').strip()
if not re.fullmatch(r'[0-9a-fA-F]{32}', key):
    raise SystemExit('Set KAKAO_NATIVE_APP_KEY in the cloud environment group.')
output = Path('.dart_tool/ios-build.json')
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps({'KAKAO_NATIVE_APP_KEY': key}), encoding='utf-8')
