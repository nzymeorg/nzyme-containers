#!/bin/sh

set -e

JAVA=/usr/share/nzyme/jvm/bin/java
JAR=/usr/share/nzyme/nzyme.jar
CONFIG="${NZYME_CONFIG_FILE:-/etc/nzyme/nzyme.conf}"
LOG_CONFIG="${NZYME_LOG_CONFIG_FILE:-/etc/nzyme/log4j2-container.xml}"
STATE=/var/lib/nzyme

DEFAULT_HEAP="1g"
HEAP_PERCENT_OF_LIMIT=70

log() {
  echo "nzyme-container: $*"
}

# A secret can be handed over as a file (Docker and Podman secrets, Kubernetes secret volumes) instead of in the
# environment, where everybody who may inspect the container can read it.
file_env() {
  var="$1"
  file_var="${var}_FILE"
  eval "value=\${$var:-}"
  eval "file=\${$file_var:-}"

  if [ -n "$value" ] && [ -n "$file" ]; then
    log "Both $var and $file_var are set. Set only one of them."
    exit 1
  fi

  if [ -n "$file" ]; then
    if [ ! -r "$file" ]; then
      log "Cannot read the file [$file] that $file_var points to."
      exit 1
    fi

    value="$(cat "$file")"
    export "$var=$value"
    unset "$file_var"
  fi
}

memory_limit_bytes() {
  if [ -r /sys/fs/cgroup/memory.max ]; then
    limit="$(cat /sys/fs/cgroup/memory.max)"
    if [ "$limit" != "max" ]; then
      echo "$limit"
    fi
    return
  fi

  # cgroup v1 reports a number that is larger than any machine when there is no limit.
  if [ -r /sys/fs/cgroup/memory/memory.limit_in_bytes ]; then
    limit="$(cat /sys/fs/cgroup/memory/memory.limit_in_bytes)"
    host="$(awk '/^MemTotal:/ { printf "%.0f", $2 * 1024 }' /proc/meminfo)"
    if [ "${#limit}" -lt 16 ] && [ "$limit" -lt "$host" ]; then
      echo "$limit"
    fi
  fi
}

file_env NZYME_DATABASE_PATH

for file in "$CONFIG" "$LOG_CONFIG"; do
  if [ ! -r "$file" ]; then
    log "Cannot read [$file] as user $(id -u). A file that is mounted there has to be readable by user or group 10001."
    exit 1
  fi
done

for dir in "$STATE/data" "$STATE/plugins"; do
  mkdir -p "$dir"
done
mkdir -p -m 700 "$STATE/crypto"

if [ ! -w "$STATE/data" ] || [ ! -w "$STATE/crypto" ]; then
  log "[$STATE] is not writable for user $(id -u). Give the volume or directory mounted there to user 10001."
  exit 1
fi

# NZYME_JAVA_OPTS, when set, is used as it is. Without it, the heap follows the memory limit of the container. A
# container without a limit sees all memory of the host, which it shares with everything else that runs there, so
# it gets the same heap as the packages.
if [ -z "${NZYME_JAVA_OPTS+set}" ]; then
  limit="$(memory_limit_bytes)"

  if [ -n "$limit" ]; then
    heap="-XX:InitialRAMPercentage=$HEAP_PERCENT_OF_LIMIT -XX:MaxRAMPercentage=$HEAP_PERCENT_OF_LIMIT"
    log "Memory limit of this container is $((limit / 1024 / 1024)) MB. Using $HEAP_PERCENT_OF_LIMIT% of it as JVM heap."
  else
    heap="-Xms$DEFAULT_HEAP -Xmx$DEFAULT_HEAP"
    log "This container has no memory limit. Using a JVM heap of $DEFAULT_HEAP. Set a memory limit or NZYME_JAVA_OPTS to change it."
  fi

  NZYME_JAVA_OPTS="$heap -XX:-OmitStackTraceInFastThrow"
fi

MIGRATE_ONLY=false
for arg in "$@"; do
  if [ "$arg" = "--migrate-database" ]; then
    MIGRATE_ONLY=true
  fi
done

# NZYME_JAVA_OPTS is split into words on purpose.
# shellcheck disable=SC2086
set -- "$JAVA" $NZYME_JAVA_OPTS \
    -Dlog4j.configurationFile="file://$LOG_CONFIG" \
    -Djava.util.logging.manager=org.apache.logging.log4j.jul.LogManager \
    -jar "$JAR" -c "$CONFIG" "$@"

if [ "$MIGRATE_ONLY" = false ] && [ "${NZYME_MIGRATE_ON_START:-false}" = "true" ]; then
  log "NZYME_MIGRATE_ON_START is set. Migrating the database before the node starts."
  "$@" --migrate-database
fi

# exec: the JVM has to be the process that receives the stop signal of the container runtime.
exec "$@"
