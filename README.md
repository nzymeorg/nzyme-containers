# Nzyme Container Images

[![Release](https://github.com/nzymeorg/nzyme-containers/actions/workflows/release.yml/badge.svg)](https://github.com/nzymeorg/nzyme-containers/actions/workflows/release.yml)
[![Build](https://github.com/nzymeorg/nzyme-containers/actions/workflows/build.yml/badge.svg)](https://github.com/nzymeorg/nzyme-containers/actions/workflows/build.yml)

Container images of [Nzyme](https://www.nzyme.org/): `nzyme-node` and `nzyme-tap`. 

| Image                          | Architectures  | Runs as                                   |
|--------------------------------|----------------|-------------------------------------------|
| `ghcr.io/nzymeorg/nzyme-node`  | amd64, arm64   | User `10001`, no capabilities             |
| `ghcr.io/nzymeorg/nzyme-tap`   | amd64, arm64   | User `10002`, two capabilities            |

## Node

### With PostgreSQL

The node image does not contain a database. PostgreSQL runs in a container of its own, from the official
`postgres` image, or anywhere else. [examples/node-with-postgres](examples/node-with-postgres) starts both:

```
cd examples/node-with-postgres
cp .env.example .env
docker compose up -d
```

The web interface is at the address you set as `NZYME_HTTP_EXTERNAL_URI`. The node creates a self-signed TLS
certificate on first start.

### With a Database That Runs Somewhere Else

[examples/node](examples/node) starts only the node. The address of the database goes into `.env`:

```
cd examples/node
cp .env.example .env && chmod 600 .env
docker compose run --rm nzyme-node --migrate-database
docker compose up -d
```


### Configuration

The image comes with a [configuration file](node/nzyme.conf) that reads everything from the environment.

| Variable                             | Required | Description                                                                             |
|--------------------------------------|----------|-----------------------------------------------------------------------------------------|
| `NZYME_DATABASE_PATH`                | Yes      | `postgresql://HOST:5432/DATABASE?user=USER&password=PASSWORD`                             |
| `NZYME_DATABASE_PATH_FILE`           |          | A file to read `NZYME_DATABASE_PATH` from instead, for example a Docker or Podman secret. |
| `NZYME_HTTP_EXTERNAL_URI`            | Yes      | The address that web browsers and taps use to reach the node. Must be `https://`.        |
| `NZYME_NODE_NAME`                    |          | Name of the node. Must be unique in a cluster. Default: `nzyme-node-01`                  |
| `NZYME_MIGRATE_ON_START`             |          | `true` migrates the database on every start, before the node starts. Default: `false`    |
| `NZYME_JAVA_OPTS`                    |          | JVM options. Replaces the heap settings described below.                                 |
| `NZYME_LOG_LEVEL`                    |          | Default: `info`                                                                          |
| `NZYME_NTP_SERVER`                   |          | Default: `pool.ntp.org`                                                                  |
| `NZYME_VERSIONCHECKS`                |          | Default: `true`                                                                          |
| `NZYME_REPORT_PROCESSOR_POOL_SIZE`   |          | Default: `3`                                                                             |
| `NZYME_DATABASE_POOL_SIZE`           |          | Default: `20`                                                                            |
| `NZYME_TCP_SESSION_TIMEOUT_SECONDS`  |          | Default: `1800`                                                                          |
| `NZYME_CUSTOM_TITLE`                 |          | Custom browser title of the web interface.                                               |
| `NZYME_CUSTOM_FAVICON_URL`           |          | URL of a custom favicon.                                                                 |

The node listens on port `22900` inside of the container. Publish it on any port of the host and set
`NZYME_HTTP_EXTERNAL_URI` to the address the outside sees.

To use a configuration file of your own, mount it at `/etc/nzyme/nzyme.conf`. It must be readable by user or group
`10001` and not by others.

The examples run the node without capabilities and with a read-only root file system. The node only writes to
`/var/lib/nzyme` and to `/tmp`, where the JVM unpacks native libraries. A `/tmp` that is mounted on its own
therefore has to allow execution (`/tmp:exec`).

### Data

Everything the node stores outside of the database is in `/var/lib/nzyme`. Keep it on a volume.

| Directory                  | Content                                                                          |
|----------------------------|----------------------------------------------------------------------------------|
| `/var/lib/nzyme/data`      | The ID of the node. A node that loses it joins the cluster as a new node.        |
| `/var/lib/nzyme/crypto`    | PGP keys and the TLS certificate of the node.                                    |
| `/var/lib/nzyme/plugins`   | Plugins.                                                                         |

A named volume belongs to user `10001` on its own. A directory of the host that you mount there has to be given
to that user: `chown -R 10001:10001`.

### Memory

A container has no memory size of its own. Without a memory limit it sees all memory of the host and shares it with
everything else that runs there, including a PostgreSQL container. The image therefore sets the heap of the JVM as
follows:

| Container                | Heap                                                    |
|--------------------------|---------------------------------------------------------|
| No memory limit          | 1 GB, the same as the `.deb` package                    |
| With a memory limit      | 70% of the limit                                        |
| `NZYME_JAVA_OPTS` is set | What the options say, for example `-Xms4g -Xmx4g`       |

The limit of the node container only covers the node. The remaining 30% are for the memory that a JVM uses outside
of its heap. Memory for PostgreSQL is not part of it, because PostgreSQL runs in another container: on a host that
runs both, leave memory free for PostgreSQL and the file cache it depends on.

The *Node Heap* health indicator of Nzyme reports a heap that is too small. See the
[documentation](https://go.nzyme.org/node-heap).

### Logging

The node writes its log to the standard output of the container and to no files. `docker logs` and `podman logs`
show it. The image uses a log configuration of its own, [log4j2-container.xml](node/log4j2-container.xml). To
replace it, mount a file at `/etc/nzyme/log4j2-container.xml`.

### Upgrading

Change the version of the image and migrate the database before the node starts again.

- With `NZYME_MIGRATE_ON_START=true`, the node container migrates the database on every start. This is what
  `examples/node-with-postgres` does.
- Otherwise run the migration once with the new image: `docker compose run --rm nzyme-node --migrate-database`.
  In a cluster, stop all nodes, migrate once and start the nodes again.

Upgrade all taps to the same version.

### Health

`nzyme-healthcheck` inside of the image succeeds when the node is up and reaches its database. The examples use it
as the health check of the container.

## Tap

### WiFi

Standard WiFi adapters are network interfaces of the host and need nothing else. Configure them by the name they
have on the host.

### Nzyme Sona, Nzyme Limina and Android Devices

These are USB devices. The host has to give them to group `10002` first. The image comes with the udev rules for
that, the same rules as the `.deb` package with another group:

```
docker run --rm --entrypoint cat ghcr.io/nzymeorg/nzyme-tap:2.0.0-alpha.22 \
    /usr/share/nzyme-tap/60-nzyme-tap-container.rules | sudo tee /etc/udev/rules.d/60-nzyme-tap-container.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=usb --subsystem-match=tty
```

Then add [compose.usb.yml](examples/tap/compose.usb.yml):

```
docker compose -f compose.yml -f compose.usb.yml up -d
```

It mounts the device files of the host and allows the tap to open USB devices and USB serial ports. Everything
else stays closed twice: by the device rules of the container and by the file permissions of the host, which give
user `10002` nothing but the devices of the udev rules.

### Bluetooth

A tap reads Bluetooth through BlueZ of the host, over the D-Bus system bus of the host. The host runs `bluetoothd`,
as it does for a tap from the `.deb` package, and the Bluetooth interfaces are configured in `nzyme-tap.conf` as
described in the [Nzyme documentation](https://docs.nzyme.org/bluetooth/).

[compose.bluetooth.yml](examples/tap/compose.bluetooth.yml) mounts the bus of the host into the container. The
host has to be prepared for it first.

**A user with the ID `10002`.** The bus of the host closes connections of users that the host does not know:

```
sudo useradd --uid 10002 --user-group --no-create-home --home-dir /nonexistent \
    --shell /usr/sbin/nologin nzyme-tap-container
```

**On a host with AppArmor (Debian, Ubuntu), the AppArmor profile of the image.** Ubuntu lets AppArmor decide who
may talk on the bus, and the default profile for containers allows nobody. The profile of the image is the
default profile of Docker with two more rules: the tap may register on the bus and it may send to BlueZ.

```
docker run --rm --entrypoint cat ghcr.io/nzymeorg/nzyme-tap:2.0.0-alpha.22 \
    /usr/share/nzyme-tap/nzyme-tap-container.apparmor | sudo tee /etc/apparmor.d/nzyme-tap-container
sudo apparmor_parser -r /etc/apparmor.d/nzyme-tap-container
```

The profile is loaded again when the host starts. Debian does not filter the bus with AppArmor, but
`compose.bluetooth.yml` selects the profile on every host with AppArmor, so a Debian host needs it as well. A
container that is started without the profile loaded fails with `unable to apply apparmor profile`.

**On a host with SELinux (Fedora, RHEL), no SELinux separation for the tap container.** SELinux does not let a
container open the bus, and there is no SELinux policy for the tap yet that opens only the bus. Bluetooth works
there with the line `label=disable` in `compose.bluetooth.yml`, which is commented out. The tap still runs as user
`10002` with its two capabilities and a read-only root file system.

Then start the tap with the file added:

```
docker compose -f compose.yml -f compose.bluetooth.yml up -d
```

When one of these steps is missing, the error that the tap logs for its Bluetooth interface says which one.

#### What the Bus Gives the Tap

On the bus, the tap is a user of the host without a login session.

- It can use BlueZ like every local user can: run discoveries, change the settings of adapters, pair and remove
  devices.
- On Ubuntu, with the AppArmor profile, BlueZ is the only service it reaches. Calls to every other service are
  refused.
- On other hosts it reaches the other services of the bus as well. It can read from them, for example the list
  of systemd units. Actions that need authorization are refused.

## Podman

[examples/podman](examples/podman) has Quadlet units, which let systemd run the containers. The Compose files are
written for `podman compose` as well: all image names include their registry.

- A node runs rootless. A tap needs Podman as root.
- On hosts with SELinux, add `:Z` to mounted files and directories of the host.
- The unit of the tap has the lines for [Bluetooth](#bluetooth), commented out. Podman does not start a container
  with an AppArmor profile on a host without AppArmor, so the profile is a line of its own there.

## Kubernetes

There are no manifests yet. What they have to take care of:

- Node: a `StatefulSet` with a volume claim at `/var/lib/nzyme`, `fsGroup: 10001`, and a probe on `/api/ping`.
- Tap: a `DaemonSet` with `hostNetwork: true` and the capabilities `NET_RAW` and `NET_ADMIN`. A configuration
  from a `Secret` needs `fsGroup: 10002` and `defaultMode: 0440`.
- Tap with Bluetooth: a `hostPath` volume for `/run/dbus`, the user `10002` on every node, and on Ubuntu nodes the
  AppArmor profile loaded on every node and selected as a `Localhost` profile.

## Building

```
./build.sh --release 2.0.0-alpha.22      # both images from the signed packages of a release
./build.sh --ref master                  # both images, compiled from a branch or tag of Nzyme
./build.sh node --ref 2.0.0-alpha.22     # one image
./build.sh --source ../nzyme             # compiled from a local checkout, including uncommitted changes
./build.sh --ref master --engine podman
```

`build.sh` has no default for what to build: one of `--release`, `--ref` and `--source` is required.

### From a Release

With `--release`, nothing is compiled. [fetch-release-package.sh](fetch-release-package.sh) runs inside of the build:

1. It downloads the Nzyme release key and compares its SHA256 hash to the one in the script. That is the hash Nzyme
   publishes on its download page, in the README of the Nzyme repository and in the DNS `TXT` record of
   `alpha.keys.nzyme.org`.
2. It downloads the package and its signature, and verifies the signature with that key. The build stops if it is
   not valid.
3. It unpacks the package without installing it. The image gets the tap binary, or the node and its Java runtime.
   The systemd units, users and maintainer scripts of the package stay out.

The amd64 images get the packages for Ubuntu 24.04 and the arm64 images the packages for Raspberry Pi OS 13. Both
run on Debian 13, which all images are based on.
