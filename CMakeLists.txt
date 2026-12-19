cmake_minimum_required(VERSION 3.24)
project(envio LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

option(ENVIO_WERROR "Treat compiler warnings as errors (on in CI)" OFF)
option(ENVIO_E2E_HOOK "Compile in the end-to-end test hook (qt/e2e_hook.cpp, tools/e2e); never in a package" OFF)
option(ENVIO_QMLTEST "Build envio-qmltest, the QML test runner that links the Envio module" OFF)

find_package(Qt5 5.15 REQUIRED COMPONENTS Core Gui Qml Quick QuickControls2 DBus)

include(FetchContent)
FetchContent_Declare(CxxQt GIT_REPOSITORY https://github.com/kdab/cxx-qt-cmake.git GIT_TAG 0.10.0)
FetchContent_MakeAvailable(CxxQt)

cxx_qt_import_crate(MANIFEST_PATH qt/Cargo.toml CRATES envio_qt LOCKED
  QT_MODULES Qt5::Core Qt5::Gui Qt5::Qml)
cxx_qt_import_qml_module(envio_qml URI "Envio" SOURCE_CRATE envio_qt)

# The push helper (crates/envio-push-helper): the push service runs it from
# push/ (the helper json's `exec` is relative to the json). Its own crate in
# the root workspace, so it builds apart from the app.
corrosion_import_crate(MANIFEST_PATH crates/envio-push-helper/Cargo.toml
  CRATES envio-push-helper LOCKED)

# Postal over QtDBus (qt/postal.cpp), called from the Rust glue. An object
# library: its objects go into each link, whatever the order of the Rust
# archive that calls them (the app and the QML test runner both link it).
add_library(envio_postal OBJECT qt/postal.cpp)
target_link_libraries(envio_postal PUBLIC Qt5::Core Qt5::DBus)
target_compile_definitions(envio_postal PRIVATE QT_NO_CAST_FROM_ASCII QT_NO_CAST_TO_ASCII QT_NO_KEYWORDS)
target_compile_options(envio_postal PRIVATE -Wall -Wextra -Wpedantic -Wshadow -Wconversion
  -Wold-style-cast -Wnon-virtual-dtor -Woverloaded-virtual -Wformat=2)
if(ENVIO_WERROR)
  target_compile_options(envio_postal PRIVATE -Werror)
endif()

# org.freedesktop.Notifications over QtDBus (qt/notify.cpp), for desktops.
add_library(envio_notify OBJECT qt/notify.cpp)
target_link_libraries(envio_notify PUBLIC Qt5::Core Qt5::Gui Qt5::DBus)
target_compile_definitions(envio_notify PRIVATE QT_NO_CAST_FROM_ASCII QT_NO_CAST_TO_ASCII QT_NO_KEYWORDS)
target_compile_options(envio_notify PRIVATE -Wall -Wextra -Wpedantic -Wshadow -Wconversion
  -Wold-style-cast -Wnon-virtual-dtor -Woverloaded-virtual -Wformat=2)
if(ENVIO_WERROR)
  target_compile_options(envio_notify PRIVATE -Werror)
endif()

# The FileChooser portal's folder picker over QtDBus (qt/folder_portal.cpp),
# for QML (Envio.Portal): Qt.labs' FolderDialog loses the portal's answer.
add_library(envio_folder_portal OBJECT qt/folder_portal.cpp)
target_link_libraries(envio_folder_portal PUBLIC Qt5::Core Qt5::DBus Qt5::Qml)
target_compile_definitions(envio_folder_portal PRIVATE QT_NO_CAST_FROM_ASCII QT_NO_CAST_TO_ASCII QT_NO_KEYWORDS)
target_compile_options(envio_folder_portal PRIVATE -Wall -Wextra -Wpedantic -Wshadow -Wconversion
  -Wold-style-cast -Wnon-virtual-dtor -Woverloaded-virtual -Wformat=2)
if(ENVIO_WERROR)
  target_compile_options(envio_folder_portal PRIVATE -Werror)
endif()

# Native xdg-activation-v1 for the notification click (qt/wayland_activate.cpp):
# Qt 5.15 has no API for the token. Needs wayland-scanner, wayland-client and
# wayland-protocols' xdg-activation XML; without them (the click build) the
# file compiles to a stub and nothing changes. Desktop only.
option(ENVIO_XDG_ACTIVATION "Use xdg-activation-v1 on Wayland when its build tools are there" ON)
set(ENVIO_XDG_ACTIVATION_READY OFF)
if(ENVIO_XDG_ACTIVATION)
  find_package(PkgConfig QUIET)
  find_program(ENVIO_WAYLAND_SCANNER wayland-scanner)
  if(PkgConfig_FOUND)
    pkg_check_modules(WAYLAND_CLIENT QUIET IMPORTED_TARGET wayland-client)
    pkg_get_variable(ENVIO_WAYLAND_PROTOCOLS_DIR wayland-protocols pkgdatadir)
  endif()
  set(ENVIO_XDG_ACTIVATION_XML "${ENVIO_WAYLAND_PROTOCOLS_DIR}/staging/xdg-activation/xdg-activation-v1.xml")
  # Qt's private GUI headers too: Qt5GuiConfig sets Qt5Gui_PRIVATE_INCLUDE_DIRS
  # even when qtbase5-private-dev is missing, so look for the header itself.
  find_package(Qt5 5.15 QUIET COMPONENTS Gui)
  find_path(ENVIO_QPA_NATIVE_IFACE qpa/qplatformnativeinterface.h
    PATHS ${Qt5Gui_PRIVATE_INCLUDE_DIRS} NO_DEFAULT_PATH)
  if(ENVIO_WAYLAND_SCANNER AND WAYLAND_CLIENT_FOUND AND EXISTS "${ENVIO_XDG_ACTIVATION_XML}"
      AND ENVIO_QPA_NATIVE_IFACE)
    set(ENVIO_XDG_ACTIVATION_READY ON)
  endif()
endif()
message(STATUS "xdg-activation-v1 for notification clicks: ${ENVIO_XDG_ACTIVATION_READY}")

add_library(envio_wayland OBJECT qt/wayland_activate.cpp)
target_link_libraries(envio_wayland PUBLIC Qt5::Core Qt5::Gui)
target_compile_definitions(envio_wayland PRIVATE QT_NO_CAST_FROM_ASCII QT_NO_CAST_TO_ASCII QT_NO_KEYWORDS)
target_compile_options(envio_wayland PRIVATE -Wall -Wextra -Wpedantic -Wshadow -Wconversion
  -Wold-style-cast -Wnon-virtual-dtor -Woverloaded-virtual -Wformat=2)
if(ENVIO_WERROR)
  target_compile_options(envio_wayland PRIVATE -Werror)
endif()
if(ENVIO_XDG_ACTIVATION_READY)
  enable_language(C)
  set(_gen "${CMAKE_CURRENT_BINARY_DIR}/wayland-gen")
  file(MAKE_DIRECTORY "${_gen}")
  add_custom_command(
    OUTPUT "${_gen}/xdg-activation-v1-client-protocol.h" "${_gen}/xdg-activation-v1-protocol.c"
    COMMAND "${ENVIO_WAYLAND_SCANNER}" client-header "${ENVIO_XDG_ACTIVATION_XML}"
      "${_gen}/xdg-activation-v1-client-protocol.h"
    COMMAND "${ENVIO_WAYLAND_SCANNER}" private-code "${ENVIO_XDG_ACTIVATION_XML}"
      "${_gen}/xdg-activation-v1-protocol.c"
    DEPENDS "${ENVIO_XDG_ACTIVATION_XML}")
  # Generated C, built apart so the C++ warning set does not apply to it.
  add_library(envio_xdg_activation_proto STATIC "${_gen}/xdg-activation-v1-protocol.c")
  set_target_properties(envio_xdg_activation_proto PROPERTIES POSITION_INDEPENDENT_CODE ON)
  target_include_directories(envio_xdg_activation_proto PUBLIC "${_gen}")
  target_link_libraries(envio_xdg_activation_proto PUBLIC PkgConfig::WAYLAND_CLIENT)
  find_package(Qt5 5.15 REQUIRED COMPONENTS Gui)
  target_compile_definitions(envio_wayland PRIVATE ENVIO_XDG_ACTIVATION)
  target_link_libraries(envio_wayland PUBLIC envio_xdg_activation_proto Qt5::GuiPrivate)
  # The generated header is needed before the C++ compiles.
  target_sources(envio_wayland PRIVATE "${_gen}/xdg-activation-v1-client-protocol.h")
endif()

add_executable(envio qt/main.cpp qml/qml.qrc qml/bindle/bindle.qrc)
target_link_libraries(envio PRIVATE envio_qml envio_postal envio_notify envio_folder_portal envio_wayland Qt5::Core Qt5::Gui Qt5::Qml Qt5::Quick Qt5::QuickControls2)
target_compile_options(envio PRIVATE -Wall -Wextra -Wpedantic -Wshadow -Wconversion
  -Wold-style-cast -Wnon-virtual-dtor -Woverloaded-virtual -Wformat=2)
target_compile_definitions(envio PRIVATE QT_NO_CAST_FROM_ASCII QT_NO_CAST_TO_ASCII
  QT_NO_KEYWORDS ENVIO_APP_ID="envio.aps")
if(ENVIO_WERROR)
  target_compile_options(envio PRIVATE -Werror)
endif()

# tools/e2e's socket hook: finds items by objectName and acts on them (#527).
if(ENVIO_E2E_HOOK)
  find_package(Qt5 5.15 REQUIRED COMPONENTS Network)
  target_sources(envio PRIVATE qt/e2e_hook.cpp)
  target_link_libraries(envio PRIVATE Qt5::Network)
  target_compile_definitions(envio PRIVATE ENVIO_E2E_HOOK)
endif()

# tests/qml/run.sh runs the QML tests with this: qmltestrunner cannot load
# the Rust `Envio` module, which is a static plugin.
if(ENVIO_QMLTEST)
  find_package(Qt5 5.15 REQUIRED COMPONENTS QuickTest Network)
  add_executable(envio-qmltest tests/qml/main.cpp)
  target_link_libraries(envio-qmltest PRIVATE envio_qml envio_postal envio_notify envio_folder_portal envio_wayland Qt5::Core Qt5::Gui Qt5::Qml Qt5::Quick
    Qt5::QuickTest Qt5::Network)
endif()

# tests/notify/run.sh: the notification glue against a fake server on a
# private session bus (#442). Needs no Rust, only the C++ glue.
option(ENVIO_NOTIFYTEST "Build envio-notifytest, the D-Bus test of qt/notify.cpp" OFF)
if(ENVIO_NOTIFYTEST)
  add_executable(envio-notifytest tests/notify/main.cpp)
  target_link_libraries(envio-notifytest PRIVATE envio_notify envio_wayland Qt5::Core Qt5::Gui Qt5::DBus)
endif()

# tests/portal/run.sh: the folder portal glue against a fake FileChooser on a
# private session bus. Needs no Rust, only the C++ glue.
option(ENVIO_PORTALTEST "Build envio-portaltest, the D-Bus test of qt/folder_portal.cpp" OFF)
if(ENVIO_PORTALTEST)
  add_executable(envio-portaltest tests/portal/main.cpp)
  target_link_libraries(envio-portaltest PRIVATE envio_folder_portal Qt5::Core Qt5::DBus Qt5::Qml)
endif()

# tests/theme/run.sh: the portal platform-theme choice (#494). QtCore only.
option(ENVIO_THEMETEST "Build envio-themetest, the test of qt/portal_theme.h" OFF)
if(ENVIO_THEMETEST)
  add_executable(envio-themetest tests/theme/main.cpp)
  target_link_libraries(envio-themetest PRIVATE Qt5::Core)
endif()

# po/*.po -> share/locale/<lang>/LC_MESSAGES/envio.aps.mo
find_program(MSGFMT msgfmt REQUIRED)
file(GLOB ENVIO_PO CONFIGURE_DEPENDS ${CMAKE_SOURCE_DIR}/po/*.po)
set(ENVIO_LOCALE_DIR ${CMAKE_BINARY_DIR}/share/locale)
file(MAKE_DIRECTORY ${ENVIO_LOCALE_DIR})
foreach(po IN LISTS ENVIO_PO)
  get_filename_component(lang ${po} NAME_WE)
  set(mo ${ENVIO_LOCALE_DIR}/${lang}/LC_MESSAGES/envio.aps.mo)
  add_custom_command(OUTPUT ${mo}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${ENVIO_LOCALE_DIR}/${lang}/LC_MESSAGES
    COMMAND ${MSGFMT} --check -o ${mo} ${po}
    DEPENDS ${po} VERBATIM)
  list(APPEND ENVIO_MO ${mo})
endforeach()
add_custom_target(translations ALL DEPENDS ${ENVIO_MO})
add_dependencies(envio translations)

install(TARGETS envio DESTINATION .)
install(IMPORTED_RUNTIME_ARTIFACTS envio-push-helper RUNTIME DESTINATION push)
install(DIRECTORY ${ENVIO_LOCALE_DIR} DESTINATION share)
install(FILES LICENSE NOTICES.md DESTINATION .)
# bindle (LGPL-3.0-only) is compiled in: ship its licence texts too.
install(FILES qml/bindle/COPYING qml/bindle/COPYING.LESSER DESTINATION licenses/bindle)
