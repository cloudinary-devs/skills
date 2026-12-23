#!/usr/bin/env bash
# Assert the factual claims the cloudinary-upload skill makes about the
# `eval` upload parameter (SKILL.md, "`eval`: Modify or Reject Upload
# Parameters").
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
#                                          # assert the eval modify/reject claims
#
# --cloud takes well under a minute and needs any VPN paused. It uploads a
# handful of tiny generated images and creates one unsigned preset; no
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
  printf '\n\033[90mSkipping eval claims. Rerun with --cloud to assert those.\033[0m\n'
  summary
fi

section "Provision a throwaway cloud"
RESP=$(npx --yes @cloudinary/cloud --json --no-env \
  --goal "assert the eval-parameter claims in the cloudinary-upload skill" \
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

API="https://api.cloudinary.com/v1_1/$CLOUD"

# A tiny valid PNG, generated inline so no external test media is needed.
IMG=$(mktemp /tmp/eval-claim-XXXX.png)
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

# upload_with_eval <public_id> <eval-script>  -> prints the raw response body
upload_with_eval() {
  curl -s "$API/image/upload" -u "$KEY:$SEC" \
    -F "file=@$IMG" \
    --form-string "public_id=$1" \
    --form-string "eval=$2"
}

section "Modify: eval sets upload_options without rejecting (SKILL.md, Modify)"

MOD=$(upload_with_eval "claims/eval_modify" "upload_options.tags = 'large';")
if echo "$MOD" | grep -q '"public_id"'; then
  _ok "a non-throwing eval script uploads normally"
  TAGS=$(echo "$MOD" | python3 -c "import sys,json; print(','.join(json.load(sys.stdin).get('tags',[])))" 2>/dev/null)
  claim "upload_options assignment inside eval was applied (tags=$TAGS)" \
    "$([ "$TAGS" = "large" ] && echo yes || echo no)" "expected tags=large, got '$TAGS'"
else
  _no "non-throwing eval script did not upload" "$(echo "$MOD" | head -c 200)"
fi

section "Reject: throw rejects the upload outright (SKILL.md, Reject)"

# "throw new Error('<msg>') stringifies as 'Error: <msg>'"
R1=$(upload_with_eval "claims/eval_reject_error_obj" "throw new Error('claim test reject');")
CODE1=$(echo "$R1" | python3 -c "
import sys,json
try: print(json.load(sys.stdin).get('error',{}).get('message',''))
except Exception: print('<not json>')
" 2>/dev/null)
claim "throw new Error(...) rejects with 'Error: <msg>'" \
  "$([ "$CODE1" = "Error: claim test reject" ] && echo yes || echo no)" "got '$CODE1'"

# "throw '<msg>' stringifies as the bare message with no prefix"
R2=$(upload_with_eval "claims/eval_reject_bare_string" "throw 'bare claim test';")
CODE2=$(echo "$R2" | python3 -c "
import sys,json
try: print(json.load(sys.stdin).get('error',{}).get('message',''))
except Exception: print('<not json>')
" 2>/dev/null)
claim "throw '<msg>' (bare string) rejects with no 'Error:' prefix" \
  "$([ "$CODE2" = "bare claim test" ] && echo yes || echo no)" "got '$CODE2'"

# "An uncaught runtime error ... rejects the upload the same way, with that
#  error's own name and message, e.g. 'ReferenceError: foo is not defined'"
R3=$(upload_with_eval "claims/eval_reject_runtime_error" "claims_undefined_var_xyz.whatever;")
CODE3=$(echo "$R3" | python3 -c "
import sys,json
try: print(json.load(sys.stdin).get('error',{}).get('message',''))
except Exception: print('<not json>')
" 2>/dev/null)
claim "an uncaught runtime error rejects like a deliberate throw (ReferenceError)" \
  "$(echo "$CODE3" | grep -q '^ReferenceError' && echo yes || echo no)" "got '$CODE3'"

# "nothing is stored" when eval throws.
STORED=$(curl -s -o /dev/null -w '%{http_code}' -u "$KEY:$SEC" \
  "$API/resources/image/upload/claims%2Feval_reject_error_obj")
claim "a rejected-by-eval upload is not stored" \
  "$([ "$STORED" = "404" ] && echo yes || echo no)" "expected 404 (not stored), got $STORED"

section "eval must be signed or set in a preset (SKILL.md, intro)"

# "eval passed directly on an unsigned upload is rejected outright"
PRESET="claims_unsigned_$$"
curl -s -o /dev/null "$API/upload_presets" -u "$KEY:$SEC" \
  --form-string "name=$PRESET" --form-string "unsigned=true"

U=$(curl -s "$API/image/upload" \
  -F "file=@$IMG" --form-string "upload_preset=$PRESET" \
  --form-string "eval=upload_options.tags = 'x';")
UMSG=$(echo "$U" | python3 -c "
import sys,json
try: print(json.load(sys.stdin).get('error',{}).get('message',''))
except Exception: print('<not json>')
" 2>/dev/null)
claim "eval on an unsigned upload is rejected with the documented message" \
  "$(echo "$UMSG" | grep -qi 'Eval parameter is not allowed when using unsigned upload' && echo yes || echo no)" \
  "got '$UMSG'"

curl -s -o /dev/null "$API/upload_presets/$PRESET" -u "$KEY:$SEC" -X DELETE

rm -f "$IMG"
summary
