const std = @import("std");

fn splitDigits(decimal: usize) ?struct { left: usize, right: usize } {
    var digit_buffer: [22]u8 = undefined;
    const digits = std.fmt.bufPrint(&digit_buffer, "{d}", .{decimal}) catch return null;
    if ((digits.len % 2) != 0)
        return null;
    const midpoint = digits.len / 2;
    return .{
        .left = std.fmt.parseInt(usize, digits[0..midpoint], 10) catch return null,
        .right = std.fmt.parseInt(usize, digits[midpoint..], 10) catch return null,
    };
}

const depthbased = struct {
    const LeftRightPair = struct {
        left: ?usize = null,
        right: ?usize = null,
    };

    pub fn pick(pair: *LeftRightPair) *?usize {
        if (pair.left != null)
            return &pair.left;
        return &pair.right;
    }

    pub fn permuteStone(stone: usize) LeftRightPair {
        if (stone == 0)
            return .{ .left = 1 };

        if (splitDigits(stone)) |split|
            return .{ .left = split.left, .right = split.right };
        
        return .{ .left = stone * 2024 };
    }

    fn permuteStoneRepeat(stone: usize, repetitions: usize, allocator: std.mem.Allocator) !usize {
        var stack = try allocator.alloc(LeftRightPair, repetitions + 1);
        defer allocator.free(stack);

        var count: usize = 0;
        var depth: usize = 0;
        stack[depth].left = stone;

        while (true) {
            const entry = &stack[depth];
            const entry_value = pick(entry);
            if (entry_value.*) |value| {
                entry_value.* = null;

                std.debug.print(".", .{});
                depth += 1;
                if (depth > repetitions) {
                    count += 1;
                    depth -= 1;
                    std.debug.print("\u{0008}", .{});
                    continue;
                }

                stack[depth] = permuteStone(value);
            } else {
                std.debug.print("\u{0008} \u{0008}", .{});
                depth -= 1;
                if (depth == 0) break;
            }
        }

        return count;
    }

    fn permuteStonesRepeat(initial: []const usize, repetitions: usize, allocator: std.mem.Allocator) !usize {
        var accum: usize = 0;
        for (initial) |stone| {
            std.debug.print("{d: >8} : ", .{stone});
            const count = try permuteStoneRepeat(stone, repetitions, allocator);
            std.debug.print(" : {d}\n", .{count});
            accum += count;
        }
        return accum;
    }
};

const depththreads = struct {
    const AtomicUsize = std.atomic.Value(usize);

    fn permuteStoneRepeat(stone: usize, repetitions: usize, allocator: std.mem.Allocator) !usize {
        var stack = try allocator.alloc(depthbased.LeftRightPair, repetitions + 1);
        defer allocator.free(stack);

        var count: usize = 0;
        var depth: usize = 0;
        stack[depth].left = stone;

        while (true) {
            const entry = &stack[depth];
            const entry_value = depthbased.pick(entry);
            if (entry_value.*) |value| {
                entry_value.* = null;

                depth += 1;
                if (depth > repetitions) {
                    count += 1;
                    depth -= 1;
                    continue;
                }

                stack[depth] = depthbased.permuteStone(value);
            } else {
                depth -= 1;
                if (depth == 0) break;
            }
        }

        return count;
    }

    fn permuteStoneThread(initial: []const usize, repetitions: []const usize, allocator: std.mem.Allocator, total_count: *usize) void {
        for (initial, repetitions) |stone, rep| {
            const count = permuteStoneRepeat(stone, rep, allocator) catch |err| {
                std.log.err("Failed permuting: {any}", .{err});
                return;
            };
            std.log.debug("{d} : {d}", .{stone, count});
            total_count.* += count;
        }
    }

    fn permuteStonesRepeat(initial: []const usize, repetitions: usize, allocator: std.mem.Allocator) !usize {
        // Start thread for each initial value
        // eventually start a thread for each core
        const thread_count: u32 = @intCast(try std.Thread.getCpuCount());

        std.log.info("Threads: {d}", .{thread_count});

        var pool: std.Thread.Pool = undefined;
        try pool.init(.{ .allocator = allocator, .n_jobs = thread_count });
        defer pool.deinit();

        var counts = try allocator.alloc(usize, thread_count);
        defer allocator.free(counts);
        @memset(counts, 0);

        const input_min_size = @max(thread_count, initial.len);
        var input_repetitions = try std.ArrayList(usize).initCapacity(allocator, input_min_size);
        defer input_repetitions.deinit();
        var input_values = try std.ArrayList(usize).initCapacity(allocator, input_min_size);
        defer input_values.deinit();

        try input_values.appendSlice(initial);
        try input_repetitions.appendNTimes(repetitions, initial.len);

        std.log.debug("Inputs: {any}", .{initial});

        var index: usize = 0;
        while (input_values.items.len < thread_count) : (index += 1) {
            if (index >= input_values.items.len)
                index = 0;

            const input = &input_values.items[index];
            const repetition = input_repetitions.items[index];

            const result = depthbased.permuteStone(input.*);
            if (result.left) |left| {
                input.* = left;
                input_repetitions.items[index] = repetition - 1;
            }
            if (result.right) |right| {
                try input_values.insert(index + 1, right);
                try input_repetitions.insert(index + 1, repetition - 1);
                index += 1;
            }
        }

        std.log.debug("Expanded: {any}", .{input_values.items});
        std.log.debug("Expanded:   {any}", .{input_repetitions.items});

        var wg = std.Thread.WaitGroup{};

        // work chunks....
        const bucket_size = input_values.items.len / thread_count;
        // divide by thread count
        var offset: usize = 0;
        index = 0;
        while (offset < input_values.items.len) : (offset += bucket_size) {
            const end = @min(offset + bucket_size, input_values.items.len);
            pool.spawnWg(&wg, permuteStoneThread, .{ input_values.items[offset..end], input_repetitions.items[offset..end], allocator, &counts[index] });
            index += 1;
        }

        std.log.info("Waiting for threads to complete..", .{});

        pool.waitAndWork(&wg);

        var total_count: usize = 0;
        for (counts[0..thread_count]) |count| {
            total_count += count;
        }

        return total_count;
    }
};

