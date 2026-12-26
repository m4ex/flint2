include $(TOPDIR)/rules.mk

PKG_NAME:=prometheus-node-exporter-lua-nlbwmon
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/prometheus-node-exporter-lua-nlbwmon
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Prometheus node exporter (nlbwmon collector)
  PKGARCH:=all
  # Runtime packages come from the router feeds, outside the standalone SDK.
  EXTRA_DEPENDS:=prometheus-node-exporter-lua (>=0), nlbwmon (>=0), libubus-lua (>=0), luci-lib-nixio (>=0)
endef

Build/Compile=

define Package/prometheus-node-exporter-lua-nlbwmon/install
	$(INSTALL_DIR) $(1)/usr/lib/lua/prometheus-collectors
	$(INSTALL_DATA) ./files/nlbwmon.lua $(1)/usr/lib/lua/prometheus-collectors/
endef

$(eval $(call BuildPackage,prometheus-node-exporter-lua-nlbwmon))
