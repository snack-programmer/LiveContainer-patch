#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "yaml"

ROOT = File.expand_path("..", __dir__)
$passed = 0
$failed = 0

def check(name)
  yield
  puts "PASS: #{name}"
  $passed += 1
rescue StandardError => e
  puts "FAIL: #{name} - #{e.message}"
  $failed += 1
end

def assert(condition, message)
  raise message unless condition
end

def source(path)
  File.read(File.join(ROOT, path))
end

def between(text, start_marker, end_marker)
  start = text.index(start_marker)
  raise "missing start marker: #{start_marker}" unless start
  finish = text.index(end_marker, start + start_marker.length)
  raise "missing end marker: #{end_marker}" unless finish
  text[start...finish]
end

check("LCSharedUtils validates certificate before writing") do
  text = source("LiveContainer/LCSharedUtils.m")
  assert(text.include?("#import <Security/Security.h>"), "Security header missing")
  body = between(text, "+ (BOOL)handleCertificateImportURL:", "+ (BOOL)launchToGuestAppWithClassicMode:")
  assert(body.include?("SecPKCS12Import"), "SecPKCS12Import missing")
  assert(body.match?(/status\s*!=\s*errSecSuccess/), "PKCS12 failure check missing")
  assert(body.include?("certificateTeamId"), "team identifier check missing")
  assert(body.include?("[self teamIdentifier]"), "team identifier source missing")
  assert(body.include?("[lcUserDefaults setObject:appGroupID forKey:@\"LCAppGroupID\"]"), "LCAppGroupID must use lcUserDefaults")
  assert(!body.include?("[NSUserDefaults.standardUserDefaults setObject:appGroupID forKey:@\"LCAppGroupID\"]"), "LCAppGroupID must not use standardUserDefaults")
end

check("LaunchAppIntent clears stale PPSign launch state") do
  text = source("LaunchAppExtension/LaunchAppIntent.swift")
  body = between(text, "if isBuiltInPPSignScheme {", "return .result()")
  assert(body.include?("LCLaunchExtensionContainerName"), "container key not cleared")
  assert(body.include?("removeObject(forKey: \"LCLaunchExtensionContainerName\")"), "container removal missing")
  assert(body.include?("LCLaunchExtensionLaunchURL"), "launch URL not written")
  assert(body.include?("launchURL.absoluteString"), "current launch URL missing")
end

check("ShareExtension clears stale container and empty payload URL") do
  text = source("ShareExtension/ShareExtensionViewModel.swift")
  body = between(text, "private func launchBuiltInPPSign(", "private func storeBookmark")
  assert(body.include?("sharedDefaults?.set(launchURLString, forKey: \"LCLaunchExtensionLaunchURL\")"), "launch URL must always be overwritten")
  assert(body.include?("sharedDefaults?.set(nil, forKey: \"LCLaunchExtensionContainerName\")"), "container key must always be cleared")
end

check("Settings certificate export handles multitasking without silence") do
  text = source("LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift")
  body = between(text, "func importCertificateFromBuiltInPPSign()", "func onSideStoreCertificateCallback")
  assert(body.include?("MultitaskManager.isMultitasking()"), "multitasking check missing")
  assert(body.include?("errorInfo"), "visible error missing")
  assert(body.include?("errorShow = true"), "error presentation missing")
  assert(body.include?("LCUtils.requestCertificateExportFromPPSign()"), "request call missing")
  assert(source("Resources/Localizable.xcstrings").include?("lc.settings.importCertFromBuiltinPPSignMultitaskError"), "localization key missing")
end

check("External SideStore JIT enabler restored") do
  settings = source("LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift")
  assert(settings.include?("case SideStore = 4"), "SideStore enum raw value missing")
  assert(settings.include?("case .SideStore: \"SideStore\""), "SideStore display name missing")
  utils = source("LiveContainerSwiftUI/Utilities/LCUtilsExtensions.swift")
  assert(utils.include?("} else if jitEnabler == .SideStore {"), "SideStore JIT branch missing")
  assert(utils.include?("sidestore://enable-jit?bundle-id="), "SideStore JIT URL missing")
end

