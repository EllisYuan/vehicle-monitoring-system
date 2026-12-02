package com.vms.deploy;

import com.vms.infrastructure.EffectiveTime;
import java.sql.Statement;
import java.time.Clock;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.jdbc.support.KeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * 演示档案 seed：独立于 Flyway migration，可重复执行。
 *
 * <p>所有数据使用固定前缀（车队/车牌/司机编号 {@code DEMO-}，终端号受 20 位数字约束使用保留前缀
 * {@code 99}）。已存在的记录不改写、不重复插入；若演示车辆或终端已被其他当前绑定占用，则跳过并在
 * 报告中列为冲突，由部署人员决定是否手工处理。本命令不创建账号、不写 migration 表。
 */
@Service
public class DemoSeedService {

    static final String DEMO_FLEET_CODE = "DEMO-FLEET";
    static final String DEMO_FLEET_NAME = "演示车队（DEMO）";
    static final List<DemoVehicle> DEMO_VEHICLES = List.of(
            new DemoVehicle("DEMO-A001", "99000000000000000001", "DEMO-D001", "演示司机一", "13800000001"),
            new DemoVehicle("DEMO-A002", "99000000000000000002", "DEMO-D002", "演示司机二", "13800000002"),
            new DemoVehicle("DEMO-A003", "99000000000000000003", "DEMO-D003", "演示司机三", "13800000003"));

    private final JdbcTemplate jdbc;
    private final Clock clock;

    public DemoSeedService(JdbcTemplate jdbc, Clock clock) {
        this.jdbc = jdbc;
        this.clock = clock;
    }

    @Transactional
    public SeedReport seed() {
        LocalDateTime now = EffectiveTime.now(clock);
        Counters counters = new Counters();
        List<String> conflicts = new ArrayList<>();

        long fleetId = ensureFleet(now, counters);
        for (DemoVehicle demo : DEMO_VEHICLES) {
            long vehicleId = ensureVehicle(demo.plateNo(), fleetId, now, counters);
            ensureFleetHistory(vehicleId, fleetId, now, counters);
            long terminalId = ensureTerminal(demo.terminalNo(), now, counters);
            ensureTerminalBinding(terminalId, vehicleId, demo.terminalNo(), now, counters, conflicts);
            long driverId = ensureDriver(demo, fleetId, now, counters);
            ensureDriverBinding(driverId, vehicleId, now, counters, conflicts);
        }
        return counters.report(conflicts);
    }

    private long ensureFleet(LocalDateTime now, Counters counters) {
        Long existing = idOrNull("SELECT id FROM fleet WHERE fleet_code = ?", DEMO_FLEET_CODE);
        if (existing != null) {
            counters.fleetsExisting++;
            return existing;
        }
        KeyHolder key = new GeneratedKeyHolder();
        try {
            jdbc.update(connection -> {
                var statement = connection.prepareStatement("""
                        INSERT INTO fleet (fleet_code, fleet_name, status, created_at, updated_at)
                        VALUES (?, ?, 'ENABLED', ?, ?)
                        """, Statement.RETURN_GENERATED_KEYS);
                statement.setString(1, DEMO_FLEET_CODE);
                statement.setString(2, DEMO_FLEET_NAME);
                statement.setObject(3, now);
                statement.setObject(4, now);
                return statement;
            }, key);
        } catch (DuplicateKeyException e) {
            counters.fleetsExisting++;
            return requireId("SELECT id FROM fleet WHERE fleet_code = ?", DEMO_FLEET_CODE);
        }
        counters.fleetsInserted++;
        return key.getKey().longValue();
    }

    private long ensureVehicle(String plateNo, long fleetId, LocalDateTime now, Counters counters) {
        Long existing = idOrNull("SELECT id FROM vehicle WHERE plate_no = ?", plateNo);
        if (existing != null) {
            counters.vehiclesExisting++;
            return existing;
        }
        KeyHolder key = new GeneratedKeyHolder();
        try {
            jdbc.update(connection -> {
                var statement = connection.prepareStatement("""
                        INSERT INTO vehicle (plate_no, fleet_id, status, created_at, updated_at)
                        VALUES (?, ?, 'ENABLED', ?, ?)
                        """, Statement.RETURN_GENERATED_KEYS);
                statement.setString(1, plateNo);
                statement.setLong(2, fleetId);
                statement.setObject(3, now);
                statement.setObject(4, now);
                return statement;
            }, key);
        } catch (DuplicateKeyException e) {
            counters.vehiclesExisting++;
            return requireId("SELECT id FROM vehicle WHERE plate_no = ?", plateNo);
        }
        counters.vehiclesInserted++;
        return key.getKey().longValue();
    }

