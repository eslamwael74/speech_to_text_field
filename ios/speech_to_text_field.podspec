Pod::Spec.new do |s|
  s.name             = 'speech_to_text_field'
  s.version          = '0.2.3'
  s.summary          = 'Native dictation for Flutter text fields.'
  s.description      = 'Provides continuous speech input for Flutter text fields.'
  s.homepage         = 'https://github.com/eslamwael74/speech_to_text_field'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Eslam Wael' => 'eslamwael74' }
  s.source           = { :path => '.' }
  s.source_files     = 'speech_to_text_field/Sources/speech_to_text_field/**/*.swift'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.swift_version    = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
