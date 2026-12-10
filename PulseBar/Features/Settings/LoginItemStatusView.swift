import SwiftUI

struct LoginItemStatusView: View {
    let status: LoginItemStatus
    let openSystemSettings: () -> Void

    var body: some View {
        switch status {
        case .enabled:
            Label("登录项已启用", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.caption)
        case .requiresApproval:
            HStack {
                Label("等待系统批准", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Spacer()
                Button("打开系统设置", action: openSystemSettings)
            }
            .font(.caption)
        case .disabled:
            Text("默认关闭；开启后由 macOS 管理登录项。")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .notFound:
            Text("当前构建无法注册为登录项。请从“应用程序”目录运行签名版本。")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}
