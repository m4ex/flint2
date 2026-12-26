include $(TOPDIR)/rules.mk

PKG_NAME:=prometheus-snmp-exporter
PKG_VERSION:=0.31.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_SOURCE:=snmp_exporter-$(PKG_VERSION).linux-arm64.tar.gz
PKG_SOURCE_URL:=https://github.com/prometheus/snmp_exporter/releases/download/v$(PKG_VERSION)/
PKG_HASH:=a854feb530c16e7e4aa5d4d96f9d44f98320c415b5048e93e152593412ffaac8

include $(INCLUDE_DIR)/package.mk

STRIP:=:
RSTRIP:=:

define Package/prometheus-snmp-exporter
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Prometheus SNMP Exporter
  URL:=https://github.com/prometheus/snmp_exporter
  DEPENDS:=@aarch64
  USERID:=snmpexp:snmpexp
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	tar -xzf $(DL_DIR)/$(PKG_SOURCE) --strip-components=1 -C $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
	/usr/bin/python3 ./modules.py $(PKG_BUILD_DIR)/snmp.yml > $(PKG_BUILD_DIR)/modules.yml
endef

define Package/prometheus-snmp-exporter/conffiles
/etc/config/prometheus_snmp_exporter
/etc/prometheus-snmp-exporter/auth.yml
/etc/prometheus-snmp-exporter/snmp.yml
endef

define Package/prometheus-snmp-exporter/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d $(1)/etc/config $(1)/etc/$(PKG_NAME) $(1)/lib/upgrade/keep.d
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/snmp_exporter $(1)/usr/bin/$(PKG_NAME)
	$(INSTALL_BIN) ./files/$(PKG_NAME).init $(1)/etc/init.d/$(PKG_NAME)
	$(INSTALL_CONF) ./files/$(PKG_NAME).config $(1)/etc/config/prometheus_snmp_exporter
	$(INSTALL_CONF) ./files/auth.yml $(1)/etc/$(PKG_NAME)/auth.yml
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/modules.yml $(1)/etc/$(PKG_NAME)/snmp.yml
	printf '%s\n' /etc/config/prometheus_snmp_exporter /etc/$(PKG_NAME)/auth.yml /etc/$(PKG_NAME)/snmp.yml > $(1)/lib/upgrade/keep.d/$(PKG_NAME)
endef

$(eval $(call BuildPackage,prometheus-snmp-exporter))
