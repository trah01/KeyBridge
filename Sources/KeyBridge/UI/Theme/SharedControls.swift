import SwiftUI

/// 带标题与轻盈阴影描边的通用容器卡（用于自定义布局区块）。
struct SectionCard<Content: View>: View {
    let title: String?
    let trailing: AnyView?
    let content: Content

    init(
        title: String? = nil,
        trailing: AnyView? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spacingSM) {
            if title != nil || trailing != nil {
                HStack(alignment: .center, spacing: DesignTokens.spacingSM) {
                    if let title {
                        Text(title)
                            .font(DesignTokens.fontSectionTitle)
                            .foregroundStyle(DesignTokens.textSecondary)
                    }
                    Spacer(minLength: 8)
                    if let trailing {
                        trailing
                    }
                }
                .padding(.horizontal, 2)
            }

            VStack(alignment: .leading, spacing: DesignTokens.spacingSM) {
                content
            }
            .padding(DesignTokens.spacingMD)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignTokens.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                    .strokeBorder(DesignTokens.border, lineWidth: 1)
            )
            .shadow(color: DesignTokens.cardShadow, radius: 8, x: 0, y: 2)
        }
    }
}

/// Apple 系统设置风格的内嵌分组列表卡（零内边距，内部由细分割线串联各行）。
struct InsetGroupCard<Content: View>: View {
    let title: String?
    let trailing: AnyView?
    let content: Content

    init(
        title: String? = nil,
        trailing: AnyView? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || trailing != nil {
                HStack(alignment: .center, spacing: DesignTokens.spacingSM) {
                    if let title {
                        Text(title)
                            .font(DesignTokens.fontSectionTitle)
                            .foregroundStyle(DesignTokens.textSecondary)
                    }
                    Spacer(minLength: 8)
                    if let trailing {
                        trailing
                    }
                }
                .padding(.horizontal, 2)
            }

            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignTokens.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                    .strokeBorder(DesignTokens.border, lineWidth: 1)
            )
            .shadow(color: DesignTokens.cardShadow, radius: 8, x: 0, y: 2)
        }
    }
}

/// 统一图标圆角底座（Apple HIG 风格控件前缀块）。
struct IconBadgeTile: View {
    let systemImage: String
    var highlighted: Bool = false
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(highlighted ? DesignTokens.accent : DesignTokens.textSecondary)
            .frame(width: size, height: size)
            .background(highlighted ? DesignTokens.accentSurface : DesignTokens.subtleSurface)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(highlighted ? DesignTokens.accentBorder : DesignTokens.border.opacity(0.8), lineWidth: 1)
            )
    }
}

/// 标准系统设置行（左侧图标+标题，右侧操作控件）。
struct SettingRow<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    let trailing: Trailing

    init(
        icon: String,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBadgeTile(systemImage: icon, size: 28)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(DesignTokens.fontBodyMedium)
                    .foregroundStyle(DesignTokens.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

struct HairlineDivider: View {
    var leadingInset: CGFloat = 54

    var body: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: leadingInset)
            Rectangle()
                .fill(DesignTokens.divider)
                .frame(height: 1)
        }
    }
}

struct StatusDot: View {
    enum State {
        case active
        case warning
        case error
        case idle
    }

    let state: State

    private var color: Color {
        switch state {
        case .active: return DesignTokens.statusReady
        case .warning: return DesignTokens.statusWarning
        case .error: return DesignTokens.statusError
        case .idle: return DesignTokens.textTertiary
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
    }
}

/// 仿 Apple Magic Keyboard 微立体物理键帽标签（带底部微抬高描边）。
struct KeyCapBadge: View {
    let text: String
    var emphasized: Bool = false
    var muted: Bool = false

    var body: some View {
        Text(text)
            .font(DesignTokens.fontMono)
            .foregroundStyle(
                emphasized ? DesignTokens.accent : (muted ? DesignTokens.textTertiary : DesignTokens.textPrimary)
            )
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                emphasized
                    ? DesignTokens.accentSurface
                    : (muted ? DesignTokens.subtleSurface.opacity(0.6) : DesignTokens.keycapSurface)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        emphasized ? DesignTokens.accentBorder : (muted ? DesignTokens.border.opacity(0.7) : DesignTokens.borderStrong.opacity(0.85)),
                        lineWidth: 1
                    )
            )
            .shadow(color: muted ? .clear : Color.black.opacity(0.05), radius: 1, x: 0, y: 1)
    }
}

struct CleanButtonStyle: ButtonStyle {
    enum Variant {
        case primary
        case secondary
        case tinted
        case destructive
        case ghost
    }

    let variant: Variant
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DesignTokens.fontBodyMedium)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, variant == .ghost ? 8 : 12)
            .padding(.vertical, 6)
            .background(backgroundColor(pressed: configuration.isPressed))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: variant == .ghost ? 0 : 1)
            )
            .shadow(
                color: (variant == .secondary || variant == .primary) ? Color.black.opacity(0.04) : .clear,
                radius: 2,
                x: 0,
                y: 1
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary: return .white
        case .secondary: return DesignTokens.textPrimary
        case .tinted: return DesignTokens.accent
        case .destructive: return DesignTokens.statusError
        case .ghost: return DesignTokens.textSecondary
        }
    }

    private func backgroundColor(pressed: Bool) -> Color {
        switch variant {
        case .primary:
            return DesignTokens.accent.opacity(pressed ? 0.85 : (isHovered ? 0.92 : 1.0))
        case .secondary:
            return pressed ? DesignTokens.subtleSurface : (isHovered ? DesignTokens.hoverSurface : DesignTokens.cardBackground)
        case .tinted:
            return pressed ? DesignTokens.accentFlashSurface : DesignTokens.accentSurface
        case .destructive:
            return pressed ? DesignTokens.statusError.opacity(0.14) : (isHovered ? DesignTokens.statusError.opacity(0.08) : DesignTokens.cardBackground)
        case .ghost:
            return pressed ? DesignTokens.border.opacity(0.7) : (isHovered ? DesignTokens.subtleSurface : .clear)
        }
    }

    private var borderColor: Color {
        switch variant {
        case .primary: return DesignTokens.accent
        case .secondary: return isHovered ? DesignTokens.borderStrong : DesignTokens.border
        case .tinted: return DesignTokens.accent
        case .destructive: return DesignTokens.statusError.opacity(0.35)
        case .ghost: return .clear
        }
    }
}

struct CompactToolbarHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: DesignTokens.spacingSM) {
            Text(title)
                .font(DesignTokens.fontPageTitle)
                .foregroundStyle(DesignTokens.textPrimary)
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, DesignTokens.spacingLG)
        .frame(height: 52)
        .background(DesignTokens.windowBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DesignTokens.border)
                .frame(height: 1)
        }
    }
}