    private void ensureFleetHistory(long vehicleId, long fleetId, LocalDateTime now, Counters counters) {
        Long current = idOrNull("SELECT id FROM vehicle_fleet_history WHERE current_vehicle_id = ?", vehicleId);
        if (current != null) {
            counters.fleetHistoryExisting++;
            return;
        }
        LocalDateTime from = latest(now, createdAt("vehicle", vehicleId));
        try {
            jdbc.update("""
                    INSERT INTO vehicle_fleet_history (vehicle_id, fleet_id, effective_from)
                    VALUES (?, ?, ?)
                    """, vehicleId, fleetId, from);
            counters.fleetHistoryInserted++;
        } catch (DuplicateKeyException e) {
            counters.fleetHistoryExisting++;
        }
    }

    private long ensureTerminal(String terminalNo, LocalDateTime now, Counters counters) {
        Long existing = idOrNull("SELECT id FROM terminal WHERE terminal_no = ?", terminalNo);
        if (existing != null) {
            counters.terminalsExisting++;
            return existing;
        }
        KeyHolder key = new GeneratedKeyHolder();
        try {
            jdbc.update(connection -> {
                var statement = connection.prepareStatement("""
                        INSERT INTO terminal (terminal_no, status, created_at, updated_at)
                        VALUES (?, 'ENABLED', ?, ?)
                        """, Statement.RETURN_GENERATED_KEYS);
                statement.setString(1, terminalNo);
                statement.setObject(2, now);
                statement.setObject(3, now);
                return statement;
            }, key);
        } catch (DuplicateKeyException e) {
            counters.terminalsExisting++;
            return requireId("SELECT id FROM terminal WHERE terminal_no = ?", terminalNo);
        }
        counters.terminalsInserted++;
        return key.getKey().longValue();
    }

    private void ensureTerminalBinding(long terminalId, long vehicleId, String terminalNo,
                                       LocalDateTime now, Counters counters, List<String> conflicts) {
        Long boundTerminal = idOrNull(
                "SELECT terminal_id FROM terminal_vehicle_binding WHERE current_vehicle_id = ?", vehicleId);
        Long boundVehicle = idOrNull(
                "SELECT vehicle_id FROM terminal_vehicle_binding WHERE current_terminal_id = ?", terminalId);
        if (boundTerminal != null || boundVehicle != null) {
            if (Objects.equals(boundTerminal, terminalId) && Objects.equals(boundVehicle, vehicleId)) {
                counters.terminalBindingsExisting++;
            } else {
                conflicts.add("终端 " + terminalNo + " 或车辆 " + vehicleId + " 已有其他当前绑定，未改动");
            }
            return;
        }
        LocalDateTime from = latest(now, createdAt("vehicle", vehicleId), createdAt("terminal", terminalId));
        try {
            jdbc.update("""
                    INSERT INTO terminal_vehicle_binding (terminal_id, vehicle_id, effective_from)
                    VALUES (?, ?, ?)
                    """, terminalId, vehicleId, from);
            counters.terminalBindingsInserted++;
        } catch (DuplicateKeyException e) {
            counters.terminalBindingsExisting++;
        }
    }

    private long ensureDriver(DemoVehicle demo, long fleetId, LocalDateTime now, Counters counters) {
        Long existing = idOrNull("SELECT id FROM driver WHERE driver_no = ?", demo.driverNo());
        if (existing != null) {
            counters.driversExisting++;
            return existing;
        }
        KeyHolder key = new GeneratedKeyHolder();
        try {
            jdbc.update(connection -> {
                var statement = connection.prepareStatement("""
                        INSERT INTO driver (driver_no, name, phone, fleet_id, status, created_at, updated_at)
                        VALUES (?, ?, ?, ?, 'ENABLED', ?, ?)
                        """, Statement.RETURN_GENERATED_KEYS);
                statement.setString(1, demo.driverNo());
                statement.setString(2, demo.driverName());
                statement.setString(3, demo.driverPhone());
                statement.setLong(4, fleetId);
                statement.setObject(5, now);
                statement.setObject(6, now);
                return statement;
            }, key);
        } catch (DuplicateKeyException e) {
            counters.driversExisting++;
            return requireId("SELECT id FROM driver WHERE driver_no = ?", demo.driverNo());
        }
        counters.driversInserted++;
        return key.getKey().longValue();
    }