const nodes = struct {
    const StoneLine = std.DoublyLinkedList(usize);

    fn permuteStonesRepeat(initial: []const usize, repetitions: usize, allocator: std.mem.Allocator) !usize {
        var arena = std.heap.ArenaAllocator.init(allocator);
        defer arena.deinit();
        const arena_allocator = arena.allocator();

        var accum: usize = 0;

        for (initial) |root| {
            std.debug.print("{d: >8} : ", .{root});

            var stones = StoneLine{};
            {
                const node = try arena_allocator.create(StoneLine.Node);
                node.*.data = root;
                stones.append(node);
            }

            for (0..repetitions) |_| {
                std.debug.print(".", .{});

                var stone_node = stones.first;
                while (stone_node) |stone| : (stone_node = stone_node.?.next) {
                    if (stone.data == 0) {
                        stone.*.data = 1;
                        continue;
                    }

                    if (splitDigits(stone.data)) |split| {
                        stone.*.data = split.left;

                        const node = try arena_allocator.create(StoneLine.Node);
                        node.*.data = split.right;
                        stones.insertAfter(stone, node);

                        stone_node = node;
                        continue;
                    }

                    stone.*.data *= 2024;
                }
            }

            std.debug.print(" : {d}\n", .{stones.len});

            accum += stones.len;
            _ = arena.reset(.retain_capacity);
        }

        return accum;
    }
};

const linear = struct {
    const StoneLine = std.ArrayList(usize);

    fn permuteStones(stones: *StoneLine) !void {
        var index: usize = 0;
        while (index < stones.*.items.len) : (index += 1) {
            if (stones.*.items[index] == 0) {
                stones.*.items[index] = 1;
                continue;
            }

            if (splitDigits(stones.*.items[index])) |split| {
                stones.*.items[index] = split.left;
                index += 1;
                try stones.*.insert(index, split.right);
                continue;
            }

            stones.*.items[index] *= 2024;
        }
    }

    fn permuteStonesRepeat(initial: []const usize, repetitions: usize, allocator: std.mem.Allocator) !usize {
        var stones = StoneLine.init(allocator);
        defer stones.deinit();

        try stones.appendSlice(initial);

        for (0..repetitions) |_| {
            // resize once per permutation by doubling
            try stones.ensureUnusedCapacity(stones.items.len);
            try permuteStones(&stones);
        }

        return stones.items.len;
    }
};

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    var arg_iter = try std.process.argsWithAllocator(allocator);
    defer arg_iter.deinit();

    _ = arg_iter.skip();
    const inputFilename = if (arg_iter.next()) |arg| arg else "input.txt";
    const inputRepetitions = if (arg_iter.next()) |arg| try std.fmt.parseInt(usize, arg, 0) else 25;

    const inputFile = try std.fs.cwd().openFile(inputFilename, .{ .mode = .read_only });
    defer inputFile.close();

    const inputString = try inputFile.readToEndAlloc(allocator, 1024);
    defer allocator.free(inputString);

    var inputStones = try std.BoundedArray(usize, 20).init(0);
    var tokens = std.mem.tokenizeAny(u8, inputString, " \r\n");
    while (tokens.next()) |token| {
        try inputStones.append(try std.fmt.parseInt(usize, token, 10));
    }

    const stone_count = try depththreads.permuteStonesRepeat(inputStones.slice(), inputRepetitions, allocator);

    std.log.info("Stone count after {d} iterations: {d}", .{inputRepetitions, stone_count});
}

const expectEqual = std.testing.expectEqual;
const expectEqualDeep = std.testing.expectEqualDeep;
const expectError = std.testing.expectError;

test "simple input" {
    try expectEqual(22, linear.permuteStonesRepeat(&[_]usize{ 125, 17 }, 6, std.testing.allocator));
    try expectEqual(55312, linear.permuteStonesRepeat(&[_]usize{ 125, 17 }, 25, std.testing.allocator));
}

test "split digits" {
    const result1 = splitDigits(1000);
     try expectEqual(10, result1.?.left);
     try expectEqual(0, result1.?.right);

    const result2 = splitDigits(10);
     try expectEqual(1, result2.?.left);
     try expectEqual(0, result2.?.right);
    
    const result3 = splitDigits(123456);
     try expectEqual(123, result3.?.left);
     try expectEqual(456, result3.?.right);

     try expectEqual(null, splitDigits(0));
     try expectEqual(null, splitDigits(1));
     try expectEqual(null, splitDigits(100));
     try expectEqual(null, splitDigits(404));
}