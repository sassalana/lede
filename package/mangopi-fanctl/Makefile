include $(TOPDIR)/rules.mk

PKG_NAME:=mangopi-fanctl
PKG_VERSION:=1.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

define Package/$(PKG_NAME)
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Temperature driven PWM fan control for MangoPi M28C
  DEPENDS:=@TARGET_rockchip
  PKGMARCH:=all
endef

define Package/$(PKG_NAME)/description
 Userspace fan curve for the 3-pin fan header on the MangoPi M28C (RK3528).
 The header is driven by pwm3, which the board DTS enables but nothing claims.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/$(PKG_NAME)/conffiles
/etc/config/fanctl
endef

define Package/$(PKG_NAME)/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d $(1)/etc/config
	$(INSTALL_BIN) ./files/fanctl.sh $(1)/usr/bin/fanctl
	$(INSTALL_BIN) ./files/fanctl.init $(1)/etc/init.d/fanctl
	$(INSTALL_CONF) ./files/fanctl.config $(1)/etc/config/fanctl
endef

$(eval $(call BuildPackage,$(PKG_NAME)))
