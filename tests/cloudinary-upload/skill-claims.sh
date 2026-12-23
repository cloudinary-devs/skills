#!/usr/bin/env bash
# Assert the factual claims the cloudinary-upload skill makes about poll
# notifications (SKILL.md, "Poll delivery: retrieve the result instead of
# receiving it at a webhook").
#
# A skill that is confidently wrong is worse than one that is silent, and
# these claims are the load-bearing ones: an agent following them will not
# second-guess them. Every check here maps to a specific line of guidance,
# and a failure means the SKILL is stale, not that the code is broken.
#
# Two modes:
#
#   ./tests/cloudinary-upload/skill-claims.sh
#                                          # claims checkable without credentials
#   ./tests/cloudinary-upload/skill-claims.sh --cloud
#                                          # also provision a fresh cloud and
#                                          # assert the poll-delivery claims
#
# --cloud takes about a minute and needs any VPN paused. It creates and
# deletes two Admin API triggers and uploads one tiny generated image; no
# external test media is needed.

set -uo pipefail
cd "$(dirname "$0")" || exit 1
. lib.sh

WITH_CLOUD=0
[ "${1:-}" = "--cloud" ] && WITH_CLOUD=1

SKILL=../../skills/platform/cloudinary-upload

# claim <label> <condition-result> <detail>
claim() { [ "$2" = "yes" ] && _ok "$1" || _no "$1" "$3"; }

section "Reference-link claims"

