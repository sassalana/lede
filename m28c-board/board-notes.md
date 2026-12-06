# MangoPi M28C（RK3528）板级笔记

本仓库收集把这台机器跑起来所需要的一切**板级/固件级**改动：
设备树、内核选项、SQM、风扇、按键、压测与刷机流程。

QModem 自身的改动（拨号、扫描、AT 命令）在另一个仓库：
<https://github.com/sassalana/QModem> 分支 `local/mangopi-m28c`。

## 硬件

| 项 | 值 |
| --- | --- |
| 主板 | MangoPi M28C（Widora），Rockchip RK3528，rockchip/armv8 |
| 固件 | LEDE 24.10.5，kernel 6.12.80，4 核 @1.416GHz，2GB RAM |
| 存储 | eMMC，squashfs + f2fs loop overlay |
| 模组 | Fibocom FM650-CN（M.2 走 USB3，2cb7:0a04 ECM / 0a05 NCM） |
| 风扇座 | 1.25 mm 3P：PIN1 5V、PIN2 GND、PIN3 PWM（pwm3 / GPIO4_C6） |
| 按键 | 用户/复位键，GPIO4_A0，低有效 |

---

## 1. 设备树补丁

`patches/board-m28c-keys-fan.patch`，目标文件
`target/linux/rockchip/files/arch/arm64/boot/dts/rockchip/rk3528-mangopi-m28c.dts`。

加了三样东西：

1. **复位按键**（`gpio-keys`，GPIO4_A0，`KEY_RESTART`）
   需要同时打开 `CONFIG_KEYBOARD_GPIO`，即
   `CONFIG_PACKAGE_kmod-input-gpio-keys=y`，否则节点不会被驱动认领。

2. **风扇**（`pwm-fan` + thermal cooling-maps）

   ```dts
   fan: pwm-fan {
       compatible = "pwm-fan";
       #cooling-cells = <2>;
       pwms = <&pwm3 0 50000 0>;              /* 20 kHz */
       cooling-levels = <50 100 150 200 255>; /* 19.6% 39% 59% 78% 100% */
   };
   ```

   配合 `&soc_thermal` 里 45/55/65/75°C 四个 `active` trip 和 cooling-maps。

   > 厂商 BSP 用的是私有属性 `rockchip,temp-trips`，主线 6.12 的 pwm-fan 驱动
   > 不实现它，所以这里换成标准写法。

3. **LED 标签**：`blue:work` → `red:work`（两版厂商固件都写 red）。

### 应用方式

```sh
cd <lede>
git apply /path/to/board-m28c-keys-fan.patch
# 或者在源码树里直接改，文件路径见上
```

### 验证

```text
输入设备 : /dev/input/event0 ("keys")，/etc/rc.button/reset 存在
风扇     : cooling_device0 type=pwm-fan cur=1/4；hwmon1 pwmfan
           pwm3 被 pwm-fan 认领，period 50000ns
LED      : blue:modem / red:work / yellow:wifi
```

> 实测这台机器的风扇是 **2 线接 5V/GND，PWM 脚空着**，所以温控生效但听不出转速变化。
> 换 3 线 PWM 风扇或加低边 MOS 管后即可自动调速，无需再改固件。

---

## 2. SQM / bufferbloat

**问题**：不整形时满载 RTT 135 ms（峰值 360 ms），空闲 30–45 ms。

**根因**：模组内部缓冲区 + 小区排队；内核原来没编 `NET_CLS`/`NET_SCH_INGRESS`，
所以运行时装不了 cake，只能随固件一起编。

需要的内核/包：

```
CONFIG_PACKAGE_tc-tiny=y
CONFIG_PACKAGE_kmod-sched-core=y
CONFIG_PACKAGE_kmod-sched-cake=y
CONFIG_PACKAGE_kmod-ifb=y
CONFIG_PACKAGE_sqm-scripts=y
CONFIG_PACKAGE_luci-app-sqm=y
```