check("PPSign workflow separates build and release permissions") do
  workflow = YAML.load_file(File.join(ROOT, ".github/workflows/ppsign-lc-in-one.yml"))
  permissions = workflow["permissions"] || {}
  assert(permissions["contents"] != "write", "workflow-level contents write must be removed")
  build = workflow["jobs"]["build"]
  release = workflow["jobs"]["release"]
  assert(!build.nil?, "build job missing")
  assert(!release.nil?, "release job missing")
  assert((build["permissions"] || {})["contents"] == "read", "build job must use contents: read")
  assert((release["permissions"] || {})["contents"] == "write", "release job must use contents: write")
  assert(Array(release["needs"]).include?("build") || release["needs"] == "build", "release must need build")
  steps = build["steps"]
  checkout = steps.find { |s| s["uses"].to_s.start_with?("actions/checkout@") }
  assert(checkout, "checkout step missing")
  assert(checkout.dig("with", "persist-credentials") == false, "build checkout must disable credential persistence")
  assert(steps.none? { |s| s["uses"].to_s.include?("action-gh-release") }, "release action must not run in build")
  upload = steps.find { |s| s["uses"].to_s.start_with?("actions/upload-artifact@") }
  assert(upload, "build upload step missing")
  assert(upload.dig("with", "if-no-files-found") == "error", "required upload must fail when missing")
  release_steps = release["steps"]
  download = release_steps.find { |s| s["uses"].to_s.start_with?("actions/download-artifact@") }
  assert(download, "release download step missing")
  publish = release_steps.find { |s| s["uses"].to_s.include?("action-gh-release") }
  assert(publish, "release publish step missing")
  assert(publish.dig("with", "target_commitish") == "${{ github.sha }}", "release tag must bind build commit")
end

check("build workflow publishes only the PPSign IPA") do
  workflow = YAML.load_file(File.join(ROOT, ".github/workflows/build.yml"))
  build = workflow["jobs"]["build"]
  outputs = build["outputs"]
  assert(!outputs.key?("artifact"), "outputs.artifact must be removed")
  assert(outputs.key?("artifact2"), "outputs.artifact2 missing")
  build_steps = build["steps"]
  uploads = build_steps.select { |s| s["uses"].to_s.start_with?("actions/upload-artifact@") }
  assert(uploads.none? { |s| s.dig("with", "name") == "${{ env.scheme }}.ipa" }, "stale LiveContainer.ipa upload remains")
  uploads.each do |s|
    assert(s.dig("with", "if-no-files-found") == "error", "upload #{s['name']} must fail when missing")
  end
  nightly = workflow["jobs"]["release__nightly"]
  nightly_steps = nightly["steps"]
  names = nightly_steps.select { |s| s["uses"].to_s.start_with?("actions/download-artifact@") }.map { |s| s.dig("with", "name") }
  assert(names == ["${{ needs.build.outputs.artifact2 }}"], "nightly downloads must only use artifact2: #{names.inspect}")
  release_step = nightly_steps.find { |s| s["uses"].to_s.include?("nightly-release") }
  files = release_step.dig("with", "files").to_s
  assert(files.include?("${{ needs.build.outputs.artifact2 }}"), "nightly files missing PPSign IPA")
  assert(!files.include?("needs.build.outputs.artifact\n") && !files.include?("needs.build.outputs.artifact "), "nightly files still reference old artifact")
  assert(source(".github/update_json.py").include?("if asset[\"name\"] == \"LiveContainer+PPSign.ipa\""), "update_json nightly asset must use PPSign IPA")
  assert(!source(".github/update_json.py").match?(/asset\["name"\] == f"LiveContainer\.ipa"/), "update_json still looks for LiveContainer.ipa")
end

