package com.vms.identity.auth;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * 受控反向代理配置。默认不信任任何转发头；只有直接连接地址命中受信代理列表时，
 * 才使用代理写入的客户端地址。trustedProxies 为逗号分隔的地址或 CIDR。
 */
@ConfigurationProperties(prefix = "vms.security.client-address")
public record ClientAddressProperties(boolean trustForwardedHeaders, String trustedProxies) {
}
