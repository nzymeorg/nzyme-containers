#!/bin/sh
#
# Runs inside of the image build. Turns the example configuration of the tap into the configuration the image
# starts with: connection to the node from the environment, no interfaces.
#
#   default-config.sh <example configuration> <target>

set -eu

EXAMPLE="$1"
TARGET="$2"

# The interface sections go, also the inactive ones: with a WiFi section in the file the tap sets up channel
# hopping, and stops on a host that has no WiFi support in its kernel. The tap replaces ${NAME} with the
# environment variable of that name when it reads the file.
awk '
  /^\[/ { drop = ($0 ~ /^\[(ethernet_interfaces|rawip_interfaces|wifi_interfaces|wifi_engagement_interfaces|bluetooth_interfaces|portal_integrity_checks)\./) }
  !drop
' "$EXAMPLE" | sed \
    -e 's#^leader_secret = .*#leader_secret = "${NZYME_TAP_LEADER_SECRET}"#' \
    -e 's#^leader_uri = .*#leader_uri = "${NZYME_TAP_LEADER_URI}"#' \
    -e 's#^accept_insecure_certs = .*#accept_insecure_certs = ${NZYME_TAP_ACCEPT_INSECURE_CERTS}#' \
    > "$TARGET"

for expected in \
    'leader_secret = "${NZYME_TAP_LEADER_SECRET}"' \
    'leader_uri = "${NZYME_TAP_LEADER_URI}"' \
    'accept_insecure_certs = ${NZYME_TAP_ACCEPT_INSECURE_CERTS}'; do
  if ! grep -q -x -F "$expected" "$TARGET"; then
    echo "The example configuration of the tap has no line to turn into [$expected]." >&2
    exit 1
  fi
done

if grep -q -E '^\[[a-z_]*interfaces\.' "$TARGET"; then
  echo "The default configuration still has an interface section." >&2
  exit 1
fi
