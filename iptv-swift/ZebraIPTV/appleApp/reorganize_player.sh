#!/bin/bash

# Script to reorganize player directory structure
cd appleApp-tvOS/Player || exit 1

echo "🔄 Reorganizing Player directory structure..."

# Create new directory structure
mkdir -p Core/Protocols
mkdir -p Core/Factory
mkdir -p Core/Analyzer
mkdir -p Implementations/AVPlayer/FFmpeg
mkdir -p Implementations/MPV
mkdir -p Implementations/VLC/Components
mkdir -p Utilities/Cache
mkdir -p Views/Shared

# Move Core files
echo "📁 Organizing Core files..."
mv Core/PlayerProtocol.swift Core/Protocols/ 2>/dev/null || true
mv Core/PlayerFactory.swift Core/Factory/ 2>/dev/null || true
mv Core/StreamFormatAnalyzer.swift Core/Analyzer/ 2>/dev/null || true

# Move AVPlayer implementation
echo "📁 Organizing AVPlayer implementation..."
mv Core/AVPlayerWrapper.swift Implementations/AVPlayer/ 2>/dev/null || true
mv Views/AVPlayerWrapperView.swift Implementations/AVPlayer/ 2>/dev/null || true

# Move MPV implementation
echo "📁 Organizing MPV implementation..."
mv Core/MPVPlayerWrapper.swift Implementations/MPV/ 2>/dev/null || true
mv Core/MPVPlayerWrapper+PlayerProtocol.swift Implementations/MPV/ 2>/dev/null || true
mv Core/MetalLayer.swift Implementations/MPV/ 2>/dev/null || true
mv Views/MPVPlayerView.swift Implementations/MPV/ 2>/dev/null || true
mv ViewRepresentables/MPVPlayerViewRepresentable.swift Implementations/MPV/ 2>/dev/null || true
mv ViewControllers/MPVPlayerViewController.swift Implementations/MPV/ 2>/dev/null || true

# Move VLC implementation
echo "📁 Organizing VLC implementation..."
mv Core/VLCPlayerWrapper.swift Implementations/VLC/ 2>/dev/null || true
mv Views/VLCPlayerWrapperView.swift Implementations/VLC/ 2>/dev/null || true
mv ViewRepresentables/VLCPlayerViewRepresentable.swift Implementations/VLC/ 2>/dev/null || true
mv ViewControllers/VLCPlayerViewController.swift Implementations/VLC/ 2>/dev/null || true
mv Components/VLCMetaButtons.swift Implementations/VLC/Components/ 2>/dev/null || true
mv Components/VLCSeekBar.swift Implementations/VLC/Components/ 2>/dev/null || true
mv Components/VLCTrackSelectionModal.swift Implementations/VLC/Components/ 2>/dev/null || true

# Move Utilities
echo "📁 Organizing Utilities..."
mv Core/TrailerPrefetcher.swift Utilities/ 2>/dev/null || true
mv Core/PerformanceSessionTracker.swift Utilities/ 2>/dev/null || true

# Move shared views
echo "📁 Organizing shared views..."
mv Views/PlayerDebugStatsOverlay.swift Views/Shared/ 2>/dev/null || true
mv Views/PerformanceReportView.swift Views/Shared/ 2>/dev/null || true
mv Views/PlayerStorageOverlayView.swift Views/Shared/ 2>/dev/null || true
mv Views/PlayerLogsOverlay.swift Views/Shared/ 2>/dev/null || true

# Clean up empty directories
echo "🧹 Cleaning up empty directories..."
rmdir Core 2>/dev/null || true
rmdir ViewRepresentables 2>/dev/null || true
rmdir ViewControllers 2>/dev/null || true
rmdir Components 2>/dev/null || true

echo "✅ Player directory reorganization complete!"
echo ""
echo "New structure:"
find . -type d | grep -v "^\.$" | sort
