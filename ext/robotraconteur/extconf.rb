# frozen_string_literal: true

# Builds the robotraconteur_native extension for `gem install`.
#
# The extension links the Robot Raconteur Core C++ library statically. Two ways:
#   * RR_RUBY_PREFIX=PREFIX: use an extension already built with
#     scripts/build_native.sh PREFIX (fast; no compiler needed here).
#   * otherwise: run scripts/build_native.sh now. It builds the core from
#     RR_SRC (a core checkout) or clones it (network needed), so this takes a
#     while; JOBS sets the parallel jobs. See "Building" in README.md.
require "rbconfig"
require "fileutils"

dlext = RbConfig::CONFIG["DLEXT"]
so_name = "robotraconteur_native.#{dlext}"
gem_root = File.expand_path("../..", __dir__)

prefix = ENV.fetch("RR_RUBY_PREFIX", nil)
if prefix.nil? || prefix.empty?
  prefix = File.join(Dir.pwd, "rr-native")
  env = { "RUBY_EXECUTABLE" => RbConfig.ruby, "BUILD_DIR" => File.join(Dir.pwd, "rr-build") }
  env["BUILD_TYPE"] = ENV.fetch("BUILD_TYPE", "Release")
  script = File.join(gem_root, "scripts", "build_native.sh")
  system(env, "bash", script, prefix) || abort("robotraconteur: #{script} failed")
end

built = File.join(File.expand_path(prefix), "lib", "ruby", "robotraconteur", so_name)
abort "robotraconteur: #{built} not found (build it with scripts/build_native.sh)" unless File.exist?(built)
FileUtils.cp(built, so_name)

# The extension is already built: the Makefile only installs it where
# RubyGems asks (sitearchdir), under robotraconteur/ like lib/robotraconteur.
File.write("Makefile", <<~MAKE)
  sitearchdir ?= #{RbConfig::CONFIG['sitearchdir']}
  all:
  \t@true
  install:
  \tmkdir -p "$(DESTDIR)$(sitearchdir)/robotraconteur"
  \tcp #{so_name} "$(DESTDIR)$(sitearchdir)/robotraconteur/#{so_name}"
  clean:
  \t@true
MAKE
