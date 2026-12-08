# https://github.com/envoyproxy/toolshed/tree/main/rust/echo
FROM envoyproxy/toolshed:echo-v0.1.0@sha256:7c51b0b0d0d1582a7c3a4aaacb2109519f3dd5e5dd55aa94756e72bfcd755db2 AS echo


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
