import SwiftUI

@main
struct KothaLikhoApp: App {
    @StateObject private var session = Session.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .onOpenURL { url in
                    // The keyboard opens kothalikho://start when the microphone session is not running.
                    if url.host == "start" { session.start() }
                }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var session: Session
    @State private var cfg = Config.load()
    @State private var saved = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("মাইক সেশন") {
                    HStack {
                        Circle().fill(session.running ? Color.red : Color.gray).frame(width: 10, height: 10)
                        Text(session.status).font(.callout)
                    }
                    if session.running {
                        Text("এখন উপরের বাঁ কোণের ◀ চেপে আগের অ্যাপে ফিরে যান।")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("সেশন বন্ধ করুন", role: .destructive) { session.stop() }
                    } else {
                        Button("সেশন চালু করুন") { session.start() }
                    }
                    if !session.lastText.isEmpty {
                        Text("শেষ লেখা: \(session.lastText)").font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("সেটিংস") {
                    SecureField("Gemini API কি", text: $cfg.sttKey)
                    Picker("ভাষা", selection: $cfg.language) {
                        Text("বাংলা (বাংলাদেশ)").tag("bn-BD")
                        Text("English").tag("en-US")
                        Text("অটো-ডিটেক্ট").tag("")
                    }
                    Picker("মোড", selection: $cfg.mode) {
                        Text("ম্যানুয়াল (যা বলি তাই)").tag("manual")
                        Text("অটো (নিজে ঠিক হবে)").tag("auto")
                    }
                    Toggle("দাঁড়ি-কমা বসানো", isOn: $cfg.punctuate)
                    Toggle("লাইভ মোড (দ্রুত)", isOn: $cfg.liveMode)
                    Button("সেভ") { cfg.save(); saved = "সেভ হয়েছে ✓" }
                    if !saved.isEmpty { Text(saved).font(.footnote).foregroundStyle(.secondary) }
                }

                Section("কিবোর্ড চালু করবেন যেভাবে (একবারই)") {
                    Text("১. iPhone Settings → General → Keyboard → Keyboards → Add New Keyboard → Kotha Likho")
                    Text("২. তালিকায় Kotha Likho চাপুন → Allow Full Access চালু করুন")
                    Text("৩. যেকোনো অ্যাপে লেখার সময় 🌐 চেপে Kotha Likho কিবোর্ডে যান, মাইক চাপুন")
                    Text("Full Access লাগে কারণ কিবোর্ড আর এই অ্যাপ নিজেদের মধ্যে কথা বলে। কিবোর্ড নিজে ইন্টারনেটে কিছু পাঠায় না।")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Kotha Likho")
        }
    }
}
