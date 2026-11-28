// swift-tools-version: 5.9
// Copyright (c) 2026 Ignore Solutions
// SPDX-License-Identifier: MIT

import PackageDescription;

let package = Package(
    name: "MidnightChannel",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MidnightChannel", targets: ["MidnightChannel"])
    ],
    targets: [
        .executableTarget(name: "MidnightChannel", path: "Sources")
    ]
);
