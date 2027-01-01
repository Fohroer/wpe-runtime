# Сборка WPE-рантайма Blockstorm

## Почему Buildroot 2020.02.12

Устройство: AISLPC R36T MAX, RK3326 (4×Cortex-A35), aarch64, Ubuntu 19.10,
**glibc 2.30**, 720×720, ~895 МБ RAM (без swap), Mali-G31, без X11/Wayland.
Buildroot 2020.02.x — последний LTS с glibc 2.30 и при этом содержит:
WPE WebKit 2.28.4, Cog 0.4.0, WPE Backend FDO 1.6.1, Weston 8.0.0,
GStreamer 1.x, eudev, Mesa 19.x. Более новые Buildroot используют glibc 2.36+
и бинарники не запустятся на устройстве без пересборки под старый sysroot.

## Локальная среда

Полная сборка WebKit требует ориентировочно 12–16 ГБ диска и 8+ ГБ RAM
(линковка — чем больше, тем лучше). На текущем PC-хосте (2 ядра, 3.8 ГБ RAM,
свободно ~1.5 ГБ) возможна только проверка конфигурации:

```bash
BUILDROOT_DIR=/tmp/opencode/br-src ./scripts/build.sh --configure-only
# .config появится в ./work/output/.config
```

`--configure-only` скачивает Buildroot (если `BUILDROOT_DIR` не задан),
применяет `blockstorm_wpe_aarch64_defconfig` и выходит.

## GitHub Actions (бесплатно)

Workflow `.github/workflows/build.yml`:

- `runs-on: ubuntu-24.04-arm` — нативный ARM64-раннер, бесплатный для
  публичных репозиториев (4 vCPU, 16 ГБ RAM);
- шаг очистки диска удаляет Android/.NET/GHC/Swift и неиспользуемые
  Docker-образы;
- сборка идёт в `ubuntu:20.04` (старые host-инструменты, чтобы не ловить
  несовместимость Buildroot 2020.02 с GCC 13/make 4.3/Python 3.12 Ubuntu 24.04);
- кэшируются `dl/` (исходники) и `ccache/` в корне репозитория; явные шаги
  `actions/cache/save` с `if: always()` сохраняют их даже после падения сборки;
- `scripts/build.sh` перед сборкой применяет
  `patches/buildroot-2020.02.12-host-python-system-libffi.patch`: в Buildroot
  2020.02.12 host-python 2.7 несёт старый libffi, который не собирается на
  aarch64-хосте (`AARCH64_FFI_WITH_V_BIT`/`AARCH64_CALL_CONTEXT_SIZE`). Патч
  переключает host-python на пакет `host-libffi` (бэкпорт коммита Buildroot
  `b31f7bc9587170855cd99769db87a5fb32b6724b`, как уже сделано для host-python3);
- `timeout-minutes: 360` (лимит GitHub — 6 часов);
- на выходе artifact `blockstorm-wpe-runtime-aarch64` с `*.tar.gz` и `.sha256`.

Запуск: push в публичный репозиторий → Actions → **Build WPE runtime** →
**Run workflow**. Для тега `runtime-*` сборка также запускается автоматически.
Холодная сборка ориентировочно 2–4 часа, тёплая — заметно быстрее.

### Если упало по времени/памяти

- Уменьшить `JOBS` (например, 3) и/или использовать `BR2_JLEVEL`; на 16 ГБ
  линковка WebKit обычно проходит с `-j4`.
- Перенести сборку на Oracle Cloud Always Free Ampere A1 (aarch64, 200 ГБ
  диска); внутри Ubuntu 20.04 запустить `JOBS=2 ./scripts/build.sh` и держать
  `work/`, `dl/`, `ccache/` между запусками.
- Отключить `BR2_CCACHE` при нехватке диска (ценой более долгих пересборок).

## Что именно собирает defconfig

`br2-external/configs/blockstorm_wpe_aarch64_defconfig`:

| Компонент | Опции |
|---|---|
| Архитектура | `BR2_aarch64`, `BR2_cortex_a35`, headers 4.4 |
| Тулчейн | internal glibc 2.30, gcc 9.x, C++, wchar, locale |
| Init/dev | BusyBox, eudev (без hwdb) |
| Шрифты | DejaVu |
| Mesa | swrast, EGL+GLES, без GLX/LLVM |
| Weston | DRM (`DEFAULT_DRM`, `WESTON_DRM`) + `WESTON_FBDEV` |
| WPE | `WPEWEBKIT`, `WPEWEBKIT_MULTIMEDIA`, без sandbox/WebDriver/GStreamer-GL |
| Cog | `COG`, `COG_PROGRAMS_HOME_URI=""` |
| GStreamer | tools, base OGG/Vorbis, good autodetect/wavparse + ALSA/convert из multimedia |
| Прочее | ccache с basedir, rootfs overlay с launcher |

