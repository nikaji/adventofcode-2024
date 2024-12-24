const std = @import("std");

pub fn main() !void {
    const inputFile = try std.fs.cwd().openFile("input", .{ .mode = .read_only });
    defer inputFile.close();

    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    const allocator = gpa.allocator();
    var leftList = std.ArrayList(i32).init(allocator);
    var rightList = std.ArrayList(i32).init(allocator);
    defer leftList.deinit();
    defer rightList.deinit();

    var lineBuffer: [32]u8 = undefined;
    while (try inputFile.reader().readUntilDelimiterOrEof(&lineBuffer, '\n')) |line| {
        var tokens = std.mem.tokenizeSequence(u8, line, "   ");

        const entry1 = try std.fmt.parseInt(i32, tokens.next().?, 10);
        const entry2 = try std.fmt.parseInt(i32, tokens.next().?, 10);

        try leftList.append(entry1);
        try rightList.append(entry2);
    }

    var frequencyMap = std.AutoHashMap(i32, i32).init(allocator);
    defer frequencyMap.deinit();

    std.mem.sort(i32, leftList.items, {}, comptime std.sort.asc(i32));
    std.mem.sort(i32, rightList.items, {}, comptime std.sort.asc(i32));

    var deltaAccum: u32 = 0;
    for (leftList.items, rightList.items) |left, right| {
        const delta = @abs(left - right);
        //std.log.info("({d}, {d}) = {d}", .{ left, right, delta });
        deltaAccum += delta;

        const entry = try frequencyMap.getOrPutValue(right, 0);
        entry.value_ptr.* += 1;
    }
    std.log.info("Accumulated delta: {d}", .{deltaAccum});

    var frequencyAccum: i32 = 0;
    for (leftList.items) |left| {
        if (frequencyMap.get(left)) |count| {
            frequencyAccum += left * count;
        }
    }

    std.log.info("Similarity score: {d}", .{frequencyAccum});
}
