# Nzyme Container Images

[![Release](https://github.com/nzymeorg/nzyme-containers/actions/workflows/release.yml/badge.svg)](https://github.com/nzymeorg/nzyme-containers/actions/workflows/release.yml)
[![Build](https://github.com/nzymeorg/nzyme-containers/actions/workflows/build.yml/badge.svg)](https://github.com/nzymeorg/nzyme-containers/actions/workflows/build.yml)

Container images of [Nzyme](https://www.nzyme.org/): `nzyme-node` and `nzyme-tap`.

| Image                          | Architectures  | Runs as                                   |
|--------------------------------|----------------|-------------------------------------------|
| `ghcr.io/nzymeorg/nzyme-node`  | amd64, arm64   | User `10001`, no capabilities             |
| `ghcr.io/nzymeorg/nzyme-tap`   | amd64, arm64   | User `10002`, two capabilities            |

The images contain the files of the signed `.deb` packages of a Nzyme release. They are pulled from the registry,
so running them needs no build and no copy of this repository. A Raspberry Pi needs a 64-bit operating system for
them.

## Versions

`[VERSION]` on this page stands for a Nzyme release, like `2.0.0-alpha.21`. Replace it in every command. The node
and all taps have to run the same version, so always name the version of an image. The versions that exist are
listed on the pages of the [node image](https://github.com/nzymeorg/nzyme-containers/pkgs/container/nzyme-node) and
the [tap image](https://github.com/nzymeorg/nzyme-containers/pkgs/container/nzyme-tap).

A tag that ends in a commit, like `master-1db4cf521`, is an image that was compiled from that commit of Nzyme, to
test a change before it is released. It does not come from signed packages.

`[ADDRESS]`, `[PASSWORD]` and `[SECRET]` stand for values of your own in the same way.

## Deployment

| With                               | What this page has                                                       |
|------------------------------------|--------------------------------------------------------------------------|
| [Docker](#docker)                  | The `docker run` commands.                                               |
| [Docker Compose](#docker-compose)  | Compose files in [examples](examples).                                   |
| [Podman](#podman)                  | Units for systemd in [examples/podman](examples/podman).                 |
| [Kubernetes](#kubernetes)          | No manifests yet. A list of what they have to take care of.              |

Every way ends at the same two steps: the node is set up in its web interface, and the tap gets its interfaces
from a [configuration file](#interfaces).

### Docker

#### Node

The node image does not contain a database. PostgreSQL runs in a container of its own, from the official
`postgres` image, or anywhere else. A network for the two lets the node find the database by its name and keeps
the database closed to everything else:

```
docker network create nzyme

docker run -d --name nzyme-postgres --network nzyme --restart unless-stopped \
    -e POSTGRES_DB=nzyme -e POSTGRES_USER=nzyme -e POSTGRES_PASSWORD=[PASSWORD] \
    -v nzyme-postgres:/var/lib/postgresql --shm-size 1g \
    docker.io/library/postgres:18

docker run -d --name nzyme-node --network nzyme --restart unless-stopped \
    -e 'NZYME_DATABASE_PATH=postgresql://nzyme-postgres:5432/nzyme?user=nzyme&password=[PASSWORD]' \
    -e NZYME_HTTP_EXTERNAL_URI=https://[ADDRESS]:22900/ \
    -e NZYME_MIGRATE_ON_START=true \
    -p 22900:22900 -v nzyme-node:/var/lib/nzyme \
    --cap-drop ALL --security-opt no-new-privileges --read-only --tmpfs /tmp:exec \
    ghcr.io/nzymeorg/nzyme-node:[VERSION]
```

`[ADDRESS]` is the address of the host, as browsers and taps reach it. The password becomes part of a URL: use
letters and digits. With a database that runs somewhere else, leave out the network and the first container and
put its address into `NZYME_DATABASE_PATH`.

The node is up when `docker logs -f nzyme-node` shows `Started web interface`. Open the address in a browser. The
node creates a self-signed TLS certificate on first start, so the browser warns once. Create the first user, then
an organization, a tenant and a tap. The page of the tap shows its secret.

#### Tap

A tap captures from the network interfaces of the host, so it runs on the network of the host and needs a
container engine that runs as root. The tap itself runs as user `10002` with the capabilities `NET_RAW` and
`NET_ADMIN`:

```
docker run -d --name nzyme-tap --network host --restart unless-stopped \
    -e NZYME_TAP_LEADER_URI=https://[ADDRESS]:22900/ \
    -e NZYME_TAP_LEADER_SECRET=[SECRET] \
    --cap-drop ALL --cap-add NET_RAW --cap-add NET_ADMIN \
    --security-opt no-new-privileges --read-only \
    -v nzyme-tap:/var/lib/nzyme-tap \
    ghcr.io/nzymeorg/nzyme-tap:[VERSION]
```

- A node with a self-signed certificate also needs `-e NZYME_TAP_ACCEPT_INSECURE_CERTS=true`.
- A tap on the same host as the node uses `https://127.0.0.1:22900/`. It is on the network of the host, where the
  port of the node is published. The name of the node container does not resolve there.

This tap shows up in the web interface and captures nothing yet. Continue with its [interfaces](#interfaces).

### Docker Compose

The Compose files are in [examples](examples). They start the same containers with the same settings as the
commands above:

```
git clone https://github.com/nzymeorg/nzyme-containers.git
```

**Node with PostgreSQL.** `.env` gets the version, the address of the host and a password:

```
cd examples/node-with-postgres
cp .env.example .env
docker compose up -d
```

**Node with a database that runs somewhere else.** `.env` also gets the address of the database:

```
cd examples/node
cp .env.example .env && chmod 600 .env
docker compose run --rm nzyme-node --migrate-database
docker compose up -d
```

**Tap.** `.env` gets the version, the address of the node and the secret of the tap:

```
cd examples/tap
cp .env.example .env && chmod 600 .env
docker compose up -d
```

To give the tap its [configuration file](#interfaces), remove the comment sign from the line in `compose.yml` that
mounts it. [USB hardware](#nzyme-sona-nzyme-limina-and-android-devices) and [Bluetooth](#bluetooth) are files of
their own that are added to the command:

```
docker compose -f compose.yml -f compose.usb.yml -f compose.bluetooth.yml up -d
```

### Podman

Podman takes the options of the `docker run` commands above unchanged. It does not start containers again after
a reboot on its own. The Quadlet units in [examples/podman](examples/podman) let systemd do that.

- A node runs rootless. A tap needs Podman as root.
- On hosts with SELinux, add `:Z` to mounted files and directories of the host.
- Podman has no Compose of its own: `podman compose` needs `docker-compose` or `podman-compose` installed.

**Node.** The unit expects a database that runs already. Write `NZYME_DATABASE_PATH` and
`NZYME_HTTP_EXTERNAL_URI` into `/etc/nzyme/nzyme-node.env`, one per line, and make the file readable for root
only. Then replace `[VERSION]` in the unit, migrate the database and start the node. The header of the unit names
the directory for a rootless node:

```
sudo cp examples/podman/nzyme-node.container /etc/containers/systemd/
sudo podman run --rm --env-file /etc/nzyme/nzyme-node.env -v nzyme-node:/var/lib/nzyme \
    ghcr.io/nzymeorg/nzyme-node:[VERSION] --migrate-database
sudo systemctl daemon-reload
sudo systemctl start nzyme-node
```

**Tap.** Write `NZYME_TAP_LEADER_URI` and `NZYME_TAP_LEADER_SECRET` into `/etc/nzyme/nzyme-tap.env` in the same
way, replace `[VERSION]` in the unit and start the tap:

```
sudo cp examples/podman/nzyme-tap.container /etc/containers/systemd/
sudo systemctl daemon-reload
sudo systemctl start nzyme-tap
```

The unit of the tap has the lines for the [configuration file](#interfaces),
[USB hardware](#nzyme-sona-nzyme-limina-and-android-devices) and [Bluetooth](#bluetooth), commented out. Podman
does not start a container with an AppArmor profile on a host without AppArmor, so the profile is a line of its
own there.

### Kubernetes

There are no manifests yet, and the images have not run on Kubernetes. What manifests have to take care of:

- Node: a `StatefulSet` with a volume claim at `/var/lib/nzyme`, `fsGroup: 10001`, and a probe on `/api/ping`.
- Tap: a `DaemonSet` with `hostNetwork: true` and the capabilities `NET_RAW` and `NET_ADMIN`. The secret of the
  tap comes from a `Secret` as an environment variable. A configuration file with interfaces needs
  `fsGroup: 10002` and `defaultMode: 0440`.
- Tap with USB hardware: the udev rules on every node, a `hostPath` volume for `/dev`, and access to the USB
  device files, which a pod only gets as a privileged container or through a device plugin.
- Tap with Bluetooth: a `hostPath` volume for `/run/dbus`, the user `10002` on every node, and on Ubuntu nodes the
  AppArmor profile loaded on every node and selected as a `Localhost` profile.

## Node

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

The node listens on port `22900` inside of the container. Publish it on any port of the host, for example with
`-p 23900:22900` when `22900` is taken, and set `NZYME_HTTP_EXTERNAL_URI` to the address the outside sees.

`NZYME_HTTP_EXTERNAL_URI` has to be an address of the host that browsers and taps on other machines can reach. The
node prints it in its log (`Access it at`) and does not check it. With a wrong address the node still answers on
the right one, but it hands out the wrong one.

The environment of a container cannot be changed. To change a setting, remove the container and start it again
with the new value, or change `.env` and run `docker compose up -d` again. The data of the node is on its volume
and stays.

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

- With `NZYME_MIGRATE_ON_START=true`, the node container migrates the database on every start. This is what the
  `docker run` command above and `examples/node-with-postgres` do.
- Otherwise run the migration once with the new image: `docker compose run --rm nzyme-node --migrate-database`.
  In a cluster, stop all nodes, migrate once and start the nodes again.

With `docker run`, an upgrade is a new container on the old volume:

```
docker rm -f nzyme-node
docker run -d --name nzyme-node ... ghcr.io/nzymeorg/nzyme-node:[VERSION]
```

Upgrade all taps to the same version in the same way.

### Health

`nzyme-healthcheck` inside of the image succeeds when the node is up and reaches its database. The examples use it
as the health check of the container.

## Tap

### Configuration

The image comes with a configuration that reads the connection to the node from the environment and has no
interfaces.

| Variable                           | Required | Description                                                                              |
|------------------------------------|----------|------------------------------------------------------------------------------------------|
| `NZYME_TAP_LEADER_URI`             | Yes      | The address of the node, as the tap reaches it.                                          |
| `NZYME_TAP_LEADER_SECRET`          | Yes      | The secret of the tap, from its page in the web interface.                               |
| `NZYME_TAP_ACCEPT_INSECURE_CERTS`  |          | `true` accepts a TLS certificate that is not trusted, like the self-signed certificate of a new node. Default: `false` |

### Interfaces

Interfaces are configured in a file. Take the configuration of the image, add the sections of the interfaces to
capture from, and give the file to the user of the tap:

```
docker run --rm --entrypoint cat ghcr.io/nzymeorg/nzyme-tap:[VERSION] \
    /etc/nzyme/nzyme-tap.conf > nzyme-tap.conf
sudo chown 10002:10002 nzyme-tap.conf && sudo chmod 600 nzyme-tap.conf
```

`/etc/nzyme/nzyme-tap.conf.example` in the image has an example of every kind of section, and the
[Nzyme documentation](https://docs.nzyme.org/) describes them. Then mount the file at `/etc/nzyme/nzyme-tap.conf`.
A container cannot get a new mount while it exists, so a tap that runs already is removed and started again:

| With            | The file is mounted by                                                                    |
|-----------------|-------------------------------------------------------------------------------------------|
| Docker          | `-v "$PWD/nzyme-tap.conf:/etc/nzyme/nzyme-tap.conf:ro"` in the `docker run` command        |
| Docker Compose  | The line in `compose.yml` that is commented out                                           |
| Podman          | The `Volume=` line in the unit that is commented out                                      |

The file keeps reading the three variables, so it holds no secret. The tap replaces every `${NAME}` in its
configuration with the environment variable of that name, and does not start if one of them is not set. A secret in
the environment can be read by everybody who may inspect the container. To keep it out of there, write it into the
file in place of `${NZYME_TAP_LEADER_SECRET}`.

### Changing the Configuration

The mounted file is the file of the host, not a copy. The tap reads it once, when it starts:

```
sudoedit nzyme-tap.conf
docker restart nzyme-tap
docker logs --tail 30 nzyme-tap
```

Some tools write a new file in place of the old one, and the new file can belong to root. The tap then cannot read
it. `ls -l nzyme-tap.conf` has to show the owner `10002` and the mode `-rw-------` after the change.

To check a file before the restart, load it in a container of its own, with the same `-e` options as the tap. It
prints the configuration as the tap understands it, or the mistake:

```
docker run --rm --cap-drop ALL --cap-add NET_RAW --cap-add NET_ADMIN \
    -v "$PWD/nzyme-tap.conf:/etc/nzyme/nzyme-tap.conf:ro" \
    ghcr.io/nzymeorg/nzyme-tap:[VERSION] --configuration-file /etc/nzyme/nzyme-tap.conf --print-configuration
```

### Ethernet and WiFi

Ethernet interfaces and standard WiFi adapters, also the ones that are plugged in over USB, are network interfaces
of the host and need nothing else. Configure them by the name they have on the host. `ip link` shows the names.

### Nzyme Sona, Nzyme Limina and Android Devices

These are USB devices that the tap opens itself. The host has to give them to group `10002` first. The image
comes with the udev rules for that, the same rules as the `.deb` package with another group:

```
docker run --rm --entrypoint cat ghcr.io/nzymeorg/nzyme-tap:[VERSION] \
    /usr/share/nzyme-tap/60-nzyme-tap-container.rules | sudo tee /etc/udev/rules.d/60-nzyme-tap-container.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=usb --subsystem-match=tty
```

`ls -l /dev/bus/usb/*/*` shows the devices with the group `10002` afterwards. The udev rules run on the host,
because the host creates the device files. The container then needs these files and the right to open USB
devices and USB serial ports:

| With            | The devices are opened by                                                                 |
|-----------------|-------------------------------------------------------------------------------------------|
| Docker          | `-v /dev:/dev --device-cgroup-rule 'c 189:* rw' --device-cgroup-rule 'c 166:* rw'`         |
| Docker Compose  | [compose.usb.yml](examples/tap/compose.usb.yml), added with `-f compose.usb.yml`           |
| Podman          | The lines under "USB hardware" in the unit that are commented out                         |

Everything else stays closed twice: by the device rules of the container and by the file permissions of the host,
which give user `10002` nothing but the devices of the udev rules. A tap that is started without these options
logs `Could not open USB device` with `No such device` for every Sona.

### Bluetooth

A tap reads Bluetooth through BlueZ of the host, over the D-Bus system bus of the host. The host runs `bluetoothd`,
as it does for a tap from the `.deb` package, and the Bluetooth interfaces are configured in `nzyme-tap.conf` as
described in the [Nzyme documentation](https://docs.nzyme.org/bluetooth/). The host has to be prepared first.

**A user with the ID `10002`.** The bus of the host closes connections of users that the host does not know:

```
sudo useradd --uid 10002 --user-group --no-create-home --home-dir /nonexistent \
    --shell /usr/sbin/nologin nzyme-tap-container
```

**On a host with AppArmor (Debian, Ubuntu), the AppArmor profile of the image.** Ubuntu lets AppArmor decide who
may talk on the bus, and the default profile for containers allows nobody. The profile of the image is the
default profile of Docker with two more rules: the tap may register on the bus and it may send to BlueZ.

```
docker run --rm --entrypoint cat ghcr.io/nzymeorg/nzyme-tap:[VERSION] \
    /usr/share/nzyme-tap/nzyme-tap-container.apparmor | sudo tee /etc/apparmor.d/nzyme-tap-container
sudo apparmor_parser -r /etc/apparmor.d/nzyme-tap-container
```

The profile is loaded again when the host starts. Debian does not filter the bus with AppArmor, but the examples
select the profile on every host with AppArmor, so a Debian host needs it as well. A container that is started
without the profile loaded fails with `unable to apply apparmor profile`. Docker ignores the profile on a host
without AppArmor.

**On a host with SELinux (Fedora, RHEL), no SELinux separation for the tap container.** SELinux does not let a
container open the bus, and there is no SELinux policy for the tap yet that opens only the bus. Bluetooth works
there with the option `label=disable`, which is commented out in the examples. The tap still runs as user `10002`
with its two capabilities and a read-only root file system.

Then the container gets the bus of the host and the profile:

| With            | The bus is opened by                                                                      |
|-----------------|-------------------------------------------------------------------------------------------|
| Docker          | `-v /run/dbus:/run/dbus:ro --security-opt apparmor=nzyme-tap-container`                    |
| Docker Compose  | [compose.bluetooth.yml](examples/tap/compose.bluetooth.yml), added with `-f compose.bluetooth.yml` |
| Podman          | The lines under "Bluetooth" in the unit that are commented out                            |

When one of these steps is missing, the tap logs an error of the bus for its Bluetooth interface:

| The error contains                                         | What is missing                                         |
|------------------------------------------------------------|---------------------------------------------------------|
| `Failed to connect to socket` and `No such file or directory` | The bus of the host in the container                  |
| `Did not receive a reply`                                  | The user with the ID `10002` on the host                |
| `AppArmor`                                                 | The AppArmor profile, loaded and selected               |
| `Failed to connect to socket` and `Permission denied`      | `label=disable` on a host with SELinux                  |

#### What the Bus Gives the Tap

On the bus, the tap is a user of the host without a login session.

- It can use BlueZ like every local user can: run discoveries, change the settings of adapters, pair and remove
  devices.
- On Ubuntu, with the AppArmor profile, BlueZ is the only service it reaches. Calls to every other service are
  refused.
- On other hosts it reaches the other services of the bus as well. It can read from them, for example the list
  of systemd units. Actions that need authorization are refused.

## Building

```
./build.sh --release <version>           # both images from the signed packages of a release
./build.sh --ref master                  # both images, compiled from a branch or tag of Nzyme
./build.sh node --ref <branch or tag>    # one image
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