## Переменные `scripts/build.sh`

| Переменная | Назначение |
|---|---|
| `BUILDROOT_VERSION` | версия, по умолчанию `2020.02.12` |
| `BUILDROOT_DIR` | готовый распакованный Buildroot (пропускает скачивание) |
| `BUILDROOT_TARBALL` / `BUILDROOT_SHA256` | свой архив и его хеш |
| `JOBS` | число параллельных job'ов (`nproc` по умолчанию) |
| `BUILD_DIR` | `./work` (там `output/`) |
| `DL_DIR`, `CCACHE_DIR`, `DIST_DIR` | `./dl`, `./ccache`, `./dist` |
| `RUNTIME_VERSION` | метка в имени архива (по умолчанию дата UTC) |

Известный sha256 официального тарбола `buildroot-2020.02.12.tar.gz`:
`c2fedeaa0ab7a758aa8d6bd62aefd22af37d566fa03926fcb11ab7789888a34a`.
Основной URL — GitHub-архив тега (`c2fedeaa…`); если он недоступен, скрипт берёт релизный тарбол `buildroot.org` (его хеш проверяется только при явном `BUILDROOT_SHA256`)
(у него другой sha256; проверка официального хеша тогда пропускается).

## Устройство архива

```
blockstorm-wpe-runtime-aarch64-<версия>/
  blockstorm-wpe.sh      # внешний launcher
  manifest.txt           # версия, дата, компоненты
  licenses/              # тексты лицензий из build-деревьев + README
  rootfs/                # Buildroot target: /usr/bin/cog, weston, libs, ...
```

`scripts/package-runtime.sh` проверяет наличие `rootfs/usr/bin/{cog,weston}`,
копирует overlay, собирает лицензии и пишет `.sha256` рядом с архивом.

## Запуск и отладка на R36T MAX

```bash
tar -xzf blockstorm-wpe-runtime-aarch64-<версия>.tar.gz
cd blockstorm-wpe-runtime-aarch64-<версия>
sudo ./blockstorm-wpe.sh --check   # проверит rootfs/weston/cog/mali
sudo ./blockstorm-wpe.sh 'http://127.0.0.1:8000/?port=1'
```

В chroot-режиме:

- монтируются `/dev`, `/dev/shm`, `/proc`, `/sys`, `/tmp`;
- vendor Mali копируется из `/usr/local/lib/aarch64-linux-gnu` (и запасных
  путей) в `rootfs/opt/mali`; в chroot он идёт первым в `LD_LIBRARY_PATH`;
- при необходимости стартует `udevd`, затем `weston` с `drm-backend.so` и
  `kiosk-shell.so`, затем `cog --platform=fdo`;
- логи: `/tmp/blockstorm-wpe-runtime/weston.log`, `cog.log`, `weston.out`;
- завершение cog/Weston гасит дочерние процессы и размонтирует каталоги.

Если DRM-бэкенд не стартует (занят EmulationStation, нет прав и т.п.):
`BLOCKSTORM_WPE_BACKEND=fbdev sudo -E ./blockstorm-wpe.sh ...`.
Если Wayland-композитор уже запущен:
`BLOCKSTORM_WPE_BACKEND=none WAYLAND_DISPLAY=wayland-0 sudo -E ./blockstorm-wpe.sh ...`.

Env-режим (`BLOCKSTORM_WPE_CHROOT=0`) полезен для быстрой проверки без root, но
может не найти модули Cog/Weston по абсолютным путям `/usr/lib/...`; для
устройства основной путь — chroot.

## Проверочный чек-лист на устройстве

1. `weston.log`: DRM backend, libinput, Mali/GBM без ошибок.
2. `cog.log`: страница загрузилась, нет ошибок WebKit.
3. В игре: WebGL2-контекст PixiJS (или ошибка — тогда нужен новый WPE/fallback),
   звук (ogg/wav через ALSA), геймпад `GO-Super Gamepad`, полный экран 720×720.
4. Память: `free -m` под нагрузкой, отсутствие OOM; при нехватке — ещё урезать
   погоду/эффекты порт-патчами (веб-версию не трогать — правки только в
   `port/patches/*.patch`).
