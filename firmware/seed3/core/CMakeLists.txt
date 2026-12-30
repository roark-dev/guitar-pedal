# Host build of the hardware-independent core (tests and demo renderer).
# The target firmware compiles these same files through the Makefile.
cmake_minimum_required(VERSION 3.16)

set(BTP_LIB_DIR "${CMAKE_CURRENT_LIST_DIR}/../lib" CACHE PATH "libDaisy/DaisySP checkout dir")

if(NOT TARGET DaisySP)
  add_subdirectory("${BTP_LIB_DIR}/DaisySP" "${CMAKE_BINARY_DIR}/DaisySP" EXCLUDE_FROM_ALL)
endif()
if(NOT TARGET DaisySP_LGPL)
  add_subdirectory("${BTP_LIB_DIR}/DaisySP/DaisySP-LGPL" "${CMAKE_BINARY_DIR}/DaisySP_LGPL" EXCLUDE_FROM_ALL)
endif()
# DaisySP-LGPL's own CMake only adds ../../Source relative to itself, which is
# wrong when it is a submodule of DaisySP; add the include it actually needs.
target_include_directories(DaisySP_LGPL PRIVATE "${BTP_LIB_DIR}/DaisySP/Source" "${BTP_LIB_DIR}/DaisySP/Source/Utility")
# -include cstddef: DaisySP-LGPL uses size_t without including <cstddef>; Apple's libc++
# (Xcode 26) does not provide it transitively the way libstdc++ does.
target_compile_options(DaisySP PRIVATE -w -include cstddef)
target_compile_options(DaisySP_LGPL PRIVATE -w -include cstddef)

file(GLOB BTP_CORE_SOURCES CONFIGURE_DEPENDS "${CMAKE_CURRENT_LIST_DIR}/*.cpp" "${CMAKE_CURRENT_LIST_DIR}/ui/*.cpp")
add_library(btpedal_core STATIC ${BTP_CORE_SOURCES})
target_include_directories(btpedal_core PUBLIC "${CMAKE_CURRENT_LIST_DIR}")
target_link_libraries(btpedal_core PUBLIC DaisySP DaisySP_LGPL)
target_compile_features(btpedal_core PUBLIC cxx_std_17)
target_compile_options(btpedal_core PRIVATE -Wall -Wextra -Wno-unused-parameter -Wno-format-truncation)
