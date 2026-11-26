# Building WebKit on a throwaway VM

You probably don't need this yet. The GNOME 51 Flatpak runtime ships WebKitGTK 2.54.3 with the web extensions API, and Alma builds and starts against it on a workstation with no WebKit compile at all:

```
cmake --preset flatpak-system-webkit-release
cmake --build --preset flatpak-system-webkit-release
```

Build WebKit yourself when you want to patch the engine, move to a WebKit newer than the runtime's, or turn on a build flag the runtime leaves off. That is what this document covers.

WebKit takes 3 to 4 GiB of RAM per build job. Kagi built it in about 30 minutes on 20 cores and 64 GiB. A 27 GiB workstation can't do that comfortably, so `scripts/vm-webkit-build.sh` rents a large server for the length of one build and deletes it afterwards.

Nobody has run this script yet. Treat the first run as the test, and read "Failure modes" before starting it.

## What runs where

```
 WebKit pin changes (rare)                  shell or core changes (daily)
 ─────────────────────────                  ─────────────────────────────
 scripts/vm-webkit-build.sh                 workstation
        │ hcloud server create ccx53          │
        ▼                                     ▼
 ┌─────────────────────────────┐          ┌──────────────────────────────┐
 │ Hetzner server, Ubuntu      │          │ cmake --preset               │
 │ GNOME SDK Flatpak sandbox   │  scp     │   flatpak-webkit-release     │
 │  1. build WebKit into /app  │ ───────► │   -DWEBKIT_PREBUILT=ON       │
 │  2. tar /app  (the prefix)  │ tarball  │ extracts the prefix, builds  │
 │  3. build alma.flatpak      │ + bundle │ only Alma's ~165k lines      │
 └─────────────────────────────┘          └──────────────────────────────┘
        │
        ▼
 hcloud server delete   (runs from an EXIT trap, also when the build fails)
```

Both sides build inside the same GNOME SDK Flatpak runtime. That is what lets a WebKit compiled on Ubuntu link on Fedora: the libraries it depends on come from the runtime, not from either host.

## One-time setup

1. Create a Hetzner Cloud project and an API token with read and write access.
2. Install the CLI and store the token:
   ```
   brew install hcloud
   hcloud context create alma
   ```
3. Upload the SSH key the script will log in with:
   ```
   hcloud ssh-key create --name powerstation --public-key-from-file ~/.ssh/id_ed25519.pub
   ```
4. Check that the project may create a `ccx53`. New accounts start with low limits, and raising them is a support request in the Hetzner console.

## Run a build

Push the branch first. The server clones from GitHub, so local commits don't reach it.

```
ALMA_VM_SSH_KEY=powerstation scripts/vm-webkit-build.sh bootstrap
```

The argument is the branch or tag to build. It defaults to the current branch. The script prints the server name, streams the build output, and ends by listing two files in `artifacts/<webkit-sha>/`:

| File | Use |
|---|---|
| `webkit-prefix-<sha>-gnome<runtime>-x86_64.tar.zst` | The `/app` prefix holding WebKit. Feed it to local builds. |
| `alma.flatpak` | The whole browser. Install it with `flatpak install --user`. |

Settings, all optional except the key:

| Variable | Default | Meaning |
|---|---|---|
| `ALMA_VM_SSH_KEY` | none, required | Name of the SSH key in the Hetzner project |
| `ALMA_VM_TYPE` | `ccx53` | 32 dedicated vCPUs, 128 GB |
| `ALMA_VM_LOCATION` | `fsn1` | Hetzner location |
| `ALMA_VM_IMAGE` | `ubuntu-24.04` | Server image |
| `ALMA_VM_KEEP_ON_FAILURE` | `0` | `1` leaves a failed server up so you can ssh in |

## Use the prebuilt WebKit locally

```
rm -rf build/flatpak-webkit-release
cmake --preset flatpak-webkit-release \
  -DWEBKIT_PREBUILT=ON \
  -DWEBKIT_PREBUILT_TARBALL=$PWD/artifacts/<webkit-sha>/webkit-prefix-<...>.tar.zst
cmake --build --preset flatpak-webkit-release
flatpak install --user install/flatpak-webkit-release/alma.flatpak
flatpak run io.github.preserved_interaction.Alma
```

The `rm -rf` matters. `cmake/flatpak.cmake` extracts the tarball only when it creates the build directory.

Rebuild on the VM when the WebKit submodule pin moves or `FLATPAK_RUNTIME_VERSION` in `Manifest.cmake` changes. A prefix built for one runtime version is not safe on another.

## Cost

Hetzner listed the CCX53 at about €0.86 per hour in November 2026 and bills each started hour. One build should cost €1 to €2. That price came from a third-party tracker, so check the console.

The script uses cloud-init instead of a saved snapshot on purpose. Snapshots keep billing after the server is gone.

## Failure modes

Listed before the first run, in the order I expect to hit them.

1. **A WebKit built from source may behave differently from the runtime's.** Alma compiles against the runtime's 2.54.3, so the pinned tag is API-compatible. The source build adds `-DENABLE_WK_WEB_EXTENSIONS=1` and drops speech synthesis, and that combination is unbuilt here. Expect the first failure inside WebKit's own configure step, most likely a missing dependency in the SDK.
2. **The prefix tarball may contain more or less than a local build needs.** It is the whole `/app` after the WebKit target, which includes the small libraries CMake installs at configure time. If the local link fails on a missing WebKit dependency, build the Flatpak fully on the VM and use `alma.flatpak` until the tarball is fixed.
3. **`WEBKIT_PREBUILT` has never linked a real build.** The option is in `app/src/core_module/cmake/gtk/WebKit.cmake`. It skips the WebKit build and fails early if `libwebkitgtk-6.0.so` is not in the prefix.
4. **Kagi recommends bare metal** and says virtualization can cause build errors. Their documented VM was WSL, so a KVM server with dedicated cores may be fine. If the build dies in odd ways, rent hourly bare metal instead (Scaleway Elastic Metal, Latitude.sh) and run the same remote commands by hand.
5. **Out of memory.** The script lets the build use every core. On a `ccx53` that is 4 GB per job. If you pick a smaller `ALMA_VM_TYPE`, the kernel may kill the compiler; set `ALMA_BUILD_CPUS` lower in the remote block.
6. **The server outlives the script.** The EXIT trap deletes it, but a killed terminal or a lost laptop lid can skip the trap. Check with `hcloud server list -l purpose=alma-build` and delete leftovers with `hcloud server delete <name>`.
7. **The ssh session drops mid-build.** The build dies with it and the trap deletes the server. Run the script inside tmux.