注意：启用这些会改变 `kernel` 包哈希，**kmod 只能随固件刷入，不能单独 opkg 安装**。

### 参数与实测

```sh
uci set sqm.@queue[0].interface='usb0'
uci set sqm.@queue[0].qdisc='cake'
uci set sqm.@queue[0].script='piece_of_cake.qos'
uci set sqm.@queue[0].download='120000'
uci set sqm.@queue[0].upload='35000'
```

| 下行整形 | 实测吞吐 | 满载 RTT 平均/最大 |
| --- | --- | --- |
| 不整形 | 111–177 Mbps | 135 / 360 ms |
| 150 Mbit | 88 Mbps | 91 ms |
| 130 Mbit | 96 Mbps | 54 ms |
| **120 Mbit（当前）** | 108 Mbps | **46 / 122 ms** |
| 110 Mbit | 85 Mbps | 95 ms |
| 80 Mbit | 67 Mbps | 50 ms |
| 70 Mbit | 59 Mbps | 37 / 63 ms |

结论：整形速率必须**低于链路瞬时能力**才生效；链路能力在 60–177 Mbps 之间波动，
所以固定值只能是折中。当前 120 Mbit 用 3 Mbps 吞吐换掉 89 ms 延迟。

### 开机竞争

SQM 在 `START=50` 启动，而 `usb0` 由内核异步枚举，可能还没出现。
qmodem 包里带了一个 hotplug 钩子（见另一仓库）在网卡出现时重新应用整形；
本仓库不再重复实现。

---

## 3. 厂商固件里有什么

从厂商镜像里提取 DTB 和根文件系统逐个对比：

| 镜像 | 版本 | 风扇 | 按键 |
| --- | --- | --- | --- |
| `openwrt-...0620-pwm.img.gz` | OpenWrt 18.06 | pwm-fan / pwm3 / 20kHz | gpio-keys GPIO4_A0 |
| `qwrt-r25.07.01-...img.gz` | OpenWrt 23.05 | 无 | `adc-keys` 但 disabled |

**没有拿的**：GPU/rkvdec/rkvenc/vdpu/jpegd/iep/rga/iommu（路由器用不上）、
VOP/HDMI（无显示）、SAI×2/codec/PDM（音频）、saradc（无消费者）、
uart1（板内 TTL 焊盘）。

---

## 4. 构建与刷机

### 构建

```sh
cd <lede>
make defconfig          # 改了 .config 之后
make -j8
```

**坑**：`make -j8` 偶尔在 `target/linux` 阶段报 `failed to build`（并行竞态）。
处理：`make -j1 target/linux/compile` 单独跑一次，再 `make -j8`。

**坑**：后台（`setsid`/`start-stop-daemon`）跑的构建会在 `target/install`
阶段被会话清理杀掉。**前台跑**最稳，增量构建约 1.5 分钟。

### 刷机

镜像在本机校验 sha256 后传到 `/tmp`，再：

```sh
sysupgrade -v /tmp/fw.img.gz
```

刷前务必备份：`sysupgrade -b /tmp/bak.tar.gz`。
需要跨刷机保留的非配置目录写进 `/etc/sysupgrade.conf`（本项目加了
`/usr/share/passwall/rules/`）。

**坑**：写进 `/usr/share` 的东西不在默认备份里，不处理就会在刷机后丢失。

---

## 5. 压测

`tools/wan_bench.sh [iface] [ping-target]`，输出：

```text
wan_bench 2026-12-06 03:09:32 iface=usb0
driver: cdc_ether  mtu: 1500  sqm: 1/120000
local hop : 0.413/0.694/0.959 ms
idle rtt  : 29.571/46.728/50.955 ms
single    : 86 Mbps
load rtt  : 26.775/46.280/121.866 ms
aggregate : 108 Mbps
drops     : dropped 0
rx errors : 0
```

> 公开镜像站按 IP 限速：如果 aggregate 明显低于整形值，说明这轮测量无效，
> 换源重测。
