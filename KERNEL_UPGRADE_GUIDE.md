# Dell XPS 13 9345 (Snapdragon X Elite) — Custom Hibernation Kernel Upgrade Guide

This guide explains everything saved in `/home/minaro/kernel-workspace/` and how to port your **0W cold-boot hibernation + Dell EC + Audio/Wi-Fi/Bluetooth/Battery** patches to any newer Linux kernel (`7.0.x`, `7.1`, `7.2+`).

---

## 1. Saved Files in `/home/minaro/kernel-workspace/`

| File | Purpose |
| :--- | :--- |
| `xps9345-hibernation.patch` | Complete, unified `patch -p1` / `git apply` patch containing all 24 modified/added kernel source files (cleanly stripped of temporary debug code). |
| `config-7.0.14-hibernation` | Working ARM64 kernel `.config` (`CONFIG_HIBERNATION=y`, LZO swap compression, Qualcomm X1E80100 drivers). |
| `build-hibernation.sh` | Automated build + install script (builds `Image`, `modules`, and `x1e80100-dell-xps13-9345.dtb`, installs modules, syncs DTB to `/boot` and `/etc/flash-kernel/dtbs/`, builds `--hostonly` `dracut` initrd, and runs `update-grub`). |

### Host-Level Hibernation Configs (Already Installed — Persist Across Kernel Upgrades)
You do **not** need to recreate these when upgrading your kernel; they live in `/etc` and `/usr` and work automatically with any new `-hibernation` kernel:
- `/etc/default/grub.d/resume.cfg` — Kernel boot args (`resume=/dev/nvme0n1p2 resume_offset=124409856 hibernate.compressor=lzo`). *(Only re-check `sudo filefrag -v /swap.img | head` if you ever delete and recreate `/swap.img`.)*
- `/etc/dracut.conf.d/resume.conf`, `10-hostonly.conf`, `qcom-firmware.conf`, `omit-remoteproc.conf` — Ensures `dracut` includes the `resume` module + Adreno GPU firmware in hostonly mode while deferring `adsp`/`ath12k` to rootfs.
- `/usr/lib/systemd/system-sleep/x1e-powersave.sh` — Pre/post sleep hook managing PCIe ASPM, USB/CCI/Wi-Fi rebinding, and sequenced Bluetooth `rfkill` unblock.
- `/etc/systemd/system/systemd-hibernate.service.d/override.conf` — Sets `SYSTEMD_SLEEP_FREEZE_USER_SESSIONS=false` so kernel task freezing handles Wayland/PipeWire cleanly without deadlocking.
- `/etc/flash-kernel/db` — Overrides `Kernel-Flavors: generic` for `Dell XPS 13 9345` so Ubuntu's `flash-kernel` package trigger only queries dpkg-managed `-generic` kernels and never errors out on source-built `-hibernation` kernels during `apt upgrade`.

---

## 2. Routine `apt upgrade` vs. Upgrading Your Custom Kernel

### Routine `sudo apt update && sudo apt upgrade`
- **Completely safe to run anytime.** Your custom kernel (`7.0.14-hibernation`), `/etc/flash-kernel/dtbs/x1e80100-dell-xps13-9345.dtb`, and `dracut` hostonly settings are all configured so `apt` will not break hibernation.
- **One thing to watch:** GRUB boots the highest version number first (`GRUB_DEFAULT=0`). As long as Ubuntu's stock kernel is `7.0.0-xx-generic`, `7.0.14-hibernation` sorts higher and boots automatically. If Ubuntu upgrades to `7.1.0-xx-generic` before you build a `7.1.x-hibernation` kernel, either pick `7.0.14-hibernation` under **"Advanced options for Ubuntu"** in GRUB or build a new `7.1.x-hibernation` kernel using the steps below.

---

## 3. Step-by-Step: Upgrading to a Newer Kernel Version

Suppose Ubuntu releases a newer `linux-source` package (for example `linux-source-7.1.0`, or an updated `/usr/src/linux-source-*.tar.bz2`), or you clone a mainline/Qualcomm Linux git tree.

