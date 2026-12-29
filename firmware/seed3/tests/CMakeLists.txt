# Host unit tests for the core. Run:
#   cmake -S seed3/tests -B seed3/tests/build && cmake --build seed3/tests/build -j && ctest --test-dir seed3/tests/build --output-on-failure
cmake_minimum_required(VERSION 3.16)
project(btpedal_tests CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE RelWithDebInfo)
endif()

add_subdirectory(../core core)

add_executable(core_tests
  main.cpp
  test_param.cpp
  test_json.cpp
  test_graph.cpp
  test_knob_mapper.cpp
  test_protocol.cpp
  test_ui.cpp
)
target_link_libraries(core_tests PRIVATE btpedal_core)
target_compile_options(core_tests PRIVATE -Wall -Wextra -Wno-unused-parameter)
# Output directory for rendered screens etc. is passed as a define so tests
# work from any cwd.
target_compile_definitions(core_tests PRIVATE BTP_TEST_OUT_DIR="${CMAKE_CURRENT_LIST_DIR}/out"
                                              BTP_REPO_ROOT="${CMAKE_CURRENT_LIST_DIR}/../../..")

enable_testing()
# One ctest entry per doctest test-suite so failures are easy to read.
foreach(suite param json graph knobs protocol ui)
  add_test(NAME ${suite} COMMAND core_tests --test-suite=${suite})
endforeach()
