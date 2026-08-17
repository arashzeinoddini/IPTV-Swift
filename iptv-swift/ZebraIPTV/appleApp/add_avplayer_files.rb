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

# Find the Player/Core and Player/Views groups
tvos_group = project.main_group['appleApp-tvOS']
player_group = tvos_group['Player']
core_group = player_group['Core']
views_group = player_group['Views']

unless core_group && views_group
  puts "❌ Could not find Player/Core or Player/Views groups"
  exit 1
end

# Add files to the project
files_to_add = [
  { path: 'appleApp-tvOS/Player/Core/AVPlayerWrapper.swift', group: core_group },
  { path: 'appleApp-tvOS/Player/Core/StreamFormatAnalyzer.swift', group: core_group },
  { path: 'appleApp-tvOS/Player/Views/AVPlayerWrapperView.swift', group: views_group }
]

files_to_add.each do |file_info|
  file_path = file_info[:path]
  group = file_info[:group]
  filename = File.basename(file_path)

  # Check if file already exists in group
  existing_file = group.files.find { |f| f.path == filename }

  if existing_file
    puts "⚠️  File #{filename} already in project, removing and re-adding with correct path"
    # Remove the existing file reference
    existing_file.remove_from_project
  end

  # Add file reference to group with just the filename (relative to group)
  file_ref = group.new_reference(filename)
  file_ref.set_source_tree('<group>')
  file_ref.set_last_known_file_type('sourcecode.swift')

  # Add file to target's sources build phase
  target.add_file_references([file_ref])

  puts "✅ Added #{filename} to project"
end

# Save the project
project.save

puts "✅ Successfully updated Xcode project"
