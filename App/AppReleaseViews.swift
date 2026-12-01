import SwiftUI

struct ReleaseHistoryView: View {
    private struct EvoPlayRelease: Identifiable {
        let version: String
        let notes: String
        var id: String { version }
    }

    private static let evoPlayReleases = [
        EvoPlayRelease(version: "1.2.15", notes: """
            - 更新 EvoPlay 应用图标，使用深蓝底色、车机屏幕和青色导航箭头。
            """),
        EvoPlayRelease(version: "1.2.14", notes: """
            - 画面、声音、后台与画中画等设置直接在「设置」首页显示。
            - 「Wi-Fi 与预设」直接列出已保存的 Wi-Fi，点按即可切换并查看当前使用的预设。
            - 在同一页添加、编辑或扫描仪表 Wi-Fi 预设。
            """),
        EvoPlayRelease(version: "1.2.13", notes: """
            - 从 CarPlay 画面内起手的滑动只操作 CarPlay，从画面外起手则滚动投屏页。
            - 切换全屏时释放上一段触控，减少残留手势造成的误触。
            """),
        EvoPlayRelease(version: "1.2.12", notes: """
            - 浏览器和 iPhone 本机输出沿用直接回连方式，启动日志显示本次使用的 Wi-Fi 预设。
            - 经典投屏可接续旧版已保存的 Wi-Fi 预设和密码。
            """),
        EvoPlayRelease(version: "1.2.11", notes: """
            - 投屏统一使用经典投屏，保留按品牌分组的输出预设和极核 AE3 Pro 5 寸投屏。
            - 经典投屏新增 MFi 身份导入入口，并可读取旧版已保存的身份。
            """),
        EvoPlayRelease(version: "1.2.10", notes: """
            - 经典投屏可读取增强仪表已保存的 MFi 身份。
            - 融合地图仪表修复切换显示模式后的副屏解码恢复，并独立检查副屏画面。
            """),
        EvoPlayRelease(version: "1.2.9", notes: """
            - 增强仪表逐帧释放解码、合成和编码的临时对象，并复用缩放画面的缓冲区，降低连续投屏的内存占用。
            """),
        EvoPlayRelease(version: "1.2.8", notes: """
            - 修复增强仪表在浏览器等无需目标 IP 的预设下丢弃 CarPlay 主屏和副屏画面的问题。
            - 副屏首帧完成合成并交给输出时，日志会显示对应状态。
            """),
        EvoPlayRelease(version: "1.2.7", notes: """
            - 修复经典投屏与增强仪表首页的上下滚动和内容高度计算。
            - 从按钮或页面内的视频预览起手也可以上下滑动，经典投屏全屏画面仍支持 CarPlay 手势。
            """),
        EvoPlayRelease(version: "1.2.6", notes: """
            - 修复增强仪表在浏览器等输出下发起 CarPlay 时缺少 Wi-Fi 参数的问题。
            - 真机启动使用已选 Wi-Fi 预设，输出日志区分目标仪表的协商与本机输出配置。
            """),
        EvoPlayRelease(version: "1.2.5", notes: """
            - 增强仪表接入浏览器、无线 CarLife、AirPlay、九号、台铃和 iPhone 本机输出。
            - 切换输出预设时保留当前投屏方案，并将融合画面交给对应的输出协议。
            """),
        EvoPlayRelease(version: "1.2.4", notes: """
            - 重做投屏方案选择页，用卡片显示当前方案和输出目标。
            - 两套方案共用按品牌分组的输出预设目录，极核 AE3 Pro 5 寸及 6.2 寸在切换方案时保留所选车型。
            - 从增强仪表选择其他输出预设时，使用该预设对应的经典投屏。
            """),
        EvoPlayRelease(version: "1.2.3", notes: """
            - 重做仪表和设置首页，统一仪表预览、分组卡片和操作样式。
            - 仪表首页显示所选仪表、画面模式与帧率上限，设置首页显示当前投屏方案、Wi-Fi 预设和输出目标。
            """),
        EvoPlayRelease(version: "1.2.2", notes: """
            - 移除仪表应用和对应的车把按键入口。
            - 所有输出目标均可选自动或 15 至 60 FPS，每 5 FPS 一档。
            - 经典投屏与增强仪表各自保存帧率设置。
            """),
        EvoPlayRelease(version: "1.2.1", notes: """
            - 极核 AE3 Pro 5 寸可选经典投屏或增强仪表。
            - 增强仪表支持融合显示、Apple 副屏地图、OBD 蓝牙和自动启停，按仪表协商的尺寸输出，最高 30 FPS。
            - 应用内统一使用 EvoPlay 品牌，版本记录显示 EvoPlay 的更新说明。
            """),
        EvoPlayRelease(version: "1.2.0", notes: """
            - 原生界面新增投屏、仪表和设置标签，首页显示仪表预览、连接设置和投屏进度。
            - 新增可切换的极核 6.2 寸增强方案，支持融合仪表、Apple 副屏地图、OBD 蓝牙和自动启停。
            - 默认 EvoPlay 方案保留已实测出画的 AE3 Pro 5 寸协议及 30 FPS 上限。
            """),
        EvoPlayRelease(version: "1.1.0", notes: """
            - 首页提供按品牌分组的输出目标、Wi-Fi 预设和本机 CarPlay 连接状态。
            - 极核 6.2 寸可选兼容模式或全屏模式，全屏模式支持车把按键配置。
            - AE3 Pro 5 寸可选 25 / 30 FPS，仪表配网支持相机与相册扫码。
            """),
        EvoPlayRelease(version: "1.0.5", notes: """
            - 极核 AE3 Pro 5 寸预设转为正式支持。
            - AE3 Pro 5 寸仪表投屏上限从 25 FPS 提高至 30 FPS，实际帧率取决于仪表取帧速度和连接状况。
            """),
        EvoPlayRelease(version: "1.0.4", notes: """
            - 新增极核 AE3 Pro 5 寸仪表输出，经实车验证可投屏。
            - 应用更名为 EvoPlay，精简设置和关于页，移除作者关注、赞赏、项目链接及更新检查入口，停用后台自动更新检查。
            - 保留版本记录和更新说明，移除版本页面的外部查看入口。
            - 修正本地 IPA 的 MFi 配件身份资源权限。
            """)
    ]