    private void ensureDriverBinding(long driverId, long vehicleId, LocalDateTime now,
                                     Counters counters, List<String> conflicts) {
        Long boundDriver = idOrNull(
                "SELECT driver_id FROM vehicle_driver_binding WHERE current_vehicle_id = ?", vehicleId);
        Long boundVehicle = idOrNull(
                "SELECT vehicle_id FROM vehicle_driver_binding WHERE current_driver_id = ?", driverId);
        if (boundDriver != null || boundVehicle != null) {
            if (Objects.equals(boundDriver, driverId) && Objects.equals(boundVehicle, vehicleId)) {
                counters.driverBindingsExisting++;
            } else {
                conflicts.add("司机 " + driverId + " 或车辆 " + vehicleId + " 已有其他当前司机关联，未改动");
            }
            return;
        }
        LocalDateTime from = latest(now, createdAt("vehicle", vehicleId), createdAt("driver", driverId));
        try {
            jdbc.update("""
                    INSERT INTO vehicle_driver_binding (driver_id, vehicle_id, effective_from)
                    VALUES (?, ?, ?)
                    """, driverId, vehicleId, from);
            counters.driverBindingsInserted++;
        } catch (DuplicateKeyException e) {
            counters.driverBindingsExisting++;
        }
    }

    private Long idOrNull(String sql, Object... args) {
        List<Long> ids = jdbc.queryForList(sql, Long.class, args);
        return ids.isEmpty() ? null : ids.getFirst();
    }

    private long requireId(String sql, Object... args) {
        Long id = idOrNull(sql, args);
        if (id == null) {
            throw new IllegalStateException("seed 记录插入后无法读取 id：" + sql);
        }
        return id;
    }

    private LocalDateTime createdAt(String table, long id) {
        List<LocalDateTime> values = jdbc.queryForList(
                "SELECT created_at FROM " + table + " WHERE id = ?", LocalDateTime.class, id);
        return values.isEmpty() ? null : values.getFirst();
    }

    private static LocalDateTime latest(LocalDateTime first, LocalDateTime... others) {
        LocalDateTime result = first;
        for (LocalDateTime other : others) {
            if (other != null && other.isAfter(result)) {
                result = other;
            }
        }
        return result;
    }

    record DemoVehicle(String plateNo, String terminalNo, String driverNo,
                       String driverName, String driverPhone) {
    }

    private static final class Counters {
        private int fleetsInserted;
        private int fleetsExisting;
        private int vehiclesInserted;
        private int vehiclesExisting;
        private int terminalsInserted;
        private int terminalsExisting;
        private int fleetHistoryInserted;
        private int fleetHistoryExisting;
        private int terminalBindingsInserted;
        private int terminalBindingsExisting;
        private int driversInserted;
        private int driversExisting;
        private int driverBindingsInserted;
        private int driverBindingsExisting;

        private SeedReport report(List<String> conflicts) {
            return new SeedReport(fleetsInserted, fleetsExisting, vehiclesInserted, vehiclesExisting,
                    terminalsInserted, terminalsExisting, fleetHistoryInserted, fleetHistoryExisting,
                    terminalBindingsInserted, terminalBindingsExisting, driversInserted, driversExisting,
                    driverBindingsInserted, driverBindingsExisting, conflicts);
        }
    }

    public record SeedReport(int fleetsInserted, int fleetsExisting,
                             int vehiclesInserted, int vehiclesExisting,
                             int terminalsInserted, int terminalsExisting,
                             int fleetHistoryInserted, int fleetHistoryExisting,
                             int terminalBindingsInserted, int terminalBindingsExisting,
                             int driversInserted, int driversExisting,
                             int driverBindingsInserted, int driverBindingsExisting,
                             List<String> conflicts) {

        public SeedReport {
            conflicts = List.copyOf(conflicts);
        }

        /** 重复执行时 inserted 全为 0、existing 增加；冲突项单独列出且不改写既有关系。 */
        public String summary() {
            return "车队 +" + fleetsInserted + "/=" + fleetsExisting
                    + "，车辆 +" + vehiclesInserted + "/=" + vehiclesExisting
                    + "，终端 +" + terminalsInserted + "/=" + terminalsExisting
                    + "，车队历史 +" + fleetHistoryInserted + "/=" + fleetHistoryExisting
                    + "，终端绑定 +" + terminalBindingsInserted + "/=" + terminalBindingsExisting
                    + "，司机 +" + driversInserted + "/=" + driversExisting
                    + "，司机关联 +" + driverBindingsInserted + "/=" + driverBindingsExisting
                    + (conflicts.isEmpty() ? "" : "，冲突 " + conflicts.size() + " 项");
        }
    }
}
