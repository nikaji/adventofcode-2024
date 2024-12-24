const std = @import("std");

const ReportStatus = enum { safe, safeDampened, unsafeDelta, unsafeTrend };

pub fn isDeltaSafe(prevLevel: i32, nextLevel: i32) bool {
    const delta = @abs(nextLevel - prevLevel);
    return delta >= 1 and delta <= 3;
}

pub fn evaluateReport(reportLevels: []const i32) ReportStatus {
    var skipIndex: ?usize = null;
    var status = ReportStatus.safe;

    std.debug.print("Testing: {any}: ", .{reportLevels});

    while (true) {
        var processed: usize = 0;    
        var prevLevel: i32 = undefined;
        var incrementing: bool = undefined;
        for (reportLevels[0..], 0..) |level, index| {
            if (skipIndex != null and index == skipIndex.?) {
                std.debug.print("|", .{});
                continue;
            }

            if (processed >= 1 and !isDeltaSafe(prevLevel, level)) {
                status = ReportStatus.unsafeDelta;
                std.debug.print("D", .{});
                break;
            }

            if (processed == 1) {
                incrementing = (level > prevLevel);
            } else if (processed > 1) {
                if ((level > prevLevel) != incrementing) {
                    status = ReportStatus.unsafeTrend;
                    std.debug.print("T", .{});
                    break;
                }
            }

            std.debug.print(".", .{});

            processed += 1;
            prevLevel = level;
        }

        if (status == ReportStatus.safe or status == ReportStatus.safeDampened) {
            break;
        }

        if (skipIndex == null) {
            skipIndex = 0;
        } else {
            skipIndex.? += 1;
        }

        if (skipIndex.? >= reportLevels.len)
            break;

        status = ReportStatus.safeDampened;
        std.debug.print("  ", .{});
    }

    const name = switch (status) {
        ReportStatus.safe => "safe",
        ReportStatus.safeDampened => "safeDampened",
        ReportStatus.unsafeDelta => "unsafeDelta",
        ReportStatus.unsafeTrend => "unsafeTrend",
    };

    std.debug.print(" == {s}\n", .{name});

    return status;
}

pub fn main() !void {
    //var gpa = std.heap.GeneralPurposeAllocator(.{});
    //const allocator = gpa.allocator();

    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    var safeReports: u32 = 0;
    var safeReportsDampened: u32 = 0;

    var reportLevels = try std.BoundedArray(i32, 16).init(0);

    var lineBuffer: [128]u8 = undefined;
    while (try inputFile.reader().readUntilDelimiterOrEof(&lineBuffer, '\n')) |line| {
        reportLevels.len = 0;

        var tokens = std.mem.tokenizeScalar(u8, line, ' ');
        while (tokens.next()) |valueStr| {
            try reportLevels.append(try std.fmt.parseInt(i32, valueStr, 10));
        }

        const status = evaluateReport(reportLevels.slice());

        if (status == ReportStatus.safe) {
            safeReports += 1;
        } else if (status == ReportStatus.safeDampened) {
            safeReportsDampened += 1;
        }
    }

    std.log.info("Safe reports: {d}", .{safeReports});
    std.log.info("Safe reports (dampened): {d} (total {d})", .{safeReportsDampened, safeReportsDampened + safeReports});
}

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "safe undampened" {
    try expectEqual(ReportStatus.safe, evaluateReport(&[_]i32{ 7, 6, 4, 2, 1 }));
    try expectEqual(ReportStatus.safe, evaluateReport(&[_]i32{ 1, 3, 6, 7, 9 }));
}

test "unsafe delta" {
    try expectEqual(ReportStatus.safeDampened, evaluateReport(&[_]i32{ 23, 27, 28, 31, 34, 37, 39, 42 }));
    try expectEqual(ReportStatus.unsafeDelta, evaluateReport(&[_]i32{ 1, 2, 7, 8, 9 }));
    try expectEqual(ReportStatus.unsafeDelta, evaluateReport(&[_]i32{ 9, 7, 6, 2, 1 }));
    try expectEqual(ReportStatus.unsafeDelta, evaluateReport(&[_]i32{ 1, 2, 7, 8, 9 }));
    try expectEqual(ReportStatus.unsafeDelta, evaluateReport(&[_]i32{ 9, 7, 6, 2, 1 }));
}

test "safe dampened" {
    try expectEqual(ReportStatus.safeDampened, evaluateReport(&[_]i32{ 1, 3, 2, 4, 5 }));
    try expectEqual(ReportStatus.safeDampened, evaluateReport(&[_]i32{ 8, 6, 4, 4, 1 }));
    try expectEqual(ReportStatus.safeDampened, evaluateReport(&[_]i32{ 56, 54, 57, 59, 61, 62, 63, 64 }));
}