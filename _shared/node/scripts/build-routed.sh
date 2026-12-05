#!/bin/bash -e

[[ -d node_modules ]] || { echo "node_modules missing - image must be rebuilt" >&2; exit 1; }
yarn build

# Serve what was built: a route for each of its files is added to the listener.
node /usr/local/share/routes.mjs /var/lib/envoy/lds.tmpl.yml /var/lib/envoy/lds.yml
