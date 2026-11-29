#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint imageio_decoder.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'imageio_decoder'
  s.version          = '0.1.0'
  s.summary          = 'Decodes images with Apple ImageIO (HEIC, AVIF, JPEG XL) at display size.'
  s.description      = <<-DESC
Decodes images with Apple ImageIO on macOS and iOS for the KomaFlow reader.
                       DESC
  s.homepage         = 'https://github.com/zhichangyao'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'zhichangyao' => '' }
  s.source           = { :path => '.' }
  s.source_files = 'imageio_decoder/Sources/imageio_decoder/**/*'

  # Set the deployment targets for both iOS and macOS.
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'

  # Define the platform-specific dependencies.
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'

  # Flutter.framework does not contain a i386 slice, which is specific to iOS.
  s.ios.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.osx.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }

  s.swift_version = '5.0'

  # If your plugin requires a privacy manifest, for example if it uses any
  # required reason APIs, update the PrivacyInfo.xcprivacy file to describe your
  # plugin's privacy impact, and then uncomment this line. For more information,
  # see https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
  # s.resource_bundles = {'imageio_decoder_privacy' => ['imageio_decoder/Sources/imageio_decoder/PrivacyInfo.xcprivacy']}
end
