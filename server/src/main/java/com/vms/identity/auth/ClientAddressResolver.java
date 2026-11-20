package com.vms.identity.auth;

import jakarta.servlet.http.HttpServletRequest;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.ArrayList;
import java.util.List;
import org.springframework.stereotype.Component;

/**
 * 解析登录限速与审计使用的客户端地址。
 *
 * <p>默认只使用 TCP 直接连接地址（{@code getRemoteAddr()}）。只有显式开启信任开关、
 * 且直接来源命中受信代理列表时，才读取代理写入的 {@code X-Forwarded-For} / {@code X-Real-IP}；
 * 其他来源携带的转发头一律忽略，防止伪造地址绕过限速桶或污染审计来源。
 *
 * <p>多级代理时从右向左逐跳检查：右侧是受信代理则跳过，遇到的第一个非受信地址就是客户端。
 * 全部跳都是受信代理时取最左侧地址。任何一跳格式非法即放弃该头并回退，避免把不可信内容
 * 当作客户端地址。
 */
@Component
public final class ClientAddressResolver {

    static final String FORWARDED_FOR = "X-Forwarded-For";
    static final String REAL_IP = "X-Real-IP";
    private static final int MAX_FORWARDED_LENGTH = 1024;
    private static final int MAX_HOPS = 16;
    private static final String UNKNOWN = "unknown";

    private final boolean trustForwardedHeaders;
    private final List<Cidr> trustedProxies;

    public ClientAddressResolver(ClientAddressProperties properties) {
        this.trustForwardedHeaders = properties.trustForwardedHeaders();
        this.trustedProxies = parseTrustedProxies(properties.trustedProxies());
    }

    public String resolve(HttpServletRequest request) {
        return resolve(request.getRemoteAddr(), request.getHeader(FORWARDED_FOR),
                request.getHeader(REAL_IP));
    }

    /** 纯函数入口，便于不启动 Spring 的单元测试覆盖各来源组合。 */
    String resolve(String remoteAddr, String forwardedFor, String realIp) {
        String socket = normalizeOrUnknown(remoteAddr);
        if (!trustForwardedHeaders || !isTrusted(socket)) {
            return socket;
        }
        List<String> hops = parseForwardedFor(forwardedFor);
        if (hops != null) {
            for (int index = hops.size() - 1; index >= 0; index--) {
                String hop = hops.get(index);
                if (!isTrusted(hop)) {
                    return hop;
                }
            }
            return hops.getFirst();
        }
        String real = parseSingle(realIp);
        return real == null ? socket : real;
    }

    private boolean isTrusted(String address) {
        InetAddress parsed = parseLiteral(address);
        if (parsed == null) {
            return false;
        }
        for (Cidr proxy : trustedProxies) {
            if (proxy.contains(parsed)) {
                return true;
            }
        }
        return false;
    }

    private static List<String> parseForwardedFor(String header) {
        if (header == null || header.isBlank() || header.length() > MAX_FORWARDED_LENGTH) {
            return null;
        }
        String[] parts = header.split(",", -1);
        if (parts.length == 0 || parts.length > MAX_HOPS) {
            return null;
        }
        List<String> hops = new ArrayList<>(parts.length);
        for (String part : parts) {
            InetAddress address = parseLiteral(part);
            if (address == null) {
                // 任何一跳非法都视为整头不可信，回退到直连地址
                return null;
            }
            hops.add(address.getHostAddress());
        }
        return hops;
    }

    private static String parseSingle(String value) {
        if (value == null || value.indexOf(',') >= 0) {
            return null;
        }
        InetAddress address = parseLiteral(value);
        return address == null ? null : address.getHostAddress();
    }

    private static String normalizeOrUnknown(String value) {
        InetAddress address = parseLiteral(value);
        return address == null ? UNKNOWN : address.getHostAddress();
    }

    private static InetAddress parseLiteral(String value) {
        if (value == null) {
            return null;
        }
        String candidate = value.trim();
        if (candidate.isEmpty()) {
            return null;
        }
        if (candidate.startsWith("[") && candidate.endsWith("]")) {
            candidate = candidate.substring(1, candidate.length() - 1);
        }
        if (!isIpv4Literal(candidate) && !isIpv6Literal(candidate)) {
            return null;
        }
        try {
            // 已限定为 IP 字面量，避免把主机名交给 DNS 解析
            return InetAddress.getByName(candidate);
        } catch (UnknownHostException e) {
            return null;
        }
    }

    private static boolean isIpv4Literal(String value) {
        String[] parts = value.split("\\.", -1);
        if (parts.length != 4) {
            return false;
        }
        for (String part : parts) {
            if (part.isEmpty() || part.length() > 3) {
                return false;
            }
            if (part.length() > 1 && part.charAt(0) == '0') {
                return false;
            }
            for (int index = 0; index < part.length(); index++) {
                if (!Character.isDigit(part.charAt(index))) {
                    return false;
                }
            }
            if (Integer.parseInt(part) > 255) {
                return false;
            }
        }
        return true;
    }

    private static boolean isIpv6Literal(String value) {
        if (value.indexOf(':') < 0) {
            return false;
        }
        for (int index = 0; index < value.length(); index++) {
            char character = value.charAt(index);
            boolean allowed = (character >= '0' && character <= '9')
                    || (character >= 'a' && character <= 'f')
                    || (character >= 'A' && character <= 'F')
                    || character == ':' || character == '.';
            if (!allowed) {
                return false;
            }
        }
        return true;
    }

    private static List<Cidr> parseTrustedProxies(String text) {
        if (text == null || text.isBlank()) {
            return List.of();
        }
        List<Cidr> proxies = new ArrayList<>();
        for (String entry : text.split(",")) {
            String trimmed = entry.trim();
            if (!trimmed.isEmpty()) {
                proxies.add(Cidr.parse(trimmed));
            }
        }
        return List.copyOf(proxies);
    }

    private record Cidr(byte[] network, int prefixBits) {

        static Cidr parse(String value) {
            int slash = value.indexOf('/');
            String addressPart = slash < 0 ? value : value.substring(0, slash);
            InetAddress address = parseLiteral(addressPart);
            if (address == null) {
                throw new IllegalArgumentException("受信代理地址无效：" + value);
            }
            byte[] bytes = address.getAddress();
            int maxBits = bytes.length * 8;
            int prefix = maxBits;
            if (slash >= 0) {
                try {
                    prefix = Integer.parseInt(value.substring(slash + 1));
                } catch (NumberFormatException e) {
                    throw new IllegalArgumentException("受信代理前缀长度无效：" + value);
                }
            }
            if (prefix < 0 || prefix > maxBits) {
                throw new IllegalArgumentException("受信代理前缀长度超出范围：" + value);
            }
            return new Cidr(bytes, prefix);
        }

        boolean contains(InetAddress address) {
            byte[] candidate = address.getAddress();
            if (candidate.length != network.length) {
                return false;
            }
            int fullBytes = prefixBits / 8;
            for (int index = 0; index < fullBytes; index++) {
                if (candidate[index] != network[index]) {
                    return false;
                }
            }
            int remainingBits = prefixBits % 8;
            if (remainingBits == 0) {
                return true;
            }
            int mask = (0xFF << (8 - remainingBits)) & 0xFF;
            return (candidate[fullBytes] & mask) == (network[fullBytes] & mask);
        }
    }
}
