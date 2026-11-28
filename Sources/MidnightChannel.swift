// Copyright (c) 2026 Ignore Solutions
// SPDX-License-Identifier: MIT
//
// MidnightChannel
// Launcher window: walks through setup (Rosetta, Wine prefix + Steam, Steam login, game install), then plays
// Persona 4 Golden through the bundled engine script.

// Imports:
import SwiftUI;
import AppKit;
import UniformTypeIdentifiers;

// Single-window launcher: no window tabbing, and closing the window quits the app.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false;
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct MidnightChannelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate;
    @StateObject private var engine = Engine();

    var body: some Scene {
        Window("Midnight Channel", id: "main") {
            LauncherView()
                .environmentObject(engine)
                .frame(minWidth: 560, minHeight: 520)
                .onAppear { engine.StartPolling(); }
        }
        .windowResizability(.contentMinSize)
        .commands {
            // About window with the bundled licenses, instead of the standard About panel:
            CommandGroup(replacing: .appInfo) { AboutCommand(); }
            // Replaces "New Window" (Cmd-N):
            CommandGroup(replacing: .newItem) {
                Button("Back Up Saves") { engine.Run("Backing up saves", ["backup-saves"]); }
                    .keyboardShortcut("b");
                Button("Show Logs in Finder") { NSWorkspace.shared.open(engine.Home.appendingPathComponent("logs")); }
                Button("Show Data Folder in Finder") { NSWorkspace.shared.open(engine.Home); }
                Divider();
                Button("Stop Wine (Steam and Game)") { engine.Run("Stopping Wine", ["kill"]); }
            }
        }

        Window("About Midnight Channel", id: "about") {
            AboutView();
        }
        .windowResizability(.contentSize)
    }
}

struct LauncherView: View {
    @EnvironmentObject var engine: Engine;
    @State private var showNewRuntime = false;
    @State private var showCap = false;
    @State private var showLog = false;

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header:
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56);
                VStack(alignment: .leading, spacing: 2) {
                    Text("Midnight Channel").font(.title.bold());
                    Text("Persona 4 Golden on Apple Silicon").foregroundStyle(.secondary);
                }
            }

            // Setup checklist:
            GroupBox {
                VStack(spacing: 10) {
                    Step("Rosetta 2", loading: !engine.Loaded, done: engine.Yes("rosetta")) {
                        Button("Install") { engine.InstallRosetta(); }
                    }
                    Step("Wine and Steam", loading: !engine.Loaded, done: engine.Yes("prefix") && engine.Yes("steam")) {
                        Button("Set Up") { engine.Run("Setting up Wine and Steam", ["setup"]); }
                            .disabled(!engine.Yes("rosetta"));
                    }
                    Step("Logged in to Steam", loading: !engine.Loaded, done: engine.Yes("steam_login")) {
                        Button("Open Steam") { engine.Run("Opening Steam", ["steam", "--login"]); }
                            .disabled(!engine.Yes("steam"));
                    }
                    Step("Persona 4 Golden installed", loading: !engine.Loaded, done: engine.Yes("game")) {
                        Button("Import…") { ImportGame(); }.disabled(!engine.Yes("steam"));
                        Button("Install in Steam") { engine.Run("Opening Steam", ["steam", "--login"]); }
                            .disabled(!engine.Yes("steam_login"));
                    }
                }
                .padding(6)
            }

            // Play:
            HStack {
                Button(action: Play) {
                    Label(engine.Yes("game_running") ? "Playing" : "Play", systemImage: "play.fill")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity, minHeight: 36);
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!engine.Loaded || !Ready || engine.Busy != nil || engine.Yes("game_running"));
                Button("Open Steam") { engine.Run("Opening Steam", ["steam", "--login"]); }
                    .controlSize(.large)
                    .disabled(!engine.Yes("steam") || engine.Busy != nil);
            }

            // Activity:
            HStack(spacing: 8) {
                if let busy = engine.Busy {
                    ProgressView().controlSize(.small);
                    Text(busy + "…");
                } else if !engine.Loaded {
                    Text("Checking…");
                } else {
                    Image(systemName: engine.Yes("steam_running") ? "circle.fill" : "circle")
                        .foregroundStyle(engine.Yes("steam_running") ? .green : .secondary)
                        .font(.caption);
                    Text(engine.Yes("steam_running") ? "Steam is running" : "Steam is not running");
                }
                Spacer();
                Button(showLog ? "Hide Log" : "Show Log") { showLog.toggle(); }.buttonStyle(.link);
            }
            .foregroundStyle(.secondary);

            if showLog {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(engine.Output.isEmpty ? "No output yet." : engine.Output)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("end");
                    }
                    .frame(minHeight: 120)
                    .background(Color(nsColor: .textBackgroundColor))
                    .onChange(of: engine.Output) { _ in proxy.scrollTo("end", anchor: .bottom); }
                }
            }

            Spacer(minLength: 0);

            // Denuvo budget:
            Text(DenuvoLine).font(.footnote).foregroundStyle(.secondary);
        }
        .padding(20)
        .alert("New Wine runtime", isPresented: $showNewRuntime) {
            Button("Launch Anyway") { engine.Run("Playing Persona 4 Golden", ["run", "--accept-new-runtime"]); }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The bundled Wine runtime changed since your last launch (for example, after an update). Denuvo will likely count this launch as a new activation. Too many in one day locks the game for 24 hours.");
        }
        .alert("Daily runtime limit reached", isPresented: $showCap) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Launching would use another Denuvo activation today. Try again in 24 hours to avoid a lockout.");
        }
    }

    var Ready: Bool {
        engine.Yes("rosetta") && engine.Yes("prefix") && engine.Yes("steam") && engine.Yes("game");
    }

    var DenuvoLine: String {
        guard engine.Loaded else { return "Denuvo: checking…"; }
        let n = engine.Status["fingerprints_24h"] ?? "?";
        let cap = engine.Status["fingerprint_cap"] ?? "3";
        var s = "Denuvo: \(n) of \(cap) runtimes used in the last 24 hours.";
        if engine.Status["runtime_lock"] == "changed" { s += " The runtime changed since the last launch."; }
        return s;
    }

    func Play() {
        engine.Run("Playing Persona 4 Golden", ["run"]) { code in
            if code == gExitNewRuntime { showNewRuntime = true; }
            if code == gExitFingerprintCap { showCap = true; }
        };
    }

    // Import an existing install (e.g. from another Wine bottle) instead of downloading it again:
    func ImportGame() {
        let panel = NSOpenPanel();
        panel.message = "Choose the \"Persona 4 Golden\" folder (the one containing P4G.exe)";
        panel.canChooseDirectories = true;
        panel.canChooseFiles = false;
        guard panel.runModal() == .OK, let url = panel.url else { return; }
        engine.Run("Importing Persona 4 Golden", ["import-game", url.path]);
    }
}

// One row of the setup checklist:
struct Step<Actions: View>: View {
    let title: String;
    let loading: Bool;
    let done: Bool;
    let actions: Actions;

    init(_ title: String, loading: Bool, done: Bool, @ViewBuilder actions: () -> Actions) {
        self.title = title;
        self.loading = loading;
        self.done = done;
        self.actions = actions();
    }

    var body: some View {
        HStack {
            if loading {
                // Same footprint as the status icon, so rows don't shift when the check returns:
                ProgressView().controlSize(.small).frame(width: 20, height: 20);
            } else {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? .green : .secondary)
                    .font(.title3)
                    .frame(width: 20, height: 20);
            }
            Text(title);
            Spacer();
            if !loading && !done { actions; }
        }
    }
}
