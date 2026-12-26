include $(TOPDIR)/rules.mk

PKG_NAME:=mihomo-exporter
PKG_VERSION:=0.1.1
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_SOURCE:=$(PKG_NAME)_v$(PKG_VERSION)_linux_arm64.tar.gz
PKG_SOURCE_URL:=https://github.com/tiancheng91/mihomo-exporter/releases/download/v$(PKG_VERSION)/
PKG_HASH:=79e36a424ffdc36a04bd784e85bf9b4f62c87b600c64d10ec14e199b29ef1c8a

include $(INCLUDE_DIR)/package.mk

STRIP:=:
RSTRIP:=:

define Package/mihomo-exporter
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Prometheus exporter for Mihomo
  URL:=https://github.com/tiancheng91/mihomo-exporter
  DEPENDS:=@aarch64
  USERID:=mihomoexp:mihomoexp
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	tar -xzf $(DL_DIR)/$(PKG_SOURCE) -C $(PKG_BUILD_DIR) ./mihomo-exporter ./LICENSE
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/mihomo-exporter/conffiles
/etc/config/mihomo_exporter
endef

define Package/mihomo-exporter/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d $(1)/etc/config $(1)/usr/share/licenses/mihomo-exporter
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/mihomo-exporter $(1)/usr/bin/mihomo-exporter
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/LICENSE $(1)/usr/share/licenses/mihomo-exporter/LICENSE
	$(INSTALL_BIN) ./files/mihomo-exporter.init $(1)/etc/init.d/mihomo-exporter
	$(INSTALL_CONF) ./files/mihomo-exporter.config $(1)/etc/config/mihomo_exporter
endef

$(eval $(call BuildPackage,mihomo-exporter))
