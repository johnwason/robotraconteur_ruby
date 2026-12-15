# frozen_string_literal: true

# rake native     build the extension into build/install (scripts/build_native.sh)
# rake test       run the tests (scripts/test.sh; RR_RUBY_PREFIX selects the build)
# rake gem        build the gem
PREFIX = ENV.fetch("RR_RUBY_PREFIX", "build/install")

desc "Build the native extension and the core into #{PREFIX}"
task :native do
  sh "scripts/build_native.sh", PREFIX
end

desc "Run the tests"
task :test do
  sh({ "RR_RUBY_PREFIX" => PREFIX }, "scripts/test.sh", *ENV.fetch("TESTS", "").split)
end

desc "Build the gem"
task :gem do
  sh "gem", "build", "robotraconteur.gemspec"
end

task default: :test
