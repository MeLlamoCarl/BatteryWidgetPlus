TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = BatteryWidgetPlus
BatteryWidgetPlus_FILES = Tweak.x ABScanner.m ABPowerSources.m ABIDevices.m ABNearcast.m ABLog.m
BatteryWidgetPlus_CFLAGS = -fobjc-arc
BatteryWidgetPlus_FRAMEWORKS = CoreBluetooth IOKit MultipeerConnectivity UIKit

include $(THEOS_MAKE_PATH)/tweak.mk

TOOL_NAME = abidevice
abidevice_FILES = abidevice.c
abidevice_ARCHS = arm64
abidevice_CFLAGS = -Ivendor/include
abidevice_LDFLAGS = -Lvendor/lib -limobiledevice-1.0 -lplist-2.0
abidevice_INSTALL_PATH = /usr/libexec/batterywidgetplus
abidevice_CODESIGN_FLAGS = -S

include $(THEOS_MAKE_PATH)/tool.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

after-install::
	install.exec "sbreload"
