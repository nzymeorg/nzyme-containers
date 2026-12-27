#!/bin/sh
# The node always serves HTTPS, with a self-signed certificate until one is installed. The check stays inside of the
# container, so the certificate is not verified.
exec curl --fail --silent --show-error --insecure --max-time 5 --output /dev/null \
    "${NZYME_HEALTHCHECK_URL:-https://127.0.0.1:22900/api/ping}"
