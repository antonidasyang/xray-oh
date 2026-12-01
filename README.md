# xray-oh

Xray-core 的鸿蒙 VPN 客户端（2in1 PC / 手机 / 平板）。系统 VPN 的 TUN 直接交给 Xray 自带的 TCP/IP 协议栈，不经过 tun2socks。

## 在 DevEco Studio 里测试

1. **打开工程**：File > Open，选择本目录。
2. **签名**：File > Project Structure > Signing Configs，勾选 *Automatically generate signature*，需要登录华为账号。`bundleName` 现在是 `com.example.xrayoh`，可以先在 `AppScope/app.json5` 里改成你自己的再签名。
3. **运行**：选中设备后点 Run。
   - 默认只编了 `arm64-v8a`，真机和 Mac 上的模拟器都是 arm64。
   - 部分模拟器镜像没有 VPN 授权组件，建议用真机。
4. **添加配置**：点“＋ 添加”，用“从文件导入…”选 Xray 的 `.json`（默认用文件名作名称），或直接粘贴，起个名字保存。可以添加多个。
5. **连接和切换**：在列表里点选一个配置，点“连接”。首次连接时系统会弹出 VPN 授权。已连接时点另一个配置，会直接切换过去。每行的“⋯”可以编辑、删除。

**PC 上的托盘**：窗口固定在右下角（360×520），关闭窗口只是隐藏，VPN 和托盘图标都保留。
- 左键点托盘图标：重新打开窗口。
- 右键菜单：列出所有配置（当前连接的打 ✓），点哪个就连哪个；连接中有“断开”；还有“打开主窗口”。点菜单时右下角会弹一个小提示窗，显示连接进度，几秒后自动关闭（固件会强制打开菜单项指定的窗口，所以用它来做提示）。
- 托盘菜单里系统自带的“退出”：断开 VPN 并完全退出。

