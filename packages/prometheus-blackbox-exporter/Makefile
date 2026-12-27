include $(TOPDIR)/rules.mk

PKG_NAME:=prometheus-blackbox-exporter
PKG_VERSION:=0.30.0
PKG_RELEASE:=2
PKG_LICENSE:=Apache-2.0
PKG_SOURCE:=blackbox_exporter-$(PKG_VERSION).linux-arm64.tar.gz
PKG_SOURCE_URL:=https://github.com/prometheus/blackbox_exporter/releases/download/v$(PKG_VERSION)/
PKG_HASH:=ce1ded666c258996aa6370aa30425206d1bac49ee8da9d3b93f80f21a60b2311

include $(INCLUDE_DIR)/package.mk

STRIP:=:
RSTRIP:=:

define Package/prometheus-blackbox-exporter
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Prometheus Blackbox Exporter
  URL:=https://github.com/prometheus/blackbox_exporter
  DEPENDS:=@aarch64
  EXTRA_DEPENDS:=ca-bundle (>=0)
  USERID:=blackboxexp:blackboxexp
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	tar -xzf $(DL_DIR)/$(PKG_SOURCE) --strip-components=1 -C $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/prometheus-blackbox-exporter/conffiles
/etc/config/prometheus_blackbox_exporter
/etc/prometheus-blackbox-exporter/blackbox.yml
endef

define Package/prometheus-blackbox-exporter/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d $(1)/etc/config $(1)/etc/$(PKG_NAME) $(1)/lib/upgrade/keep.d
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/blackbox_exporter $(1)/usr/bin/$(PKG_NAME)
	$(INSTALL_BIN) ./files/$(PKG_NAME).init $(1)/etc/init.d/$(PKG_NAME)
	$(INSTALL_CONF) ./files/$(PKG_NAME).config $(1)/etc/config/prometheus_blackbox_exporter
	$(INSTALL_CONF) ./files/blackbox.yml $(1)/etc/$(PKG_NAME)/blackbox.yml
	printf '%s\n' /etc/config/prometheus_blackbox_exporter /etc/$(PKG_NAME)/blackbox.yml > $(1)/lib/upgrade/keep.d/$(PKG_NAME)
endef

$(eval $(call BuildPackage,prometheus-blackbox-exporter))
