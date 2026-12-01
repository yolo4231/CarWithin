# 源码构建说明

使用 Xcode 打开 TDSCarKit.xcodeproj，选择 TDSCarKit scheme，配置自己的开发团队、Bundle ID 和签名，再构建 iOS 目标。最低部署目标为 iOS 16.0。

源码不包含配件认证身份、私钥、证书或 Apple 签名材料。没有可用身份时应用可编译，但本机 CarPlay 连接需要另行配置有效身份。Tools/generate_project.py 会将本地 App/BundledIdentity 内的文件加入生成的工程，请勿把该目录中的身份材料提交到公开仓库。

发布安装包与源码应对应同一代码版本。第三方许可与来源见 THIRD_PARTY_NOTICES.txt 和 LICENSES。

## GitHub Actions 构建包

推送到 `main`、`ae3-pro` 或 `evoplay-native` 分支后，`Build iOS IPA` 会运行 PXC 模拟测试并构建 arm64 iOS 应用。也可在 Actions 页面手动运行。成功后从对应运行的 Artifacts 下载 `EvoPlay-AE3-Pro-unsigned`，解压得到未签名 IPA。请用自己的工具签名和安装。公开 CI 构建不包含 MFi 配件身份，实际启动本机 CarPlay 仍需有效身份。

`evoplay-native` 是首轮原生集成分支。极核 6.2 寸可选 EvoPlay 或 ZYNPG_JH 的 PXC 会话，后者输出 1024×600，并支持已接通的车把键动作。建议分别验证握手、出画及按键。AE3 Pro 仍用 EvoPlay 输出链路，帧率上限可选 25 或 30 FPS。

在 App 中选择「当前输出 → 极核 AE3 Pro 5 寸」。此模式复用极核 PXC 投屏，IP 独立保存，默认 `192.168.0.1`。H.264 输出尺寸取自仪表媒体协商，最高 30 FPS。已在一台 AE3 Pro 实车确认可以投屏，实际帧率取决于仪表取帧速度和连接状况。
