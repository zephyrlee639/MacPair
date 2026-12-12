<p align="center">
  <img src="Resources/BrandIcon.png" width="128" alt="MacPair icon" />
</p>
<h1 align="center">MacPair</h1>
<p align="center">让每一台 Mac，都成为你的好搭档。<br />A native workspace for your Macs.</p>
<p align="center">macOS 14+ · Apple Silicon & Intel · SwiftUI · 无云端账户</p>

MacPair 用一个原生 macOS App 管理多台 Mac：添加设备、完成安全配对、查看实时性能，把独立构建任务交给合适的设备。

**当前为 1.0 Preview。** 已提供多设备版源码、Universal App 构建脚本和测试。公开分发前仍需完成 Developer ID 签名、公证和更多实体机验证；临时签名的预览包不是已经公证的正式发行版。验证范围见 [测试记录](docs/VALIDATION.md)。

![MacPair 设备网络（演示数据，连接地图展开）](docs/images/dashboard.png)

## 你可以做什么

- **从 1 台到 N 台**：不再绑定 M3 / M4、固定 IP、用户名或 SSH 别名。MacBook、Mac mini、iMac、Mac Studio 和 Mac Pro 均按系统能力读取指标。
- **引导式一键配置**：发现局域网内开启 SSH 的 Mac → 核对主机指纹 → 在系统终端完成一次登录授权 → 自动配置公钥和安装原生采集器。目标 Mac 无需 Python / Homebrew。
- **直连与多级中转**：通过 SSH 跳板连接不同网络中的 Mac；检查循环、缺失上游和禁用节点。不会复制私钥到中转设备。
- **实时设备面板**：CPU、内存、磁盘、热状态、可用的 GPU / 电池指标、五分钟 CPU 趋势、菜单栏快速查看。离线隐藏过期数值，自动退避重连。
- **多机独立构建**：将同一个固定 Git 提交发送到选定 Mac，最多两台并行运行 Swift Package 构建或 macOS Xcode 构建 / 分析。独立目录、可取消、真实退出状态与日志。
- **配置可迁移**：导出 / 合并设备配置；不导出密码、私钥或主机信任记录。

多机协作指**多个独立任务分发**。MacPair 不会把多台 Mac 的 CPU / 内存合并，也不声称单个 Xcode 编译自动获得线性加速。SSH 中转是网络路径，不是计算流水线。

## 3 分钟开始

### 1. 准备目标 Mac

