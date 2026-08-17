#!/usr/bin/env ruby

require 'xcodeproj'

# Open the project
project_path = 'appleApp.xcodeproj'
project = Xcodeproj::Project.open(project_path)

# Find the tvOS target
target = project.targets.find { |t| t.name == 'appleApp-tvOS' }

unless target
  puts "❌ Could not find appleApp-tvOS target"
  exit 1
end

# Find the Player group
tvos_group = project.main_group['appleApp-tvOS']
player_group = tvos_group['Player']

unless player_group
  puts "❌ Could not find Player group"
  exit 1
end

puts "🔄 Updating Player group structure..."

# Remove old Core, ViewRepresentables, ViewControllers, Components groups if empty
['Core', 'ViewRepresentables', 'ViewControllers', 'Components'].each do |old_group_name|
  old_group = player_group[old_group_name]
  if old_group && old_group.children.empty?
    old_group.remove_from_project
    puts "🗑️ Removed empty group: #{old_group_name}"
  end
end

# Create new group structure
core_group = player_group.find_subpath('Core', true) || player_group.new_group('Core')
protocols_group = core_group.find_subpath('Protocols', true) || core_group.new_group('Protocols')
factory_group = core_group.find_subpath('Factory', true) || core_group.new_group('Factory')
analyzer_group = core_group.find_subpath('Analyzer', true) || core_group.new_group('Analyzer')

implementations_group = player_group.find_subpath('Implementations', true) || player_group.new_group('Implementations')
avplayer_group = implementations_group.find_subpath('AVPlayer', true) || implementations_group.new_group('AVPlayer')
ffmpeg_group = avplayer_group.find_subpath('FFmpeg', true) || avplayer_group.new_group('FFmpeg')
mpv_group = implementations_group.find_subpath('MPV', true) || implementations_group.new_group('MPV')
vlc_group = implementations_group.find_subpath('VLC', true) || implementations_group.new_group('VLC')
vlc_components_group = vlc_group.find_subpath('Components', true) || vlc_group.new_group('Components')

utilities_group = player_group.find_subpath('Utilities', true) || player_group.new_group('Utilities')
cache_group = utilities_group.find_subpath('Cache', true) || utilities_group.new_group('Cache')

views_group = player_group['Views']
shared_views_group = views_group.find_subpath('Shared', true) || views_group.new_group('Shared')

puts "✅ Created new group structure"

# Set physical paths for groups
core_group.set_path('Core')
protocols_group.set_path('Protocols')
factory_group.set_path('Factory')
analyzer_group.set_path('Analyzer')

implementations_group.set_path('Implementations')
avplayer_group.set_path('AVPlayer')
ffmpeg_group.set_path('FFmpeg')
mpv_group.set_path('MPV')
vlc_group.set_path('VLC')
vlc_components_group.set_path('Components')

utilities_group.set_path('Utilities')
cache_group.set_path('Cache')

shared_views_group.set_path('Shared')

# Update all file references to use correct groups (relative paths)
file_mappings = {
  'PlayerProtocol.swift' => { group: protocols_group, path: 'Core/Protocols' },
  'PlayerFactory.swift' => { group: factory_group, path: 'Core/Factory' },
  'StreamFormatAnalyzer.swift' => { group: analyzer_group, path: 'Core/Analyzer' },

  'AVPlayerWrapper.swift' => { group: avplayer_group, path: 'Implementations/AVPlayer' },
  'AVPlayerWrapperView.swift' => { group: avplayer_group, path: 'Implementations/AVPlayer' },

  'MPVPlayerWrapper.swift' => { group: mpv_group, path: 'Implementations/MPV' },
  'MPVPlayerWrapper+PlayerProtocol.swift' => { group: mpv_group, path: 'Implementations/MPV' },
  'MetalLayer.swift' => { group: mpv_group, path: 'Implementations/MPV' },
  'MPVPlayerView.swift' => { group: mpv_group, path: 'Implementations/MPV' },
  'MPVPlayerViewRepresentable.swift' => { group: mpv_group, path: 'Implementations/MPV' },
  'MPVPlayerViewController.swift' => { group: mpv_group, path: 'Implementations/MPV' },

  'VLCPlayerWrapper.swift' => { group: vlc_group, path: 'Implementations/VLC' },
  'VLCPlayerWrapperView.swift' => { group: vlc_group, path: 'Implementations/VLC' },
  'VLCPlayerViewRepresentable.swift' => { group: vlc_group, path: 'Implementations/VLC' },
  'VLCPlayerViewController.swift' => { group: vlc_group, path: 'Implementations/VLC' },
  'VLCMetaButtons.swift' => { group: vlc_components_group, path: 'Implementations/VLC/Components' },
  'VLCSeekBar.swift' => { group: vlc_components_group, path: 'Implementations/VLC/Components' },
  'VLCTrackSelectionModal.swift' => { group: vlc_components_group, path: 'Implementations/VLC/Components' },

  'TrailerPrefetcher.swift' => { group: utilities_group, path: 'Utilities' },
  'PerformanceSessionTracker.swift' => { group: utilities_group, path: 'Utilities' },

  'PlayerDebugStatsOverlay.swift' => { group: shared_views_group, path: 'Views/Shared' },
  'PerformanceReportView.swift' => { group: shared_views_group, path: 'Views/Shared' },
  'PlayerStorageOverlayView.swift' => { group: shared_views_group, path: 'Views/Shared' },
  'PlayerLogsOverlay.swift' => { group: shared_views_group, path: 'Views/Shared' }
}

# Find and move file references
project.main_group.recursive_children.each do |item|
  next unless item.is_a?(Xcodeproj::Project::Object::PBXFileReference)

  filename = item.path
  next unless file_mappings.key?(filename)

  mapping = file_mappings[filename]
  target_group = mapping[:group]

  # Remove from current group and add to new group
  current_parent = item.parent
  if current_parent && current_parent != target_group
    item.move(target_group)
    puts "📁 Moved #{filename} to #{mapping[:path]}/"
  end
end

# Save the project
project.save

puts "✅ Successfully updated Xcode project structure"
