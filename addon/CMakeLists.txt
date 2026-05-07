cmake_minimum_required(VERSION 3.15)
project(OpticNext_SCS_Addon VERSION 1.0)

# C++ Standardı
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# DLL (Shared Library) olarak derliyoruz
add_library(${PROJECT_NAME} SHARED main.cpp scs_telemetry.hpp)

# ReShade 64-bit oyunlar için 64-bit eklenti bekler
if(CMAKE_SIZEOF_VOID_P EQUAL 8)
    set_target_properties(${PROJECT_NAME} PROPERTIES PREFIX "")
    set_target_properties(${PROJECT_NAME} PROPERTIES SUFFIX ".addon64")
else()
    set_target_properties(${PROJECT_NAME} PROPERTIES PREFIX "")
    set_target_properties(${PROJECT_NAME} PROPERTIES SUFFIX ".addon")
endif()

# ReShade SDK Başlık Dosyaları (reshade.hpp vb.) için Include Yolu
# Kullanıcının SDK'yı 'reshade_sdk' klasörüne indirdiğini varsayıyoruz.
target_include_directories(${PROJECT_NAME} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/reshade_sdk/include)

# Windows kütüphanelerini bağla (Memory Mapped Files için gerekli)
target_link_libraries(${PROJECT_NAME} PRIVATE kernel32 user32)
