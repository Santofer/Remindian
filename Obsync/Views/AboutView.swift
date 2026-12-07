import SwiftUI

struct AboutView: View {
    private let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.2.0"
    private let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "3"
    private let githubURL = "https://github.com/Santofer/Remindian"
    #if !APPSTORE
    private let buyMeCoffeeURL = "https://buymeacoffee.com/santofer"

    @StateObject private var updater = UpdaterService.shared
    #else
    @StateObject private var tipJar = TipJar()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif

    var body: some View {
        VStack(spacing: 16) {
            // App icon
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .cornerRadius(20)
                .shadow(radius: 4)

            // App name & version
            Text("Remindian")
                .font(.title)
                .fontWeight(.bold)

            Text("Version \(appVersion) (\(buildNumber))")
                .font(.caption)
                .foregroundColor(.secondary)

            // Tagline
            Text("Sync your tasks between Obsidian, Apple Reminders & Things 3")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Divider()
                .frame(width: 240)

            // Author & info
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("Made by")
                        .foregroundColor(.secondary)
                    Text("Santofer")
                        .fontWeight(.medium)
                }
                .font(.callout)

                HStack(spacing: 4) {
                    Image(systemName: "lock.open.fill")
                        .foregroundColor(.green)
                        .font(.caption)
                    Text("Open Source")
                        .fontWeight(.medium)
                }
                .font(.callout)
            }

            Divider()
                .frame(width: 240)

            #if !APPSTORE
            // Update section
            if updater.updateAvailable {
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.circle.fill")
                            .foregroundColor(.blue)
                        Text("Update available: \(updater.latestVersion)")
                            .fontWeight(.medium)
                    }
                    .font(.callout)

                    Button(action: {
                        updater.downloadUpdate()
                    }) {
                        HStack {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("Download Update")
                        }
                        .frame(width: 200)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(action: {
                        updater.openReleasePage()
                    }) {
                        Text("View Release Notes")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.accentColor)
                }
            } else {
                Button(action: {
                    Task { await updater.checkForUpdates(silent: false) }
                }) {
                    HStack {
                        if updater.isChecking {
                            ProgressView()
                                .controlSize(.small)
                                .padding(.trailing, 2)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(updater.isChecking ? "Checking..." : "Check for Updates")
                    }
                    .frame(width: 200)
                }
                .buttonStyle(.bordered)
                .disabled(updater.isChecking)

                if updater.upToDate {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.caption)
                        Text("You're up to date!")
                            .fontWeight(.medium)
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                } else if let lastCheck = updater.lastCheckDate {
                    Text("Last checked: \(lastCheck, style: .relative) ago")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            if let error = updater.errorMessage {
                Text(error)
                    .font(.caption2)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .frame(width: 260)
            }
            #endif

            // Action buttons
            VStack(spacing: 10) {
                Button(action: {
                    if let url = URL(string: githubURL) {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    HStack {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                        Text("View on GitHub")
                    }
                    .frame(width: 200)
                }
                .buttonStyle(.bordered)

                #if !APPSTORE
                // Buy Me a Coffee button
                Button(action: {
                    if let url = URL(string: buyMeCoffeeURL) {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    HStack(spacing: 6) {
                        Text("\u{2615}")
                            .font(.body)
                        Text("Buy Me a Coffee")
                            .fontWeight(.medium)
                    }
                    .frame(width: 200)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                #endif
            }

            #if APPSTORE
            tipSection
            #endif

            Text("Free and open source under the MIT License")
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.top, 2)
        }
        .padding(30)
        #if APPSTORE
        .frame(width: 340, height: tipJar.products.isEmpty ? 450 : 620)
        .overlay {
            if tipJar.state == .thanked && !reduceMotion { ConfettiView() }
        }
        .task { await tipJar.load() }
        #else
        .frame(width: 340, height: 580)
        #endif
    }

    #if APPSTORE
    @ViewBuilder
    private var tipSection: some View {
        if tipJar.products.isEmpty {
            // The menu's "Leave a Tip…" row lands here, so say why there is nothing to tap.
            if tipJar.loaded {
                Text("Tips are unavailable right now.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else {
            VStack(spacing: 8) {
                Text("Remindian is free. If it saves you time, you can leave a tip.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 260)

                ForEach(tipJar.products, id: \.id) { product in
                    Button(action: { Task { await tipJar.buy(product) } }) {
                        HStack {
                            Text(verbatim: product.displayName)
                            Spacer()
                            Text(verbatim: product.displayPrice)
                                .foregroundColor(.secondary)
                        }
                        .frame(width: 180)
                    }
                    .buttonStyle(.bordered)
                    .disabled(tipJar.state == .purchasing)
                }

                switch tipJar.state {
                case .purchasing:
                    ProgressView().controlSize(.small)
                case .thanked:
                    Label("Thank you!", systemImage: "heart.fill")
                        .font(.headline)
                        .foregroundColor(.pink)
                case .failed(let message):
                    Text(verbatim: message)
                        .font(.caption2)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .frame(width: 260)
                default:
                    EmptyView()
                }
            }
        }
    }
    #endif
}

#if APPSTORE
/// One burst of falling paper after a tip. Decorative only.
private struct ConfettiView: View {
    @State private var fall = false
    private let colors: [Color] = [.purple, .blue, .pink, .orange, .green, .yellow]

    var body: some View {
        GeometryReader { geo in
            ForEach(0..<70, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(colors[i % colors.count])
                    .frame(width: 6, height: 10)
                    .rotationEffect(.degrees(fall ? Double(i * 47) : 0))
                    .position(x: CGFloat((i * 53) % 100) / 100 * geo.size.width,
                              y: fall ? geo.size.height + 20 : -20)
                    .animation(.easeIn(duration: 1.6 + Double(i % 7) * 0.2).delay(Double(i % 10) * 0.06), value: fall)
            }
        }
        .allowsHitTesting(false)
        .onAppear { fall = true }
    }
}
#endif

#Preview {
    AboutView()
}
