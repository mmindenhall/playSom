#!/usr/bin/env ruby
# Bootstrap the playSomTests target. Run once.
# Idempotent: skips work if the target already exists.

require 'xcodeproj'

PROJECT_PATH = File.expand_path(File.join(__dir__, '..', 'playSom.xcodeproj'))
APP_TARGET_NAME = 'playSom'
TEST_TARGET_NAME = 'playSomTests'
TESTS_DIR = File.expand_path(File.join(__dir__, '..', 'playSomTests'))

project = Xcodeproj::Project.open(PROJECT_PATH)

if project.targets.any? { |t| t.name == TEST_TARGET_NAME }
  puts "Test target '#{TEST_TARGET_NAME}' already exists. Nothing to do."
  exit 0
end

app_target = project.targets.find { |t| t.name == APP_TARGET_NAME } \
  or abort("Could not find app target '#{APP_TARGET_NAME}'")

# Create the tests directory and a placeholder sanity test.
FileUtils.mkdir_p(TESTS_DIR)
sanity_path = File.join(TESTS_DIR, 'playSomTests.swift')
File.write(sanity_path, <<~SWIFT) unless File.exist?(sanity_path)
  import Testing
  @testable import playSom

  @Suite("playSom baseline coverage")
  struct BaselineSuite {
      @Test func sanity() {
          #expect(true)
      }
  }
SWIFT

# Create the test target.
test_target = project.new_target(
  :unit_test_bundle,
  TEST_TARGET_NAME,
  :osx,
  '15.0',
  project.products_group,
  :swift
)

# Make tests depend on the app and use host bundle loading so @testable works.
test_target.add_dependency(app_target)

test_target.build_configurations.each do |config|
  bs = config.build_settings
  bs['PRODUCT_NAME']                   = '$(TARGET_NAME)'
  bs['PRODUCT_MODULE_NAME']            = '$(PRODUCT_NAME:c99extidentifier)'
  bs['PRODUCT_BUNDLE_IDENTIFIER']      = 'com.tobiaslettenmeier.playSomTests'
  bs['BUNDLE_LOADER']                  = '$(TEST_HOST)'
  bs['TEST_HOST']                      = '$(BUILT_PRODUCTS_DIR)/playSom.app/Contents/MacOS/playSom'
  bs['SWIFT_VERSION']                  = '5.0'
  bs['MACOSX_DEPLOYMENT_TARGET']       = '15.0'
  bs['GENERATE_INFOPLIST_FILE']        = 'YES'
  bs['CODE_SIGN_STYLE']                = 'Automatic'
  bs['ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES'] = 'YES'
  bs['LD_RUNPATH_SEARCH_PATHS'] = [
    '$(inherited)',
    '@executable_path/../Frameworks',
    '@loader_path/../Frameworks'
  ]
end

# Create the group and reference the sanity test file.
tests_group = project.main_group.find_subpath(TEST_TARGET_NAME, true)
tests_group.set_source_tree('SOURCE_ROOT')
tests_group.set_path(TEST_TARGET_NAME)

sanity_ref = tests_group.new_reference(File.basename(sanity_path))
sanity_ref.last_known_file_type = 'sourcecode.swift'
test_target.add_file_references([sanity_ref])

# Create a shared scheme for the test target so `xcodebuild test -scheme playSom`
# picks it up via the existing app scheme. We add the test target as a testable
# to the existing playSom scheme.
schemes_dir = File.join(PROJECT_PATH, 'xcshareddata', 'xcschemes')
FileUtils.mkdir_p(schemes_dir)
scheme_path = File.join(schemes_dir, "#{APP_TARGET_NAME}.xcscheme")

scheme =
  if File.exist?(scheme_path)
    Xcodeproj::XCScheme.new(scheme_path)
  else
    new_scheme = Xcodeproj::XCScheme.new
    new_scheme.configure_with_targets(app_target, test_target)
    new_scheme
  end

# Ensure the test action references the test target.
test_action = scheme.test_action
already_in_tests = test_action.testables.any? do |t|
  t.buildable_references.any? { |ref| ref.target_name == TEST_TARGET_NAME }
end
unless already_in_tests
  testable = Xcodeproj::XCScheme::TestAction::TestableReference.new(test_target)
  test_action.add_testable(testable)
end
scheme.save_as(PROJECT_PATH, APP_TARGET_NAME, true)

project.save

puts "Created test target '#{TEST_TARGET_NAME}' and shared scheme. Sanity test at #{sanity_path}."
