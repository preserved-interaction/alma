# Alma fork recipe

Alma is a fork of Kagi's [Orion for Linux](https://github.com/kagisearch/orion-linux), released under Apache 2.0 in November 2026 and no longer maintained upstream. This file tracks what it takes to turn that archive into a browser I can change freely.

Status as of 2026-11-26. `[x]` is done and checked, `[~]` is written but unverified, `[ ]` is not started.

## Where things stand

```
 source ──► configure ──► compile ──► link ──► launch ──► load a page ──► bundle (.flatpak)
   ok          ok           ok         ok        ok         unverified      blocked: needs
                                                                            appstream-compose
```

Alma compiles, links against WebKitGTK 2.54.3 from the GNOME 51 Flatpak runtime, and opens a window in a headless Weston session. I have not seen it render a web page.

## 1. Fork and identity

- [x] Fork `kagisearch/orion-linux` to `preserved-interaction/alma`
- [x] Application ID `io.github.preserved_interaction.Alma`, command `alma`, name "Alma" (`Manifest.cmake`)
- [x] User-visible "Orion" strings renamed in dialogs, menus and window titles
- [x] Metainfo license changed from "Commercial" to Apache-2.0
- [ ] Replace Kagi's artwork: `cmake/app_icon_*.png`, `app/data/icons/orion-logo.png`, `app/data/icons/kagi-logo.png`. Apache 2.0 does not license their trademarks. Needs a human.
- [ ] Remove the Orion+ subscription and Kagi login UI (`get_orion_plus_dialog`, `log_in_to_kagi_dialog`, the Orion+ settings page, `kagi_service.cpp`)
- [ ] Replace the Kagi screenshots listed in `Manifest.cmake`
- [ ] Enable issues on the fork. The About dialog links to them.
- [ ] Decide whether to rename the `orion::` namespace and `orion_*` files. Left alone for now: about 12,000 mentions, no user sees them.

## 2. Submodules

The public release listed its submodules in `.gitmodules` but committed no pins, so `git submodule update` fetched nothing. Each one is now pinned to a release tag.

- [x] WebKit `webkitgtk-2.54.3`, the version the GNOME 51 runtime ships
- [x] sqlite 3.54.1, libuv 1.53.0, libzip 1.12.1, libsecret 0.21.8.2, zlib 1.3.2, pugixml 1.16, reflect-cpp 0.27.1, vcpkg 2026.10.16, unifdef 2.12, libbacktrace `0b9b49c`
- [x] `find_package(ZLIB ... COMPONENTS static)` and `-DREFLECTCPP_USE_VCPKG=OFF`, which these versions need
- [~] These are my picks, not Kagi's. They compile. Runtime behaviour of the newer sqlite and libuv is unexercised beyond startup and the 63 database migrations that ran on first launch.

## 3. Local build

- [x] Core library alone: `cd app/src/core_module && cmake --preset linux && cmake --build --preset linux-release`. Homebrew must be off `PATH`, or CMake links Homebrew's non-PIC `libuv.a` and the link fails.
- [x] Flatpak build can see the source tree (`--filesystem` added in `cmake/flatpak.cmake`; Flatpak 1.18 hides it by default)
- [x] `WEBKIT_SYSTEM` option: link the runtime's WebKit instead of building one
- [x] Full app compiles and links with `cmake --preset flatpak-webkit-release -DWEBKIT_SYSTEM=ON`
- [~] `flatpak-system-webkit-release` preset. Same settings as the line above under a new name; the preset itself has not been built.
- [ ] Bundle step. It fails on `appstreamcli compose`. Fix: `sudo dnf install appstream-compose`, then rerun the build.
- [ ] Install the bundle and run it as a normal Flatpak

Until the bundle works, run the build tree directly:

```
flatpak build --share=network --share=ipc --socket=wayland --device=dri \
  build/flatpak-webkit-release/install alma
```

## 4. Does it browse

- [x] Starts, creates its profile database, draws the main window (screenshot taken in headless Weston)
- [ ] Load a page and confirm rendering. Not done: the binary ignores a URL argument and the headless session had no input device.
- [ ] Content blocking, password save, session restore, extension load from disk
- [ ] Check that WebKit's web process sandbox works inside an installed Flatpak

## 5. WebKit on a throwaway VM

Optional since step 3 works against the runtime's WebKit. Needed to patch the engine or use a newer one. Plan and failure modes: [docs/VM-BUILD.md](docs/VM-BUILD.md).

- [~] `scripts/vm-webkit-build.sh` and `scripts/vm-cloud-init.yml`. Passes `bash -n`. Never run.
- [~] `WEBKIT_PREBUILT` option and tarball extraction in `cmake/flatpak.cmake`. Never linked a real build.
- [ ] Hetzner project, API token, `hcloud` CLI, SSH key, `ccx53` limit
- [ ] First VM build
- [ ] Local build against the tarball it produces

## 6. First features worth building

From the gaps Kagi documented in `README.md`, ordered by how much each blocks daily use.

- [ ] Open a URL passed on the command line (also unblocks automated page-load tests)
- [ ] Address bar autocomplete. The UI exists and is connected to no model.
- [ ] Content scripts for extensions. `scripting` is a mock, which stops uBlock Origin, Bitwarden and Dark Reader.
- [ ] `webRequest` and `webNavigation` event dispatch
- [ ] Printing, spell check, screenshots

## 7. Housekeeping

- [ ] Merge `bootstrap` into `main`
- [ ] CI: the inherited workflow builds only the core module and its `.github/` directory is gitignored
- [ ] Rewrite `README.md` for Alma. It still describes Orion.
- [ ] Decide how to follow upstream. Kagi plans to archive the repository, so there may be nothing to follow.
