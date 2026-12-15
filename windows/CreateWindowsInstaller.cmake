cmake_minimum_required(VERSION 3.14)

# Package the Windows Release bundle after Flutter's CMake install phase.
# The portable ZIP is the required baseline artifact; the Setup EXE is an
# optional additional artifact when Inno Setup's command-line compiler exists.

if(NOT CMAKE_INSTALL_CONFIG_NAME STREQUAL "Release")
  return()
endif()

get_filename_component(AGP_PROJECT_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set(AGP_INSTALLER_SCRIPT "${AGP_PROJECT_ROOT}/tool/installer/AmitarGalleryPlayer.iss")
set(AGP_ICON_FILE "${AGP_PROJECT_ROOT}/assets/icons/app-icon.ico")
set(AGP_OUTPUT_DIR "${AGP_PROJECT_ROOT}/dist")
file(MAKE_DIRECTORY "${AGP_OUTPUT_DIR}")
set(AGP_INSTALLER_LOG_DIR "${AGP_PROJECT_ROOT}/build/windows/installer")
file(MAKE_DIRECTORY "${AGP_INSTALLER_LOG_DIR}")
set(AGP_INSTALLER_LOG "${AGP_INSTALLER_LOG_DIR}/installer-build.log")
file(WRITE "${AGP_INSTALLER_LOG}"
  "AmitarGalleryPlayer Windows Release packaging\nProject: ${AGP_PROJECT_ROOT}\n")

file(STRINGS "${AGP_PROJECT_ROOT}/pubspec.yaml" AGP_VERSION_LINE REGEX "^version:")
string(REGEX MATCH "([0-9]+[.][0-9]+[.][0-9]+)" AGP_APP_VERSION "${AGP_VERSION_LINE}")
if(NOT AGP_APP_VERSION)
  message(FATAL_ERROR "Could not determine the application semantic version from pubspec.yaml.")
endif()

# Flutter's install prefix is normally the complete Release bundle. Keep the
# known locations as fallbacks for supported Flutter/CMake generator layouts.
set(_AGP_BUNDLE_CANDIDATES
  "${CMAKE_INSTALL_PREFIX}"
  "${AGP_PROJECT_ROOT}/build/windows/x64/runner/Release"
  "${AGP_PROJECT_ROOT}/build/windows/x64/Release"
  "${AGP_PROJECT_ROOT}/build/windows/runner/Release"
)
set(AGP_BUNDLE_DIR "")
foreach(_AGP_CANDIDATE IN LISTS _AGP_BUNDLE_CANDIDATES)
  if(EXISTS "${_AGP_CANDIDATE}/amitar_gallery_player.exe"
     AND IS_DIRECTORY "${_AGP_CANDIDATE}/data/flutter_assets")
    set(AGP_BUNDLE_DIR "${_AGP_CANDIDATE}")
    break()
  endif()
endforeach()
if(AGP_BUNDLE_DIR STREQUAL "")
  message(FATAL_ERROR
    "Flutter's Release bundle is incomplete. Checked CMAKE_INSTALL_PREFIX='${CMAKE_INSTALL_PREFIX}' "
    "and standard build/windows/x64/runner/Release locations for amitar_gallery_player.exe "
    "and data/flutter_assets. Ensure `flutter build windows` completed the Runtime install phase.")
endif()

# Always create the portable package first. This path does not require Inno
# Setup and remains available if installer compilation is missing or fails.
set(AGP_PORTABLE_NAME "AmitarGalleryPlayer-${AGP_APP_VERSION}-Windows-x64-Portable.zip")
set(AGP_PORTABLE_ZIP "${AGP_OUTPUT_DIR}/${AGP_PORTABLE_NAME}")
set(AGP_PORTABLE_STAGE "${AGP_OUTPUT_DIR}/.windows-portable-stage")
set(AGP_PORTABLE_CONTENT "${AGP_PORTABLE_STAGE}/AmitarGalleryPlayer")
file(REMOVE_RECURSE "${AGP_PORTABLE_STAGE}")
file(REMOVE "${AGP_PORTABLE_ZIP}")
file(MAKE_DIRECTORY "${AGP_PORTABLE_CONTENT}")
file(COPY "${AGP_BUNDLE_DIR}/" DESTINATION "${AGP_PORTABLE_CONTENT}")

execute_process(
  COMMAND "${CMAKE_COMMAND}" -E tar cf "${AGP_PORTABLE_ZIP}" --format=zip AmitarGalleryPlayer
  WORKING_DIRECTORY "${AGP_PORTABLE_STAGE}"
  RESULT_VARIABLE AGP_PORTABLE_RESULT
  OUTPUT_VARIABLE AGP_PORTABLE_STDOUT
  ERROR_VARIABLE AGP_PORTABLE_STDERR
)
if(NOT "${AGP_PORTABLE_RESULT}" STREQUAL "0" OR NOT EXISTS "${AGP_PORTABLE_ZIP}")
  file(APPEND "${AGP_INSTALLER_LOG}"
    "PORTABLE ZIP FAILED: ${AGP_PORTABLE_RESULT}\n${AGP_PORTABLE_STDOUT}\n${AGP_PORTABLE_STDERR}\n")
  message(FATAL_ERROR
    "Could not create the required Windows portable ZIP. CMake tar exit='${AGP_PORTABLE_RESULT}'. "
    "${AGP_PORTABLE_STDERR}")
endif()
file(SIZE "${AGP_PORTABLE_ZIP}" AGP_PORTABLE_SIZE)
if(AGP_PORTABLE_SIZE LESS 1024)
  message(FATAL_ERROR "The Windows portable ZIP is unexpectedly small (${AGP_PORTABLE_SIZE} bytes).")
endif()
file(APPEND "${AGP_INSTALLER_LOG}"
  "PORTABLE SUCCESS: ${AGP_PORTABLE_ZIP} (${AGP_PORTABLE_SIZE} bytes)\n")
file(REMOVE_RECURSE "${AGP_PORTABLE_STAGE}")
message(STATUS "AmitarGalleryPlayer portable ZIP created: ${AGP_PORTABLE_ZIP} (${AGP_PORTABLE_SIZE} bytes)")

# Search for the optional Inno Setup 6/7 command-line compiler. ISIDE.exe is
# the GUI compiler IDE; only ISCC.exe is used for unattended builds.
set(_AGP_ISCC_HINTS
  "$ENV{ProgramFiles}/Inno Setup 7"
  "$ENV{ProgramFiles}/Inno Setup 6"
  "$ENV{ProgramW6432}/Inno Setup 7"
  "$ENV{ProgramW6432}/Inno Setup 6"
  "$ENV{LOCALAPPDATA}/Programs/Inno Setup 7"
  "$ENV{LOCALAPPDATA}/Programs/Inno Setup 6"
  "C:/Program Files/Inno Setup 7"
  "C:/Program Files/Inno Setup 6"
  "C:/Program Files (x86)/Inno Setup 7"
  "C:/Program Files (x86)/Inno Setup 6"
)
if(DEFINED ENV{ProgramFiles})
  get_filename_component(_AGP_PROGRAM_FILES_PARENT "$ENV{ProgramFiles}" DIRECTORY)
  list(APPEND _AGP_ISCC_HINTS
    "${_AGP_PROGRAM_FILES_PARENT}/Program Files (x86)/Inno Setup 7"
    "${_AGP_PROGRAM_FILES_PARENT}/Program Files (x86)/Inno Setup 6"
  )
endif()
set(_AGP_EXPLICIT_ISCC "C:/Program Files/Inno Setup 7/ISCC.exe")
if(DEFINED AGP_ISCC_EXECUTABLE AND EXISTS "${AGP_ISCC_EXECUTABLE}")
  # Respect an explicit -DAGP_ISCC_EXECUTABLE override first.
elseif(EXISTS "${_AGP_EXPLICIT_ISCC}")
  set(AGP_ISCC_EXECUTABLE "${_AGP_EXPLICIT_ISCC}")
else()
  unset(AGP_ISCC_EXECUTABLE CACHE)
  unset(AGP_ISCC_EXECUTABLE)
  find_program(AGP_ISCC_EXECUTABLE
    NAMES ISCC.exe ISCC iscc.exe iscc
    HINTS ${_AGP_ISCC_HINTS}
  )
endif()

set(AGP_SETUP_EXE "${AGP_OUTPUT_DIR}/AmitarGalleryPlayer-${AGP_APP_VERSION}-Windows-x64-Setup.exe")
file(REMOVE "${AGP_SETUP_EXE}")

if(NOT AGP_ISCC_EXECUTABLE)
  set(_AGP_INSTALLER_SKIP_REASON
    "Inno Setup ISCC.exe was not found; portable ZIP is ready and Setup EXE was skipped.")
  file(APPEND "${AGP_INSTALLER_LOG}" "INSTALLER SKIPPED: ${_AGP_INSTALLER_SKIP_REASON}\n")
  message(WARNING "${_AGP_INSTALLER_SKIP_REASON} Install Inno Setup 6/7 to also create the Setup EXE. See ${AGP_INSTALLER_LOG}")
  return()
endif()

foreach(_AGP_REQUIRED_FILE IN ITEMS "${AGP_INSTALLER_SCRIPT}" "${AGP_ICON_FILE}")
  if(NOT EXISTS "${_AGP_REQUIRED_FILE}")
    set(_AGP_INSTALLER_SKIP_REASON "Installer input is missing: ${_AGP_REQUIRED_FILE}")
    file(APPEND "${AGP_INSTALLER_LOG}" "INSTALLER SKIPPED: ${_AGP_INSTALLER_SKIP_REASON}\n")
    message(WARNING "${_AGP_INSTALLER_SKIP_REASON} Portable ZIP is ready. See ${AGP_INSTALLER_LOG}")
    return()
  endif()
endforeach()

message(STATUS "AmitarGalleryPlayer installer compiler: ${AGP_ISCC_EXECUTABLE}")
message(STATUS "AmitarGalleryPlayer Release bundle: ${AGP_BUNDLE_DIR}")
message(STATUS "AmitarGalleryPlayer installer output: ${AGP_OUTPUT_DIR}")
message(STATUS "AmitarGalleryPlayer installer log: ${AGP_INSTALLER_LOG}")
file(APPEND "${AGP_INSTALLER_LOG}"
  "Compiler: ${AGP_ISCC_EXECUTABLE}\nBundle: ${AGP_BUNDLE_DIR}\nOutput: ${AGP_OUTPUT_DIR}\n")

# Inno Setup's /D switch defines an ISPP expression. Quote the value *inside*
# each /D argument so Windows project paths containing spaces survive parsing.
execute_process(
  COMMAND "${AGP_ISCC_EXECUTABLE}"
    "/DBuildRoot=\"${AGP_BUNDLE_DIR}\""
    "/DAppVersion=\"${AGP_APP_VERSION}\""
    "/DOutputDir=\"${AGP_OUTPUT_DIR}\""
    "/DProjectRoot=\"${AGP_PROJECT_ROOT}\""
    "${AGP_INSTALLER_SCRIPT}"
  WORKING_DIRECTORY "${AGP_PROJECT_ROOT}"
  RESULT_VARIABLE AGP_ISCC_RESULT
  OUTPUT_VARIABLE AGP_ISCC_STDOUT
  ERROR_VARIABLE AGP_ISCC_STDERR
)
file(APPEND "${AGP_INSTALLER_LOG}"
  "ISCC exit: ${AGP_ISCC_RESULT}\n--- ISCC stdout ---\n${AGP_ISCC_STDOUT}\n--- ISCC stderr ---\n${AGP_ISCC_STDERR}\n")

if("${AGP_ISCC_RESULT}" STREQUAL "0" AND EXISTS "${AGP_SETUP_EXE}")
  file(SIZE "${AGP_SETUP_EXE}" AGP_SETUP_SIZE)
  if(AGP_SETUP_SIZE GREATER_EQUAL 1024)
    file(APPEND "${AGP_INSTALLER_LOG}" "INSTALLER SUCCESS: ${AGP_SETUP_EXE} (${AGP_SETUP_SIZE} bytes)\n")
    message(STATUS "AmitarGalleryPlayer Windows Setup EXE created: ${AGP_SETUP_EXE} (${AGP_SETUP_SIZE} bytes)")
    return()
  endif()
endif()

file(REMOVE "${AGP_SETUP_EXE}")
set(_AGP_INSTALLER_FAILURE
  "Inno Setup could not produce a valid Setup EXE (exit='${AGP_ISCC_RESULT}'). The portable ZIP is ready.")
file(APPEND "${AGP_INSTALLER_LOG}" "INSTALLER FAILED: ${_AGP_INSTALLER_FAILURE}\n")
message(WARNING "${_AGP_INSTALLER_FAILURE} Review ISCC output in ${AGP_INSTALLER_LOG}")
