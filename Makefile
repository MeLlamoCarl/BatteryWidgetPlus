TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
# Rootless by default; "make package ROOTFUL=1" builds the rootful package.
ifneq ($(ROOTFUL),1)
THEOS_PACKAGE_SCHEME = rootless
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = BatteryWidgetPlus
BatteryWidgetPlus_FILES = Tweak.x ABScanner.m ABPowerSources.m ABIDevices.m ABNearcast.m ABLog.m
# Recent Xcode versions sign the class_ro pointer on arm64e, which crashes on iOS 15.0.
BatteryWidgetPlus_CFLAGS = -fobjc-arc -fno-ptrauth-objc-class-ro
BatteryWidgetPlus_FRAMEWORKS = CoreBluetooth IOKit MultipeerConnectivity UIKit

include $(THEOS_MAKE_PATH)/tweak.mk

TOOL_NAME = abidevice
abidevice_FILES = abidevice.c
abidevice_ARCHS = arm64
abidevice_CFLAGS = -Ivendor/include
abidevice_LDFLAGS = -Lvendor/lib -limobiledevice-1.0 -lplist-2.0 -rpath /usr/lib
abidevice_INSTALL_PATH = /usr/libexec/batterywidgetplus
abidevice_CODESIGN_FLAGS = -S

include $(THEOS_MAKE_PATH)/tool.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

# The LaunchDaemons and install scripts use @PREFIX@: /var/jb when rootless, nothing when rootful.
before-package::
	@grep -rl "@PREFIX@" "$(THEOS_STAGING_DIR)" | xargs perl -pi -e 's#\@PREFIX\@#$(THEOS_PACKAGE_INSTALL_PREFIX)#g'

after-install::
	install.exec "aic respring 2>/dev/null || respring 2>/dev/null || sbreload"