check("PPSign custom Anisette client info patch covers UI and FFI") do
  path = "patches/ppsign/0004-anisette-custom-client-info.patch"
  patch = source(path)
  assert(patch.include?("Client Info"), "Client Info label missing")
  assert(patch.include?("User Agent"), "User Agent label missing")
  assert(patch.include?("defaultClientInfo = \"<Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>\""), "default Client Info missing")
  assert(patch.include?("defaultUserAgent = \"akd/1.0 CFNetwork/808.1.4\""), "default User Agent missing")
  assert(patch.include?("static func customIdentity(for server: String)"), "custom identity selector missing")
  assert(patch.include?("AnisetteSettings.clientInfo"), "Client Info persistence missing")
  assert(patch.include?("AnisetteSettings.userAgent"), "User Agent persistence missing")
  assert(patch.include?("pub fn set_client_info("), "RemoteV3 client info override missing")
  assert(patch.include?("custom_client_info: Option<AnisetteClientInfo>"), "custom client info field missing")
  assert(patch.include?("custom_client_info_overrides_the_server"), "vendor regression test missing")
  assert(patch.include?("anisette_client_info: *const c_char"), "FFI Client Info parameter missing")
  assert(patch.include?("anisette_user_agent: *const c_char"), "FFI User Agent parameter missing")
  assert(source(".github/workflows/build.yml").include?(path), "build.yml must apply #{path}")
  assert(source(".github/workflows/ppsign-lc-in-one.yml").include?(path), "ppsign workflow must apply #{path}")
  assert(source("README.md").include?(path), "README must list #{path}")
  assert(source("scripts/check_ppsign_patches.sh").include?("test -f #{path}"), "patch check must verify #{path}")
end

check("verification scripts avoid host-only ripgrep dependency") do
  %w[scripts/verify_ppsign_ipa.sh scripts/check_ppsign_patches.sh].each do |path|
    assert(!source(path).match?(/(^|\s)rg\s/), "#{path} still calls rg")
  end
end

check("PPSign baseline commit references align across workflows and docs") do
  PR_COMMIT = "3fa73d67904bd829e66d169443032f2ebb659ec4"
  ppsign_workflow = YAML.load_file(File.join(ROOT, ".github/workflows/ppsign-lc-in-one.yml"))
  build_workflow = YAML.load_file(File.join(ROOT, ".github/workflows/build.yml"))
  build_commit = build_workflow.dig("jobs", "build", "env", "PPSIGN_COMMIT")
  release_commit = ppsign_workflow.dig("jobs", "release", "env", "PPSIGN_COMMIT")
  ppsign_build_commit = ppsign_workflow.dig("jobs", "build", "env", "PPSIGN_COMMIT")
  assert(build_commit == PR_COMMIT, "build.yml PPSIGN_COMMIT mismatch")
  assert(ppsign_build_commit == PR_COMMIT, "build job PPSIGN_COMMIT mismatch")
  assert(release_commit == PR_COMMIT, "release job PPSIGN_COMMIT mismatch")
  assert(source("README.md").include?(PR_COMMIT), "README missing pinned commit")
  assert(source("docs/TEST-RECORD-LC-PPSign.md").include?(PR_COMMIT), "test record missing pinned commit")
  release_step = ppsign_workflow.dig("jobs", "release", "steps").find { |s| s["uses"].to_s.include?("action-gh-release") }
  assert(release_step.dig("with", "body").to_s.include?("(1.0.10)"), "release body version mismatch")
  assert(source("README.md").include?("(1.0.10)"), "README version mismatch")
end

check("PPSign patch covers suffix LC capabilities, app groups and error chains") do
  patch = source("patches/ppsign/0003-livecontainer-memory-capabilities.patch")
  assert(patch.include?("fn livecontainer_capabilities_for("), "capability helper missing")
  assert(patch.include?("fn app_group_identifiers_for("), "app group helper missing")
  assert(patch.include?("app_group_identifiers_for(\n+                special.as_ref(),\n+                &main_bundle_id"), "sign_app must use app group helper")
  assert(patch.include?("same_team_resigned_livecontainer_gets_all_three_capabilities"), "missing capability regression test")
  assert(patch.include?("same_team_resigned_livecontainer_gets_both_app_groups"), "missing app group regression test")
  assert(patch.include?("fn report_text("), "report_text helper missing")
  assert(patch.include?("fn error_text("), "error_text helper missing")
  assert(patch.include?("report_text(&e)"), "report_text usage missing")
  assert(patch.include?("error_text(&e)"), "error_text usage missing")
end

puts "Source regression checks: #{$passed} passed, #{$failed} failed"
exit($failed.zero? ? 0 : 1)
