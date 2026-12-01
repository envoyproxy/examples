#!/bin/bash -e

# Add local user
# Either use the LOCAL_UID if passed in at runtime or
# fallback

DEFAULT_USER_NAME=node

USER_UID=${LOCAL_UID:-1000}
USER_NAME=${LOCAL_USER_NAME:-worker}
USER_HOME=${LOCAL_USER_HOME:-"/home/${USER_NAME}"}

echo "Starting (${*}) with user: $USER_UID $USER_NAME $USER_HOME"
usermod -l "$USER_NAME" -md "$USER_HOME" -u "$USER_UID" "$DEFAULT_USER_NAME" || :
chown "$USER_NAME" "$USER_HOME"
export HOME="${USER_HOME}"
export PATH=$PATH:"${HOME}/.yarn/bin/"
if [[ ! -e node_modules && -d /opt/app/node_modules ]]; then
    ln -s /opt/app/node_modules node_modules
fi
mkdir -p ./dist
chown -R "$USER_NAME" ./dist
# Run the command as the user, in place of this script. `setpriv` is part of the
# image (util-linux).
exec setpriv --reuid="${USER_NAME}" --regid="$(id -g "${USER_NAME}")" --init-groups -- "$@"
