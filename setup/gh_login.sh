#!/usr/bin/env bash
# Log the issue-filing GitHub account into the project's own gh configuration.
#
#   bash setup/gh_login.sh
#
# Uses the OAuth device flow driven by curl, because `gh auth login --web` needs
# a terminal. The script prints a one-time code, waits until the code has been
# entered at https://github.com/login/device, then stores the token with gh.
# The account is expected to be a personal one: enterprise-managed accounts are
# blocked by the enterprise IP allow list from cluster nodes.

set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/../env.sh"

CLIENT_ID=178c6fc778ccc68e1d6a   # public OAuth client id of the GitHub CLI
SCOPE="repo,read:org,gist"

field() { python3 -c "import json,sys; print(json.loads(sys.argv[1]).get(sys.argv[2], ''))" "$1" "$2"; }

device="$(curl -sS -X POST https://github.com/login/device/code \
    -H 'Accept: application/json' -d "client_id=$CLIENT_ID" -d "scope=$SCOPE")"
device_code="$(field "$device" device_code)"
user_code="$(field "$device" user_code)"
interval="$(field "$device" interval)"; interval="${interval:-5}"
expires_in="$(field "$device" expires_in)"; expires_in="${expires_in:-900}"
[ -n "$device_code" ] || { echo "Could not get a device code: $device" >&2; exit 1; }

echo "Open https://github.com/login/device and enter: $user_code"
echo "Sign in as $FBH_GH_ACCOUNT. The code is valid for $((expires_in / 60)) minutes."

token=""
deadline=$(( $(date +%s) + expires_in ))
while [ "$(date +%s)" -lt "$deadline" ]; do
    sleep "$interval"
    resp="$(curl -sS -X POST https://github.com/login/oauth/access_token \
        -H 'Accept: application/json' -d "client_id=$CLIENT_ID" -d "device_code=$device_code" \
        -d 'grant_type=urn:ietf:params:oauth:grant-type:device_code')"
    case "$(field "$resp" error)" in
        authorization_pending) ;;
        slow_down) interval=$((interval + 5)) ;;
        "") token="$(field "$resp" access_token)"; break ;;
        *) echo "Device flow failed: $(field "$resp" error)" >&2; exit 1 ;;
    esac
done
[ -n "$token" ] || { echo "The code expired before it was entered." >&2; exit 1; }

login="$(curl -sS -H "Authorization: Bearer $token" https://api.github.com/user \
    | python3 -c "import json,sys; print(json.load(sys.stdin).get('login', ''))")"
if [ "$login" != "$FBH_GH_ACCOUNT" ]; then
    echo "Authorized as '${login:-unknown}', expected $FBH_GH_ACCOUNT. Nothing was stored." >&2
    exit 1
fi

mkdir -p "$GH_CONFIG_DIR"; chmod 700 "$GH_CONFIG_DIR"
printf '%s' "$token" | gh auth login --hostname github.com --git-protocol https --with-token
echo "LOGIN_OK $login"
