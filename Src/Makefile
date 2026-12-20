export THEOS_PACKAGE_SCHEME = rootless

ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0
INSTALL_TARGET_PROCESSES = Preferences

include $(THEOS)/makefiles/common.mk

TOOL_NAME = iosnethelperd
iosnethelperd_FILES = daemon/main.m daemon/NHPrefs.m daemon/NHNetInfo.m daemon/NHRoute.m daemon/NHEngine.m daemon/NHSC.m
iosnethelperd_CFLAGS = -fobjc-arc -I$(THEOS_PROJECT_DIR) -I$(THEOS_PROJECT_DIR)/daemon -Wno-deprecated-declarations -Wno-unavailable-declarations
iosnethelperd_FRAMEWORKS = Foundation SystemConfiguration
iosnethelperd_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/daemon/entitlements.plist
iosnethelperd_INSTALL_PATH = /usr/libexec

BUNDLE_NAME = iOSNetHelper
iOSNetHelper_FILES = prefs/NHRootListController.m
iOSNetHelper_CFLAGS = -fobjc-arc -I$(THEOS_PROJECT_DIR) -Wno-unavailable-declarations
iOSNetHelper_FRAMEWORKS = UIKit
iOSNetHelper_PRIVATE_FRAMEWORKS = Preferences
iOSNetHelper_INSTALL_PATH = /Library/PreferenceBundles
iOSNetHelper_RESOURCE_DIRS = prefs/Resources

include $(THEOS_MAKE_PATH)/tool.mk
include $(THEOS_MAKE_PATH)/bundle.mk

before-package::
	$(ECHO_NOTHING)chmod 755 $(THEOS_STAGING_DIR)/usr/libexec/iosnethelperd$(ECHO_END)
	$(ECHO_NOTHING)chmod 644 $(THEOS_STAGING_DIR)/Library/LaunchDaemons/com.shuanglong2.iosnethelper.plist$(ECHO_END)
	$(ECHO_NOTHING)chmod 755 $(THEOS_STAGING_DIR)/DEBIAN/postinst $(THEOS_STAGING_DIR)/DEBIAN/prerm $(THEOS_STAGING_DIR)/DEBIAN/postrm$(ECHO_END)
