#!/bin/bash
# يشغّل تدقيق الواجهة على كل التركيبات المعتمدة ويطبع المخالفات. يتطلب: python3 -m http.server 8765 داخل المستودع، وNODE_PATH يضم playwright وsharp.
cd "$(dirname "$0")/.."; rc=0
for cfg in \
 '{"role":"owner","w":360,"h":640,"ext":0}' '{"role":"owner","w":360,"h":640,"ext":1}' '{"role":"owner","w":360,"h":640,"ext":2}' \
 '{"role":"staff","w":360,"h":640,"ext":0}' '{"role":"owner","w":412,"h":915,"ext":0}' '{"role":"owner","w":800,"h":1280,"ext":0}' \
 '{"role":"owner","w":851,"h":393,"ext":0}' '{"role":"owner","w":360,"h":640,"ext":0,"fs":1.3}'; do
  echo "### $cfg"; node tools/ui-audit.js "$cfg" 2>&1 | grep -E "TOTAL|errors \[[^]]" ; [ ${PIPESTATUS[0]} -ne 0 ] && rc=1
done; exit $rc
