#!/bin/sh
case "$1/$2" in
  pre/*)
    if [ -f /sys/power/mem_sleep ]; then
      echo s2idle > /sys/power/mem_sleep 2>/dev/null || true
    fi

    for dev in /sys/bus/pci/devices/*; do
      if [ -f "$dev/power/control" ]; then
        echo auto > "$dev/power/control" 2>/dev/null || true
      fi
    done

    if [ -f /sys/module/pcie_aspm/parameters/policy ]; then
      echo powersupersave > /sys/module/pcie_aspm/parameters/policy 2>/dev/null || true
    fi

    rfkill block wifi 2>/dev/null || true
    rfkill block bluetooth 2>/dev/null || true

    if [ "$2" = "hibernate" ]; then
      for adev in /sys/bus/platform/devices/6*soundwire* /sys/bus/platform/devices/6*codec*; do
        [ -f "$adev/power/autosuspend_delay_ms" ] && echo 50 > "$adev/power/autosuspend_delay_ms" 2>/dev/null || true
      done
      echo Y > /sys/module/printk/parameters/console_suspend 2>/dev/null || true
      echo 0 > /sys/power/pm_async 2>/dev/null || true
      [ -e /sys/bus/pci/drivers/ath12k_wifi7_pci/0004:01:00.0 ] && echo 0004:01:00.0 > /sys/bus/pci/drivers/ath12k_wifi7_pci/unbind 2>/dev/null
      [ -e /sys/bus/platform/drivers/dwc3-qcom-legacy/a8f8800.usb ] && echo a8f8800.usb > /sys/bus/platform/drivers/dwc3-qcom-legacy/unbind 2>/dev/null
      [ -e /sys/bus/platform/drivers/i2c-qcom-cci/ac16000.cci ] && echo ac16000.cci > /sys/bus/platform/drivers/i2c-qcom-cci/unbind 2>/dev/null
    fi
    sync
    ;;

  post/*)
    rfkill unblock wifi 2>/dev/null || true

    if [ "$2" = "hibernate" ]; then
      for adev in /sys/bus/platform/devices/6*soundwire* /sys/bus/platform/devices/6*codec*; do
        [ -f "$adev/power/autosuspend_delay_ms" ] && echo 3000 > "$adev/power/autosuspend_delay_ms" 2>/dev/null || true
      done
      echo 1 > /sys/power/pm_async 2>/dev/null || true
      echo a8f8800.usb > /sys/bus/platform/drivers/dwc3-qcom-legacy/bind 2>/dev/null
      echo ac16000.cci > /sys/bus/platform/drivers/i2c-qcom-cci/bind 2>/dev/null
      echo 0004:01:00.0 > /sys/bus/pci/drivers/ath12k_wifi7_pci/bind 2>/dev/null
      sleep 2; rfkill unblock bluetooth 2>/dev/null || true
    else
      rfkill unblock bluetooth 2>/dev/null || true
    fi

    for dev in /sys/bus/pci/devices/*; do
      if [ -f "$dev/power/control" ]; then
        echo auto > "$dev/power/control" 2>/dev/null || true
      fi
    done
    if [ -f /sys/module/pcie_aspm/parameters/policy ]; then
      echo powersupersave > /sys/module/pcie_aspm/parameters/policy 2>/dev/null || true
    fi
    exit 0
    ;;
esac
exit 0
