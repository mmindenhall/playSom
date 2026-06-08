#!/usr/bin/env ruby
# Add a Swift source file to a target's compile sources phase.
#
# Usage: bin/add-swift-file.rb <relative-path-to-swift-file> <target-name>
#
# Examples:
#   bin/add-swift-file.rb playSomTests/TrackParseableTests.swift playSomTests
#   bin/add-swift-file.rb playSom/Models/PinnedChannel.swift playSom
#
# Idempotent: if the file is already a build source for the target, exits 0.

require 'xcodeproj'

PROJECT_PATH = File.expand_path(File.join(__dir__, '..', 'playSom.xcodeproj'))

abort("usage: #{$0} <relative-path> <target-name>") unless ARGV.size == 2
relative_path, target_name = ARGV

source_root = File.expand_path(File.join(__dir__, '..'))
abs_path    = File.expand_path(relative_path, source_root)
abort("File does not exist: #{abs_path}") unless File.exist?(abs_path)

project = Xcodeproj::Project.open(PROJECT_PATH)
target  = project.targets.find { |t| t.name == target_name } \
  or abort("Could not find target '#{target_name}'")

# Find or create the group hierarchy that mirrors the file's parent path.
group_path  = File.dirname(relative_path)
group_parts = group_path.split('/')

# The first segment (e.g. 'playSom' or 'playSomTests') is the top-level group
# already created on the project's main group. The rest are subgroups under it.
top = project.main_group.find_subpath(group_parts.first, true)
top.set_source_tree('SOURCE_ROOT')
top.set_path(group_parts.first) if top.path.nil? || top.path.empty?

current = top
group_parts.drop(1).each do |part|
  sub = current.find_subpath(part, true)
  sub.set_source_tree('<group>')
  sub.set_path(part) if sub.path.nil? || sub.path.empty?
  current = sub
end
group = current

# Avoid duplicate file references.
file_ref = group.files.find { |f| f.path == File.basename(relative_path) }
unless file_ref
  file_ref = group.new_reference(File.basename(relative_path))
  file_ref.last_known_file_type = 'sourcecode.swift'
end

# Avoid duplicate build phase entries.
unless target.source_build_phase.files_references.include?(file_ref)
  target.add_file_references([file_ref])
end

project.save
puts "Added #{relative_path} to target #{target_name}"
