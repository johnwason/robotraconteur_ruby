cmake_minimum_required(VERSION 3.16)
# Version of the Ruby bindings; keep in sync with lib/robotraconteur/version.rb
project(RobotRaconteurRuby VERSION 0.1.0 LANGUAGES C CXX)

# Native part of the Robot Raconteur Ruby bindings (see README.md, "Building"):
#   robotraconteur_native.so: the Ruby extension. The committed SWIG C++
#   wrapper (native/gen, regenerated with scripts/regen_swig.sh) plus the core's
#   SWIG/RobotRaconteurWrapped.cpp, linked with the static RobotRaconteurCore.
# Installed with the Ruby runtime (lib/) into <prefix>/lib/ruby, so
#   RUBYLIB=<prefix>/lib/ruby ruby -e 'require "robotraconteur"'
# works. Needs an installed static RobotRaconteurCore (find_package) and the
# core source tree (RR_SOURCE_DIR) of the same version. SWIG is not used.

set(RR_SOURCE_DIR "${CMAKE_SOURCE_DIR}/../robotraconteur" CACHE PATH "Robot Raconteur core source directory")
get_filename_component(RR_SOURCE_DIR "${RR_SOURCE_DIR}" ABSOLUTE)
if(NOT EXISTS "${RR_SOURCE_DIR}/SWIG/RobotRaconteurWrapped.cpp")
    message(FATAL_ERROR "RR_SOURCE_DIR (${RR_SOURCE_DIR}) is not a Robot Raconteur core source tree")
endif()

set(CMAKE_CXX_STANDARD 14)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)

find_package(RobotRaconteur REQUIRED)

# Ruby headers and extension conventions from the Ruby that will load the
# extension (RUBY_EXECUTABLE selects it).
find_program(RUBY_EXECUTABLE ruby REQUIRED)
function(rrrb_rbconfig var key)
    execute_process(COMMAND "${RUBY_EXECUTABLE}" -e "print RbConfig::CONFIG['${key}']" OUTPUT_VARIABLE out
                    RESULT_VARIABLE res)
    if(NOT res EQUAL 0)
        message(FATAL_ERROR "could not query RbConfig ${key} from ${RUBY_EXECUTABLE}")
    endif()
    set(${var} "${out}" PARENT_SCOPE)
endfunction()
rrrb_rbconfig(RRRB_RUBY_HDRDIR rubyhdrdir)
rrrb_rbconfig(RRRB_RUBY_ARCHHDRDIR rubyarchhdrdir)
rrrb_rbconfig(RRRB_RUBY_DLEXT DLEXT)
rrrb_rbconfig(RRRB_RUBY_VERSION ruby_version)
message(STATUS "Ruby ${RRRB_RUBY_VERSION}: ${RRRB_RUBY_HDRDIR}")

# The C++ wrapper depends on the type of int64_t: long on Linux (LP64), long
# long on macOS (LP64, but int64_t is long long) and Windows (LLP64).
include(CheckCXXSourceCompiles)
check_cxx_source_compiles("#include <cstdint>
#include <type_traits>
static_assert(std::is_same<std::int64_t, long>::value, \"\");
int main() { return 0; }" RRRB_INT64_IS_LONG)
if(RRRB_INT64_IS_LONG)
    set(RRRB_DATA_MODEL int64_long)
else()
    set(RRRB_DATA_MODEL int64_longlong)
endif()
set(RRRB_WRAP_DIR "${CMAKE_SOURCE_DIR}/native/gen/${RRRB_DATA_MODEL}")
set(RRRB_WRAP_CXX "${RRRB_WRAP_DIR}/RobotRaconteurRuby_wrap.cxx")

add_library(robotraconteur_native MODULE "${RRRB_WRAP_CXX}" "${RR_SOURCE_DIR}/SWIG/RobotRaconteurWrapped.cpp")
target_include_directories(robotraconteur_native PRIVATE "${RRRB_WRAP_DIR}" "${RR_SOURCE_DIR}/SWIG" "${CMAKE_SOURCE_DIR}/swig"
                                                         "${RRRB_RUBY_HDRDIR}" "${RRRB_RUBY_ARCHHDRDIR}")
target_link_libraries(robotraconteur_native PRIVATE RobotRaconteurCore)
set_target_properties(robotraconteur_native PROPERTIES PREFIX "" SUFFIX ".${RRRB_RUBY_DLEXT}")
if(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
    # The SWIG wrapper is a very large translation unit; keep memory use bounded.
    set_source_files_properties("${RRRB_WRAP_CXX}" PROPERTIES COMPILE_OPTIONS "-g0")
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    # Ruby symbols resolve from the loading process. Keep the static core's
    # symbols private so other extensions linking another core cannot clash.
    target_link_options(robotraconteur_native PRIVATE "-Wl,--exclude-libs,ALL")
elseif(WIN32)
    # Windows extensions link the Ruby DLL's import library (RubyInstaller /
    # MSYS2: libdir/libx64-ucrt-rubyNNN.dll.a). Boost and the C++ runtime are static.
    # The Ruby DLL also exports its rb_w32_* socket wrappers under the Winsock
    # names (setsockopt, send, ...); they take Ruby file descriptors, not
    # SOCKETs. Link Winsock first so the core's calls bind to ws2_32.dll.
    rrrb_rbconfig(RRRB_RUBY_LIBDIR libdir)
    rrrb_rbconfig(RRRB_RUBY_LIBRUBY LIBRUBY)
    target_link_libraries(robotraconteur_native PRIVATE ws2_32 mswsock iphlpapi
                                                        "${RRRB_RUBY_LIBDIR}/${RRRB_RUBY_LIBRUBY}")
    if(MINGW)
        target_link_options(robotraconteur_native PRIVATE -static-libgcc -static-libstdc++)
    endif()
elseif(APPLE)
    target_link_options(robotraconteur_native PRIVATE "-undefined" "dynamic_lookup")
endif()

include(GNUInstallDirs)
set(RRRB_INSTALL_RUBYDIR "${CMAKE_INSTALL_LIBDIR}/ruby" CACHE STRING "Install directory of the Ruby files, relative to the prefix")
install(TARGETS robotraconteur_native LIBRARY DESTINATION "${RRRB_INSTALL_RUBYDIR}/robotraconteur")
install(DIRECTORY "${CMAKE_SOURCE_DIR}/lib/" DESTINATION "${RRRB_INSTALL_RUBYDIR}")
