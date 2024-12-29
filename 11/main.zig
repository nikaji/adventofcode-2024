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
            //std.log.debug("{d} : {d}", .{stone, count});
            total_count.* += count;
        }
    }

    const ValueReptitions = struct {
        value: usize,
        repetitions: usize,
    };

    const ValueReptitionsList = std.MultiArrayList(ValueReptitions);

    fn permuteUntilSize(values: *ValueReptitionsList, target_len: usize) void {
        var index: usize = 0;
        while (values.*.len < target_len) : (index += 1) {
            if (index >= values.*.len)
                index = 0;

            const entry = values.*.get(index);

            const result = depthbased.permuteStone(entry.value);
            if (result.left) |left| {
                values.*.set(index, .{
                    .value = left,
                    .repetitions = entry.repetitions - 1,
                });
            }
            if (result.right) |right| {
                index += 1;
                values.*.insertAssumeCapacity(index, .{
                    .value = right,
                    .repetitions = entry.repetitions - 1,
                });
            }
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

        const input_size = @max(thread_count, initial.len);
        var inputs = ValueReptitionsList{};
        try inputs.ensureTotalCapacity(allocator, input_size);
        defer inputs.deinit(allocator);

        for (initial) |initial_value| {
            inputs.appendAssumeCapacity(.{
                .value = initial_value,
                .repetitions = repetitions,
            });
        }

        permuteUntilSize(&inputs, input_size);

        std.log.info("Expanded {d} inputs to {d}", .{initial.len, inputs.len});

        var counts = try allocator.alloc(usize, thread_count);
        defer allocator.free(counts);
        @memset(counts, 0);

        var wg = std.Thread.WaitGroup{};

        // work chunks....
        const bucket_size = inputs.len / thread_count;
        // divide by thread count
        var offset: usize = 0;
        var index: usize = 0;
        while (offset < inputs.len) : (offset += bucket_size) {
            const end = @min(offset + bucket_size, inputs.len);
            pool.spawnWg(&wg, permuteStoneThread, .{ inputs.items(.value)[offset..end], inputs.items(.repetitions)[offset..end], allocator, &counts[index] });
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

const memoized = struct {
    // The idea is to map a stone value to the depth + resulting value when a split occurs
    const LeftRightPair = depthbased.LeftRightPair;

    const SplitDepth = struct {
        depth: usize,
        split: LeftRightPair,
    };
    const SplitMap = std.AutoHashMap(usize, SplitDepth);

    const permuteStone = depthbased.permuteStone;
    const permuteUntilSize = depththreads.permuteUntilSize;

    fn permuteUntilSplit(value: usize, max_repetitions: usize) ?SplitDepth {
        var current_value = value;
        for (0..max_repetitions) |depth| {
            const result = permuteStone(current_value);
            if (result.right) |_| {
                return .{
                    .depth = depth + 1, // should this be +1?
                    .split = result,
                };
            }

            current_value = result.left.?;
        }

        return null;
    }

    fn permuteStoneThread(initial: []const usize, repetitions: []const usize, allocator: std.mem.Allocator, total_count: *usize) void {
        var splitMap = SplitMap.init(allocator);
        defer splitMap.deinit();

        // Keep a stack of repetitions to traverse
        var pending = std.ArrayList(depththreads.ValueReptitions).init(allocator);
        defer pending.deinit();

        // add on initial values
        for (initial[0..], repetitions[0..]) |value, reps| {
            pending.append(.{
                .value = value,
                .repetitions = reps,
            }) catch |err| {
                std.log.err("Failed to append: {any}", .{err});
                return;
            };
        }

        while (pending.popOrNull()) |entry| {
            // reached max depth
            if (entry.repetitions == 0) {
                total_count.* += 1;
                continue;
            }

            //std.log.debug("Processing: {d} @ {d}", .{entry.value, entry.repetitions});

            // see if there is an entry in the map that we can skip to
            // otherwise find where a split happens
            if (splitMap.get(entry.value)) |splitAt| {
                if (splitAt.depth > entry.repetitions) {
                    total_count.* += 1;
                    continue;
                }

                const reps = entry.repetitions - splitAt.depth;
                pending.append(.{
                    .value = splitAt.split.left.?,
                    .repetitions = reps,
                }) catch |err| {
                    std.log.err("Failed to append: {any}", .{err});
                    return;
                };
                pending.append(.{
                    .value = splitAt.split.right.?,
                    .repetitions = reps,
                }) catch |err| {
                    std.log.err("Failed to append: {any}", .{err});
                    return;
                };
            } else if (permuteUntilSplit(entry.value, entry.repetitions)) |splitAt| {
                // record in map
                //std.log.debug("Caching: {d} => ({d}, {d}|{d})", .{entry.value, splitAt.depth, splitAt.split.left.?, splitAt.split.right.?});
                splitMap.put(entry.value, splitAt) catch |err| {
                    std.log.err("Failed to put in map: {any}", .{err});
                };

                if (splitAt.depth > entry.repetitions) {
                    // overflows end, increment
                    total_count.* += 1;
                    continue;
                }

                const reps = entry.repetitions - splitAt.depth;
                pending.append(.{
                    .value = splitAt.split.left.?,
                    .repetitions = reps,
                }) catch |err| {
                    std.log.err("Failed to append: {any}", .{err});
                    return;
                };
                pending.append(.{
                    .value = splitAt.split.right.?,
                    .repetitions = reps,
                }) catch |err| {
                    std.log.err("Failed to append: {any}", .{err});
                    return;
                };
            } else {
                // No split within range, increment count
                total_count.* += 1;
            }
        }
    }

    fn permuteStonesRepeat(initial: []const usize, repetitions: usize, allocator: std.mem.Allocator) !usize {
        const thread_count: u32 = @intCast(try std.Thread.getCpuCount());
        std.log.info("Threads: {d}", .{thread_count});

        const input_size = @max(thread_count, initial.len);
        var inputs = depththreads.ValueReptitionsList{};
        try inputs.ensureTotalCapacity(allocator, input_size);
        defer inputs.deinit(allocator);

        for (initial) |initial_value| {
            inputs.appendAssumeCapacity(.{
                .value = initial_value,
                .repetitions = repetitions,
            });
        }

        permuteUntilSize(&inputs, input_size);

        var counts = try allocator.alloc(usize, thread_count);
        defer allocator.free(counts);
        @memset(counts, 0);

        var pool: std.Thread.Pool = undefined;
        try pool.init(.{ .allocator = allocator, .n_jobs = thread_count });
        defer pool.deinit();
        var wg = std.Thread.WaitGroup{};

        // work chunks....
        const bucket_size = inputs.len / thread_count;
        // divide by thread count
        var offset: usize = 0;
        var index: usize = 0;
        while (offset < inputs.len) : (offset += bucket_size) {
            const end = @min(offset + bucket_size, inputs.len);
            pool.spawnWg(&wg, permuteStoneThread, .{ inputs.items(.value)[offset..end], inputs.items(.repetitions)[offset..end], allocator, &counts[index] });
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

    const start_time = std.time.microTimestamp();

    const stone_count = try memoized.permuteStonesRepeat(inputStones.slice(), inputRepetitions, allocator);

    const end_time = std.time.microTimestamp();
    const delta_time = end_time - start_time;
    const delta_time_ms = @divTrunc(delta_time, 1000);
    const delta_time_ms_frac = @mod(delta_time, 1000);

    std.log.info("Stone count after {d} iterations: {d} (took {d}.{d} ms)", .{inputRepetitions, stone_count, delta_time_ms, delta_time_ms_frac});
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