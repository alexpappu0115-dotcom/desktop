# iOS devices (arm64), static. Same as the vcpkg community triplet plus a
# deployment target that matches the app (flutter/ios, IPHONEOS_DEPLOYMENT_TARGET 15.0).
# 15.0 also makes every object carry LC_BUILD_VERSION, which the simulator test
# build (res/ios/retag_for_simulator.py) relies on.
set(VCPKG_TARGET_ARCHITECTURE arm64)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE static)
set(VCPKG_CMAKE_SYSTEM_NAME iOS)
set(VCPKG_OSX_ARCHITECTURES arm64)
set(VCPKG_OSX_DEPLOYMENT_TARGET 15.0)
