import Foundation
import MacPhotosCore

/// Lightweight bilingual (VI / EN) helper for MacPhotosClean.
public func L(_ vi: String, _ en: String, lang: AppLanguage) -> String {
    switch lang {
    case .vi:
        return vi
    case .en:
        return en
    }
}

public enum L10n {
    public static func appSubtitle(_ lang: AppLanguage) -> String {
        L("Apple Photos Offline AI", "Apple Photos Offline AI", lang: lang)
    }

    public static func sidebarExplore(_ lang: AppLanguage) -> String {
        L("Khám phá", "Explore", lang: lang)
    }

    public static func sidebarCleanUp(_ lang: AppLanguage) -> String {
        L("Dọn dẹp", "Clean Up", lang: lang)
    }

    public static func sidebarCreate(_ lang: AppLanguage) -> String {
        L("Sáng tạo", "Create", lang: lang)
    }

    public static func scopeLabel(_ lang: AppLanguage) -> String {
        L("Phạm vi", "Scope", lang: lang)
    }

    public static func openFolderButton(_ lang: AppLanguage) -> String {
        L("Mở thư mục ngoài...", "Open Folder...", lang: lang)
    }

    public static func similarityLabel(_ lang: AppLanguage) -> String {
        L("Độ giống", "Match", lang: lang)
    }

    public static func crossDayDuplicates(_ lang: AppLanguage) -> String {
        L("Gom trùng khác ngày", "Cross-day duplicates", lang: lang)
    }

    public static func scanNow(_ lang: AppLanguage) -> String {
        L("Quét ngay", "Scan Now", lang: lang)
    }

    public static func stopScan(_ lang: AppLanguage) -> String {
        L("Dừng", "Stop", lang: lang)
    }

    public static func safetyFooterPhotos(_ lang: AppLanguage) -> String {
        L(
            "Mọi thao tác xóa đều chuyển vào Đã xóa gần đây (30 ngày) trong Apple Photos — an toàn, có thể hoàn tác.",
            "All deletions move items safely to Recently Deleted (30 days) in Apple Photos — fully reversible.",
            lang: lang
        )
    }

    public static func safetyFooterFolder(_ lang: AppLanguage) -> String {
        L(
            "Chế độ thư mục ngoài: Mọi thao tác xóa đều chuyển vào Thùng rác macOS (Trash) — an toàn, có thể hoàn tác.",
            "External folder mode: All deletions move files safely to macOS Trash — fully reversible.",
            lang: lang
        )
    }

    public static func autoMarkRuleName(_ rule: AutoMarkRule, lang: AppLanguage) -> String {
        switch lang {
        case .vi: return rule.displayNameVI
        case .en: return rule.displayNameEN
        }
    }

    public static func storageCategoryTitle(_ stat: StorageCategoryStat, lang: AppLanguage) -> String {
        switch lang {
        case .vi: return stat.titleVI
        case .en: return stat.titleEN
        }
    }
}
