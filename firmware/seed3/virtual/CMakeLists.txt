# Virtual pedal: the firmware core + ESP32 bridge logic as a host program
# behind a TCP port. Host-only (cmake + clang/gcc); no libDaisy, no ARM tools.
#   cmake -S seed3/virtual -B <build> && cmake --build <build> && <build>/virtual_pedal
cmake_minimum_required(VERSION 3.16)
project(btpedal_virtual CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()
find_package(Threads REQUIRED)

add_subdirectory(../core core)

add_library(btpedal_virtual STATIC virtual_pedal.cpp)
target_include_directories(btpedal_virtual PUBLIC "${CMAKE_CURRENT_LIST_DIR}"
  "${CMAKE_CURRENT_LIST_DIR}/../../esp32c3/btpedal_bridge"   # bridge_core.h (the real ESP32 logic)
  "${CMAKE_CURRENT_LIST_DIR}/../demo"                        # host_pools.h, wav_io.h
  "${CMAKE_CURRENT_LIST_DIR}/../tests")                      # png_writer.h, mini_json.h
target_link_libraries(btpedal_virtual PUBLIC btpedal_core Threads::Threads)
target_compile_options(btpedal_virtual PRIVATE -Wall -Wextra -Wno-unused-parameter)
target_compile_definitions(btpedal_virtual PRIVATE BTPEDAL_FW_VERSION="0.1.0" BTPEDAL_ESP_VERSION="0.1.0")

add_executable(virtual_pedal main.cpp)
target_link_libraries(virtual_pedal PRIVATE btpedal_virtual)

enable_testing()
add_executable(virtual_tests test_virtual.cpp)
target_link_libraries(virtual_tests PRIVATE btpedal_virtual)
target_compile_definitions(virtual_tests PRIVATE BTP_REPO_ROOT="${CMAKE_CURRENT_LIST_DIR}/../../..")
add_test(NAME virtual COMMAND virtual_tests)