不需要 Go 工具链：首次编译时，CMake 会从 [Release v0.1.0](https://github.com/antonidasyang/xray-oh/releases/tag/v0.1.0) 下载预编译的 `libxray.so` 到 `entry/libs/arm64-v8a/`，并校验 SHA256。只有改了 Go 代码或 Xray 源码才需要自己编（见下文）。

## 配置

只需要提供 `outbounds`，其余部分应用会自动补上（见 `entry/src/main/ets/service/XrayConfig.ets`）：

- 没有 `tun` 入站时，自动添加一个，tag 为 `tun-in`。
- 其他入站（桌面配置里的 `socks`/`http` 本地代理端口）会被去掉并在日志里提示：VPN 模式下流量都从 TUN 进入。所以 Windows 上的配置可以直接粘贴。
- `geoip:`/`geosite:` 规则可以直接用：应用自带 `geoip.dat`（geoip-lite）和 `geosite.dat`，来自 [XTLS/Xray-rules-dat](https://github.com/XTLS/Xray-rules-dat)，首次连接时复制到应用数据目录。更新数据用 `bash scripts/update_geodata.sh`。
- 从 TUN 发往 53 端口的流量会交给 `dns` 出站，没有这个出站时自动添加，tag 为 `dns-out`。
- 没有 `dns` 段时，使用 `1.1.1.1` 和 `8.8.8.8`。

示例（VLESS + REALITY，`<...>` 部分换成你自己的）：

```json
{
  "log": { "loglevel": "info" },
  "outbounds": [
    {
      "tag": "proxy",
      "protocol": "vless",
      "settings": {
        "vnext": [{ "address": "<服务器 IP>", "port": 443,
                    "users": [{ "id": "<UUID>", "encryption": "none", "flow": "xtls-rprx-vision" }] }]
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": { "serverName": "<SNI>", "fingerprint": "chrome",
                             "password": "<公钥>", "shortId": "<shortId>" }
      }
    },
    { "tag": "direct", "protocol": "freedom" }
  ]
}
```

**目前请把服务器地址写成 IP。** 写成域名的话，解析它用的是系统解析器，解析请求会进入这个 VPN 自身。

## 结构

| 位置 | 内容 |
| --- | --- |
| `golib/` | Go 写的 C ABI（`XrayStart`/`XrayStop`/`XraySetCallbacks`…），编成 `libxray.so` |
| `entry/src/main/cpp/napi_init.cpp` | NAPI 模块 `libxraybridge.so`：启动和停止放在工作线程；Xray 每开一个 socket 就排队给 JS 做 `protect(fd)` |
| `entry/src/main/ets/vpnability/` | `XrayVpnExtensionAbility`：建 VPN（`vpn-tun`，默认路由 v4+v6），启动和停止 Xray |
| `entry/src/main/ets/service/` | UI 进程这一侧的控制器、配置补全、跨进程事件 |

两个进程之间通过 CommonEvent 通信：
- 发布时只投递给本应用；
- 订阅时只接收本应用发布的事件。

扩展进程每 2 秒发一次心跳，UI 超过 10 秒收不到，就判定扩展已退出。

## 重新编译 libxray.so

```bash
bash scripts/build_libxray.sh                              # 用 golib/go.mod 里的 Xray-core fork
XRAY_CORE_DIR=../xray-core bash scripts/build_libxray.sh   # 用本地 Xray-core 源码（通过临时 go.work）
```

产物会覆盖 `entry/libs/arm64-v8a/libxray.so`。目录里已有库时，CMake 直接使用，不再下载。脚本会检查产物里有 `R_AARCH64_TLSDESC`，并且只导出 `Xray*` 符号。

**Xray-core**：用的是 [antonidasyang/Xray-core](https://github.com/antonidasyang/Xray-core/tree/harmonyos) 的 `harmonyos` 分支，`golib/go.mod` 通过 `replace` 指向这个分支的某个提交。这个分支让鸿蒙在 TUN 和进程查找上走 Android 的路子：TUN fd 由外部传入，不做 `TUNGETIFF` 检查。换提交的方法：

```bash
cd golib && go mod edit -replace=github.com/xtls/xray-core=github.com/antonidasyang/Xray-core@<commit> && go mod tidy
```

**鸿蒙版 Go 1.27 工具链**：放在 `~/ohos-toolchain/ohos-go-1.27.4`，可以用 `OHOS_GO` 覆盖。官方 Go 编出的 c-shared 库在鸿蒙（musl）上加载会崩，必须用带 `openharmony` 端口和 arm64 TLSDESC 的版本。
- 这个工具链是把第三方分支 [star4277/ohos-go](https://github.com/star4277/ohos-go) v1.26.5-beta1 的补丁三方合并到官方 go1.27.4 上得到的。
- 合并记录在 `~/ohos-toolchain/port`（git 仓库，分支 `ohos-1.27.4`）。
- 重新生成工具链：`cd ~/ohos-toolchain/port && git archive ohos-1.27.4 | tar -x -C <目标目录>`，然后在 `<目标目录>/src` 下执行 `GOROOT_BOOTSTRAP=<任意 go1.24.6+> bash make.bash`。

**C 编译器**：用 DevEco 自带的 OHOS clang。

**发布新的预编译库**：
1. 把 fork 版本的构建产物上传到一个新的 Release；
2. 修改 `entry/src/main/cpp/CMakeLists.txt` 里的 `LIBXRAY_RELEASE` 和 `LIBXRAY_SHA256`；
3. 如果 C 接口有变，同时提交新的 `entry/src/main/cpp/include/libxray.h`。

## 已验证与未验证

- **已在 2in1 模拟器（API 24）上验证**：`dlopen` libxray.so；主线程和外来线程调用 Go；Xray 启动、输出日志、停止。
- **未验证**（需要真机，`hdc shell` 进程没有网络权限，没法测）：
  - VPN 建立后流量是否真的走 Xray；
  - `protect` 能否把 Xray 自己的连接排除出 VPN；
  - 鸿蒙给的 TUN fd 能否用非阻塞模式和 `F_DUPFD_CLOEXEC` 处理。
- **还没做**：
  - 代理服务器用域名时的解析；
  - 流量统计、自动重连。
