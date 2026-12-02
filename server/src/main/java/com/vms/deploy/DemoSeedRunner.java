package com.vms.deploy;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.ApplicationContext;
import org.springframework.stereotype.Component;

/**
 * seed 命令入口：仅在 {@code --vms.seed.demo=true} 时执行，完成后关闭应用并以退出码返回结果。
 * 退出码 0 表示无冲突；2 表示存在未改写的既有绑定冲突（数据已按可插入部分完成）。
 * 由部署脚本以非 Web 模式启动，与正常服务启动互斥。
 */
@Component
@ConditionalOnProperty(name = "vms.seed.demo", havingValue = "true")
public class DemoSeedRunner implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(DemoSeedRunner.class);

    private final DemoSeedService seedService;
    private final ApplicationContext context;

    public DemoSeedRunner(DemoSeedService seedService, ApplicationContext context) {
        this.seedService = seedService;
        this.context = context;
    }

    @Override
    public void run(ApplicationArguments args) {
        DemoSeedService.SeedReport report = seedService.seed();
        log.info("演示档案 seed 完成：{}", report.summary());
        for (String conflict : report.conflicts()) {
            log.warn("seed 未改写：{}", conflict);
        }
        int exitCode = report.conflicts().isEmpty() ? 0 : 2;
        System.exit(SpringApplication.exit(context, () -> exitCode));
    }
}
