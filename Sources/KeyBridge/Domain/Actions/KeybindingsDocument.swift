import Foundation

/// 独立按键配置文件导入模式。
enum KeybindingsImportMode: Equatable {
    /// 合并导入：保留现有方案；同名方案按 overwriteSameName 决定覆盖或新增副本。
    case merge(overwriteSameName: Bool)
    /// 完整替换：以导入文件中的方案列表与全局切方案键替换当前映射配置。
    case replaceAll
}

/// 导出文件范围：完整多方案配置 或 单一方案分享文件。
enum KeybindingsDocumentScope: String, Codable, Equatable {
    case allProfiles = "all_profiles"
    case singleProfile = "single_profile"
}

/// 导入解析结果摘要（用于在确认弹窗与状态提示中清晰展示）。
struct KeybindingsImportPreview: Equatable {
    let scope: KeybindingsDocumentScope
    let profileNames: [String]
    let conflictingNames: [String]
}

enum KeybindingsCodecError: LocalizedError, Equatable {
    case emptyProfiles
    case unknownButton(String)
    case unknownAction(String)
    case invalidActionObject(String)

    var errorDescription: String? {
        switch self {
        case .emptyProfiles:
            return L10n.tr("配置文件中不包含任何按键方案。", "The config file contains no profiles.")
        case .unknownButton(let key):
            return L10n.tr("无法识别的按键名称：\(key)", "Unrecognized button key: \(key)")
        case .unknownAction(let raw):
            return L10n.tr("无法识别的动作名称：\(raw)", "Unrecognized action: \(raw)")
        case .invalidActionObject(let detail):
            return L10n.tr("动作配置格式无效：\(detail)", "Invalid action definition: \(detail)")
        }
    }
}

/// 面向人工编辑、导出与导入的独立按键映射文档（对应 keybindings.json）。
struct KeybindingsDocument: Codable, Equatable {
    static let currentFormatVersion = 1

    var schemaNote: String?
    var formatVersion: Int
    var scope: KeybindingsDocumentScope
    var activeProfile: String?
    var globalSwitchKeys: GlobalSwitchKeysDTO?
    var profiles: [KeybindingProfileDTO]

    enum CodingKeys: String, CodingKey {
        case schemaNote = "$schemaNote"
        case formatVersion
        case scope
        case activeProfile
        case globalSwitchKeys
        case profiles
    }

    init(
        schemaNote: String? = "KeyBridge 独立按键映射配置文件：可直接编辑每个按键的 single / double / long 手势，保存后自动生效。",
        formatVersion: Int = Self.currentFormatVersion,
        scope: KeybindingsDocumentScope = .allProfiles,
        activeProfile: String? = nil,
        globalSwitchKeys: GlobalSwitchKeysDTO? = nil,
        profiles: [KeybindingProfileDTO]
    ) {
        self.schemaNote = schemaNote
        self.formatVersion = formatVersion
        self.scope = scope
        self.activeProfile = activeProfile
        self.globalSwitchKeys = globalSwitchKeys
        self.profiles = profiles
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaNote = try container.decodeIfPresent(String.self, forKey: .schemaNote)
        formatVersion = try container.decodeIfPresent(Int.self, forKey: .formatVersion) ?? Self.currentFormatVersion
        activeProfile = try container.decodeIfPresent(String.self, forKey: .activeProfile)
        globalSwitchKeys = try container.decodeIfPresent(GlobalSwitchKeysDTO.self, forKey: .globalSwitchKeys)
        let decodedProfiles = try container.decode([KeybindingProfileDTO].self, forKey: .profiles)
        scope = try container.decodeIfPresent(KeybindingsDocumentScope.self, forKey: .scope)
            ?? (decodedProfiles.count == 1 && globalSwitchKeys == nil ? .singleProfile : .allProfiles)
        profiles = decodedProfiles
    }
}

struct GlobalSwitchKeysDTO: Codable, Equatable {
    var remote: [String: String]?
    var gamepad: String?
}

struct BoundAppDTO: Codable, Equatable {
    var bundleId: String
    var name: String
    var path: String?
}

struct KeybindingProfileDTO: Codable, Equatable {
    var id: UUID?
    var name: String
    var icon: String?
    var isDefault: Bool?
    var boundApps: [BoundAppDTO]?
    var remote: [String: KeybindingGestureDTO]?
    var gamepad: [String: KeybindingGestureDTO]?
}

/// 单个物理按键的三手势绑定：支持对象形式 `{ "single": ..., "double": ..., "long": ... }` 或直接简写为字符串/动作对象（等同 single）。
struct KeybindingGestureDTO: Codable, Equatable {
    var single: KeybindingActionDTO?
    var double: KeybindingActionDTO?
    var long: KeybindingActionDTO?

    enum CodingKeys: String, CodingKey {
        case single, double, long
        case singleClick, doubleClick, longPress
    }

    init(single: KeybindingActionDTO? = nil, double: KeybindingActionDTO? = nil, long: KeybindingActionDTO? = nil) {
        self.single = single
        self.double = double
        self.long = long
    }

    init(from decoder: Decoder) throws {
        if let singleValue = try? decoder.singleValueContainer(),
           let shorthand = try? singleValue.decode(KeybindingActionDTO.self) {
            if case .string = shorthand {
                self.single = shorthand
                return
            }
            if case .object(let obj) = shorthand, obj.type != nil {
                self.single = shorthand
                return
            }
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        single = try container.decodeIfPresent(KeybindingActionDTO.self, forKey: .single)
            ?? container.decodeIfPresent(KeybindingActionDTO.self, forKey: .singleClick)
        double = try container.decodeIfPresent(KeybindingActionDTO.self, forKey: .double)
            ?? container.decodeIfPresent(KeybindingActionDTO.self, forKey: .doubleClick)
        long = try container.decodeIfPresent(KeybindingActionDTO.self, forKey: .long)
            ?? container.decodeIfPresent(KeybindingActionDTO.self, forKey: .longPress)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let single { try container.encode(single, forKey: .single) }
        if let double { try container.encode(double, forKey: .double) }
        if let long { try container.encode(long, forKey: .long) }
    }
}

/// 动作的 JSON 表示：简单动作直接用字符串（如 "scrollUp" / "cmd+["），复合动作使用扁平对象（type 区分）。
enum KeybindingActionDTO: Codable, Equatable {
    case string(String)
    case object(ActionObjectDTO)

    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if let text = try? single.decode(String.self) {
            self = .string(text)
            return
        }
        self = .object(try single.decode(ActionObjectDTO.self))
    }

    func encode(to encoder: Encoder) throws {
        var single = encoder.singleValueContainer()
        switch self {
        case .string(let text): try single.encode(text)
        case .object(let obj): try single.encode(obj)
        }
    }
}

struct ActionObjectDTO: Codable, Equatable {
    var type: String?
    var preset: String?
    var keys: String?
    var keyCode: UInt16?
    var modifiers: [String]?
    var label: String?
    var kind: String?
    var target: String?
    var windowPercent: [Double]?
    var screenPoint: [Double]?
    var restoreCursor: Bool?
    var direction: String?
    var mode: String?
    var amount: Int?
    var name: String?
    var steps: [KeybindingActionDTO]?
    var ms: Int?
    var bundleId: String?
    var path: String?
    var profileId: UUID?
    var profileName: String?
}
