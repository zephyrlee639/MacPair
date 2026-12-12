# 结构与边界

```text
SwiftUI App / Menu bar
  ├─ FleetStore: configuration, strict SSH, bounded sampler, onboarding
  ├─ JobStore: fixed Git archive, queue, logs, remote cancellation
  └─ PairCore: device graph, quoted SSH configuration, bounded ProcessRunner
                   │
       SSH (optional multi-hop, private key stays here)
                   │
       Native universal MacPairAgent
          ├─ one-shot read-only metrics
          └─ --job: scoped folder, own process group, cancel marker, 30 min limit
```

`Sources/PairCore` 包含可独立测试的数据模型与进程执行器。配置 schema 有版本号，读取错误保留原始文件，不自动重置损坏数据。状态与采样按 UUID 隔离，迟到的旧采样通过轮次标记丢弃。

`Sources/MacPairAgent` 使用 Foundation、Darwin 与 IOKit，单次采样后退出。不同机型缺失的电池和 GPU 指标编码为空；不假装存在。任务 worker 只接受当前用户 `MacPair/Jobs/<UUID>` 下的路径，不接受任意运行目录。

设备管理与传输配置由控制端持有。中转通过递归 `ProxyCommand ssh -F ... -W ...` 实现，配置文件路径显式 shell 引用，解决系统 `Application Support` 路径含空格的问题。每一跳都有独立 HostKeyAlias 和严格 known_hosts 校验。

显示的网络速率是设备接口计数差；CPU 是两次系统 tick 之差。所有数据以内存中的本次会话为限，配置和构建日志才写入磁盘。无遥测上传，无常驻远端 daemon。