    let installed: String

    var body: some View {
        List {
            Section("EvoPlay") {
                ForEach(Self.evoPlayReleases) { release in
                    NavigationLink {
                        ScrollView {
                            ReleaseNotesView(markdown: "# EvoPlay \(release.version)\n\n\(release.notes)")
                                .padding(24)
                                .frame(maxWidth: 720, alignment: .leading)
                                .frame(maxWidth: .infinity)
                        }
                        .background(Color(uiColor: .systemGroupedBackground))
                        .navigationTitle("版本更新记录")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack {
                            Text("EvoPlay \(release.version)")
                            if release.version == installed {
                                Spacer()
                                Text("当前安装").foregroundStyle(.secondary).font(.caption)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("版本记录")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReleaseNotesView: View {
    struct Block: Identifiable {
        let id: Int
        let text: String
        let heading: Int
        let code: Bool
    }
    let markdown: String

    private var blocks: [Block] {
        var result: [Block] = []
        var paragraph: [String] = []
        var inCode = false
        func flush() {
            guard !paragraph.isEmpty else { return }
            result.append(Block(id: result.count, text: paragraph.joined(separator: "\n"), heading: 0, code: inCode))
            paragraph = []
        }
        for line in markdown.components(separatedBy: .newlines) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                flush()
                inCode.toggle()
            } else if inCode {
                paragraph.append(line)
            } else if line.isEmpty {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                let level = line.prefix(while: { $0 == "#" }).count
                if level <= 6, line.dropFirst(level).hasPrefix(" ") {
                    result.append(Block(id: result.count, text: String(line.dropFirst(level + 1)), heading: level, code: false))
                } else { paragraph.append(line) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("> ") {
                flush()
                let prefix = line.hasPrefix("> ") ? "│ " : "• "
                result.append(Block(id: result.count, text: prefix + line.dropFirst(2), heading: 0, code: false))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(blocks) { block in
                if block.code {
                    Text(block.text).font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Text(.init(block.text))
                        .font(block.heading > 0 ? .headline : .body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .textSelection(.enabled)
    }
}
