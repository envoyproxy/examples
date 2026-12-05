FROM debian:bookworm-slim@sha256:e67eeead736ff7bbe258ef088bff683635c561b1fcfefad0806c1df4ab49ce0e AS websocket-base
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
