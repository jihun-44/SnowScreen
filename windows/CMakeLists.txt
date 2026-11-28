cmake_minimum_required(VERSION 3.20)
project(SnowScreen CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# link the C++ runtime in, so the .exe runs on a clean PC
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
set(CORE ${CMAKE_CURRENT_SOURCE_DIR}/../core)

add_executable(SnowScreen WIN32 main.cpp graphics.cpp windows.cpp ${CORE}/src/world.cpp ${CORE}/src/draw.cpp)
target_include_directories(SnowScreen PRIVATE ${CORE}/src)
target_compile_definitions(SnowScreen PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN)
target_compile_options(SnowScreen PRIVATE /utf-8 /W4)
target_link_libraries(SnowScreen PRIVATE d2d1 d3d11 dxgi dcomp dwmapi wtsapi32 shell32 user32 gdi32 advapi32)

add_executable(coretest ${CORE}/tests/test.cpp ${CORE}/src/world.cpp ${CORE}/src/draw.cpp)
target_include_directories(coretest PRIVATE ${CORE}/src)
target_compile_definitions(coretest PRIVATE NOMINMAX)
target_compile_options(coretest PRIVATE /utf-8)
