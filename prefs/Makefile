ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
    ARCHS ?= arm64 arm64e
    TARGET ?= iphone:clang:latest:15.0
    P3D_PREFS_FLAGS = -DP3D_SCHEME_ROOTLESS=1
else ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
    ARCHS ?= arm64 arm64e
    TARGET ?= iphone:clang:latest:15.0
    P3D_PREFS_FLAGS = -DP3D_SCHEME_ROOTHIDE=1
else
    ifeq ($(LEGACY_32BIT),1)
        ARCHS ?= armv7
        TARGET ?= iphone:clang:11.2:7.0
    else
        ARCHS ?= arm64 arm64e
        TARGET ?= iphone:clang:latest:7.0
    endif
    P3D_PREFS_FLAGS = -DP3D_SCHEME_ROOTFUL=1
endif

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = Pura3DPrefs

Pura3DPrefs_FILES = P3DRootListController.m
Pura3DPrefs_FRAMEWORKS = UIKit Foundation
Pura3DPrefs_PRIVATE_FRAMEWORKS = Preferences
Pura3DPrefs_INSTALL_PATH = /Library/PreferenceBundles
Pura3DPrefs_CFLAGS = -fobjc-arc -I../src/core -Wno-deprecated-declarations -Wno-availability $(P3D_PREFS_FLAGS)
Pura3DPrefs_OBJCFLAGS_arm64e += -miphoneos-version-min=14.0
Pura3DPrefs_LDFLAGS_arm64e += -miphoneos-version-min=14.0

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
    Pura3DPrefs_LIBRARIES += roothide
endif

include $(THEOS_MAKE_PATH)/bundle.mk