# Every references/ link in the skill must resolve.
BROKEN=$(grep -oh 'references/[a-z-]*\.md' "$SKILL/SKILL.md" "$SKILL"/references/*.md \
  | sort -u | while read -r r; do [ -f "$SKILL/$r" ] || echo "$r"; done)
[ -z "$BROKEN" ] && _ok "all reference links resolve" || _no "broken links" "$BROKEN"

if [ "$WITH_CLOUD" -eq 0 ]; then
  printf '\n\033[90mSkipping poll-delivery claims. Rerun with --cloud to assert those.\033[0m\n'
  summary
fi

section "Provision a throwaway cloud"
RESP=$(npx --yes @cloudinary/cloud --json --no-env \
  --goal "assert the poll-notification claims in the cloudinary-upload skill" \
  ${MODEL:+--model "$MODEL"} 2>&1 | sed -n '/^{/,$p')

if echo "$RESP" | grep -q delivery_ips_not_public; then
  _no "provision" "behind a VPN: pause it and rerun"
  summary
fi

eval "$(echo "$RESP" | python3 -c "
import sys,json
d,_=json.JSONDecoder().raw_decode(sys.stdin.read())
e=d['product_environments'][0]
print(f'CLOUD={e[\"cloud_name\"]}'); print(f'KEY={e[\"api_key\"]}'); print(f'SEC={e[\"api_secret\"]}')
" 2>/dev/null)"
[ -n "${CLOUD:-}" ] && _ok "provisioned $CLOUD" || { _no "provision" "$RESP"; summary; }

UPLOAD_API="https://api.cloudinary.com/v1_1/$CLOUD"
ADMIN_API="https://api.cloudinary.com/v1_1/$CLOUD"
NOTIFY_API="https://api.cloudinary.com/v2/notifications/$CLOUD"

# A tiny valid PNG, generated inline so no external test media is needed.
IMG=$(mktemp /tmp/upload-claim-XXXX.png)
python3 -c "
import struct, zlib
def chunk(tag, data):
    c = tag + data
    return struct.pack('>I', len(data)) + c + struct.pack('>I', zlib.crc32(c))
sig = b'\x89PNG\r\n\x1a\n'
ihdr = struct.pack('>IIBBBBB', 1, 1, 8, 2, 0, 0, 0)
idat = zlib.compress(b'\x00\xff\x00\x00')
with open('$IMG', 'wb') as f:
    f.write(sig + chunk(b'IHDR', ihdr) + chunk(b'IDAT', idat) + chunk(b'IEND', b''))
"

section "poll://* + batch_id round-trip for a resource-level call (upload)"

# "Use poll://* (retrieved by batch_id) ... for an upload ... that carries a
# batch_id" via a global trigger, additive:false, so no notification_url is
# needed on the request itself.
TRIG1=$(curl -s "$ADMIN_API/triggers" -u "$KEY:$SEC" \
  --form-string "uri_type=poll" --form-string "uri=poll://*" \
  --form-string "event_type=upload" --form-string "additive=false")
TRIG1_ID=$(echo "$TRIG1" | python3 -c "import sys,json; print(json.load(sys.stdin).get('id',''))" 2>/dev/null)
if [ -n "$TRIG1_ID" ]; then
  _ok "poll://* trigger created for event_type=upload"
  BATCH1="claim-upload-$$"
  UP1=$(curl -s "$UPLOAD_API/image/upload" -u "$KEY:$SEC" \
    -F "file=@$IMG" --form-string "public_id=claims/poll_upload_probe" \
    --form-string "batch_id=$BATCH1")
  if echo "$UP1" | grep -q '"public_id"'; then
    _ok "upload with an explicit batch_id succeeded"
    POLL1=$(curl -s "$NOTIFY_API/messages?batch_id=$BATCH1&wait_seconds=20" -u "$KEY:$SEC")
    claim "notification retrieved by batch_id for an upload-type event" \
      "$(echo "$POLL1" | grep -q '"messages"' && echo "$POLL1" | python3 -c "
import sys,json; d=json.load(sys.stdin); print('yes' if d.get('messages') else 'no')
" 2>/dev/null || echo no)" \
      "SKILL says poll://* + batch_id works for an upload/resource-level call: $(echo "$POLL1" | head -c 150)"
  else
    _no "upload with explicit batch_id failed" "$(echo "$UP1" | head -c 150)"
  fi
  curl -s -o /dev/null "$ADMIN_API/triggers/$TRIG1_ID" -u "$KEY:$SEC" -X DELETE
else
  _no "could not create poll://* trigger for upload" "$(echo "$TRIG1" | head -c 200)"
fi

section "poll://* silently fails for a non-resource trigger event (create_folder)"

# "poll://* there accepts the trigger with no error, but buffers a
# notification nothing can retrieve" for events with no batch_id, e.g.
# create_folder.
TRIG2=$(curl -s "$ADMIN_API/triggers" -u "$KEY:$SEC" \
  --form-string "uri_type=poll" --form-string "uri=poll://*" \
  --form-string "event_type=create_folder" --form-string "additive=false")
TRIG2_ID=$(echo "$TRIG2" | python3 -c "import sys,json; print(json.load(sys.stdin).get('id',''))" 2>/dev/null)
if [ -n "$TRIG2_ID" ]; then
  _ok "poll://* trigger accepted with no error for event_type=create_folder"
  curl -s -o /dev/null "$ADMIN_API/folders/claims_poll_star_$$" -u "$KEY:$SEC" -X POST
  sleep 2
  POLL2=$(curl -s "$NOTIFY_API/messages?batch_id=claims_poll_star_$$&wait_seconds=5" -u "$KEY:$SEC")
  EMPTY2=$(echo "$POLL2" | python3 -c "
import sys,json
try: d=json.load(sys.stdin)
except Exception: print('no'); raise SystemExit
print('yes' if not d.get('messages') else 'no')
" 2>/dev/null)
  claim "the create_folder notification is buffered but unretrievable by any batch_id" \
    "$EMPTY2" "expected no messages to come back for any guessed batch_id; got $(echo "$POLL2" | head -c 150)"
  curl -s -o /dev/null "$ADMIN_API/triggers/$TRIG2_ID" -u "$KEY:$SEC" -X DELETE
else
  _no "could not create poll://* trigger for create_folder" "$(echo "$TRIG2" | head -c 200)"
fi

section "Named poll://<channel> works for the same non-resource event"

# "Use a named poll://<channel> instead for a trigger on any other event":
# the same create_folder event, pointed at a channel, must be retrievable.
CHANNEL="claims-folder-events-$$"
TRIG3=$(curl -s "$ADMIN_API/triggers" -u "$KEY:$SEC" \
  --form-string "uri_type=poll" --form-string "uri=poll://$CHANNEL" \
  --form-string "event_type=create_folder" --form-string "additive=false")
TRIG3_ID=$(echo "$TRIG3" | python3 -c "import sys,json; print(json.load(sys.stdin).get('id',''))" 2>/dev/null)
if [ -n "$TRIG3_ID" ]; then
  _ok "poll://<channel> trigger created for event_type=create_folder"
  curl -s -o /dev/null "$ADMIN_API/folders/claims_poll_channel_$$" -u "$KEY:$SEC" -X POST
  sleep 2
  POLL3=$(curl -s "$NOTIFY_API/messages?channel=$CHANNEL&wait_seconds=20" -u "$KEY:$SEC")
  claim "notification retrieved by channel for a non-resource trigger event" \
    "$(echo "$POLL3" | python3 -c "
import sys,json
try: d=json.load(sys.stdin)
except Exception: print('no'); raise SystemExit
print('yes' if d.get('messages') else 'no')
" 2>/dev/null)" \
    "SKILL says a named channel works here where poll://* doesn't: $(echo "$POLL3" | head -c 150)"
  # Acknowledge so the channel isn't left with a dangling buffered message.
  HANDLE=$(echo "$POLL3" | python3 -c "
import sys,json
try: d=json.load(sys.stdin); print(d['messages'][0]['receipt_handle'])
except Exception: pass
" 2>/dev/null)
  [ -n "$HANDLE" ] && curl -s -o /dev/null "$NOTIFY_API/messages/ack" -u "$KEY:$SEC" \
    -X POST -H "Content-Type: application/json" \
    -d "{\"receipt_handles\": [\"$HANDLE\"]}"
  curl -s -o /dev/null "$ADMIN_API/triggers/$TRIG3_ID" -u "$KEY:$SEC" -X DELETE
else
  _no "could not create poll://<channel> trigger for create_folder" "$(echo "$TRIG3" | head -c 200)"
fi

rm -f "$IMG"
summary
