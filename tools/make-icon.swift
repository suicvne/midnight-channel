// Copyright (c) 2026 Ignore Solutions
// SPDX-License-Identifier: MIT
//
// make-icon.swift
// Draws the Midnight Channel app icon (a yellow CRT television showing static, in the rain) at 1024x1024.
// Usage: swift tools/make-icon.swift <out.png>

// Imports:
import AppKit;
import CoreGraphics;

let gSize: CGFloat = 1024;
let gYellow = CGColor(red: 1.0, green: 0.84, blue: 0.0, alpha: 1);

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png";
let cs = CGColorSpaceCreateDeviceRGB();
let ctx = CGContext(data: nil, width: Int(gSize), height: Int(gSize), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!;

// Background: macOS icon grid squircle (824pt body inset 100pt), near-black with a faint purple night tint:
let body = CGRect(x: 100, y: 100, width: 824, height: 824);
let bg = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil);
ctx.addPath(bg);
ctx.clip();
let grad = CGGradient(colorsSpace: cs, colors: [CGColor(red: 0.13, green: 0.10, blue: 0.20, alpha: 1),
                                                CGColor(red: 0.02, green: 0.02, blue: 0.04, alpha: 1)] as CFArray,
                      locations: [0, 1])!;
ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: []);

// Rain:
ctx.setStrokeColor(CGColor(red: 0.55, green: 0.6, blue: 0.75, alpha: 0.28));
ctx.setLineWidth(5);
ctx.setLineCap(.round);
var seed: UInt64 = 4;
func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31); }
for _ in 0..<70 {
    let x = 100 + rnd() * 900, y = 100 + rnd() * 860, l = 40 + rnd() * 50;
    ctx.move(to: CGPoint(x: x, y: y));
    ctx.addLine(to: CGPoint(x: x - l * 0.3, y: y - l));
}
ctx.strokePath();

// Antennas:
ctx.setStrokeColor(gYellow);
ctx.setLineWidth(22);
ctx.move(to: CGPoint(x: 470, y: 690)); ctx.addLine(to: CGPoint(x: 380, y: 830));
ctx.move(to: CGPoint(x: 554, y: 690)); ctx.addLine(to: CGPoint(x: 650, y: 850));
ctx.strokePath();

// Cabinet:
let cabinet = CGRect(x: 220, y: 250, width: 584, height: 450);
ctx.addPath(CGPath(roundedRect: cabinet, cornerWidth: 70, cornerHeight: 70, transform: nil));
ctx.setFillColor(gYellow);
ctx.fillPath();

// Feet:
ctx.fill(CGRect(x: 300, y: 215, width: 60, height: 40));
ctx.fill(CGRect(x: 664, y: 215, width: 60, height: 40));

// Screen with static and scanlines:
let screen = CGRect(x: 268, y: 300, width: 420, height: 350);
let screenPath = CGPath(roundedRect: screen, cornerWidth: 60, cornerHeight: 60, transform: nil);
ctx.saveGState();
ctx.addPath(screenPath);
ctx.clip();
ctx.setFillColor(CGColor(gray: 0.08, alpha: 1));
ctx.fill(screen);
let cell: CGFloat = 14;
var y = screen.minY;
while y < screen.maxY {
    var x = screen.minX;
    while x < screen.maxX {
        ctx.setFillColor(CGColor(gray: 0.15 + rnd() * 0.75, alpha: 1));
        ctx.fill(CGRect(x: x, y: y, width: cell, height: cell * 0.6));
        x += cell;
    }
    y += cell;
}
ctx.restoreGState();

// Knobs:
ctx.setFillColor(CGColor(red: 0.1, green: 0.08, blue: 0.12, alpha: 1));
ctx.fillEllipse(in: CGRect(x: 714, y: 560, width: 56, height: 56));
ctx.fillEllipse(in: CGRect(x: 714, y: 470, width: 56, height: 56));

// Write PNG:
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!);
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out));