在每台目标 Mac 打开 **系统设置 → 通用 → 共享 → 远程登录**，允许你使用的账户。确认控制端能通过局域网、雷电网桥、以太网或已有 VPN 访问它。参考 [Apple 官方说明](https://support.apple.com/guide/mac-help/allow-a-remote-computer-to-access-your-mac-mchlp1066/mac)。

### 2. 打开 MacPair

从本仓库构建，或使用维护者提供的已核对来源的预览包。将 `MacPair.app` 拖入 Applications，然后打开。首次出现系统本地网络授权时允许查找设备。

### 3. 添加设备并完成配对

点击 **添加设备**，选择附近设备或填写地址、名称和目标 Mac 的账户短名称。点击 **检查连接**，在目标 Mac 上核对 SHA256 指纹。确认后点击 **信任并一键配置**，在打开的终端中完成登录授权。回到 App 等待设备变为在线。

第一次需要的是目标 Mac 的合法登录授权，不是 GitHub 密码或 Apple ID。密码由系统 SSH 直接处理，MacPair 不保存它。自动化后续连接使用保存在当前用户目录的专用 SSH 密钥。

![MacPair 配对向导](docs/images/pairing.png)

更详细的配对、多级中转、构建、迁移、排错和撤销授权步骤：[完整使用指南](docs/USER_GUIDE.md)。

## 支持的环境

| 项目 | 要求 |
| --- | --- |
| 控制端和目标端 | macOS 14 或更新版本 |
| 处理器 | Apple Silicon（arm64）或 Intel（x86_64） |
| 连接 | 可达的 SSH 服务，默认端口 22，可自定义 |
| 仅监控 | 不需安装开发工具或 Python |
| Swift 构建 | 目标设备的 Swift / Command Line Tools 满足项目要求 |
| Xcode 构建 | 目标设备安装匹配项目的 Xcode，提供支持 macOS 的共享 Scheme |

Universal 包包含两种处理器的原生程序。各机型不保证提供同样的传感器；不支持的数据标为 `—`。Intel / macOS 14 实体机验收仍见验证记录，不用构建成功替代实机验收。

## 从源码构建

安装包含 Swift 5.9+ 的 Xcode / Command Line Tools，然后在仓库目录运行：

```bash
./build.sh
open dist/MacPair.app
```

脚本分别编译 arm64、x86_64，合并为 Universal App，生成图标并进行本地临时签名。默认编译并发为 2，可用 `BUILD_JOBS=4 ./build.sh` 调整。

本项目无第三方运行时依赖。源码目标由 Swift Package Manager 管理：

```bash
swift test --jobs 2
python3 -m unittest discover -s IntegrationTests -v
./scripts/package.sh
python3 scripts/source-package.py
```

原生集成测试需要先运行 `./build.sh`，测试的是包内采集器和真实子进程取消。`swift run MacPair` 没有打包 Resources，请使用构建后的 `.app` 运行界面。界面演示模式：

```bash
open -n dist/MacPair.app --args --demo
```

演示模式使用明确标注的模拟数据，禁止写入真实设备配置或发起配对 / 构建，不是连接验收证据。

## 数据和权限

- 控制端：`~/Library/Application Support/MacPairFleet/`
- 目标采集器：`~/Library/Application Support/MacPair/Agent/MacPairAgent`
- 目标构建：`~/Library/Application Support/MacPair/Jobs/<UUID>/`
- 全程严格主机密钥校验。SSH 私钥只在控制端，文件权限 600；不启用 agent forwarding。
- 无分析统计 SDK，不上传设备数据，不修改睡眠策略，不安装管理员后台服务。
- 配置 JSON 也包含地址与用户名，请不要提交真实配置到公共仓库。移除设备不自动撤销目标机器的公钥，见 [撤销配对](docs/USER_GUIDE.md#撤销配对与卸载)。

## 已知边界

- 最多四路远端采样；设备很多时刷新周期会增长。最多两台并行构建，每个任务最长 30 分钟。
- 一个批次可以在多台 Mac 独立构建；没有增量远程编译、分布式编译缓存或跨机单任务加速。
- `git archive` 不包含未提交文件；不支持 Git 子模块，LFS 只包含指针文件。
- 仅构建 macOS 目标，不启动模拟器。二进制 / xcresult 保留在远端，目前自动回传文本日志。
- 网络切换后重新连接；不配置系统路由、NAT 穿透或自动 VPN。
- 历史双机版的电池合盖 / 特权助手 / `m4-build` 不自动迁移。新版本与旧版使用不同 bundle ID 和控制端数据目录，避免影响原有环境。

## 准备发布到 GitHub

仓库已提供 `.gitignore`、测试、[CI 工作流](.github/workflows/ci.yml)、[贡献说明](CONTRIBUTING.md)、[安全说明](SECURITY.md)和[发布检查单](docs/RELEASING.md)。源码包使用允许列表，不包含本机数据、密钥、旧验证快照或构建缓存。

当前目录尚未自动创建 GitHub 仓库，也没有执行 commit / push。建议先创建**私有仓库**并检查文件，再选择正式发布范围。开源许可证需由仓库所有者决定；当前未授予开源许可证，不能把“可以查看源码”理解为可随意再分发。

图标通过图像生成工具制作，创作说明在 [图标设计记录](docs/ICON.md)。产品界面使用 SF Symbols 和系统字体。
