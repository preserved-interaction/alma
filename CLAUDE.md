# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Alma is a fork of Kagi's Orion for Linux (Apache 2.0, unmaintained upstream): a WebKitGTK browser with a GTK4/libadwaita UI. `RECIPE.md` tracks what is done, unverified (`[~]`), and not started. Read it before picking up work and update it when a step's status changes. `README.md` still describes Orion, but its architecture and feature-status sections are accurate.

## Build

The top-level `CMakeLists.txt` is a superbuild. With `FLATPAK_HOST` set (every `flatpak-*` preset), `cmake/flatpak.cmake` runs the real `app/` build inside `flatpak build` against the GNOME runtime. Otherwise it builds `app/` natively.

- Working path on this machine (compiles and links, links the runtime's WebKitGTK 2.54.3):
  ```
  cmake --preset flatpak-webkit-release -DWEBKIT_SYSTEM=ON
  cmake --build --preset flatpak-webkit-release
  ```
  `flatpak-system-webkit-release` is the same settings as a preset, not yet built.
- Without `WEBKIT_SYSTEM`, WebKit builds from the submodule: ~30 min on 20 cores, 3–4 GiB RAM per core. Limit cores with `taskset -c 0-N`.
- The bundle step (`.flatpak`) fails on `appstreamcli compose` until `appstream-compose` is installed. Until then, run the build tree:
  ```
  flatpak build --share=network --share=ipc --socket=wayland --device=dri \
    build/flatpak-webkit-release/install alma
  ```
- Core library alone (fast iteration, what CI builds):
  ```
  cd app/src/core_module && cmake --preset linux && cmake --build --preset linux-release
  ```
  Homebrew must be off `PATH`, or CMake links Homebrew's non-PIC `libuv.a` and the link fails.
- `linux-release` / `linux-webkit-release` are native builds (Ubuntu deps in `Development.md`).
- New cache variables in `CMakePresets.json` must also be forwarded in `cmake/flatpak.cmake`, which re-invokes CMake inside the sandbox with an explicit `-D` list.
- `WEBKIT_PREBUILT` + `WEBKIT_PREBUILT_TARBALL` link a WebKit built on a VM (`scripts/vm-webkit-build.sh`, `docs/VM-BUILD.md`). Never exercised.
- CMake downloads a pinned Go toolchain for code generation.

Submodules live in `app/src/core_module/third_party/` and are pinned to release tags picked for this fork (see `RECIPE.md` §2): `git submodule update --init --recursive`.

## Tests

There is no test suite. `app/src/test/file_download_test.cpp` is compiled into the app, not a runner. The binary ignores a URL argument, so automated page-load checks are blocked until that is implemented (`RECIPE.md` §6). Verification so far is launching in a headless Weston session.

## Architecture

Two layers:

- `app/` — GTK4/libadwaita UI. Entry `app/src/main.cpp`, lifecycle `app/src/app.cpp`. UI layouts are Blueprint (`.blp`) files compiled at build time by the vendored `app/tools/blueprint-compiler`; every new `.blp` and `.cpp` must be listed in `app/CMakeLists.txt` (`NewDialog.md` walks through adding a dialog). `app/src/action/main_window/action_map.cpp` is the source of truth for which menu/toolbar features actually work; many menu items ported from macOS Orion have no handler.
- `app/src/core_module/` — `orion_core`, a UI-agnostic C++20 library: sqlite storage (`core/profiles_db/`, one `profiles.db` with migrations), the WebExtensions engine (`core/webextensions/`), form analysis for password autofill, and the WebKit bridge. Shared utilities (coroutines, run loop, crypto, zip) in `common/src/`.

How they talk:

- UI → core: through the `orion::CoreApi` façade (`core/core_api.h`) using C++20 coroutines (`AWAIT(...)`).
- Core → UI: a generated RPC bridge. IDL files (`.idl`, `.idlv2`) in `core/webkit_bridge/codegen/` are turned into C++ by Go generators at build time. The UI implements `orion::bridge::*Host` classes in `app/src/webextensions/`, which attach to core-owned `*Bridge` objects or to a `ProfileWorld`. Start with `core/webkit_bridge/API/bridge.h`, then `CoreApi::attach_profile_host()`, then `profile_host.cpp` (`core_module/BUILDING.md`).
- Password storage (libsecret) and downloads are implemented in the UI and injected via `CoreApi::set_password_storage()` / `set_downloader_factory()`.
- WebExtension API support status: `core/webkit_bridge/codegen/IMPLEMENTATION_STATUS.md` and `core_module/docs/webextensions_api_tracker/`. `scripting`, `webRequest`, `webNavigation` are mocks.
- One `WebKitWebContext` per profile world (normal, private), so private browsing and extension pages are process-isolated.

## Conventions

- The `orion::` namespace and `orion_*` file names are kept on purpose (~12,000 mentions, not user-visible). User-visible strings say "Alma"; app ID `io.github.preserved_interaction.Alma`, command `alma` (`Manifest.cmake`).
- Kagi artwork and the Orion+/Kagi login UI are still present and slated for removal; don't extend them.
- `.github/` is gitignored. The existing `core-module.yml` is tracked, but any new file there needs `git add -f`.
- Indent 4 spaces; 2 for `.blp`, `.xml`, `.css`, `.json` (`.editorconfig`).
