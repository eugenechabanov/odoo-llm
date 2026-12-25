#!/bin/bash
# Error responses of the MCP endpoint (stateful mode).
#
# Anonymous callers must never receive a Python traceback and must get a real
# HTTP error status, so that web-server level throttling (fail2ban, rate
# limits) can see them.
#
# Usage: ./test_error_responses.sh [BASE_URL]
#   MCP_API_KEY=<odoo api key>  also runs the authenticated checks

BASE_URL="${1:-http://localhost:8069}"
URL="$BASE_URL/mcp"
FAILED=0
HDR=$(mktemp)
OUT=$(mktemp)
trap 'rm -f "$HDR" "$OUT"' EXIT

post() { # post <json> [extra curl args...] -> sets STATUS, body in $OUT
    local data="$1"
    shift
    STATUS=$(curl -s -o "$OUT" -w "%{http_code}" --max-time 20 -X POST "$URL" \
        -H "Content-Type: application/json" \
        -H "Accept: application/json, text/event-stream" \
        "$@" -d "$data")
}

check() { # check <name> <expected status> [expected text in body]
    local name="$1" expected="$2" needle="$3" ok=1
    [ "$STATUS" = "$expected" ] || ok=0
    if [ -n "$needle" ] && ! grep -q -- "$needle" "$OUT"; then ok=0; fi
    if grep -q -e "Traceback" -e '"debug"' -e "Odoo Server Error" "$OUT"; then ok=0; fi
    if [ $ok = 1 ]; then
        echo "PASS  $name (HTTP $STATUS)"
    else
        echo "FAIL  $name: HTTP $STATUS, expected $expected ${needle:+with '$needle'}"
        head -c 300 "$OUT"
        echo
        FAILED=1
    fi
}

INIT='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"error-test","version":"1"}}}'
# A session id nobody was given: anonymous callers cannot obtain a real one.
FAKE=(-H "Mcp-Session-Id: 00000000000000000000000000000000")

echo "== anonymous"
curl -s -o "$OUT" -D "$HDR" -w "" --max-time 20 -X POST "$URL" \
    -H "Content-Type: application/json" -d "$INIT"
STATUS=$(head -1 "$HDR" | awk '{print $2}')
check "initialize without a key" 401
if grep -qi '^mcp-session-id' "$HDR"; then
    echo "FAIL  anonymous initialize was given a session id"
    FAILED=1
else
    echo "PASS  anonymous initialize gets no session"
fi
curl -s -o "$OUT" -D "$HDR" --max-time 20 -X POST "$URL" \
    -H "Content-Type: application/json" -H "Authorization: Bearer wrong-key" -d "$INIT"
STATUS=$(head -1 "$HDR" | awk '{print $2}')
check "initialize with a wrong key" 401
post '{"jsonrpc":"2.0","id":4,"method":"tools/list","params":{}}' "${FAKE[@]}"
check "tools/list on a made-up session" 404
post '{"jsonrpc":"2.0","id":2,"method":"nope/nope","params":{}}' "${FAKE[@]}"
check "unknown method on a made-up session" 404
post '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":"x"}' "${FAKE[@]}"
check "params not an object" 400 "-32602"
post '{"jsonrpc":"2.0","id":6,"params":{}}' "${FAKE[@]}"
check "no method" 400 "-32600"
post '{"jsonrpc":"2.0","id":7,"method":7,"params":{}}' "${FAKE[@]}"
check "method not a string" 400 "-32600"
post '{"jsonrpc":"2.0","id":8,"method":"tools/list","params":{}}'
check "no session id" 400 "-32600"
post '{bad'
check "broken JSON" 400
post '[1,2,3]'
check "JSON array" 400

if [ -n "$MCP_API_KEY" ]; then
    echo "== authenticated"
    A=(-H "Authorization: Bearer $MCP_API_KEY")
    curl -s -o "$OUT" -D "$HDR" --max-time 20 -X POST "$URL" \
        -H "Content-Type: application/json" "${A[@]}" -d "$INIT"
    SID=$(grep -i '^mcp-session-id' "$HDR" | awk '{print $2}' | tr -d '\r')
    if [ -z "$SID" ]; then
        echo "FAIL  initialize with the key returned no session id"
        exit 1
    fi
    echo "PASS  initialize with the key opens a session"
    S=(-H "Mcp-Session-Id: $SID")
    post '{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}}' "${S[@]}"
    check "tools/list on a real session without the key" 401
    post '{"jsonrpc":"2.0","method":"notifications/initialized"}' "${S[@]}" "${A[@]}"
    post '{"jsonrpc":"2.0","id":10,"method":"tools/list","params":{}}' "${S[@]}" "${A[@]}"
    check "tools/list" 200 '"tools"'
    post '{"jsonrpc":"2.0","id":9,"method":"ping","params":{}}' "${S[@]}" "${A[@]}"
    check "ping answers" 200 '"result"'
    post '{"jsonrpc":"2.0","id":11,"method":"nope/nope","params":{}}' "${S[@]}" "${A[@]}"
    check "unknown method" 200 "-32601"
    post '{"jsonrpc":"2.0","id":12,"method":"tools/list","params":{}}' "${S[@]}" \
        -H "Authorization: Bearer wrong-key"
    check "wrong key" 401
    curl -s -o /dev/null --max-time 20 -X DELETE "$URL" "${S[@]}" "${A[@]}"
else
    echo "== authenticated checks skipped (MCP_API_KEY not set)"
fi

exit $FAILED
