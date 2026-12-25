include $(TOPDIR)/rules.mk

PKG_NAME:=vmagent
PKG_VERSION:=1.112.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_SOURCE:=vmutils-linux-arm64-v$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://github.com/VictoriaMetrics/VictoriaMetrics/releases/download/v$(PKG_VERSION)/
PKG_HASH:=c53658821e3d57fc33f2e476ddde5e4d7bb550347751dc1f6f5c5d825ecf9cd2

include $(INCLUDE_DIR)/package.mk

STRIP:=:
RSTRIP:=:

define Package/vmagent
  SECTION:=net
  CATEGORY:=Network
  TITLE:=VictoriaMetrics metrics collector
  URL:=https://victoriametrics.com/
  DEPENDS:=@aarch64
  USERID:=vmagent:vmagent
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	tar -xzf $(DL_DIR)/$(PKG_SOURCE) -C $(PKG_BUILD_DIR) vmagent-prod
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/vmagent/conffiles
/etc/config/vmagent
/etc/vmagent/scrape.yaml
endef

define Package/vmagent/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d $(1)/etc/config $(1)/etc/vmagent $(1)/lib/upgrade/keep.d
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/vmagent-prod $(1)/usr/bin/vmagent
	$(INSTALL_BIN) ./files/vmagent.init $(1)/etc/init.d/vmagent
	$(INSTALL_CONF) ./files/vmagent.config $(1)/etc/config/vmagent
	$(INSTALL_DATA) ./files/scrape.yaml $(1)/etc/vmagent/scrape.yaml
	printf '%s\n' /etc/config/vmagent /etc/vmagent/scrape.yaml > $(1)/lib/upgrade/keep.d/vmagent
endef

$(eval $(call BuildPackage,vmagent))
