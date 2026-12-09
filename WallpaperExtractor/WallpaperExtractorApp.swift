//
//  WallpaperExtractorApp.swift
//  WallpaperExtractor
//
//  Created by TrinityHades on 11/2/25.
//

import SwiftUI

@main
struct WallpaperExtractorApp: App {
    @StateObject private var extractor = PackageExtractor()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(extractor)
                .frame(minWidth: 900, minHeight: 600)
                .onAppear {
                    // Cleanup temp directory once at launch
                    extractor.cleanupTemporaryRawDirectory()
                    let args = CommandLine.arguments
                    if let idx = args.firstIndex(of: "--open"), idx + 1 < args.count {
                        let targetURL = URL(fileURLWithPath: args[idx + 1])
                        Task {
                            try? await extractor.extractPackage(from: targetURL)
                        }
                    }
                }
                .onOpenURL { url in
                    Task {
                        try? await extractor.extractPackage(from: url)
                    }
                }
        }
    }
}
