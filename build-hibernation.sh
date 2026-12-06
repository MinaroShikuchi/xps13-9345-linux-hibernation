#!/usr/bin/env bash
set -euo pipefail

KDIR="${KDIR:-/home/minaro/kernel-workspace/linux-source-7.0.0}"
cd "$KDIR"
KVER="${KVER:-$(make -s ARCH=arm64 kernelrelease)}"

echo "=== Building kernel $KVER from $KDIR ==="
make ARCH=arm64 -j"$(nproc)" Image modules qcom/x1e80100-dell-xps13-9345.dtb

cp -a "$KDIR/Module.symvers" "$KDIR/Module.symvers.full"

make ARCH=arm64 modules_install
depmod -a "$KVER"

mkdir -p "/boot/dtbs/$KVER/qcom"
cp -v "$KDIR/arch/arm64/boot/Image" "/boot/vmlinuz-$KVER"
cp -v "$KDIR/System.map" "/boot/System.map-$KVER"
cp -v "$KDIR/.config" "/boot/config-$KVER"
cp -v "$KDIR/arch/arm64/boot/dts/qcom/x1e80100-dell-xps13-9345.dtb" "/boot/dtbs/$KVER/qcom/x1e80100-dell-xps13-9345.dtb"
ln -nfs "qcom/x1e80100-dell-xps13-9345.dtb" "/boot/dtbs/$KVER/x1e80100-dell-xps13-9345.dtb"
ln -nfs "dtbs/$KVER/qcom/x1e80100-dell-xps13-9345.dtb" "/boot/dtb-$KVER"

if [ -d /etc/flash-kernel/dtbs ]; then
    cp -v "$KDIR/arch/arm64/boot/dts/qcom/x1e80100-dell-xps13-9345.dtb" /etc/flash-kernel/dtbs/x1e80100-dell-xps13-9345.dtb
fi

dracut --force --hostonly "/boot/initrd.img-$KVER" "$KVER"
update-grub

echo "=== Build & Initrd Verification ($KVER) ==="
ls -lh "/boot/vmlinuz-$KVER" "/boot/initrd.img-$KVER" "/boot/dtbs/$KVER/qcom/x1e80100-dell-xps13-9345.dtb"
lsinitrd "/boot/initrd.img-$KVER" | grep -E "nvme\.ko|systemd-hibernate-resume|msm\.ko|pinctrl-lpass-lpi\.ko|soundwire-qcom\.ko" || true
