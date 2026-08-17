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

# Files to clean up
files_to_remove = [
  'AVPlayerWrapper.swift',
  'StreamFormatAnalyzer.swift',
  'AVPlayerWrapperView.swift'
]

# Remove all references to these files from the project
project.main_group.recursive_children.each do |item|
  next unless item.is_a?(Xcodeproj::Project::Object::PBXFileReference)

  if files_to_remove.include?(item.path)
    puts "Removing duplicate reference to #{item.path}"
    item.remove_from_project
  end
end

# Remove from build phases
target.source_build_phase.files.to_a.each do |build_file|
  next unless build_file.file_ref

  if files_to_remove.include?(build_file.file_ref.path)
    puts "Removing from build phase: #{build_file.file_ref.path}"
    target.source_build_phase.remove_build_file(build_file)
  end
end

# Save the project
project.save

puts "✅ Cleaned up duplicate file references"
