import AppKit
import SwiftUI
import Testing
@testable import NeverPressStart

@MainActor
struct SettingsLayoutTests {
    private let width: CGFloat = 360

    private func height(_ view: some View) -> CGFloat {
        NSHostingView(rootView: view.frame(width: width).fixedSize(horizontal: false, vertical: true)).fittingSize.height
    }

    /// Every summary in the Extensions list shows in full, never cut to one line (#43).
    @Test func extensionRowsShowWholeSummary() {
        for ext in OverlayExtensions.all {
            let summaryRows = height(Form { ExtensionRow(ext) }.formStyle(.grouped))
                - height(Form { Text(ext.title) }.formStyle(.grouped))
            #expect(summaryRows >= height(Text(ext.summary)), "\(ext.title)")
        }
    }
}
