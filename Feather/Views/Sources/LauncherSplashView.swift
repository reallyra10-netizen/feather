import SwiftUI

struct LauncherSplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 26) {
                Image("LauncherLogo").resizable().scaledToFit().frame(width: 132, height: 132)
                    .scaleEffect(pulse && !reduceMotion ? 1.06 : 1)
                    .opacity(pulse && !reduceMotion ? 1 : 0.75)
                ProgressView().tint(.white)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityLabel("RYO GAMES loading")
    }
}
