#!/bin/sh
# dump.sh 'mode=frame&t=1,2'   : prints the harness's dump block, one line per requested item
here=$(cd "$(dirname "$0")" && pwd)
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu \
  --user-data-dir="${TMPDIR:-/tmp}/fp-prismania-chrome" --virtual-time-budget=20000 \
  --dump-dom "file://$here/harness.html?$1" 2>/dev/null \
  | python3 -c 'import re,sys; print(re.search(r"<pre id=\"dump\">(.*?)</pre>", sys.stdin.read(), re.S).group(1))'
