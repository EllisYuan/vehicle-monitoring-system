package com.vms.deploy;

import java.io.IOException;
import java.io.InputStream;
import java.util.Properties;

/**
 * 版本输出命令：只读取打包时写入的版本资源，不启动 Spring，也不连接 MySQL/Redis。
 * 输出不含任何凭证或环境变量值。
 */
public final class VersionCommand {

    private static final String RESOURCE = "/version.properties";

    private VersionCommand() {
    }

    public static void main(String[] args) throws IOException {
        System.out.print(render(load()));
    }

    static Properties load() throws IOException {
        Properties properties = new Properties();
        try (InputStream stream = VersionCommand.class.getResourceAsStream(RESOURCE)) {
            if (stream == null) {
                throw new IOException("缺少版本资源 " + RESOURCE);
            }
            properties.load(stream);
        }
        return properties;
    }

    static String render(Properties properties) {
        return "application.version=" + value(properties, "app.version") + "\n"
                + "build.time=" + value(properties, "build.time") + "\n"
                + "git.commit=" + value(properties, "git.commit") + "\n";
    }

    private static String value(Properties properties, String key) {
        String value = properties.getProperty(key);
        return value == null || value.isBlank() ? "unknown" : value.trim();
    }
}
