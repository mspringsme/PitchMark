import SwiftUI

/// PM Display has no Guide screen; SignInView (shared) names this, and the
/// Display's sign-in never shows the Guide button. PitchMark's real one is
/// in PitchMark/Guide/GuideViews.swift.
struct GuidePresenter: ViewModifier {
    @Binding var isPresented: Bool
    var articleId: String? = nil

    func body(content: Content) -> some View {
        content
    }
}

/// PitchMark's "?" (GuideViews.swift). Shared screens compiled into PM
/// Display (the result sheet, the lineup sheet) name it; Display shows
/// nothing.
struct GuideLink: View {
    let article: String
    var compact: Bool = false

    var body: some View {
        EmptyView()
    }
}
