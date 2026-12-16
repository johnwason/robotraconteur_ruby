# frozen_string_literal: true

require_relative "lib/robotraconteur/version"

Gem::Specification.new do |s|
  s.name = "robotraconteur"
  s.version = RobotRaconteur::VERSION
  s.summary = "Robot Raconteur bindings for Ruby"
  s.description = "Ruby bindings for Robot Raconteur, the communication framework for robotics and automation. " \
                  "The native extension wraps the Robot Raconteur Core C++ library (SWIG); the API is dynamic, " \
                  "like the Python bindings, with Numo arrays for numeric data."
  s.license = "Apache-2.0"
  s.authors = ["Robot Raconteur contributors"]
  s.homepage = "https://github.com/robotraconteur/robotraconteur"
  s.required_ruby_version = ">= 3.0"
  s.metadata = { "rubygems_mfa_required" => "true" }

  s.files = Dir["lib/**/*.rb", "ext/**/extconf.rb", "swig/*", "native/gen/**/*", "cmake/*", "CMakeLists.txt",
                "scripts/build_native.sh", "examples/**/*", "README.md", "LICENSE.txt"]
  s.require_paths = ["lib"]
  s.extensions = ["ext/robotraconteur/extconf.rb"]

  s.add_dependency "numo-narray", ">= 0.9.2"
  s.add_development_dependency "minitest", "~> 5.0"
  s.add_development_dependency "rake", ">= 13.0"
end
