# ergou-ime — 二狗输入法 for Linux: a fcitx5 input method addon.
# SPDX-License-Identifier: GPL-3.0-only
#
# Built from linux/fcitx5/build.sh, which first assembles the Rime data
# (prepare-data.sh) and passes its folder as ERGOU_RIME_DATA.
cmake_minimum_required(VERSION 3.10)
project(ergou-ime-fcitx5 VERSION 0.0.0 LANGUAGES CXX)   # real version: -DERGOU_VERSION

find_package(ECM 1.0.0 REQUIRED)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH} ${CMAKE_MODULE_PATH})
include(GNUInstallDirs)

find_package(Fcitx5Core 5.1.2 REQUIRED)
find_package(Fcitx5Module REQUIRED COMPONENTS Notifications)
find_package(PkgConfig REQUIRED)
# librime: our own static build (build-librime.sh; what releases use), or
# with -DERGOU_SYSTEM_RIME=ON the distribution's shared library. The system
# library cannot share one fcitx5 process with fcitx5-rime, see build-librime.sh.
option(ERGOU_SYSTEM_RIME "Link the distribution's librime instead of the bundled static one" OFF)
if(ERGOU_SYSTEM_RIME)
  pkg_check_modules(Rime REQUIRED IMPORTED_TARGET "rime>=1.8.0")
  set(RIME_TARGET PkgConfig::Rime)
else()
  if(NOT DEFINED ERGOU_RIME_STATIC OR NOT EXISTS "${ERGOU_RIME_STATIC}/lib/librime.a")
    message(FATAL_ERROR "ERGOU_RIME_STATIC must point at the folder made by build-librime.sh")
  endif()
  find_package(Threads REQUIRED)
  find_library(ERGOU_BOOST_REGEX NAMES libboost_regex.a)
  if(NOT ERGOU_BOOST_REGEX)
    message(FATAL_ERROR "libboost_regex.a not found (libboost-regex-dev)")
  endif()
  set(_l "${ERGOU_RIME_STATIC}/lib")
  add_library(ergou_rime INTERFACE)
  target_include_directories(ergou_rime INTERFACE "${ERGOU_RIME_STATIC}/include")
  # whole-archive: librime's modules (core, dict, gears, lua, octagram, ...)
  # register themselves from static initialisers nothing else refers to.
  target_link_libraries(ergou_rime INTERFACE
    -Wl,--whole-archive "${_l}/librime.a" -Wl,--no-whole-archive
    -Wl,--start-group "${_l}/libopencc.a" "${_l}/libleveldb.a" "${_l}/libmarisa.a"
    "${_l}/libyaml-cpp.a" "${_l}/libglog.a" "${ERGOU_BOOST_REGEX}" -Wl,--end-group
    Threads::Threads ${CMAKE_DL_LIBS})
  set(RIME_TARGET ergou_rime)
endif()

if(NOT DEFINED ERGOU_VERSION)
  set(ERGOU_VERSION "0.0.0-dev")
endif()
if(NOT DEFINED ERGOU_RIME_DATA OR NOT EXISTS "${ERGOU_RIME_DATA}/ergou_pinyin_ime.schema.yaml")
  message(FATAL_ERROR "ERGOU_RIME_DATA must point at the folder made by prepare-data.sh")
endif()
set(ERGOU_DATA_DIR "${CMAKE_INSTALL_FULL_DATADIR}/ergou-ime/rime-data")

add_definitions(-DERGOU_DATA_DIR="${ERGOU_DATA_DIR}")
add_definitions(-DFCITX_GETTEXT_DOMAIN="fcitx5-ergou")
add_definitions(-DFCITX_RIME_VERSION="${ERGOU_VERSION}")

include("${FCITX_INSTALL_CMAKECONFIG_DIR}/Fcitx5Utils/Fcitx5CompilerSettings.cmake")

set(ERGOU_SOURCES
    src/rimestate.cpp
    src/rimeengine.cpp
    src/rimecandidate.cpp
    src/rimesession.cpp
    src/ergouconfig.cpp)
set(ERGOU_LIBRARIES Fcitx5::Core Fcitx5::Config ${RIME_TARGET} Fcitx5::Module::Notifications)

find_package(Fcitx5ModuleDBus QUIET)
if(Fcitx5ModuleDBus_FOUND)
  list(APPEND ERGOU_SOURCES src/rimeservice.cpp)
  list(APPEND ERGOU_LIBRARIES Fcitx5::Module::DBus)
else()
  add_definitions(-DFCITX_RIME_NO_DBUS)
endif()

add_library(ergou MODULE ${ERGOU_SOURCES})
target_link_libraries(ergou ${ERGOU_LIBRARIES})
set_target_properties(ergou PROPERTIES PREFIX "lib")
if(NOT ERGOU_SYSTEM_RIME)
  # Keep the bundled librime and its dependencies private to this module:
  # none of their symbols are exported, and our own calls bind to our copy
  # even when fcitx5-rime has loaded the system librime into the process.
  target_link_options(ergou PRIVATE -Wl,--exclude-libs,ALL -Wl,-Bsymbolic -Wl,--no-undefined)
  install(DIRECTORY "${ERGOU_RIME_STATIC}/share/opencc/" DESTINATION "${ERGOU_DATA_DIR}/opencc")
  install(DIRECTORY "${ERGOU_RIME_STATIC}/share/" DESTINATION "${CMAKE_INSTALL_DATADIR}/doc/ergou-ime"
          FILES_MATCHING PATTERN "LICENSE.*" PATTERN "opencc" EXCLUDE)
endif()
install(TARGETS ergou DESTINATION "${CMAKE_INSTALL_LIBDIR}/fcitx5")

configure_file(conf/ergou-addon.conf.in "${CMAKE_CURRENT_BINARY_DIR}/ergou-addon.conf" @ONLY)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/ergou-addon.conf" RENAME ergou.conf
        DESTINATION "${FCITX_INSTALL_PKGDATADIR}/addon")
install(FILES conf/ergou.conf DESTINATION "${FCITX_INSTALL_PKGDATADIR}/inputmethod")

install(DIRECTORY icons/scalable DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor")
install(DIRECTORY "${ERGOU_RIME_DATA}/" DESTINATION "${ERGOU_DATA_DIR}")
install(FILES conf/fcitx5.yaml DESTINATION "${ERGOU_DATA_DIR}")
install(FILES LICENSE.LGPL-2.1-or-later ../../LICENSE NOTICE.md
        DESTINATION "${CMAKE_INSTALL_DATADIR}/doc/ergou-ime")
