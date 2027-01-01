# Blockstorm WPE runtime (aarch64, glibc 2.30)

**English** | [Русский](README.ru.md)

Standalone repository/folder for building a WPE runtime for **AISLPC R36T MAX**
(RK3326, Cortex-A35, 720×720, Ubuntu 19.10 / glibc 2.30, Mali-G31, no X11/Wayland).
The build runs on a free GitHub Actions ARM64 runner (`ubuntu-24.04-arm`, public
repository) inside an `ubuntu:20.04` container, because the local host
(2 cores, ~4 GB RAM, ~1.5 GB free disk) is not suitable for WebKit.

## What is built

Buildroot **2020.02.12** (the last LTS with glibc 2.30):

- toolchain: aarch64, Cortex-A35, glibc 2.30, gcc 9.3, C++, wchar, locale;
- WPE WebKit **2.28.4** (`BR2_PACKAGE_WPEWEBKIT_MULTIMEDIA=y`) + WPE Backend FDO;
- Cog **0.4.0** (FDO/Wayland platform);
- Weston **8.0.0** (DRM/GBM, FBDEV fallback backend) + eudev;
- GStreamer 1.x: OGG/Vorbis, WAV, ALSA output;
- Mesa (build-time/fallback, swrast); on the device the launcher substitutes the
  vendor Mali-G31 libraries (`/opt/mali`), with Mesa kept as a fallback;
- DejaVu fonts, BusyBox init and a minimal rootfs.

## Repository layout

```
br2-external/
  external.desc, Config.in, external.mk
  configs/blockstorm_wpe_aarch64_defconfig     # build configuration
  rootfs-overlay/usr/bin/blockstorm-wpe-launch # Weston + Cog launcher inside rootfs
runtime/blockstorm-wpe.sh   # outer launcher (chroot or env mode)
scripts/build.sh            # download Buildroot, apply defconfig, build, package
scripts/package-runtime.sh  # pack output/target into tar.gz + manifest + licenses
.github/workflows/build.yml # free build on ubuntu-24.04-arm
docs/BUILD.md               # detailed build instructions and diagnostics (Russian)
README.ru.md                # Russian README
```

## Quick start (GitHub Actions)

1. Create a **public** GitHub repository and push the contents of this folder
   **to the repository root** (it is self-contained; `.gitignore` already
   excludes `work/ dl/ ccache/ dist/`; the `port/wpe-runtime/` prefix is not
   needed in the repository):

   ```bash
   # from the port/wpe-runtime directory
   git init -b main
   git add .
   git commit -m "Initial WPE runtime build setup"
   git remote add origin https://github.com/<user>/<repo>.git
   git push -u origin main
   ```

2. In repository settings: **Settings → Actions → General → Allow all actions**
   (Actions are usually enabled by default on public repositories). The workflow
   only needs `contents: read` permission.
3. Open **Actions → Build WPE runtime (aarch64, glibc 2.30) → Run workflow**.
   A cold build on 4 vCPU / 16 GB RAM takes roughly **2–4 hours**; the job limit
   is 6 hours. `dl/` and `ccache/` are cached (also after a failed build), so
   subsequent builds are faster.
4. Download the finished archive from the `blockstorm-wpe-runtime-aarch64`
   artifact: `blockstorm-wpe-runtime-aarch64-<date>.tar.gz` + `.sha256`.

> Free and no credit card required: GitHub Actions for public repositories.
> A fallback for long iterations is Oracle Cloud Always Free Ampere A1 (aarch64,
> 200 GB disk; 2026 quotas are 2 OCPU / 12 GB RAM — for WebKit linking `JOBS=2`
> is safer).

## Local configuration check (no full build)

```bash
BUILDROOT_DIR=/tmp/opencode/br-src ./scripts/build.sh --configure-only
bash -n scripts/build.sh scripts/package-runtime.sh runtime/blockstorm-wpe.sh \
  br2-external/rootfs-overlay/usr/bin/blockstorm-wpe-launch
python3 -c "import yaml; yaml.safe_load(open('.github/workflows/build.yml'))"
```

Do **not** run the full build locally — there is not enough RAM or disk space.

## Running on the device (after the build)

```bash
tar -xzf blockstorm-wpe-runtime-aarch64-<date>.tar.gz
cd blockstorm-wpe-runtime-aarch64-<date>
sudo ./blockstorm-wpe.sh 'http://127.0.0.1:8000/?port=1'
```

- With root/`sudo` available (as with PortMaster on ArkOS), the launcher enters
  the rootfs `chroot`, mounts `/dev`, `/proc`, `/sys`, `/tmp`, copies the vendor
  Mali libraries into `rootfs/opt/mali`, and starts `weston` (DRM backend) +
  `cog --platform=fdo`.
- Without root it uses env mode (`LD_LIBRARY_PATH`, `GST_PLUGIN_PATH`,
  `WEBKIT_EXEC_PATH`); this is less reliable because Weston/Cog modules use
  absolute paths, so chroot is the primary path.
- Variables: `BLOCKSTORM_WPE_BACKEND=drm|fbdev|none`,
  `BLOCKSTORM_WPE_URL=...`, `BLOCKSTORM_WPE_COG_ARGS=...`,
  `BLOCKSTORM_WPE_CHROOT=1|0`, and `--check` for `blockstorm-wpe-launch`.
- Logs: `/tmp/blockstorm-wpe-runtime/{weston.log,cog.log}`.

## Known risks (to verify on R36T MAX)

1. **WebGL2**: PixiJS 8 requires WebGL2. WPE WebKit 2.28.4 and Mali-G31 (libmali
   rxp0) may not provide WebGL2 or the required GLES3 context. If WebGL2 is
   unavailable, a newer WPE build against a glibc 2.30 sysroot or a separate
   fallback renderer will be needed.
2. **Input**: there is one built-in `GO-Super Gamepad` (`/dev/input/event2`).
   Check whether WebKit Gamepad API sees it through udev/eudev; otherwise add an
   evdev→Gamepad bridge or gptokeyb2.
3. **Audio**: the GStreamer ALSA sink must use the device `asound.conf`
   (`/roms/tools/PortMaster/libs/asound.conf`: plug→softvol→dmix, 44.1 kHz).
4. **Mali driver**: the vendor `libmali-bifrost-g31-rxp0-wayland-gbm.so` is part
   of the device firmware and is not included in the archive; the launcher
   copies it locally.
5. **Licenses**: the archive collects license texts from build trees; before
   public redistribution, generate full `make legal-info` and a source offer.

## Next steps

- Push the repository to GitHub, start the workflow, download the artifact.
- Verify `weston`/`cog`/Mali/WebGL2/audio on R36T MAX, then integrate the runtime
  and `Blockstorm.sh`/`port.json`/`gameinfo.xml` into the PortMaster port (stage 2).
