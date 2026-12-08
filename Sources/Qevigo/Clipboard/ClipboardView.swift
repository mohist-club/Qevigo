import AppKit
import QevigoCore
import SwiftUI

struct ClipboardView: View {
    @ObservedObject var model: ClipboardPanelModel
    @ObservedObject private var monitor = ClipboardMonitor.shared
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 10) {
            topBar
            content
        }
        .padding(.top, 14)
        .padding(.bottom, 12)
        .onChange(of: model.focusRequest) { _, _ in searchFocused = true }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("", text: $model.query, prompt: Text(tr("搜索剪贴板", "Search Clipboard")))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(width: 230, height: 28)
            .background(Capsule().fill(Color.primary.opacity(0.07)))

            HStack(spacing: 4) {
                filterChip(nil, title: tr("全部", "All"))
                ForEach(ClipKind.allCases) { kind in filterChip(kind, title: kind.localizedName) }
            }

            Spacer(minLength: 8)

            Text(tr("\(model.items.count) 条", "\(model.items.count) items"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Button { model.onOpenSettings() } label: {
                Image(systemName: "gearshape").font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(tr("剪贴板设置", "Clipboard Settings"))
        }
        .padding(.horizontal, 20)
    }

    private func filterChip(_ kind: ClipKind?, title: String) -> some View {
        let selected = model.kind == kind
        return Button { model.kind = kind } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.clear))
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        let items = model.items
        if !monitor.isEnabled && monitor.history.items.isEmpty {
            placeholder(tr("剪贴板历史还没有开启", "Clipboard history is off"),
                        button: tr("打开设置", "Open Settings")) { model.onOpenSettings() }
        } else if items.isEmpty {
            placeholder(monitor.history.items.isEmpty
                        ? tr("复制的内容会出现在这里", "What you copy will appear here")
                        : tr("没有匹配的内容", "Nothing matches"))
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            ClipCard(item: item, index: index, isSelected: index == model.selection)
                                .id(item.id)
                                .onTapGesture(count: 2) { model.paste(at: index, plainText: false) }
                                .onTapGesture { model.selection = index }
                                .contextMenu { menu(for: item, at: index) }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                }
                .onChange(of: model.selection) { _, selection in
                    guard items.indices.contains(selection) else { return }
                    withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(items[selection].id, anchor: .center) }
                }
            }
        }
    }

    @ViewBuilder
    private func menu(for item: ClipItem, at index: Int) -> some View {
        Button(tr("粘贴", "Paste")) { model.paste(at: index, plainText: false) }
        if item.kind != .image {
            Button(tr("粘贴为纯文本", "Paste as Plain Text")) { model.paste(at: index, plainText: true) }
        }
        if item.kind == .text || item.kind == .link, let text = item.text {
            Button(tr("翻译", "Translate")) { model.onTranslate(text) }
        }
        Divider()
        Button(tr("删除", "Delete"), role: .destructive) { model.delete(item) }
    }

    private func placeholder(_ text: String, button: String? = nil, action: @escaping () -> Void = {}) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 30))
                .foregroundStyle(.tertiary)
            Text(text).font(.system(size: 14)).foregroundStyle(.secondary)
            if let button { Button(button, action: action) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One copied item: where it came from and when, a preview, and its size.
private struct ClipCard: View {
    let item: ClipItem
    let index: Int
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                sourceIcon.frame(width: 16, height: 16)
                Text(item.kind.localizedName).font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 4)
                Text(Self.relative(item.date)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            preview.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 6) {
                Text(item.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                if index < 9 {
                    Text("⌘\(index + 1)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
            }
        }
        .padding(12)
        .frame(width: 220, height: 236)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2.5 : 0.5)
        )
        .shadow(color: .black.opacity(isSelected ? 0.18 : 0.08), radius: isSelected ? 8 : 3, y: 2)
        .scaleEffect(isSelected ? 1 : 0.97)
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .contentShape(Rectangle())
        .help(item.sourceName.map { tr("来自 \($0)", "From \($0)") } ?? "")
    }

    @ViewBuilder
    private var sourceIcon: some View {
        if let id = item.sourceBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "doc.on.clipboard").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var preview: some View {
        switch item.kind {
        case .text:
            Text(String((item.text ?? "").prefix(800)))
                .font(.system(size: 13))
                .lineLimit(9)
        case .link:
            let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "link").font(.system(size: 20)).foregroundStyle(Color.accentColor)
                Text(URL(string: text)?.host ?? text).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(text).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(4)
            }
        case .image:
            if let image = ClipboardMonitor.shared.image(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: "photo").font(.system(size: 30)).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .file:
            let files = item.files ?? []
            VStack(spacing: 8) {
                if let first = files.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first)).resizable().frame(width: 56, height: 56)
                }
                Text(files.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n"))
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: I18n.current == .chinese ? "zh_Hans" : "en")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
