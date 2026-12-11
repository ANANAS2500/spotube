// Copyright (C) 2026 Kingkor Roy Tirtho and Spotube Contributors
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.

import UIKit
import SwiftUI
import ComposeApp

struct ComposeView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        MainViewControllerKt.MainViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

struct ContentView: View {
    @StateObject private var gate = LicenseGate()

    var body: some View {
        ZStack {
            if gate.isUnlocked {
                ComposeView()
                    .ignoresSafeArea()
            } else {
                LockScreenView(gate: gate)
            }
        }
        .onAppear {
            gate.checkStoredCode()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            gate.checkStoredCode()
        }
    }
}

private struct LockScreenView: View {
    @ObservedObject var gate: LicenseGate

    var body: some View {
        VStack(spacing: 16) {
            Text("Adgang kræves")
                .font(.title2.bold())

            TextField("Kode (f.eks. Testenhed)", text: $gate.codeInput)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if let error = gate.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
            }

            Button(gate.isChecking ? "Tjekker..." : "Lås op") {
                gate.verifyCurrentInput()
            }
            .buttonStyle(.borderedProminent)
            .disabled(gate.isChecking)
        }
        .padding(24)
    }
}

@MainActor
private final class LicenseGate: ObservableObject {
    private let projectId = "verify-1508a"
    private let collection = "Devices"
    private let storageKey = "spotube_device_code"

    @Published var codeInput: String
    @Published var isUnlocked = false
    @Published var isChecking = false
    @Published var errorMessage: String?

    init() {
        self.codeInput = UserDefaults.standard.string(forKey: storageKey) ?? ""
    }

    func checkStoredCode() {
        let saved = (UserDefaults.standard.string(forKey: storageKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !saved.isEmpty else {
            isUnlocked = false
            return
        }
        codeInput = saved
        Task { await verify(code: saved) }
    }

    func verifyCurrentInput() {
        let cleaned = codeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            errorMessage = "Skriv din kode."
            return
        }
        Task { await verify(code: cleaned) }
    }

    private func verify(code: String) async {
        isChecking = true
        errorMessage = nil
        defer { isChecking = false }

        let host = "firestore." + "googleapis.com"
        let endpoint = "https://" + host + "/v1/projects/"
            + projectId
            + "/databases/(default)/documents/"
            + collection
            + "/"

        guard let encoded = code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: endpoint + encoded) else {
            isUnlocked = false
            errorMessage = "Ugyldig kode."
            return
        }

        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                isUnlocked = false
                errorMessage = "Koden blev ikke fundet."
                return
            }

            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let fields = json?["fields"] as? [String: Any]
            let aktivField = fields?["Aktiv"] as? [String: Any]
            let isActive = aktivField?["booleanValue"] as? Bool ?? false

            if isActive {
                UserDefaults.standard.set(code, forKey: storageKey)
                isUnlocked = true
            } else {
                isUnlocked = false
                errorMessage = "Adgang er sat på pause."
            }
        } catch {
            isUnlocked = false
            errorMessage = "Ingen forbindelse. Prøv igen."
        }
    }
}
