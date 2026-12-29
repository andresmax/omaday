cmake_minimum_required(VERSION 3.21)
project(omaday LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)
find_package(PkgConfig REQUIRED)
pkg_check_modules(LIBSODIUM REQUIRED IMPORTED_TARGET libsodium)
pkg_check_modules(LIBSECRET REQUIRED IMPORTED_TARGET libsecret-1)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB omaday_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM omaday_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(omaday_core STATIC ${omaday_sources})
target_include_directories(omaday_core PUBLIC src)
target_link_libraries(omaday_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus
  PkgConfig::LIBSODIUM PkgConfig::LIBSECRET)
target_compile_options(omaday_core PUBLIC -Wall -Wextra)

add_executable(omaday src/main.cpp src/resources.qrc)
target_link_libraries(omaday PRIVATE omaday_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(omaday_tests tests/omaday_tests.cpp src/resources.qrc)
target_link_libraries(omaday_tests PRIVATE omaday_core Qt6::Test)
add_test(NAME omaday_tests COMMAND omaday_tests)
set_tests_properties(omaday_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS omaday RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/omaday.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/omaday.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/omaday)
