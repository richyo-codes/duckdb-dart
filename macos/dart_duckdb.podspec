#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint duckdb.podspec' to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'dart_duckdb'
  s.version          = File.read(File.join('..', 'pubspec.yaml')).match(/version:\s+(\d+\.\d+\.\d+)/)[1]
  s.summary          = 'DuckDB bindings for Flutter maintained by richyo-codes.'
  s.description      = <<-DESC
    DuckDB bindings for Flutter maintained by richyo-codes.
  DESC
  s.homepage         = 'https://github.com/richyo-codes/duckdb-dart/tree/native-assets'
  s.license          = { :file => '../LICENSE' }
  s.author           = 'Richard Young'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'

  s.platform = :osx, '10.13'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'

  s.vendored_libraries = 'Libraries/release/libduckdb.dylib'

  # Use a pre-install hook to check if the library exists
  s.prepare_command = <<-CMD
    mkdir -p Libraries/release  # Ensure the directory exists
    if [ ! -f "Libraries/release/libduckdb.dylib" ]; then
      echo "Downloading DuckDB library..."
      curl -fL -o duckdb-shared-libs-osx-universal.tar.gz "https://github.com/duckdb/duckdb/releases/download/v2.0.1/duckdb-shared-libs-osx-universal.tar.gz"
      tar -xzf duckdb-shared-libs-osx-universal.tar.gz -C Libraries/release/
      rm duckdb-shared-libs-osx-universal.tar.gz
    else
      echo "DuckDB library already exists."
    fi
  CMD
end
