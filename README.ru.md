# Blockstorm WPE runtime (aarch64, glibc 2.30)

[English README](README.md)

Отдельный репозиторий/каталог для сборки WPE-рантайма под **AISLPC R36T MAX**
(RK3326, Cortex-A35, 720×720, Ubuntu 19.10 / glibc 2.30, Mali-G31, без X11/Wayland).
Сборка идёт на бесплатном GitHub Actions ARM64-раннере (`ubuntu-24.04-arm`,
публичный репозиторий) в контейнере `ubuntu:20.04`, потому что локальный хост
(2 ядра, ~4 ГБ RAM, ~1.5 ГБ свободного диска) для WebKit не подходит.

## Что собирается

Buildroot **2020.02.12** (последний LTS с glibc 2.30):

- тулчейн: aarch64, Cortex-A35, glibc 2.30, gcc 9.3, C++, wchar, locale;
- WPE WebKit **2.28.4** (`BR2_PACKAGE_WPEWEBKIT_MULTIMEDIA=y`) + WPE Backend FDO;
- Cog **0.4.0** (FDO/Wayland платформа);
- Weston **8.0.0** (DRM/GBM, FBDEV как запасной backend) + eudev;
- GStreamer 1.x: OGG/Vorbis, WAV, ALSA-вывод;
- Mesa (сборка/fallback, swrast); на устройстве launcher подставляет vendor
  Mali-G31 (`/opt/mali`), Mesa остаётся запасным вариантом;
- DejaVu-шрифты, BusyBox-инита и минимальный rootfs.

## Структура

```
br2-external/
  external.desc, Config.in, external.mk
  configs/blockstorm_wpe_aarch64_defconfig   # конфиг сборки
  rootfs-overlay/usr/bin/blockstorm-wpe-launch # запуск Weston + Cog внутри rootfs
runtime/blockstorm-wpe.sh   # внешний launcher (chroot либо env-режим)
scripts/build.sh            # скачать Buildroot, применить defconfig, собрать, упаковать
scripts/package-runtime.sh  # упаковать output/target в tar.gz + manifest + лицензии
.github/workflows/build.yml # бесплатная сборка на ubuntu-24.04-arm
docs/BUILD.md               # подробная инструкция и диагностика
```

## Быстрый старт (GitHub Actions)

1. Создать **публичный** репозиторий на GitHub и залить туда содержимое этого
   каталога **в корень репозитория** (он самодостаточен, `.gitignore` уже
   исключает `work/ dl/ ccache/ dist/`; папка `port/wpe-runtime/` в репозитории
   не нужна):

   ```bash
   # находясь в каталоге port/wpe-runtime
   git init -b main
   git add .
   git commit -m "Initial WPE runtime build setup"
   git remote add origin https://github.com/<user>/<repo>.git
   git push -u origin main
   ```

2. В настройках репозитория: **Settings → Actions → General → Allow all actions**
   (для публичного репозитория Actions обычно включены сразу). Права workflow —
   только `contents: read`.
3. Вкладка **Actions → Build WPE runtime (aarch64, glibc 2.30) → Run workflow**.
   Холодная сборка на 4 vCPU/16 ГБ RAM: ориентировочно **2–4 часа**, лимит job —
   6 часов. Кэшируются `dl/` и `ccache/` (в том числе после упавшей сборки);
   повторные сборки быстрее.
4. Готовый архив скачивается из артефакта `blockstorm-wpe-runtime-aarch64`:
   `blockstorm-wpe-runtime-aarch64-<дата>.tar.gz` + `.sha256`.

> Бесплатно и без карты: GitHub Actions для публичных репозиториев. Запасной
> вариант для долгих итераций — Oracle Cloud Always Free Ampere A1 (aarch64,
> 200 ГБ диска; квоты 2026 года — 2 OCPU/12 ГБ RAM, для линковки WebKit лучше
> `JOBS=2`).

## Локальная проверка конфигурации (без полной сборки)

```bash
BUILDROOT_DIR=/tmp/opencode/br-src ./scripts/build.sh --configure-only
bash -n scripts/build.sh scripts/package-runtime.sh runtime/blockstorm-wpe.sh \
  br2-external/rootfs-overlay/usr/bin/blockstorm-wpe-launch
python3 -c "import yaml; yaml.safe_load(open('.github/workflows/build.yml'))"
```

Полная сборка локально **не запускается** — не хватает RAM и диска.

## Запуск на устройстве (после сборки)

```bash
tar -xzf blockstorm-wpe-runtime-aarch64-<дата>.tar.gz
cd blockstorm-wpe-runtime-aarch64-<дата>
sudo ./blockstorm-wpe.sh 'http://127.0.0.1:8000/?port=1'
```

- При наличии root/`sudo` (как в PortMaster на ArkOS) launcher входит в `chroot`
  rootfs, монтирует `/dev`, `/proc`, `/sys`, `/tmp`, копирует vendor Mali в
  `rootfs/opt/mali` и запускает `weston` (DRM backend) + `cog --platform=fdo`.
- Без root — env-режим (`LD_LIBRARY_PATH`, `GST_PLUGIN_PATH`, `WEBKIT_EXEC_PATH`);
  он менее надёжен из-за абсолютных путей модулей Weston/Cog, поэтому основной
  путь — chroot.
- Переменные: `BLOCKSTORM_WPE_BACKEND=drm|fbdev|none`,
  `BLOCKSTORM_WPE_URL=...`, `BLOCKSTORM_WPE_COG_ARGS=...`,
  `BLOCKSTORM_WPE_CHROOT=1|0`, `--check` у `blockstorm-wpe-launch`.
- Логи: `/tmp/blockstorm-wpe-runtime/{weston.log,cog.log}`.

## Известные риски (проверить на R36T MAX)

1. **WebGL2**: PixiJS 8 требует WebGL2. WPE WebKit 2.28.4 и Mali-G31 (libmali
   rxp0) могут не дать WebGL2/нужный GLES3-контекст. Если WebGL2 недоступен,
   понадобится более новый WPE (сборка под glibc 2.30 sysroot) или отдельный
   fallback-рендер.
2. **Ввод**: один встроенный `GO-Super Gamepad` (`/dev/input/event2`). Нужно
   проверить, видит ли WebKit Gamepad API через udev/eudev; иначе добавить
   evdev→Gamepad-мост или gptokeyb2.
3. **Звук**: GStreamer ALSA sink должен использовать `asound.conf` устройства
   (`/roms/tools/PortMaster/libs/asound.conf`: plug→softvol→dmix, 44.1 кГц).
4. **Драйвер Mali**: vendor `libmali-bifrost-g31-rxp0-wayland-gbm.so` — часть
   прошивки устройства, в архив не входит; launcher копирует его на месте.
5. **Лицензии**: в архиве собираются тексты из build-деревьев; перед публичной
   раздачей нужно сформировать полный `make legal-info` и source-offer.

## Следующие шаги

- Залить репозиторий на GitHub, запустить workflow, скачать артефакт.
- Проверить `weston`/`cog`/Mali/WebGL2/звук на R36T MAX, затем встроить runtime
  и `Blockstorm.sh`/`port.json`/`gameinfo.xml` в PortMaster-порт (этап 2).
