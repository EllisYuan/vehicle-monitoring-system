package com.vms.identity.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.vms.support.MutableClock;
import java.net.InetAddress;
import java.time.Instant;
import java.time.ZoneId;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;

/**
 * 纯 JUnit 覆盖代理感知的客户端地址解析：直连、受信代理、伪造转发头与多级代理。
 * 不启动 Spring、不连接 MySQL/Redis。
 */
class ClientAddressResolverTest {

    private static final String PROXY = "10.0.0.5";
    private static final String PROXY_CIDR = "10.0.0.0/8";

    @Test
    void directConnectionIgnoresForwardedHeadersWhenTrustDisabled() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(false, PROXY_CIDR));

        String source = resolver.resolve("203.0.113.7", "198.51.100.9", "198.51.100.10");

        assertThat(source).isEqualTo("203.0.113.7");
    }

    @Test
    void trustedProxyUsesForwardedClientAddress() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));

        assertThat(resolver.resolve(PROXY, "203.0.113.7", null)).isEqualTo("203.0.113.7");
        assertThat(resolver.resolve(PROXY, " 203.0.113.8 ", null)).isEqualTo("203.0.113.8");
    }

    @Test
    void untrustedSourceCannotForgeForwardedHeaders() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));

        String source = resolver.resolve("203.0.113.50", "198.51.100.9", "198.51.100.10");

        assertThat(source).isEqualTo("203.0.113.50");
    }

    @Test
    void multiLevelProxySkipsTrustedHopsFromRightToLeft() {
        var resolver = new ClientAddressResolver(
                new ClientAddressProperties(true, "10.0.0.0/8, 192.168.0.0/16"));

        String source = resolver.resolve("10.0.0.5", "203.0.113.7, 192.168.0.10", null);

        assertThat(source).isEqualTo("203.0.113.7");
    }

    @Test
    void forgedLeftEntryDoesNotOverrideNearestUntrustedHop() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));

        // 右侧是代理追加的真实客户端地址；左侧 1.1.1.1 为客户端伪造，不能作为限速 key
        String source = resolver.resolve(PROXY, "1.1.1.1, 203.0.113.7", null);

        assertThat(source).isEqualTo("203.0.113.7");
    }

    @Test
    void malformedForwardedHeaderFallsBackToSocketAddress() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));

        assertThat(resolver.resolve(PROXY, "not-an-ip", null)).isEqualTo(PROXY);
        assertThat(resolver.resolve(PROXY, "203.0.113.7, garbage", null)).isEqualTo(PROXY);
        assertThat(resolver.resolve(PROXY, "1.2.3.4:5678", null)).isEqualTo(PROXY);
    }

    @Test
    void xRealIpIsUsedOnlyFromTrustedProxy() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));

        assertThat(resolver.resolve(PROXY, null, "203.0.113.9")).isEqualTo("203.0.113.9");
        assertThat(resolver.resolve("203.0.113.50", null, "203.0.113.9"))
                .isEqualTo("203.0.113.50");
    }

    @Test
    void forwardedForTakesPrecedenceOverXRealIpFromTrustedProxy() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));

        assertThat(resolver.resolve(PROXY, "203.0.113.7", "203.0.113.9"))
                .isEqualTo("203.0.113.7");
    }

    @Test
    void allTrustedHopsUseLeftmostAddress() {
        var resolver = new ClientAddressResolver(
                new ClientAddressProperties(true, "10.0.0.0/8, 192.168.0.0/16"));

        assertThat(resolver.resolve("10.0.0.5", "192.168.0.20, 192.168.0.10", null))
                .isEqualTo("192.168.0.20");
    }

    @Test
    void ipv6ProxyMatchesCidr() throws Exception {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, "2001:db8::/32"));
        String expected = InetAddress.getByName("2001:db8:1::9").getHostAddress();

        assertThat(resolver.resolve("2001:db8::2", "2001:db8:1::9", null)).isEqualTo(expected);
        assertThat(resolver.resolve("2001:db9::2", "2001:db8:1::9", null))
                .isEqualTo(InetAddress.getByName("2001:db9::2").getHostAddress());
    }

    @Test
    void invalidTrustedProxyConfigurationFailsFast() {
        assertThatThrownBy(() -> new ClientAddressResolver(
                new ClientAddressProperties(true, "10.0.0.0/99")))
                .isInstanceOf(IllegalArgumentException.class)
                .hasMessageContaining("前缀长度");
        assertThatThrownBy(() -> new ClientAddressResolver(
                new ClientAddressProperties(true, "proxy.local")))
                .isInstanceOf(IllegalArgumentException.class)
                .hasMessageContaining("地址无效");
    }

    @Test
    void servletRequestUsesForwardedHeaderOnlyFromTrustedProxy() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));
        var request = new MockHttpServletRequest();
        request.setRemoteAddr(PROXY);
        request.addHeader(ClientAddressResolver.FORWARDED_FOR, "203.0.113.7");

        assertThat(resolver.resolve(request)).isEqualTo("203.0.113.7");
    }

    @Test
    void twoClientsBehindSameProxyDoNotShareRateLimitBucket() {
        var resolver = new ClientAddressResolver(new ClientAddressProperties(true, PROXY_CIDR));
        String first = resolver.resolve(PROXY, "203.0.113.10", null);
        String second = resolver.resolve(PROXY, "203.0.113.11", null);
        assertThat(first).isNotEqualTo(second);

        var clock = new MutableClock(Instant.parse("2026-11-18T00:00:00Z"), ZoneId.of("Asia/Shanghai"));
        var limiter = new LoginRateLimiter(clock, new LoginPolicyProperties(5, 10, 2, 60));
        consumeFailedAttempt(limiter, first);
        consumeFailedAttempt(limiter, first);
        // 若两个来源共享代理地址的桶，这一步会因为前两次失败已被限速
        consumeFailedAttempt(limiter, second);

        assertThatThrownBy(() -> limiter.acquire(first))
                .isInstanceOf(LoginRateLimitedException.class);
        // 第二个来源仍可再用一次自己的配额：两个来源没有因为共享代理地址落进同一个桶
        consumeFailedAttempt(limiter, second);
    }

    private static void consumeFailedAttempt(LoginRateLimiter limiter, String source) {
        try (var permit = limiter.acquire(source)) {
            permit.failed();
        }
    }
}
