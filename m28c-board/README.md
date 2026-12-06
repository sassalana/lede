# m28c-board

MangoPi M28C（RK3528）在这棵树上的板级改动。分支 `m28c-board` 已经包含：

- `target/linux/rockchip/files/arch/arm64/boot/dts/rockchip/rk3528-mangopi-m28c.dts`
  复位按键（GPIO4_A0）+ 风扇（pwm3，45/55/65/75°C 四档）+ LED 标签修正
- `package/mangopi-fanctl/` 用户态风扇曲线（没有内核 pwm-fan 节点时的后备）
- `scripts/wan_bench.sh` WAN 回归基线

## 还需要手动做的两件事

### 1. .config 打开对应选项

```
CONFIG_PACKAGE_kmod-input-gpio-keys=y
CONFIG_PACKAGE_kmod-hwmon-pwmfan=y
CONFIG_PACKAGE_tc-tiny=y
CONFIG_PACKAGE_kmod-sched-core=y
CONFIG_PACKAGE_kmod-sched-cake=y
CONFIG_PACKAGE_kmod-ifb=y
CONFIG_PACKAGE_sqm-scripts=y
CONFIG_PACKAGE_luci-app-sqm=y
```

`.config` 不入库，所以只能写在这里。

### 2. sqm-scripts 补丁（属于 packages feed，不在本仓库）

```sh
cp m28c-board/sqm-scripts-100-quiet-missing-modules.patch \
   feeds/packages/net/sqm-scripts/patches/100-quiet-missing-modules.patch
make package/feeds/packages/sqm-scripts/{clean,compile}
```

作用：SQM 启动时会对 `act_ipt` / `nss-ifb` 两个不存在的模块 `modprobe`，
每小时刷几条 `failed to find a module` 到 syslog；补丁给 modprobe 加 `-q`。

## 验证（刷机后）

```text
input  : /dev/input/event0 ("keys")，/etc/rc.button/reset 存在
fan    : cooling_device0 type=pwm-fan cur=1/4；hwmon1 pwmfan
         pwm3 被 pwm-fan 认领，period 50000ns，47°C 时 duty≈39%
led    : blue:modem / red:work / yellow:wifi
```

## 说明

- 风扇温控由内核驱动，不需要用户态守护进程；`mangopi-fanctl` 只在没有
  pwm-fan 节点的配置下才有意义。
- 这台机器的风扇是 **2 线接 5V/GND，PWM 脚空着**，所以曲线生效但听不出变化。
  换 3 线 PWM 风扇或加低边 MOS 管后自动可用。
- 更详细的板级数据（SQM 实测、厂商固件对比、构建与刷机坑）见
  [board-notes.md](board-notes.md)。
