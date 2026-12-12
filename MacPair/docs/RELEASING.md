# 发布检查单

当前状态：**准备上传，尚未创建远端仓库 / commit / push / 公共发布。**

1. 由所有者确定仓库名称、公开或私有、版权与许可证。建议首次使用私有仓库审阅。
2. 阅读 `.gitignore`，运行 `python3 scripts/source-package.py`。核对 `dist/source-manifest.json` 和源码包内容，不上传本机 `Library`、设备配置或旧工程快照。
3. 本地运行 `swift test --jobs 2`、`./build.sh` 和原生集成测试。CI 尚需在 GitHub 上实际运行，工作流文件存在不代表 CI 已通过。
4. 完成 Intel 实体机、最低 macOS 14、不同用户账户、多个独立远端、真实多级跳板和权限拒绝场景验收。记录实际结果。
5. 需要正式二进制分发时，以自己的 Developer ID 签名：

   ```bash
   CODE_SIGN_IDENTITY='Developer ID Application: YOUR NAME (TEAMID)' ./build.sh
   ./scripts/package.sh
   xcrun notarytool submit dist/MacPair-1.0.0-preview.1-universal.zip --keychain-profile YOUR_PROFILE --wait
   xcrun stapler staple dist/MacPair.app
   ./scripts/package.sh
   ```

   必须看到 Apple 公证接受并完成 staple 后，才可称为已公证版本。密钥与凭证仅存在开发者机器 / GitHub 加密 secrets 中，不写进脚本。

6. 所有者批准后才初始化仓库、commit 和 push。以下命令是手动示例，当前交付没有执行：

   ```bash
   git init -b main
   git add Package.swift Sources Resources Tests tests docs scripts .github .gitignore build.sh README.md CONTRIBUTING.md SECURITY.md
   git diff --cached --stat
   git diff --cached --check
   git commit -m "Introduce MacPair multi-device preview"
   # 在 GitHub 创建仓库后，按页面提供的地址添加 origin，再 git push。
   ```

7. 发布说明标记 Preview、实际测试范围和已知边界。Release 附件包括 Universal ZIP 与 SHA256SUMS；不上传私钥、真实拓扑或本机运行日志。
