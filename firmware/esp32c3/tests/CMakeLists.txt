# Host tests for the ESP32-C3 bridge core (no Arduino needed). Run:
#   cmake -S esp32c3/tests -B <build> && cmake --build <build> && ctest --test-dir <build>
cmake_minimum_required(VERSION 3.16)
project(btpedal_bridge_tests CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
add_executable(bridge_tests test_bridge.cpp)
target_include_directories(bridge_tests PRIVATE ../btpedal_bridge ../../seed3/tests)
target_compile_definitions(bridge_tests PRIVATE BTP_REPO_ROOT="${CMAKE_CURRENT_LIST_DIR}/../../..")
target_compile_options(bridge_tests PRIVATE -Wall -Wextra)
enable_testing()
add_test(NAME bridge COMMAND bridge_tests)
