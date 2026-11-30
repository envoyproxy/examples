# https://github.com/envoyproxy/toolshed/tree/main/rust/echo
FROM envoyproxy/toolshed:echo-v0.1.0@sha256:39bd51f9db5e2fe2982e158c7c9d1d4eeb5b85e8644923137d7f7226da4e16a7 AS echo


FROM debian:trixie-slim
COPY --from=echo /usr/local/bin/toolshed-echo /usr/local/bin/example-echo
EXPOSE 8080
COPY <<EOF /etc/config.yaml
listeners:
  http:
    port: 8080
    host: >-
      0.0.0.0

EOF
COPY ./snakeoil /tmp/snakeoil
CMD ["example-echo", "-c", "/etc/config.yaml"]