### Step 1 — Extract the New Kernel Source
```bash
sudo apt update
sudo apt install -y linux-source build-essential bc bison flex libssl-dev libelf-dev dwarves dracut

mkdir -p ~/kernel-workspace/new-kernel
tar -xjf /usr/src/linux-source-*.tar.bz2 -C ~/kernel-workspace/new-kernel
cd ~/kernel-workspace/new-kernel/linux-source-*
```

### Step 2 — Test & Apply `xps9345-hibernation.patch`
First run a **dry-run** to see if every file applies cleanly:
```bash
patch --dry-run -p1 < ~/kernel-workspace/xps9345-hibernation.patch
```
- **If every file says `checking file ...` with no errors:** apply it for real:
  ```bash
  patch -p1 < ~/kernel-workspace/xps9345-hibernation.patch
  ```
- **If 1–2 files report `FAILED` on a newer kernel (e.g. `7.2+`):**
  Run `patch -p1 --reject-format=unified < ~/kernel-workspace/xps9345-hibernation.patch`.
  - Check any `.rej` file (`find . -name '*.rej'`).
  - Often a hunk fails simply because **upstream Linux already merged the same fix** (for example, `apr.c` callback ordering or a Qualcomm `.restore` callback) — if upstream already has it, just delete the `.rej` file! Otherwise, apply those few lines by hand using Section 4 below as a reference, then delete the `.rej` and `.orig` files (`find . \( -name '*.rej' -o -name '*.orig' \) -delete`).

### Step 3 — Carry Over the Kernel Configuration
Copy our working config and let Kbuild set safe defaults for any brand-new kernel options:
```bash
cp ~/kernel-workspace/config-7.0.14-hibernation .config
make ARCH=arm64 olddefconfig

# Confirm hibernation and Dell EC module are still enabled:
grep -E "CONFIG_HIBERNATION=|CONFIG_ARCH_HIBERNATION" .config
```
Also set `LOCALVERSION="-hibernation"` (already in `.config`, or pass `LOCALVERSION=-hibernation` during build) so your new kernel gets a distinct name like `7.1.0-hibernation` and **never overwrites** your working `7.0.14-hibernation` fallback!

### Step 4 — Build & Install (Automated)
Check the exact version string the new tree will produce, then run `build-hibernation.sh`:
```bash
NEW_KVER=$(make -s ARCH=arm64 kernelrelease)
echo "New kernel release will be: $NEW_KVER"

sudo KDIR="$PWD" KVER="$NEW_KVER" ~/kernel-workspace/build-hibernation.sh
```
*(Building the full kernel + modules on all 12 Oryon cores takes ~12–18 minutes.)*

### Step 5 — Reboot & Verify
```bash
sudo reboot
```
After logging in:
1. Check `uname -r` matches `$NEW_KVER` and check `dmesg | grep -i gic-lpi` confirms the reserved LPI table is active.
2. Run **`sudo systemctl hibernate`**, wait for full 0W power-off, press the power button, and verify Display, Wi-Fi, Bluetooth, Battery %, and Internal Speakers!
3. Your previous `7.0.14-hibernation` kernel remains in GRUB under **"Advanced options for Ubuntu"** as an instant safety net until you choose to delete old `/boot/*-7.0.14-hibernation` and `/lib/modules/7.0.14-hibernation` files.

---

## 4. Reference: What Each File in `xps9345-hibernation.patch` Does

If a hunk ever conflicts on a future kernel (`7.2+`), consult this table to know why it exists:

