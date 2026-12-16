import SwiftUI

struct PairingSheet: View {
    @EnvironmentObject var client: DeckSocketClient
    @StateObject private var bonjour = BonjourBrowser()
    @Environment(\.presentationMode) private var presentationMode

    @State private var showScanner = false
    @State private var manualHost = ""
    @State private var manualPort = "51820"
    @State private var manualToken = ""
    @State private var errorText: String?

    var body: some View {
        NavigationView {
            ScrollView {
                HStack(alignment: .top, spacing: 14) {
                    // Left column: QR & Bonjour
                    VStack(alignment: .leading, spacing: 12) {
                        Button(action: { showScanner = true }) {
                            HStack {
                                Image(systemName: "qrcode.viewfinder")
                                    .font(.system(size: 20, weight: .bold))
                                Text("Quét mã QR từ PC Companion")
                                    .font(.system(size: 14, weight: .bold))
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                            .foregroundColor(.white)
                            .padding(14)
                            .background(Color(hex: "#0284C7"))
                            .cornerRadius(12)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Máy tính trong mạng (mDNS)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.gray)
                                Spacer()
                                Button("Tìm lại") {
                                    bonjour.discoveredHosts.removeAll()
                                    bonjour.start()
                                }
                                .font(.system(size: 12, weight: .medium))
                            }

                            if bonjour.discoveredHosts.isEmpty {
                                Text("Đang tìm DeckPulse trên Wi-Fi LAN / USB Hotspot...")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                                    .padding(.vertical, 8)
                            } else {
                                ForEach(bonjour.discoveredHosts) { item in
                                    Button(action: {
                                        manualHost = item.host
                                        manualPort = String(item.port)
                                    }) {
                                        HStack {
                                            Image(systemName: "laptopcomputer")
                                                .foregroundColor(.cyan)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.name)
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundColor(.white)
                                                Text("\(item.host):\(item.port)")
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundColor(.gray)
                                            }
                                            Spacer()
                                            Text("Chọn")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(.cyan)
                                        }
                                        .padding(10)
                                        .background(Color(hex: "#0F172A"))
                                        .cornerRadius(8)
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .background(Color(hex: "#1E293B"))
                        .cornerRadius(12)
                    }
                    .frame(maxWidth: .infinity)

                    // Right column: Manual connection
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Kết nối thủ công / USB Hotspot")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.gray)

                        TextField("IP máy tính (VD: 192.168.1.50)", text: $manualHost)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(9)
                            .background(Color(hex: "#0F172A"))
                            .cornerRadius(8)

                        TextField("Port (mặc định 51820)", text: $manualPort)
                            .keyboardType(.numberPad)
                            .padding(9)
                            .background(Color(hex: "#0F172A"))
                            .cornerRadius(8)

                        TextField("Pairing Token", text: $manualToken)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .padding(9)
                            .background(Color(hex: "#0F172A"))
                            .cornerRadius(8)

                        if let errorText {
                            Text(errorText)
                                .font(.system(size: 12))
                                .foregroundColor(.red)
                        }

                        HStack(spacing: 10) {
                            Button("Kết nối ngay") {
                                connectManual()
                            }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(hex: "#16A34A"))
                            .cornerRadius(8)

                            if client.pairingConfig != nil {
                                Button("Xóa ghép nối") {
                                    client.clearPairing()
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.red)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 10)
                                .background(Color.red.opacity(0.15))
                                .cornerRadius(8)
                            }
                        }
                    }
                    .padding(12)
                    .background(Color(hex: "#1E293B"))
                    .cornerRadius(12)
                    .frame(maxWidth: .infinity)
                }
                .padding(16)
            }
            .background(Color(hex: "#0F172A").ignoresSafeArea())
            .navigationTitle("Ghép nối với Windows PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .onAppear {
                if let cfg = client.pairingConfig {
                    manualHost = cfg.hosts.first ?? ""
                    manualPort = String(cfg.port)
                    manualToken = cfg.token
                }
                bonjour.start()
            }
            .onDisappear {
                bonjour.stop()
            }
            .fullScreenCover(isPresented: $showScanner) {
                QRScannerView(
                    onScanned: { code in
                        showScanner = false
                        if let parsed = DeckSocketClient.parsePairingUri(code) {
                            client.applyPairing(parsed)
                            presentationMode.wrappedValue.dismiss()
                        } else {
                            errorText = "Mã QR không đúng định dạng DeckPulse."
                        }
                    },
                    onCancel: {
                        showScanner = false
                    }
                )
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func connectManual() {
        let host = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = Int(manualPort.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 51820

        guard !host.isEmpty, !token.isEmpty else {
            errorText = "Vui lòng nhập đủ IP và Pairing Token."
            return
        }

        errorText = nil
        let cfg = PairingConfig(hosts: [host], port: port, token: token, pcName: "Windows PC")
        client.applyPairing(cfg)
        presentationMode.wrappedValue.dismiss()
    }
}
