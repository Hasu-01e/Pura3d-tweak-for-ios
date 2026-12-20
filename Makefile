# ==============================================================================
# Pura3D — Huawei Pura 90 3D Dynamic Photo, Parallax & 3D Object Scanner Tweak
#
# Supports:
#   - iOS 7.0 -> iOS 27.2 beta 1 - beta 2
#   - Rootful  (iphoneos-arm)    : make package FINALPACKAGE=1
#   - Rootless (iphoneos-arm64)  : make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
#   - RootHide (iphoneos-arm64e) : make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
#   - Legacy 32-bit slice        : make LEGACY_32BIT=1 FINALPACKAGE=1
# ==============================================================================

INSTALL_TARGET_PROCESSES = SpringBoard Camera MobileSlideShow

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
    ARCHS ?= arm64 arm64e
    TARGET ?= iphone:clang:latest:15.0
    P3D_SCHEME_FLAGS = -DP3D_SCHEME_ROOTLESS=1
else ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
    ARCHS ?= arm64 arm64e
    TARGET ?= iphone:clang:latest:15.0
    P3D_SCHEME_FLAGS = -DP3D_SCHEME_ROOTHIDE=1
else
    ifeq ($(LEGACY_32BIT),1)
        ARCHS ?= armv7
        TARGET ?= iphone:clang:11.2:7.0
    else
        ARCHS ?= arm64 arm64e
        TARGET ?= iphone:clang:latest:7.0
    endif
    P3D_SCHEME_FLAGS = -DP3D_SCHEME_ROOTFUL=1
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Pura3D

Pura3D_FILES = \
    src/Tweak.x \
    src/core/P3DPrefs.m \
    src/core/P3DSpatialStore.m \
    src/engine/P3DDepthEngine.m \
    src/engine/P3DMetalParallaxView.m \
    src/engine/P3DLayerParallaxView.m \
    src/engine/P3DParallaxContainerView.m \
    src/scanner/P3DMeshBuilder.m \
    src/scanner/P3DExporter.m \
    src/scanner/P3DModelViewerController.m \
    src/scanner/P3DScannerController.m \
    src/ui/P3DStudioOverlayController.m \
    src/ui/P3DSettingsSheetController.m \
    src/hooks/P3DCameraHooks.x \
    src/hooks/P3DPhotosHooks.x \
    src/hooks/P3DLockScreenHooks.x

Pura3D_CFLAGS = -fobjc-arc \
    -Isrc -Isrc/core -Isrc/engine -Isrc/scanner -Isrc/ui -Isrc/hooks \
    -Wno-deprecated-declarations -Wno-availability $(P3D_SCHEME_FLAGS)
Pura3D_OBJCFLAGS = -fobjc-arc $(P3D_SCHEME_FLAGS)

# Per-architecture minimum OS: modern Xcode PAC arm64e ABI requires iOS 14.0+, armv7/arm64 support iOS 7.0
Pura3D_OBJCFLAGS_arm64e += -miphoneos-version-min=14.0
Pura3D_LDFLAGS_arm64e += -miphoneos-version-min=14.0

# Strong-linked frameworks present on every iOS version from iOS 7.0 -> iOS 27.2
Pura3D_FRAMEWORKS = \
    UIKit \
    Foundation \
    CoreGraphics \
    QuartzCore \
    CoreImage \
    CoreMotion \
    CoreMedia \
    CoreVideo \
    AVFoundation \
    ImageIO \
    Accelerate \
    MobileCoreServices \
    AudioToolbox

# Weak-linked frameworks introduced after iOS 7.0 (zero dyld crashes on iOS 7-14)
Pura3D_WEAK_FRAMEWORKS = \
    Metal \
    SceneKit \
    ModelIO \
    Photos \
    PhotosUI \
    Vision \
    ARKit \
    UniformTypeIdentifiers

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
    Pura3D_LIBRARIES += roothide
endif

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
