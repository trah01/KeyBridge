import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 独立按键配置文件（keybindings.json）管理卡：支持直接打开编辑、热加载、单方案导出、全量导出与智能导入。
struct KeybindingsConfigCard: View {
    @ObservedObject var coordinator: AppCoordinator
    let selectedProfile: MappingProfile
    @Binding var editingProfileID: UUID

    @AppStorage("profiles.configCardExpanded") private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    Text(L10n.tr("独立按键配置文件（支持直接编辑与导入导出）", "Standalone Keybindings File (Edit, Import & Export)"))
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .accessibilityHidden(true)
                }
                .font(DesignTokens.fontSectionTitle)
                .foregroundStyle(DesignTokens.textSecondary)
                .padding(.horizontal, 2)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(expanded ? L10n.tr("已展开", "Expanded") : L10n.tr("已收起", "Collapsed")))

            if expanded {
                cardBody
            }
        }
    }

    private var cardBody: some View {
        InsetGroupCard {
            SettingRow(
                icon: "doc.text",
                title: L10n.tr("独立配置文件路径", "Keybindings Config File"),
                subtitle: shortenedPath
            ) {
                HStack(spacing: 6) {
                    Button {
                        coordinator.openKeybindingsFile()
                    } label: {
                        Label(L10n.tr("打开编辑", "Edit File"), systemImage: "square.and.pencil")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button {
                        coordinator.revealKeybindingsInFinder()
                    } label: {
                        Label(L10n.tr("访达显示", "Finder"), systemImage: "folder")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button {
                        coordinator.openKeybindingsReference()
                    } label: {
                        Label(L10n.tr("写法速查", "Syntax"), systemImage: "book")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button {
                        if coordinator.reloadKeybindingsFromDisk(isAutomatic: false) {
                            editingProfileID = coordinator.activeProfileID
                        }
                    } label: {
                        Label(L10n.tr("重新加载", "Reload"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                }
            }

            HairlineDivider()

            SettingRow(
                icon: "arrow.up.arrow.down.square",
                title: L10n.tr("导入与导出配置", "Import & Export"),
                subtitle: L10n.tr(
                    "手改 keybindings.json 保存后自动热生效；也可导出单方案或整份配置分享备份",
                    "Edits to keybindings.json auto-reload on save; export or import single or all profiles"
                )
            ) {
                HStack(spacing: 6) {
                    Button {
                        importConfigPanel()
                    } label: {
                        Label(L10n.tr("导入配置…", "Import…"), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .primary))

                    Button {
                        exportSingleProfilePanel()
                    } label: {
                        Label(L10n.tr("导出当前方案…", "Export Profile…"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button {
                        exportAllPanel()
                    } label: {
                        Label(L10n.tr("导出全部…", "Export All…"), systemImage: "tray.and.arrow.up")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                }
            }

            if let notice = coordinator.keybindingsNotice {
                HairlineDivider(leadingInset: 14)
                HStack(spacing: 8) {
                    StatusDot(state: notice.isError ? .error : .active)
                    Text(notice.message)
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(notice.isError ? DesignTokens.statusError : DesignTokens.textSecondary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Button {
                        coordinator.keybindingsNotice = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DesignTokens.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
    }

    private var shortenedPath: String {
        let full = coordinator.keybindingsFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if full.hasPrefix(home) {
            return "~" + full.dropFirst(home.count)
        }
        return full
    }

    // MARK: - 导出与导入原生对话框

    private func exportSingleProfilePanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        let safeName = sanitizedFileName(selectedProfile.name)
        panel.nameFieldStringValue = "\(safeName).keybridge.json"
        panel.title = L10n.tr("导出当前按键方案", "Export Profile")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try coordinator.exportProfile(selectedProfile, to: url)
        } catch {
            coordinator.keybindingsNotice = (
                L10n.tr("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)"),
                true
            )
        }
    }

    private func exportAllPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "keybindings.json"
        panel.title = L10n.tr("导出全部按键配置", "Export All Keybindings")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try coordinator.exportAllKeybindings(to: url)
        } catch {
            coordinator.keybindingsNotice = (
                L10n.tr("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)"),
                true
            )
        }
    }

    private func importConfigPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = L10n.tr("选择要导入的按键配置文件", "Select Keybindings JSON File")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let result = try coordinator.previewImportKeybindings(from: url)
            guard let mode = confirmImportMode(preview: result.preview) else { return }
            let selectedID = try coordinator.commitImportKeybindings(result.document, mode: mode)
            editingProfileID = selectedID
        } catch {
            coordinator.keybindingsNotice = (
                L10n.tr("导入失败：\(error.localizedDescription)", "Import failed: \(error.localizedDescription)"),
                true
            )
        }
    }

    private func confirmImportMode(preview: KeybindingsImportPreview) -> KeybindingsImportMode? {
        if preview.scope == .singleProfile && preview.conflictingNames.isEmpty {
            return .merge(overwriteSameName: false)
        }

        let alert = NSAlert()
        alert.alertStyle = .informational
        let listText = preview.profileNames.joined(separator: L10n.tr("、", ", "))

        if preview.scope == .singleProfile {
            alert.messageText = L10n.tr("发现同名方案：\(listText)", "Profile Name Conflict: \(listText)")
            alert.informativeText = L10n.tr(
                "当前已存在同名方案，请选择覆盖原方案或作为新方案导入。",
                "A profile with the same name already exists. Overwrite it or import as a new copy?"
            )
            alert.addButton(withTitle: L10n.tr("覆盖同名方案", "Overwrite Existing"))
            alert.addButton(withTitle: L10n.tr("作为新方案导入", "Import as New"))
            alert.addButton(withTitle: L10n.tr("取消", "Cancel"))
            switch alert.runModal() {
            case .alertFirstButtonReturn: return .merge(overwriteSameName: true)
            case .alertSecondButtonReturn: return .merge(overwriteSameName: false)
            default: return nil
            }
        } else {
            alert.messageText = L10n.tr(
                "导入 \(preview.profileNames.count) 个按键方案",
                "Import \(preview.profileNames.count) Profile(s)"
            )
            alert.informativeText = L10n.tr(
                "包含方案：\(listText)。\n选择「合并导入」将保留现有其他方案；选择「替换全部」将完整使用导入文件。",
                "Profiles: \(listText).\nMerge keeps your other profiles; Replace All overwrites the entire mapping list."
            )
            alert.addButton(withTitle: L10n.tr("合并导入（覆盖同名）", "Merge (Overwrite Same Name)"))
            alert.addButton(withTitle: L10n.tr("替换全部方案", "Replace All Profiles"))
            alert.addButton(withTitle: L10n.tr("取消", "Cancel"))
            switch alert.runModal() {
            case .alertFirstButtonReturn: return .merge(overwriteSameName: true)
            case .alertSecondButtonReturn: return .replaceAll
            default: return nil
            }
        }
    }

    private func sanitizedFileName(_ raw: String) -> String {
        let illegal = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = raw.components(separatedBy: illegal).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "profile" : cleaned
    }
}
