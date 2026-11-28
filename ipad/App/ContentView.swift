import PhotosUI
import SwiftUI

struct ContentView: View {
    @StateObject private var model = SnowModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var picked: PhotosPickerItem?
    @State private var photo: UIImage? = ContentView.savedPhoto()
    @State private var showsPicker = false
    @State private var dragStart: [UInt32: CGPoint] = [:]

    private var paused: Bool { !model.isOn || lowPower || scenePhase != .active }

    var body: some View {
        GeometryReader { screen in
            ZStack(alignment: .topLeading) {
                background
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { model.sweep(to: $0.location) }
                        .onEnded { _ in model.endSweep() })
                ForEach(model.cards) { card in
                    CardView { model.close(card) }
                        .frame(width: card.size.width, height: card.size.height)
                        .offset(x: card.origin.x, y: card.origin.y)
                        .gesture(DragGesture(coordinateSpace: .named("screen"))
                            .onChanged { value in
                                let start = dragStart[card.id] ?? card.origin
                                dragStart[card.id] = start
                                model.drag(card, to: CGPoint(x: start.x + value.translation.width,
                                                             y: max(0, start.y + value.translation.height)))
                            }
                            .onEnded { _ in
                                dragStart[card.id] = nil
                                model.endDrag()
                            })
                }
                MetalSnowView(model: model, paused: paused)
                    .allowsHitTesting(false)
                controls(screen.size)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(24)
            }
            .coordinateSpace(name: "screen")
            .onAppear { model.resize(to: screen.size) }
            .onChange(of: screen.size) { _, size in model.resize(to: size) }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .photosPicker(isPresented: $showsPicker, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                photo = image
                try? data.write(to: ContentView.photoURL)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        // the screen stays awake while the snow is on show
        .onChange(of: paused, initial: true) { _, isPaused in UIApplication.shared.isIdleTimerDisabled = !isPaused }
    }

    @ViewBuilder private var background: some View {
        if let photo {
            Image(uiImage: photo).resizable().scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        } else {
            LinearGradient(colors: [Color(red: 0.06, green: 0.1, blue: 0.19), Color(red: 0.17, green: 0.25, blue: 0.4)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    private func controls(_ size: CGSize) -> some View {
        VStack(alignment: .trailing, spacing: 12) {
            if lowPower {
                Text("저전력 모드라 쉬는 중").padding(10).background(.ultraThinMaterial, in: Capsule())
            }
            Menu {
                Toggle("눈 켜기", isOn: $model.isOn)
                Button("눈 날리기", systemImage: "wind") { model.blow() }
                Picker("눈 양", selection: $model.amount) {
                    Text("적게").tag(SnowAmount.light)
                    Text("보통").tag(SnowAmount.normal)
                    Text("많이").tag(SnowAmount.heavy)
                }
                .pickerStyle(.menu)
                Toggle("카드에 눈 쌓기", isOn: $model.piles)
                Divider()
                Button("카드 추가", systemImage: "plus.rectangle") { model.addCard(in: size) }
                Button("배경 사진 고르기", systemImage: "photo") { showsPicker = true }
                if photo != nil {
                    Button("기본 배경", systemImage: "moon.stars") {
                        photo = nil
                        try? FileManager.default.removeItem(at: ContentView.photoURL)
                    }
                }
            } label: {
                Image(systemName: "snowflake").font(.title).padding(16)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("눈 설정")
        }
    }

    private static var photoURL: URL {
        URL.documentsDirectory.appending(path: "background.img")
    }

    private static func savedPhoto() -> UIImage? {
        (try? Data(contentsOf: photoURL)).flatMap(UIImage.init(data:))
    }
}

private struct CardView: View {
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").font(.title3)
                }
                .accessibilityLabel("카드 닫기")
                Spacer()
            }
            .padding(10)
            Divider()
            Spacer()
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}
