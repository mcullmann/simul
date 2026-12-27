cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "audio_mixer.cc"
  "clipboard.cc"
  "hotkeys.cc"
  "tray_icon.cc"
  "window_dock.cc"
  "native_channels.cc"
  "video_player.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
# libgcc_s has to come first: libflutter_linux_gtk.so exports its own
# _Unwind_* functions. If they win, any C++ exception inside a plugin (such as
# a missing or locked keyring) ends the whole program instead of being caught.
target_link_libraries(${BINARY_NAME} PRIVATE
  -Wl,--push-state,--no-as-needed -lgcc_s -Wl,--pop-state)
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::SOUND PkgConfig::KEYS PkgConfig::VIDEO)
target_compile_features(${BINARY_NAME} PRIVATE cxx_std_17)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
