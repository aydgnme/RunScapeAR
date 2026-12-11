import Platform
import SwiftUI

@main
struct RunScapeARApp: App {
    @State private var model = AppModel.live()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .tint(TrailTheme.ink)
                .onOpenURL { url in
                    // Share sheet, "Open in" and Files all deliver the GPX file here (D6: it opens).
                    Task { await model.importFile(at: url) }
                }
        }
    }
}

struct RootView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch model.screen {
            case .starting:
                TrailTheme.canvas.ignoresSafeArea()
            case .library:
                LibraryView(model: model)
            case .course:
                if let session = model.session {
                    CourseScreen(
                        session: session,
                        notice: model.notice,
                        onDownloadTerrain: { model.downloadTerrain() },
                        onBack: { model.showLibrary() }
                    )
                    .id(session.id)
                }
            }
        }
        .task {
            model.reduceMotion = reduceMotion
            await model.start()
        }
        .onChange(of: reduceMotion) { model.reduceMotion = reduceMotion }
        .alert(
            model.importFailure?.title ?? "",
            isPresented: Binding(get: { model.importFailure != nil }, set: {
                if !$0 {
                    model.importFailure = nil
                }
            })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.importFailure?.reason ?? "")
        }
    }
}
