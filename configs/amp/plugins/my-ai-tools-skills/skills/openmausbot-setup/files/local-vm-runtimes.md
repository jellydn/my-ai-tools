# Local VM container runtimes

The Local VM is the isolated Cua desktop owned by `server/container-computer.ts`. It takes the first healthy
runtime from `docker`, `podman`, `container` (in that order; `container` never wins on Windows), pulls the pinned
`trycua/xfce-cua` base by digest, builds `localhost/openmausbot/cua-local-vm:driver-<version>-v<layer>` and then
runs it. Nothing here trusts a tag: a runtime must answer four questions before the panel will create, resume or
attach anything.

| Question                     | Read from                                                                                                                                                                                                                | Code                                                                                  |
| ---------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------- |
| Is this our image?           | image `Config.Labels`: `com.openmausbot.local-vm` `=1`, `.cua-driver`, `.cua-base`, `.image-layer`                                                                                                                       | `imageLabelsMatch()`, `inspectedImage()` (`server/container-computer.ts:384`, `:411`) |
| Is this our container?       | container labels: `.local-vm` `=1`, `.workspace` `=1`, `.local-vm-target`                                                                                                                                                | `containerOwnershipLabelsMatch()`                                                     |
| Is the viewer loopback only? | `HostConfig.PortBindings`: every published port on `127.0.0.1`/`::1`                                                                                                                                                     | `dockerPortsAreLocal()`                                                               |
| Is it hardened?              | `CapDrop` `all`, exact `CapAdd` set, `Privileged` false, no `PidMode`/`UTSMode`/`UsernsMode`, `IpcMode` `private`, `CgroupnsMode` `private`, no `unconfined`/`disable` in `SecurityOpt`, no devices, restart policy `no` | `dockerSecurityIsHardened()` (`server/container-isolation.ts:114`)                    |

Anything short of "yes" on all four keeps `status.ready` false and the panel shows
`Prepare the Cua desktop image with Driver <version>` (`server/container-computer.ts:362`), or
`The existing Local VM is missing safety limits; recreate it` (`:379`). `autoLocalVmAttachable()` then declines to
attach (`:345`), and the build/run pauses because a container the panel cannot verify is never started on its own.

## Verified

Docker (Desktop, OrbStack) and podman are the runtimes these checks are written against: Docker reports the
namespace modes it was given, and both keep image labels across a build. This page was measured on a kiri host
only, so treat the Docker and podman rows as the code's assumption rather than a re-test.

## Kiri — not supported

Measured on kiri 0.2.2 (`docker` client 29.9.2, engine API 1.47 / server 27.5.1, macOS 27.2.1, arm64). Building and
running work: the image builds from the pinned base, the container comes up healthy, `noVNC` answers on
`127.0.0.1:6080` and `cua-driver 0.37.0` reports OK inside it. Two inspect fields the checks require are missing, so
the panel never accepts the result.

| Gap                             | What kiri answers                                                                                                                                                                               | Effect                                                                                                                           |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| Image labels are dropped        | `GET /images/<ref>/json` returns a `Config` with **no `Labels` key at all** — a `FROM ubuntu` + `LABEL x=1` build reports none either, so this is the runtime's import path, not our Dockerfile | `imageLabelsMatch()` false → `status.image` false → the panel keeps asking to prepare the image; `autoLocalVmAttachable()` false |
| Namespace modes come back empty | container created with `--ipc private --cgroupns private`; inspect reports `HostConfig.IpcMode: ""` and `CgroupnsMode: ""`                                                                      | `dockerSecurityIsHardened()` false → `status.security: "unsafe"` → the `desktopReady` probe never runs                           |

Both gaps hit only the read side: the container's own labels (set by `--label` at run time) are preserved, so
`managed: true` and `imageMatches: true` even while `image: false` and `security: "unsafe"`.

### Evidence

```bash
# label loss, independent of us: build anything with a LABEL and inspect it
d=$(mktemp -d) && printf 'FROM ubuntu:latest\nLABEL com.test.hello=1\n' > "$d/Dockerfile"
docker build -t labeltest:1 "$d"
curl -s --unix-socket "$HOME/.kiri/run/docker.sock" \
  "http://localhost/images/labeltest:1/json" | jq '.Config | keys'
# → ["Cmd","Entrypoint","Env","Healthcheck","User","WorkingDir"]   (no Labels)

# namespace modes the panel was given, as the runtime reports them back
docker inspect openmausbot-computer \
  --format '{{.HostConfig.IpcMode}}|{{.HostConfig.CgroupnsMode}}'
# → |
```

`GET /api/local-computer` on such a host reports `"image": false, "imageMatches": true, "managed": true,
"security": "unsafe", "ready": false`.

### Workaround

The desktop is usable by hand; only OpenMausBot's management of it is blocked. The container name is fixed, so free
it first — `docker rename openmausbot-computer openmausbot-computer-old` — then run the command the panel prints (or
`containerRunArgs()` in `server/container-computer.ts` reproduces it), and open
`http://127.0.0.1:6080/vnc.html`.

## If we decide to tolerate kiri

Two narrow, independently testable changes; each one loosens a safety check, so it needs its own test:

1. `inspectedImage()`: when the runtime returns no `Labels` at all, treat the image as unverified-but-current when
   `RepoTags` contains our exact `IMAGE` and the container labels, image ID and the `cua-driver --version` probe
   (already run at `server/container-computer.ts:443`) all match. Do not accept a _different_ label set.
2. `dockerSecurityIsHardened()`: accept `""` as the default-private value for `IpcMode` and `CgroupnsMode`. Docker
   reports `host` when either namespace is shared, so an empty string still means private — but this is the field a
   future runtime could answer differently, so state it in the function's comment.

The alternative is a runtime that implements these fields: `kiri diag report --out kiri.json` produces the file kiri
asks for.

## Re-checking a host

```bash
docker version --format '{{.Server.Version}}'            # engine API level
curl -s --unix-socket "$HOME/.kiri/run/docker.sock" http://localhost/images/<ref>/json | jq .Config.Labels
docker inspect openmausbot-computer --format '{{json .HostConfig}}' | jq '{IpcMode,CgroupnsMode,CapDrop,CapAdd}'
curl -s http://127.0.0.1:8799/api/local-computer | jq '{image,imageMatches,managed,security,ready,problem}'
```
