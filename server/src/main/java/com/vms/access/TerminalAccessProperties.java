package com.vms.access;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties(prefix = "vms.access")
public class TerminalAccessProperties {

    private int tcpPort = 9000;
    private String bindAddress = "127.0.0.1";

    public int getTcpPort() {
        return tcpPort;
    }

    public void setTcpPort(int tcpPort) {
        if (tcpPort < 0 || tcpPort > 65535) {
            throw new IllegalArgumentException("TCP 端口超出范围：" + tcpPort);
        }
        this.tcpPort = tcpPort;
    }

    public String getBindAddress() {
        return bindAddress;
    }

    /** 默认只监听回环；容器部署显式配置 VMS_TCP_BIND_ADDRESS=0.0.0.0。 */
    public void setBindAddress(String bindAddress) {
        if (bindAddress == null || bindAddress.isBlank()) {
            throw new IllegalArgumentException("TCP 绑定地址不能为空");
        }
        this.bindAddress = bindAddress.trim();
    }
}
