cmake_minimum_required(VERSION 3.21)
project(taller VERSION 0.6.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

option(TALLER_BUILD_TESTS "Build the offscreen test suite" ON)
if(TALLER_BUILD_TESTS)
  find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)
else()
  find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus)
endif()
find_library(VTERM_LIBRARY NAMES vterm REQUIRED)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB taller_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM taller_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(taller_core STATIC ${taller_sources})
target_include_directories(taller_core PUBLIC src)
target_link_libraries(taller_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus
  ${VTERM_LIBRARY} util)
target_compile_options(taller_core PUBLIC -Wall -Wextra)

add_executable(taller src/main.cpp src/resources.qrc)
target_link_libraries(taller PRIVATE taller_core)

# The tests load the real Main.qml, so they carry the resources too.
if(TALLER_BUILD_TESTS)
  enable_testing()
  add_executable(taller_tests tests/taller_tests.cpp src/resources.qrc)
  target_link_libraries(taller_tests PRIVATE taller_core Qt6::Test)
  add_test(NAME taller_tests COMMAND taller_tests)
  set_tests_properties(taller_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
endif()

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS taller RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/taller.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/taller.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/taller)