| Subsystem | Patched File(s) | Why It Is Needed |
| :--- | :--- | :--- |
| **ARM64 Cache Coherency** | `arch/arm64/kernel/hibernate-asm.S` | Replaces `dc cvau` with `dc civac` so restored RAM is flushed to DRAM (PoC) for non-coherent DMA engines (Adreno GPU, DPU display, USB). |
| **NVMe Swap Flush** | `kernel/power/swap.c` | Calls `sync_blockdev()` + `blkdev_issue_flush()` before power-off so volatile NVMe caches don't lose the hibernation signature. |
| **GICv3 & MSI LPI Tables** | `arch/arm64/boot/dts/qcom/x1e80100-dell-xps13-9345.dts`<br>`drivers/irqchip/irq-gic-v3-its.c`<br>`drivers/irqchip/irq-gic-v3.c` | Reserves physical `0x890000000` (`2 MB`) so GICv3 ITS MSI LPI tables get identical physical addresses in the boot and resumed kernels, plus restores GICv3 distributor/redistributor state. |
| **Dell XPS 9345 EC** | `drivers/platform/arm64/dell-xps-ec.c`<br>`drivers/platform/arm64/Makefile`<br>`arch/arm64/boot/dts/qcom/x1e80100-dell-xps13-9345.dts` | Driver + I2C5 `@0x3b` DT node for Dell's ARM64 Embedded Controller (touchbar, keyboard backlight, fans, `SUSPEND`/`RESUME`/`.shutdown`). |
| **Camera CCI NoC Guard** | `drivers/i2c/busses/i2c-qcom-cci.c` | Skips `cci_resume` MMIO access when runtime-suspended so unpowered `titan_top_gdsc` doesn't trigger a Qualcomm NoC reset. |
| **RPMh PMIC Rails (1.8V/1.2V)** | `include/linux/hib_restore_notify.h`<br>`kernel/power/hibernate.c`<br>`drivers/regulator/qcom-rpmh-regulator.c` | Pre-DPM notifier that re-votes active parent SMPS/BOBs and child LDOs (`vreg_l15b_1p8`, `vreg_l12b_1p2`) in RPMh hardware before PCIe/SoundWire resume. |
| **Wi-Fi 7 (`WCN7850` PCIe4)** | `drivers/pci/controller/dwc/pcie-qcom.c`<br>`drivers/power/sequencing/pwrseq-qcom-wcn.c` | Adds `.freeze_noirq`/`.restore_noirq`, handles `pcie->pci->suspended` inside `resume_noirq` (working around `genpd_finish_resume`), and restores WCN GPIO output direction. |
| **Bluetooth (`WCN7850` UART)** | `drivers/tty/serial/qcom_geni_serial.c` | Clears `port->setup = false` across `.freeze`/`.restore` so GENI UART14 re-runs FIFO/DMA hardware setup after 0W power-off. |
| **Battery & ADSP Recovery** | `drivers/soc/qcom/smp2p.c`<br>`drivers/remoteproc/qcom_q6v5_pas.c` | Resyncs SMP2P `ssr_ack` + inbound state against UEFI's zeroed SMEM and triggers clean post-hibernation ADSP restart (`qcom-battmgr` + audio DSP). |
| **SPMI PMIC & Thermal IRQs** | `drivers/spmi/spmi-pmic-arb.c`<br>`drivers/thermal/qcom/qcom-spmi-temp-alarm.c` | Restores SPMI IRQ trigger types (`QPNPINT_REG_SET_TYPE`) in `.restore_noirq` and re-initializes PMIC `temp-alarm` thresholds in `.restore`, preventing post-hibernation `temp-alarm` IRQ storms. |
| **Internal Speakers (`LPASS` / `SoundWire` / `WSA8845`)** | `drivers/soc/qcom/apr.c`<br>`sound/soc/qcom/qdsp6/q6dsp-lpass-clocks.c`, `.h`, `q6prm-clocks.c`<br>`drivers/pinctrl/qcom/pinctrl-lpass-lpi.c`<br>`drivers/soundwire/qcom.c`<br>`sound/soc/codecs/lpass-wsa-macro.c`<br>`sound/soc/codecs/wsa884x.c` | Sets `adev->svc.callback` before `apr` probe (fixing 5s GPR command timeouts), keeps `q6dsp` clocks persistent across ADSP restart, restores all 23 LPASS LPI pins + `WSA8845` reset lines, pulses WSA SoundWire reset, and re-enumerates all 4 `WSA8845` amps cleanly after `RPM_ACTIVE`. |
