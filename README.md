# Dell XPS 13 9345 (Snapdragon X Elite) — Linux 0W Hibernation

Complete kernel patch, `.config`, and userspace configuration to enable **0W cold-boot hibernation (`suspend-to-disk`)** on the **Dell XPS 13 9345** (`x1e80100`, ARM64, tested on Ubuntu 26.04 with Linux `7.0.14`).

After full power-off (`0 W`) and cold-boot resume, the GNOME Wayland desktop unlocks with all hardware working:
- **Display & Adreno GPU** (`msm`, DPU, GMU)
- **Wi-Fi 7** (`WCN7850` / `ath12k_wifi7_pci`)
- **Bluetooth** (`WCN7850` / GENI UART14)
- **Battery & Power Telemetry** (`ADSP` / `qcom-battmgr` + fast ~4s shutdown)
- **Dell Embedded Controller** (`dell-xps-ec`: capacitive touch function row, keyboard backlight, fans) & USB-C
- **Internal Speakers & Microphones** (`LPASS` / `Q6APM` / `Q6PRM` / `SoundWire` / 4x `WSA8845`)

---

## Repository Structure

```text
xps13-9345-linux-hibernation/
├── README.md
├── KERNEL_UPGRADE_GUIDE.md              # Step-by-step guide for porting to newer kernels (7.1+)
├── build-hibernation.sh                 # Kernel + DTB + dracut initramfs + GRUB build/install script
├── patches/
│   └── xps9345-hibernation.patch        # Unified 24-file kernel patch
├── config/
│   └── config-7.0.14-hibernation        # Tested ARM64 kernel .config
└── system-configs/
    ├── etc/
    │   ├── dracut.conf.d/
    │   │   ├── 10-hostonly.conf
    │   │   ├── omit-remoteproc.conf
    │   │   ├── qcom-firmware.conf
    │   │   └── resume.conf
    │   ├── flash-kernel/db              # Keeps Ubuntu flash-kernel from failing on custom kernels
    │   ├── systemd/
    │   │   ├── logind.conf.d/
    │   │   │   └── 99-hibernate.conf    # Optional: lid close on battery -> hibernate
    │   │   └── system/
    │   │       ├── systemd-hibernate.service.d/
    │   │       │   └── override.conf    # Disables user-session freezer deadlock on Wayland/PipeWire
    │   │       └── systemd-suspend.service.d/
    │   │           └── override.conf    # Optional: makes GNOME "Suspend" button hibernate
    └── usr/lib/systemd/system-sleep/
        └── x1e-powersave.sh             # Pre/post hibernate hook (ASPM, USB/CCI/Wi-Fi bind, BT rfkill)
```

---

## What the Kernel Patch Fixes

