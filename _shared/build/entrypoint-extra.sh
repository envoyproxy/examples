#!/usr/bin/env bash

# This is sourced by the entrypoint of the build image, as root, before it runs
# the command as the build user, which has been given the uid of `USER_UID`.

chown envoybuild /output
