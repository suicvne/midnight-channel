// Copyright (c) 2026 Ignore Solutions
// SPDX-License-Identifier: MIT
//
// Engine
// Runs Resources/midnight-channel.sh (the bundled engine script) and publishes its state and output.

// Imports:
import Foundation;
import AppKit;

// Exit codes from midnight-channel.sh's Denuvo guard:
let gExitNewRuntime: Int32 = 3;
let gExitFingerprintCap: Int32 = 4;

@MainActor
final class Engine: ObservableObject {
    @Published var Status: [String: String] = [:];
    @Published var Output: String = "";
    @Published var Busy: String? = nil;          // label of the running operation, nil when idle
    @Published var Loaded = false;               // false until the first status check returns

    let Script = Bundle.main.url(forResource: "midnight-channel", withExtension: "sh")!;
    private var Poller: Timer?;
    private var PollTicks = 0;

    func Yes(_ key: String) -> Bool { Status[key] == "yes" }

    var Home: URL {
        URL(fileURLWithPath: Status["home"] ?? NSHomeDirectory() + "/Library/Application Support/Midnight Channel");
    }

    // Poll the cheap status every 10 s, so Steam/game running state stays current. Each check spawns about 15
    // processes, so while the game runs poll only every 30 s (Run's termination handler refreshes on exit anyway):
    func StartPolling() {
        Refresh(full: false);                    // fast first answer for the checklist
        Refresh(full: true);                     // then the runtime hash for the Denuvo lock
        Poller = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { @MainActor in
                self.PollTicks += 1;
                if self.Yes("game_running") && self.PollTicks % 3 != 0 { return; }
                self.Refresh(full: false);
            }
        };
    }

    func Refresh(full: Bool) {
        let args = full ? ["status", "--full"] : ["status"];
        Task.detached {
            let (_, out) = Engine.Capture(self.Script, args);
            var s: [String: String] = [:];
            for line in out.split(separator: "\n") {
                let kv = line.split(separator: "=", maxSplits: 1).map(String.init);
                if kv.count == 2 { s[kv[0]] = kv[1]; }
            }
            let parsed = s;
            await MainActor.run {
                // Keep the last full runtime_lock result across cheap polls:
                var next = parsed;
                if next["runtime_lock"] == "unknown", let old = self.Status["runtime_lock"] { next["runtime_lock"] = old; }
                self.Status = next;
                self.Loaded = true;
            }
        };
    }

    // Run an engine command, streaming its output; calls done with the exit code.
    func Run(_ label: String, _ args: [String], done: ((Int32) -> Void)? = nil) {
        guard Busy == nil else { return; }
        Busy = label;
        Output += "\n$ midnight-channel.sh \(args.joined(separator: " "))\n";
        let p = Process();
        p.executableURL = Script;
        p.arguments = args;
        let pipe = Pipe();
        p.standardOutput = pipe;
        p.standardError = pipe;
        pipe.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData;
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return; }
            Task { @MainActor in self.Output += text; }
        };
        p.terminationHandler = { proc in
            pipe.fileHandleForReading.readabilityHandler = nil;
            let code = proc.terminationStatus;
            Task { @MainActor in
                self.Busy = nil;
                self.Refresh(full: true);
                done?(code);
            }
        };
        do {
            try p.run();
        } catch {
            Output += "failed to start engine: \(error)\n";
            Busy = nil;
        }
    }

    // Rosetta 2 needs an administrator prompt; softwareupdate does the install.
    func InstallRosetta() {
        Busy = "Installing Rosetta 2";
        Task.detached {
            let script = "do shell script \"/usr/sbin/softwareupdate --install-rosetta --agree-to-license\" with administrator privileges";
            let (_, out) = Engine.Capture(URL(fileURLWithPath: "/usr/bin/osascript"), ["-e", script]);
            await MainActor.run {
                self.Output += out;
                self.Busy = nil;
                self.Refresh(full: true);
            };
        };
    }

    nonisolated static func Capture(_ exe: URL, _ args: [String]) -> (Int32, String) {
        let p = Process();
        p.executableURL = exe;
        p.arguments = args;
        let pipe = Pipe();
        p.standardOutput = pipe;
        p.standardError = pipe;
        do { try p.run(); } catch { return (-1, "\(error)\n"); }
        let data = pipe.fileHandleForReading.readDataToEndOfFile();
        p.waitUntilExit();
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "");
    }
}