| Subsystem | Patched File(s) | Purpose |
| :--- | :--- | :--- |
| **ARM64 Cache Coherency** | `arch/arm64/kernel/hibernate-asm.S` | Uses `dc civac` instead of `dc cvau` so restored pages flush to DRAM (PoC) for non-coherent DMA (Adreno GPU, DPU, USB). |
| **NVMe Swap Flush** | `kernel/power/swap.c` | Flushes block device caches before power-off so NVMe volatile write caches don't lose the hibernation signature. |
| **GICv3 & MSI LPI Tables** | `arch/arm64/boot/dts/qcom/x1e80100-dell-xps13-9345.dts`<br>`drivers/irqchip/irq-gic-v3-its.c`<br>`drivers/irqchip/irq-gic-v3.c` | Reserves `2 MB` at `0x890000000` (`gic-lpi-tables@890000000`) so ITS LPI tables match across boot and resumed kernels, and restores GICv3 state. |
| **Dell XPS 9345 EC** | `drivers/platform/arm64/dell-xps-ec.c`<br>`drivers/platform/arm64/Makefile`<br>`arch/arm64/boot/dts/qcom/x1e80100-dell-xps13-9345.dts` | Driver + I2C5 `@0x3b` DT node for Dell's ARM64 Embedded Controller (touch function row, keyboard backlight, fans, clean `.shutdown`). |
| **Camera CCI NoC Guard** | `drivers/i2c/busses/i2c-qcom-cci.c` | Skips `cci_resume` MMIO when runtime-suspended to avoid NoC reset on unpowered `titan_top_gdsc`. |
| **RPMh PMIC Rails** | `include/linux/hib_restore_notify.h`<br>`kernel/power/hibernate.c`<br>`drivers/regulator/qcom-rpmh-regulator.c` | Pre-DPM notifier that re-votes active SMPS/BOB/LDO rails (`vreg_l15b_1p8`, `vreg_l12b_1p2`) in RPMh hardware before PCIe/SoundWire resume. |
| **Wi-Fi 7 (`WCN7850`)** | `drivers/pci/controller/dwc/pcie-qcom.c`<br>`drivers/power/sequencing/pwrseq-qcom-wcn.c` | Adds `.freeze_noirq`/`.restore_noirq`, handles `pcie->pci->suspended` inside `resume_noirq`, and restores WCN GPIO output direction. |
| **Bluetooth (`WCN7850`)** | `drivers/tty/serial/qcom_geni_serial.c` | Clears `port->setup` across `.freeze`/`.restore` so GENI UART14 re-initializes FIFO/DMA after 0W power-off. |
| **Battery & ADSP** | `drivers/soc/qcom/smp2p.c`<br>`drivers/remoteproc/qcom_q6v5_pas.c` | Resyncs SMP2P state against UEFI's zeroed SMEM and triggers clean post-hibernation ADSP restart (`qcom-battmgr` + audio DSP). |
| **SPMI PMIC & Thermal IRQs** | `drivers/spmi/spmi-pmic-arb.c`<br>`drivers/thermal/qcom/qcom-spmi-temp-alarm.c` | Restores SPMI IRQ trigger types (`QPNPINT_REG_SET_TYPE`) in `.restore_noirq` and re-initializes PMIC `temp-alarm` thresholds in `.restore` (prevents 3,500 Hz `temp-alarm` IRQ storm after 0W cold boot). |
| **Audio (`LPASS` / `WSA8845`)** | `drivers/soc/qcom/apr.c`<br>`sound/soc/qcom/qdsp6/q6dsp-lpass-clocks.c`, `.h`, `q6prm-clocks.c`<br>`drivers/pinctrl/qcom/pinctrl-lpass-lpi.c`<br>`drivers/soundwire/qcom.c`<br>`sound/soc/codecs/lpass-wsa-macro.c`, `wsa884x.c` | Sets `adev->svc.callback` before `apr` probe, keeps `q6dsp` clocks persistent, restores 23 LPI pins + `WSA8845` reset lines, pulses WSA SWR reset, and defers SoundWire slave re-enumeration until `RPM_ACTIVE`. |

---

## Installation Guide (Ubuntu 26.04 ARM64)

### 1. Install Build Dependencies & Extract Kernel Source
```bash
sudo apt update
sudo apt install -y linux-source build-essential bc bison flex libssl-dev libelf-dev dwarves dracut

mkdir -p ~/kernel-workspace
tar -xjf /usr/src/linux-source-*.tar.bz2 -C ~/kernel-workspace
cd ~/kernel-workspace/linux-source-*
```
*(Note: If you have multiple `linux-source-*.tar.bz2` archives in `/usr/src/`, replace `*` with the specific version you want to build.)*

### 2. Apply the Patch & Copy Kernel Config
```bash
patch --dry-run -p1 < /path/to/xps13-9345-linux-hibernation/patches/xps9345-hibernation.patch
patch -p1 < /path/to/xps13-9345-linux-hibernation/patches/xps9345-hibernation.patch

cp /path/to/xps13-9345-linux-hibernation/config/config-7.0.14-hibernation .config
make ARCH=arm64 olddefconfig
```

