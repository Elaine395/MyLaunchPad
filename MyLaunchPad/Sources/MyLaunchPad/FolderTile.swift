import AppKit
import SwiftUI

// Preview the category subtree, with stable application order and at most nine icons.
enum FolderPreview {
    static func apps(in folderID: UUID, folders: [VirtualFolder], assignments: [String: UUID],
                     apps: [InstalledApp], limit: Int = 9) -> [InstalledApp] {
        var included: Set<UUID> = [folderID]
        var previousCount = 0
        while previousCount != included.count {
            previousCount = included.count
            for folder in folders {
                if let parentID = folder.parentID, included.contains(parentID) { included.insert(folder.id) }
            }
        }
        return Array(AppNameOrdering.sorted(apps.filter { app in
            assignments[app.id].map { included.contains($0) } ?? false
        }).prefix(max(0, limit)))
    }
}

struct FolderTile: View, Equatable {
    let folder: VirtualFolder
    let store: LaunchpadStore
    let isSelected: Bool
    let previews: [InstalledApp]
    let newFolder: () -> Void
    let renameFolder: () -> Void
    let deleteFolder: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.folder == rhs.folder && lhs.isSelected == rhs.isSelected
            && lhs.previews == rhs.previews && lhs.store === rhs.store
    }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 15)
                    .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.45))
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                if previews.isEmpty {
                    Image(systemName: "folder")
                        .font(.system(size: 32)).foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(16), spacing: 3), count: 3), spacing: 3) {
                        ForEach(0..<9, id: \.self) { index in
                            if index < previews.count {
                                Image(nsImage: AppIconCache.shared.icon(for: previews[index]))
                                    .resizable().interpolation(.high)
                                    .frame(width: 16, height: 16)
                            } else {
                                Color.clear.frame(width: 16, height: 16)
                            }
                        }
                    }.padding(6)
                }
            }.frame(width: 66, height: 66)
            Text(folder.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                .frame(width: 105, height: 34, alignment: .top)
        }
        .frame(width: 116, height: 116)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2))
        .modifier(FolderDropFeedback(store: store, folderID: folder.id))
        .contentShape(Rectangle())
        .accessibilityLabel("文件夹：\(folder.name)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction { store.openFolder(folder) }
        .overlay(LauncherDragSurface(store: store, kind: .folderTile(folder.id),
            newFolder: newFolder, renameFolder: renameFolder, deleteFolder: deleteFolder))
        .help("单击选中，双击进入；缩略图显示分类及子分类中的应用；可拖入应用或文件夹")
    }
}
