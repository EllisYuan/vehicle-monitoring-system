package com.vms.deploy;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.HashSet;
import java.util.Properties;
import java.util.Set;
import org.junit.jupiter.api.Test;

/**
 * 纯 JUnit：验证 seed 演示标识的前缀、终端号长度与唯一性，以及版本输出不包含凭证。
 * 不启动 Spring、不连接数据库。
 */
class DeploymentCommandTest {

    @Test
    void demoArchivesUseClearPrefixesAndValidTerminalNumbers() {
        assertThat(DemoSeedService.DEMO_FLEET_CODE).startsWith("DEMO-");
        assertThat(DemoSeedService.DEMO_VEHICLES).hasSize(3);

        Set<String> plates = new HashSet<>();
        Set<String> terminals = new HashSet<>();
        Set<String> drivers = new HashSet<>();
        for (DemoSeedService.DemoVehicle vehicle : DemoSeedService.DEMO_VEHICLES) {
            assertThat(vehicle.plateNo()).startsWith("DEMO-");
            assertThat(vehicle.driverNo()).startsWith("DEMO-");
            assertThat(vehicle.terminalNo()).matches("[0-9]{20}");
            assertThat(vehicle.driverPhone()).matches("[0-9]{11}");
            assertThat(plates.add(vehicle.plateNo())).isTrue();
            assertThat(terminals.add(vehicle.terminalNo())).isTrue();
            assertThat(drivers.add(vehicle.driverNo())).isTrue();
        }
    }

    @Test
    void versionOutputContainsVersionTimeAndCommitButNoCredentials() throws Exception {
        String output = VersionCommand.render(VersionCommand.load());

        assertThat(output).contains("application.version=");
        assertThat(output).contains("build.time=");
        assertThat(output).contains("git.commit=");
        assertThat(output.toLowerCase())
                .doesNotContain("password", "passwd", "secret", "token", "authcode", "credential");
    }

    @Test
    void versionOutputUsesUnknownForMissingProperties() {
        String output = VersionCommand.render(new Properties());

        assertThat(output).isEqualTo("application.version=unknown\n"
                + "build.time=unknown\n"
                + "git.commit=unknown\n");
    }
}
