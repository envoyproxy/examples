FROM debian:bookworm-slim@sha256:b1211f6d19afd012477bd34fdcabb6b663d680e0f4b0537da6e6b0fd057a3ec3 AS websocket-base
# `websocat` is statically linked: it needs nothing to be installed, and is
# added with its checksum, rather than downloaded with a tool that has to be
# installed first.
ADD --checksum=sha256:dc5524b9f03a344b88a12c859fb02f8bb56b3373dbc43a6e0c45a2ab52b853d7 \
    --chmod=755 \
    https://github.com/vi/websocat/releases/download/v1.11.0/websocat.x86_64-unknown-linux-musl \
    /usr/local/bin/websocat
ENTRYPOINT ["websocat"]


FROM websocket-base AS websocket-client
COPY --chmod=755 interact.sh /interact.sh
ENTRYPOINT ["/interact.sh"]


FROM websocket-base
