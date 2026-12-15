# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(amitar_gallery_player LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "amitar_gallery_player")

# Keep this project compatible with the currently shipped
# media_kit_libs_windows_video CMakeLists, which omits POST_BUILD from two
# TARGET-form add_custom_command() calls. The plugin calls its own
# cmake_minimum_required(VERSION 3.14), so set the policy default before any
# third-party add_subdirectory() calls as well as in this directory scope.
# This is a compatibility bridge until the dependency adds explicit events.
cmake_policy(VERSION 3.14...3.25)
if(POLICY CMP0175)
  cmake_policy(SET CMP0175 OLD)
  set(CMAKE_POLICY_DEFAULT_CMP0175 OLD)
endif()

# flutter_secure_storage_windows includes ATL headers (notably atlstr.h).
# ATL is an optional Visual Studio C++ component, so fail before compiling
# generated plugin sources instead of surfacing a late C1083 include error.
if(MSVC)
  set(_AGP_MSVC_TOOLSET_ROOTS)
  if(DEFINED ENV{VCToolsInstallDir})
    list(APPEND _AGP_MSVC_TOOLSET_ROOTS "$ENV{VCToolsInstallDir}")
  endif()
  if(DEFINED ENV{VSINSTALLDIR})
    file(GLOB _AGP_VS_TOOLSETS "$ENV{VSINSTALLDIR}/VC/Tools/MSVC/*")
    list(APPEND _AGP_MSVC_TOOLSET_ROOTS ${_AGP_VS_TOOLSETS})
  endif()
  if(CMAKE_CXX_COMPILER)
    get_filename_component(_AGP_COMPILER_DIR "${CMAKE_CXX_COMPILER}" DIRECTORY)
    get_filename_component(_AGP_COMPILER_BIN "${_AGP_COMPILER_DIR}/../.." ABSOLUTE)
    get_filename_component(_AGP_DERIVED_TOOLSET "${_AGP_COMPILER_BIN}/.." ABSOLUTE)
    list(APPEND _AGP_MSVC_TOOLSET_ROOTS "${_AGP_DERIVED_TOOLSET}")
  endif()

  set(_AGP_ATL_FOUND FALSE)
  foreach(_AGP_TOOLSET IN LISTS _AGP_MSVC_TOOLSET_ROOTS)
    if(EXISTS "${_AGP_TOOLSET}/atlmfc/include/atlstr.h"
       AND EXISTS "${_AGP_TOOLSET}/atlmfc/include/atlbase.h"
       AND EXISTS "${_AGP_TOOLSET}/atlmfc/lib/x64/atls.lib")
      set(_AGP_ATL_FOUND TRUE)
      break()
    endif()
  endforeach()
  if(NOT _AGP_ATL_FOUND)
    message(FATAL_ERROR
      "Windows desktop build requires the Visual Studio C++ ATL component. "
      "Install 'C++ ATL for latest v143 build tools (x86 & x64)' in Visual Studio Installer, "
      "or run: powershell -NoProfile -ExecutionPolicy Bypass -File tool/ensure_windows_atl.ps1 -InstallATL. "
      "Required files: atlmfc/include/atlstr.h, atlbase.h and atlmfc/lib/x64/atls.lib.")
  endif()
endif()

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application. CMP0175's default above is inherited by third-party
# plugin subdirectories even when their own cmake_minimum_required() resets
# the policy version to an older baseline.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)

# `flutter build windows` runs CMake's install phase after assembling the full
# Flutter bundle. Compile the user-facing Setup EXE at the end of that install
# phase so the standard Flutter command produces an installer, not only a loose
# Release folder. Debug builds remain untouched.
install(SCRIPT "${CMAKE_CURRENT_LIST_DIR}/CreateWindowsInstaller.cmake")
