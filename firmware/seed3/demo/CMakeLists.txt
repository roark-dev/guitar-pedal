# Host demo renderer. Run:
#   cmake -S seed3/demo -B <build> && cmake --build <build> && <build>/render_demo firmware/demo-audio
cmake_minimum_required(VERSION 3.16)
project(btpedal_demo CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()
add_subdirectory(../core core)
add_executable(render_demo render_demo.cpp)
target_link_libraries(render_demo PRIVATE btpedal_core)
target_compile_definitions(render_demo PRIVATE BTP_REPO_ROOT="${CMAKE_CURRENT_LIST_DIR}/../../..")
target_compile_options(render_demo PRIVATE -Wall -Wextra -Wno-unused-parameter)

add_executable(prims_dump prims_dump.cpp)
target_link_libraries(prims_dump PRIVATE btpedal_core)

# render_graph uses the host DSP C library (firmware/hostdsp), as the app does.
add_subdirectory(../../hostdsp hostdsp)
add_executable(render_graph render_graph.cpp)
target_link_libraries(render_graph PRIVATE btp_dsp)
target_compile_options(render_graph PRIVATE -Wall -Wextra)
