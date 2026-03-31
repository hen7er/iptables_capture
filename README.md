# Android 单应用抓包脚本

一个基于 `iptables + NFLOG` 的 Android 单应用流量抓取工具，支持可选 DNS 捕获，可配合 Wireshark 实时分析。

## 功能特性

- 🎯 **单应用定向**：通过 UID 精准捕获目标应用流量
- 🌐 **双栈支持**：同时支持 IPv4 和 IPv6 流量
- 🔍 **DNS 捕获**：可选捕获 DNS/DoT (53/853 端口) 流量
- 📡 **实时分析**：配合 tcpdump + Wireshark 实时抓包

## 使用方法

### 1. 启动抓包

```bash
# 基本用法（仅捕获应用流量）
sh iptables_capture.sh start <包名>

# 启用 DNS 捕获
sh iptables_capture.sh start <包名> --dns
sh iptables_capture.sh start <包名> -d
```

**示例：**
```bash
sh iptables_capture.sh start com.example.app
sh iptables_capture.sh start com.example.app -d
```

### 2. 实时查看流量（电脑端）

脚本启动后会提示执行以下命令，在电脑端实时查看抓包：

```bash
# Windows
adb exec-out "su -c 'tcpdump -i nflog:1 -U -w - 2>/dev/null'" | "C:\Program Files\Wireshark\Wireshark.exe" -k -i -

# Mac/Linux
adb exec-out "su -c 'tcpdump -i nflog:1 -U -w - 2>/dev/null'" | wireshark -k -i -
```

### 3. 停止抓包

```bash
sh iptables_capture.sh stop
```

## 系统要求

- Android 设备已 Root
- 已安装 `iptables` / `ip6tables`
- 已安装 `tcpdump`
- 电脑端已安装 ADB 和 Wireshark

## 工作原理

1. 使用 `iptables -m owner --uid-owner` 匹配目标应用
2. 通过 `CONNMARK` 标记连接，捕获双向流量
3. 使用 `NFLOG` 将包发送到 nflog 组
4. `tcpdump` 读取 nflog 组数据并通过管道传给 Wireshark

## 注意事项

- 需要 Root 权限运行
- 脚本会清理现有 mangle 表规则，避免冲突
- DNS 捕获默认关闭，需显式使用 `--dns` 或 `-d` 启用
