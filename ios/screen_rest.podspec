#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint screen_rest.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'screen_rest'
  s.version          = '0.1.0'
  s.summary          = 'Rests the screen and wakes it at a set time.'
  s.description      = <<-DESC
Rests the screen and wakes it at a set time.
                       DESC
  s.homepage         = 'https://github.com/recepteksi'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Recep Ekşi' => '' }
  s.source           = { :path => '.' }
  s.source_files = 'screen_rest/Sources/screen_rest/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'screen_rest_privacy' => ['screen_rest/Sources/screen_rest/PrivacyInfo.xcprivacy']}
end
