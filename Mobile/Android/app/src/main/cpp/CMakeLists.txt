cmake_minimum_required(VERSION 3.22.1)
project(voice_jni LANGUAGES C CXX)

set(WHISPER_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../Offline/vendor/whisper.cpp")
if(NOT EXISTS "${WHISPER_ROOT}/include/whisper.h")
    message(FATAL_ERROR "Prepare Mobile/Offline before building the Android app.")
endif()

# A single CPU-only library, portable across phones without runtime code downloads.
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
foreach(feature WHISPER_BUILD_TESTS WHISPER_BUILD_EXAMPLES WHISPER_BUILD_SERVER WHISPER_CURL
        GGML_NATIVE GGML_OPENMP GGML_METAL GGML_BLAS GGML_AVX GGML_AVX2 GGML_FMA GGML_F16C
        GGML_BMI2 GGML_CCACHE)
    set(${feature} OFF CACHE BOOL "" FORCE)
endforeach()
if(ANDROID)
    # Whisper is too slow with an unoptimized debug build. Leave symbols enabled.
    # Don’t ship a developer’s home path through native assertion messages.
    get_filename_component(MOBILE_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../../.." REALPATH)
    add_compile_options(-O3 "-ffile-prefix-map=${MOBILE_ROOT}=Mobile")
endif()
add_subdirectory("${WHISPER_ROOT}" whisper EXCLUDE_FROM_ALL)
add_library(voice_jni SHARED voice_jni.cpp)
target_compile_features(voice_jni PRIVATE cxx_std_17)
target_link_libraries(voice_jni PRIVATE whisper)
if(ANDROID)
    target_link_libraries(voice_jni PRIVATE log)
    target_link_options(voice_jni PRIVATE "-Wl,-z,max-page-size=16384" "-Wl,-z,common-page-size=16384")
else()
    # Compile the identical bridge on the host for the offline transcription smoke test.
    find_package(JNI REQUIRED)
    target_include_directories(voice_jni PRIVATE ${JNI_INCLUDE_DIRS})
endif()
