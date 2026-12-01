#!/bin/bash -e

# Send 2 messages to the socket, one after the other, and check that there is
# the reply of the backend to each of them.

interact_ws () {
    local port="$1" \
          protocol="$2" \
          backend="$3" \
          insecure=() \
          replies
    if [ "$protocol" == "wss" ]; then
        insecure=(--insecure)
    fi
    # The socket is kept open for long enough to read each reply.
    replies="$(
        { echo HELO; sleep 1; echo GOODBYE; sleep 1; } \
            | timeout 10 websocat "${insecure[@]}" "$protocol://localhost:$port")" || :
    echo "$replies"
    [[ "$(grep -cxF "[$backend] HELO" <<< "$replies")" -eq 2 ]]
}

interact_ws "$@"
