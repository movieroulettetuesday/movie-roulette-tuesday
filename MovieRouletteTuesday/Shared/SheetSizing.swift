import SwiftUI
import MRTCore

extension View {
    /// iPad: present sheets as form sheets (iPadOS 18+ `presentationSizing`).
    /// On iPhone, and on iPadOS 17, the system default applies (iPad already
    /// uses a form sheet there); detents keep working on iPhone.
    @ViewBuilder
    func adaptiveSheetSizing() -> some View {
        if #available(iOS 18.0, *) {
            presentationSizing(.form)
        } else {
            self
        }
    }

    /// Resizable sheets show the grabber so the drag affordance is obvious.
    func dsResizableSheet() -> some View {
        presentationDragIndicator(.visible)
    }
}

/// Shared Done control for sheets: checkmark + "Done".
struct SheetDoneButton: View {
    var identifier: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Done", systemImage: "checkmark")
        }
        .modifier(OptionalAccessibilityIdentifier(identifier))
    }
}

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?
    init(_ identifier: String?) { self.identifier = identifier }

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