### 3. Install System Configs
```bash
cd /path/to/xps13-9345-linux-hibernation

# Required: dracut, flash-kernel override, Wayland freezer override, and sleep hook
sudo cp system-configs/etc/dracut.conf.d/*.conf /etc/dracut.conf.d/
sudo cp system-configs/etc/flash-kernel/db /etc/flash-kernel/db
sudo mkdir -p /etc/systemd/system/systemd-hibernate.service.d
sudo cp system-configs/etc/systemd/system/systemd-hibernate.service.d/override.conf /etc/systemd/system/systemd-hibernate.service.d/
sudo install -m 0755 system-configs/usr/lib/systemd/system-sleep/x1e-powersave.sh /usr/lib/systemd/system-sleep/x1e-powersave.sh

# Optional: make GNOME "Suspend" button & battery lid-close trigger 0W Hibernate
# (Recommended on Snapdragon X Elite because PMIC RTC wakealarm is owned by ADSP,
#  so timer-based suspend-then-hibernate cannot wake from s2idle.)
sudo mkdir -p /etc/systemd/system/systemd-suspend.service.d /etc/systemd/logind.conf.d
sudo cp system-configs/etc/systemd/system/systemd-suspend.service.d/override.conf /etc/systemd/system/systemd-suspend.service.d/
sudo cp system-configs/etc/systemd/logind.conf.d/99-hibernate.conf /etc/systemd/logind.conf.d/

sudo systemctl daemon-reload
```

### 4. Configure Swap & GRUB `resume=` Parameters
Hibernation requires a swap file (or swap partition) large enough to hold compressed RAM (e.g. `16G`–`32G` on a 16–32 GB laptop):

1. If you don't already have `/swap.img`, create one:
   ```bash
   sudo fallocate -l 24G /swap.img
   sudo chmod 600 /swap.img
   sudo mkswap /swap.img
   sudo swapon /swap.img
   ```
   Make sure `/swap.img none swap sw 0 0` is in `/etc/fstab`.

2. Find your root partition and physical swap file offset:
   ```bash
   ROOT_DEV=$(findmnt -no SOURCE /)
   SWAP_OFFSET=$(sudo filefrag -v /swap.img | awk '$1=="0:" {print $4}' | tr -d '.')
   echo "resume=$ROOT_DEV resume_offset=$SWAP_OFFSET"
   ```

3. Create `/etc/default/grub.d/resume.cfg` using **your** values:
   ```bash
   sudo tee /etc/default/grub.d/resume.cfg >/dev/null <<EOF
   GRUB_CMDLINE_LINUX="\${GRUB_CMDLINE_LINUX} resume=${ROOT_DEV} resume_offset=${SWAP_OFFSET} hibernate.compressor=lzo deferred_probe_timeout=60 sbsa_gwdt.timeout=120 regulator_ignore_unused"
   EOF
   ```

### 5. Build & Install the Kernel
```bash
cd ~/kernel-workspace/linux-source-*
NEW_KVER=$(make -s ARCH=arm64 kernelrelease)
sudo KDIR="$PWD" KVER="$NEW_KVER" /path/to/xps13-9345-linux-hibernation/build-hibernation.sh
sudo reboot
```

### 6. Verify After Reboot
1. Confirm your custom kernel and reserved GIC LPI table are active:
   ```bash
   uname -r
   dmesg | grep -i gic-lpi
   ```
2. Test 0W hibernation:
   ```bash
   sudo systemctl hibernate
   ```
   Wait for the power LED to turn completely off (`0 W`), press the power button, and verify Display, Wi-Fi, Bluetooth, Battery %, Dell touchbar/backlight, and Internal Speakers.

---

## Porting to Newer Kernels
See [KERNEL_UPGRADE_GUIDE.md](KERNEL_UPGRADE_GUIDE.md) for upgrading to future kernel releases (`7.1+`) and keeping your custom DTB intact across `apt upgrade`.
