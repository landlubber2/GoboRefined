# GoboRefined — an independent desktop operating system built on the GoboLinux tree

Not official GoboLinux, and not made by the GoboLinux developers. GoboRefined keeps GoboLinux's clean
`/Programs` / `/System` / `/Users` filesystem layout and tools, paired with a modern Linux 6.12 LTS kernel,
glibc 2.38, Mesa 26.3 (+ Vulkan/NVK), Xorg 21.1, OpenSSL 3.5 LTS, GTK 3.24.52, Python 3.13, signed A/B btrfs
system updates, automatic signed Firefox ESR browser updates, a whole-disk BIOS/UEFI installer, and a unified
desktop look & Settings app.

## Repository layout

- `installer/gobo-install` — whole-disk BIOS/UEFI installer with btrfs A/B system slots.
- `look/gobo11/` — desktop look (AwesomeWM theme, taskbar, Start menu, terminal, GTK dark/light, CopyQ) and `apply.sh`.
- `spin/` — ISO builder (`build-iso.sh`), package builder (`build-programs.sh`), patches, A/B updater (`gobo-update`),
  browser auto-updater (`gobo-browser-update`), XDG dark/light portal, and the Settings app.
- `build/` — **build the ISO yourself** from `build/sources.manifest` and this repository: see **`BUILDING.md`**.
- `tools/` — unattended build/test pipeline (`pipeline`), weekly upstream CVE/version watcher (`watch-upstream`),
  kernel/glibc helpers (`bump-kernel`, `bump-glibc`), and release index signer (`make-release-index`).
- `docs/` — architecture & operational guides:
  - [`docs/stable-plan.md`](docs/stable-plan.md) — roadmap toward `1.0` Stable and `2.0` (Wayland/PipeWire/sandboxing)
  - [`docs/security.md`](docs/security.md) — plain-language security model & boundaries
  - [`docs/release-gate.md`](docs/release-gate.md) & [`docs/release-checklist.md`](docs/release-checklist.md) — 3-layer test gate, support window, and release procedure
  - [`docs/kernel-policy.md`](docs/kernel-policy.md) & [`docs/glibc-policy.md`](docs/glibc-policy.md) — LTS kernel & glibc maintenance policies
  - [`docs/rolling-lanes.md`](docs/rolling-lanes.md) — pluggable Rolling Apps standard (`gobo-lane`: Firefox ESR, opt-in official Google Chrome, custom APT lanes)
  - [`docs/making-apps.md`](docs/making-apps.md) — packaging apps for Settings → Software → Apps (`apps/` holds examples)
  - [`docs/third-party.md`](docs/third-party.md) — third-party components and licences
- `dist/` — built ISOs, `.update` files, and signed `index.json` (not tracked in git).
- `vm/` — automated VirtualBox test suites and golden desktop screenshot baselines.
- `HANDOFF.md` — detailed engineering log and lab VM notes.

Internal names stay as they were (`gobo11` look, `/Programs/GoboSpin`, disk label `GoboLinux`).

## Licence

Our own scripts, look files and tools are licensed GPL-2.0-or-later (see `LICENSE`). Third-party components
keep their own licences; they are listed in `docs/third-party.md`.
