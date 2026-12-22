import SwiftUI

/// Along the bottom: switch between lists, or edit the one being shown.
struct ListBar: View {
    @Bindable var session: PanelSession
    @Namespace private var highlight
    @FocusState private var isNaming: Bool

    var body: some View {
        Group {
            if let id = session.editingList, let list = session.store.list(id) {
                editor(list).transition(.opacity.combined(with: .offset(y: 6)))
            } else {
                picker.transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(.horizontal, PanelLayout.inset - PanelLayout.rowInset)
        .frame(height: PanelLayout.footer)
        .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.08)).frame(height: 1) }
        .animation(Motion.move, value: session.editingList)
        .animation(Motion.move, value: session.filter?.id)
    }

    private var picker: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    tab("All", color: nil, isOn: session.filter == nil) { session.show(list: nil) }
                    ForEach(session.store.lists) { list in
                        tab(list.name, color: Theme.listColor(list.color), isOn: session.filter?.id == list.id) { session.show(list: list.id) }
                    }
                }
            }
            .scrollIndicators(.never)
            if let list = session.filter {
                IconButton(symbol: "pencil", label: "Edit \(list.name)") { session.beginListEdit(list.id) }
                    .transition(.opacity)
            }
        }
    }

    private func tab(_ name: String, color: Color?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color { Circle().fill(color).frame(width: 7, height: 7) }
                Text(name).lineLimit(1)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isOn ? .primary : .secondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                if isOn {
                    RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.1))
                        .matchedGeometryEffect(id: "tab", in: highlight)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func editor(_ list: ListItem) -> some View {
        HStack(spacing: 4) {
            TextField("List name", text: $session.listNameText)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .focused($isNaming)
                .onAppear { isNaming = true }
                .onSubmit { session.commitListEdit() }
                .onChange(of: isNaming) { _, naming in
                    if !naming { session.commitListEdit() }
                }
                .padding(.leading, PanelLayout.rowInset)
            ForEach(Theme.listColors.indices, id: \.self) { index in
                Button { session.store.recolorList(list.id, to: index) } label: {
                    Circle().fill(Theme.listColor(index))
                        .frame(width: 12, height: 12)
                        .padding(3)
                        .overlay { Circle().strokeBorder(.primary.opacity(list.color == index ? 0.7 : 0), lineWidth: 1.3) }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colour \(index + 1)")
            }
            IconButton(symbol: "trash", label: "Delete list, keep its tasks", color: Theme.delete) { session.deleteList(list.id) }
            IconButton(symbol: "checkmark", label: "Done") { session.commitListEdit() }
        }
        .animation(Motion.move, value: list.color)
    }
}
