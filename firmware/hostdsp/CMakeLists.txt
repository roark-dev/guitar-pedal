# Host DSP library: libbtp_dsp.a + its test. Built from exactly the files in
# sources.txt so the list the app mirrors is the list that is tested.
#   cmake -S firmware/hostdsp -B <build> [-DCMAKE_CXX_COMPILER=clang++] && cmake --build <build> && ctest --test-dir <build>
cmake_minimum_required(VERSION 3.16)
project(btp_dsp C CXX)
set(CMAKE_C_STANDARD 99)
set(CMAKE_C_EXTENSIONS OFF)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF) # -std=c++17, not gnu++17: the app builds with Xcode's clang
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

get_filename_component(BTP_REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)

file(STRINGS "${CMAKE_CURRENT_LIST_DIR}/sources.txt" BTP_SOURCE_LINES)
set(BTP_DSP_SOURCES "")
foreach(line IN LISTS BTP_SOURCE_LINES)
  if(line MATCHES "^[^#].*\\.cpp$")
    list(APPEND BTP_DSP_SOURCES "${BTP_REPO_ROOT}/${line}")
  endif()
endforeach()

add_library(btp_dsp STATIC ${BTP_DSP_SOURCES})
target_include_directories(btp_dsp
  PUBLIC "${CMAKE_CURRENT_LIST_DIR}"
  PRIVATE "${BTP_REPO_ROOT}/firmware/seed3/core"
          "${BTP_REPO_ROOT}/firmware/seed3/lib/DaisySP/DaisySP-LGPL/Source")
target_compile_options(btp_dsp PRIVATE -Wall -Wextra -pedantic -Wno-unused-parameter)
target_compile_definitions(btp_dsp PRIVATE BTPEDAL_FW_VERSION="0.1.0")
# ReverbSc is third-party; keep its warnings out of our build log.
set_source_files_properties("${BTP_REPO_ROOT}/firmware/seed3/lib/DaisySP/DaisySP-LGPL/Source/Effects/reverbsc.cpp"
  PROPERTIES COMPILE_OPTIONS "-w")

# Test: C header usable from C (compiled as C), engine behaviour from C++.
enable_testing()
add_executable(hostdsp_tests test_hostdsp.cpp c_header_check.c)
target_link_libraries(hostdsp_tests PRIVATE btp_dsp)
target_include_directories(hostdsp_tests PRIVATE "${BTP_REPO_ROOT}/firmware/seed3/tests"
  "${BTP_REPO_ROOT}/firmware/seed3/core" "${BTP_REPO_ROOT}/firmware/seed3/lib/DaisySP/DaisySP-LGPL/Source")
target_compile_definitions(hostdsp_tests PRIVATE BTP_REPO_ROOT="${BTP_REPO_ROOT}")
set_source_files_properties(c_header_check.c PROPERTIES LANGUAGE C)
add_test(NAME hostdsp COMMAND hostdsp_tests)
