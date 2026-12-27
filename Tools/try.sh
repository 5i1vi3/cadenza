#!/bin/sh
# End-to-end check for a throwaway CI Mac: grants the permission, types into another app,
# and looks at what Cadenza recorded. It edits the system privacy database. Don't run it on your own Mac.
set -eu
[ "${CI:-}" = true ] || { echo "CI only"; exit 1; }
record="$HOME/Library/Application Support/Cadenza/record.json"
for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do
  sudo sqlite3 "$db" "insert or replace into access (service, client, client_type, auth_value, auth_reason, auth_version, flags) values ('kTCCServiceListenEvent', 'io.github.5i1vi3.cadenza', 0, 2, 4, 1, 0)" || true
done
rm -rf /Applications/Cadenza.app
cp -R build/Cadenza.app /Applications/
open /Applications/Cadenza.app
sleep 6
screencapture -x build/first.png || true
echo "Network connections: $(sudo lsof -nP -i 2>/dev/null | grep -c -E "^(Cadenza|com.apple.*WebKit)" || true)"
open -a TextEdit
sleep 3
osascript <<'A'
tell application "System Events"
  keystroke "n" using command down
  delay 1
  repeat with letter in characters of "typing steadily here"
    keystroke letter
    delay 0.1
  end repeat
  delay 4
  repeat with letter in characters of "and again after a pause"
    keystroke letter
    delay 0.1
  end repeat
end tell
A
sleep 3
open /Applications/Cadenza.app
sleep 3
osascript -e 'tell application "System Events" to keystroke "t" using command down'; sleep 2
osascript <<'A'
tell application "System Events"
  repeat with letter in characters of "The orchestra stops, and for a minuet the soloist is alone. There is no conductor to follow and nobody to hide behind. She plays what her hands have practised for years, a little faster than she planned, and the hall leans forward to listen. "
    keystroke letter
    delay 0.09
  end repeat
end tell
A
sleep 12
screencapture -x build/first.png || true
screencapture -x build/window.png || true
screencapture -x build/first.png
screencapture -x build/window.png
osascript -e 'tell application "System Events" to keystroke "w" using command down'
sleep 3
pid=$(pgrep -x Cadenza)
before=$(ps -o time= -p "$pid"); sleep 30; after=$(ps -o time= -p "$pid")
echo "CPU time across 30 idle seconds: $before to $after"
echo "Memory with the window closed, KB: $(ps -o rss= -p "$pid")"
echo "WebKit processes left: $(pgrep -fl 'WebKit.WebContent' | wc -l)"
osascript -e 'tell application id "io.github.5i1vi3.cadenza" to quit'
sleep 2
cat "$record"; echo
python3 - "$record" <<'P'
import json, sys
r = json.load(open(sys.argv[1]))
tallies = [t for l in r["languages"].values() for d in l["days"].values() for t in d["total"]]
n, c, s = (sum(t[k] for t in tallies) for k in ("segments", "characters", "seconds"))
print(f"{n} segments, {c} characters, {s:.1f} s, {c / 5 / (s / 60):.0f} wpm")
assert 2 <= n <= 6 and 30 <= c <= 41 and s < 25, "the pause was counted, or typing was missed"
P
