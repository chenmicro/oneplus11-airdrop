# AirDrop for OnePlus 11

A KernelSU module that lets the OnePlus 11 send to and receive from Apple devices with AirDrop,
through the Quick Share that is already on the phone.

> [!WARNING]
> **Early version.** It replaces the Wi-Fi driver while the phone runs. Tested on one phone: it starts by
> itself after a restart, and file transfers with a Mac work in both directions. iPhones, large files,
> battery use and a full day of use have not been tested yet. Use it at your own risk.

## What you need

- OnePlus 11 **CPH2449** with system build **17.0.1.200(EX01)**. The module does nothing on any other
  model or build, including after a system update.
- KernelSU, started with the phone (not its "late load" mode). Magisk and APatch are not supported yet.
- A computer, to add the Wi-Fi firmware to the module (see below).

## Install

1. Download the module zip from the latest `Build | Module` run on the Actions page (it needs a GitHub
   login), or [build it](#build).
2. Add the Wi-Fi firmware. It belongs to Samsung and Qualcomm, so it is not in this repository or in
   the zip. This script downloads it from the s23-ultra-tweaks project and checks it:

   ```sh
   tools/add-firmware.sh oneplus11-airdrop-v0.2.0-no-firmware.zip
   ```

   Keep the finished zip to yourself.
3. Install the zip in KernelSU and restart the phone.
4. Unlock the phone and wait about a minute. Wi-Fi disconnects briefly while the driver is replaced.

Tap the module in KernelSU to open its page, with the status, the switches, the log and what
the module depends on.

## Use

- **Receive:** open Quick Share from its Quick Settings tile and let everyone share with you. The phone
  then appears in AirDrop on the Apple device.
- **Send:** set AirDrop on the Apple device to receive from everyone, share a file on the phone with
  Quick Share, and tap the device.

If Apple devices are slow to appear, try a 2.4 GHz Wi-Fi network. On 5 GHz, Quick Share may
disconnect Wi-Fi while AirDrop is in use.

Mosey reads the whole file once before it contacts the other device. For a file of several GB, that
takes some seconds.

## Turn off or remove

Use the "Use AirDrop" switch on the module's page, or remove the module, and restart the phone. The original driver
and firmware come back with every restart, because no partition is ever changed.

If a start does not finish, the module skips the next boot. After two failures it stays off until you
switch it on again. If Wi-Fi crashes while AirDrop is loaded, the module restarts the phone,
the first time with "Faster AirDrop" switched off.

## How it works

AirDrop needs a Wi-Fi mode that the OnePlus 11's firmware does not have. The Galaxy S24 uses the same
family of Wi-Fi chip, and its firmware does. At each boot the module:

1. takes Google's AirDrop component, Mosey, off OnePlus's list of switched-off apps. It is already on
   the phone;
2. after the first unlock, unloads the Wi-Fi driver and loads the Galaxy S24 driver, built for this
   phone's kernel, with the S24 firmware. The phone's own Wi-Fi calibration stays in use;
3. loads `wonder`, Google's driver that gives Mosey access to the Wi-Fi chip;
4. gives Mosey its permissions and sets the four Google Play services settings that connect Quick
   Share to it, and four settings of Mosey itself that make it faster;
5. keeps watching for Wi-Fi crashes, missing permissions and undone settings.

| Folder | Contents |
|---|---|
| `module/` | everything that goes onto the phone. The scripts here are started by KernelSU |
| `module/bin/` | what runs: the background script and the commands of the page |
| `module/lib/` | shared parts: Wi-Fi driver, Play services settings, Mosey settings, and `manager.sh`, the only file that depends on the root manager |
| `module/webroot/` | the module's page |
| `kernel/` | build of the three kernel modules |
| `tools/` | packaging, firmware script, language checks, Play services settings tool |
| `third_party/` | the driver sources, as submodules |

## What it depends on

The model and build number stand for the parts below. A system update can change several of them at
once, so the module only runs on the one build it was tested with.

| Part | Comes from | Why the module needs it |
|---|---|---|
| Kernel 5.15.197 (`g5db9a745ae6b`) | OnePlus system | it only loads a driver whose function checksums match (`kernel/phone.symvers`) |
| Memory layout of `cnss2.ko` and `mhi.ko` | OnePlus system, Qualcomm drivers | `mhifix` frees memory at exact places in them. It checks the layout first |
| Wi-Fi driver, its settings file and folders | OnePlus system, Qualcomm driver | the module covers exactly these files |
| Line that switches Mosey off (`app_v2.xml`) | OnePlus system | the module takes it out of the list |
| Wi-Fi chip, PCI ID 17cb:1107 | the phone, made by Qualcomm | the S24 firmware is made for this chip family |
| Galaxy S24 Wi-Fi driver and `wonder` | this module, from Samsung's, Qualcomm's and Google's source | the driver side of AirDrop |
| Galaxy S24 Wi-Fi firmware | Samsung and Qualcomm, added by you | it has the Wi-Fi mode that AirDrop needs |
| Mosey 1.0.927074190 (27391) | Google app, part of the OnePlus system | it does the AirDrop part |
| Four Mosey settings | the Mosey app | they make AirDrop faster, see below |
| Four Play services settings | Google Play services, which updates by itself | they connect Quick Share to Mosey |
| Starting the scripts and showing the page | KernelSU | it runs the module |

The module's page lists what can be read on the phone, with its value, and marks what does not match.

### Settings

All of them are switched off, or missing, until the module sets them.

| Setting | Belongs to | What it does |
|---|---|---|
| `45704091` | Play services, Quick Share | lets other sharing apps take part |
| `45723015` | Play services, Quick Share | accepts Mosey as one of them |
| `sharing_package_whitelist_check_bypass` | Play services, Quick Share | skips the check of who made the app |
| `45645310` | Play services, core | allows the messages about a transfer |
| `45767349` | Mosey | passes the three settings below on to Mosey's service |
| `45768303` | Mosey | joins small packets into larger ones |
| `45768304` | Mosey, for the Wi-Fi firmware | lets the chip bundle packets |
| `45768306` | Mosey, for the Wi-Fi firmware | lets the chip choose the speed |

The Mosey settings are the "Faster AirDrop" switch, which is on by default. Without them AirDrop sends at
one fixed, slow speed. Measured in single test runs with a Mac:

| Direction | Off | On |
|---|---|---|
| Phone to Mac | 11 MB/s | 16 MB/s |
| Mac to phone | 5 MB/s | 11 MB/s |

The switch works without a restart. If AirDrop is in use, the change waits until its link closes. If Mosey
has another version, or Wi-Fi crashes, only this feature is switched off. While it is on, Mosey uses its
built-in values for all its other settings.

The names of the Play services settings come from the s23-ultra-tweaks project. The Mosey settings were
found in the Mosey app itself.

Other OnePlus 11 models and builds are untested. To support one, compare all of these parts first, then
build with its own `kernel/phone.symvers` and `kernel/config`, check the positions in `mhifix.c`, and
change the values in `module/lib/common.sh`.

## Build

On x86_64 Linux with about 12 GB of free space, 16 GB of memory and an Android NDK:

```sh
kernel/build.sh fetch work out
kernel/build.sh build work out
tools/opflags/build.sh /path/to/android-ndk out/opflags
tools/build-module.sh out dist/oneplus11-airdrop.zip
```

The submodules do not need to be checked out: the script downloads only the folders it needs, at the
commits they point to. GitHub runs the same steps in `Build | Module`. `tools/check.sh` runs the
language checks.

## Credits

### Code used here

- [dtechterminal/s23-ultra-tweaks](https://github.com/dtechterminal/s23-ultra-tweaks): the method, on
  the Galaxy S23 Ultra. Our `wonder` changes for kernel 5.15, driver adaptation and Play services
  settings come from it. GPL-2.0.
- [cui0v0/MiAirDrop-5.15](https://github.com/cui0v0/MiAirDrop-5.15): the same method on the Xiaomi 13
  Ultra. `mhifix` is adapted from its kernel code.
- Samsung's Galaxy S24 Ultra source, with Qualcomm's Wi-Fi driver and Google's `wonder`, from the copy
  in [bushman74/SM-S928B-Kernel](https://github.com/bushman74/SM-S928B-Kernel).
- OnePlus's [kernel](https://github.com/OnePlusOSS/android_kernel_oneplus_sm8550) and
  [module](https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8550) source.
- [SQLite](https://www.sqlite.org), in the settings tool. Public domain.

### Projects we learned from

- [Weverses/OPAirDrop](https://github.com/Weverses/OPAirDrop) (OnePlus 13) and its
  [OnePlus 13T port](https://github.com/onlymykazari/OPAirDrop-13T): starting at boot, waiting for the
  first unlock, limited retries.
- [ggchen175-lgtm/-OnePlus-AirDrop-Bridge](https://github.com/ggchen175-lgtm/-OnePlus-AirDrop-Bridge)
  and [FeelLiao/mosey-bada](https://github.com/FeelLiao/mosey-bada) (OnePlus 15).
- [nullhorizon243/QuickShare-AirDrop-PMA110](https://github.com/nullhorizon243/QuickShare-AirDrop-PMA110)
  (OPPO Find X9 Ultra).
- [Anton7444/MT6991-Airdrop](https://github.com/Anton7444/MT6991-Airdrop) (OnePlus Pad 2).
- [leofungwai/oneplus13-mosey-research](https://github.com/leofungwai/oneplus13-mosey-research).
- [Th0rgal/qualcomm-airdrop](https://github.com/Th0rgal/qualcomm-airdrop) and its
  [Galaxy S23 port](https://github.com/dhirendrabhatta29-lab/s23-qualcomm-airdrop): AirDrop on the
  original firmware.
- [ha0xin/houji-airdrop](https://github.com/ha0xin/houji-airdrop) (Xiaomi 14),
  [ColdLemonTea/MiAirDrop-6.6](https://github.com/ColdLemonTea/MiAirDrop-6.6) and
  [wxxsfxyzm/MiAirDrop](https://github.com/wxxsfxyzm/MiAirDrop).
- [thelok1s/mosey-extended](https://github.com/thelok1s/mosey-extended) and
  [longnguyen5512/mosey-p8a](https://github.com/longnguyen5512/mosey-p8a) (older Pixels).
- [TEESimulator](https://github.com/JingMatrix/TEESimulator),
  [Zygisk Next](https://github.com/Dr-TSNG/ZygiskNext), [bindhosts](https://github.com/bindhosts/bindhosts)
  and [PlayIntegrityFork](https://github.com/osm0sis/PlayIntegrityFork): how a module is laid out for
  different root managers.
- [seemoo-lab/owl](https://github.com/seemoo-lab/owl): research on AWDL, the Wi-Fi protocol behind
  AirDrop.

## License

GPL-2.0, see [LICENSE](LICENSE). The submodules keep their own licenses.

This project is not affiliated with Apple, Google, OnePlus, Qualcomm, Samsung or Xiaomi. AirDrop is a
trademark of Apple Inc.
