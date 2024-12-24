const std = @import("std");

const SortingRule = struct { preceding: u32, following: u32 };

fn testPageOrdering(pages: []const u32, rules: []const SortingRule) !bool {
    var allocator_buffer: [1024]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&allocator_buffer);
    const allocator = fba.allocator();

    var page_orders = std.AutoHashMap(u32, u32).init(allocator);
    defer page_orders.deinit();

    // Build a hash map of indices
    for (pages, 0..) |page, index| {
        try page_orders.put(page, @intCast(index));
    }

    // for each rule check index ordering
    for (rules) |rule| {
        if (page_orders.get(rule.preceding)) |precedingIndex| {
            if (page_orders.get(rule.following)) |followingIndex| {
                if (precedingIndex >= followingIndex)
                    return false;
            }
        }
    }

    return true;
}

fn reorderPages(pages: []u32, rules: []const SortingRule, allocator: anytype) !void {
    const PageDependencyArray = std.BoundedArray(u32, 30);
    var page_dependencies = std.AutoHashMap(u32, PageDependencyArray).init(allocator);
    defer page_dependencies.deinit();
    
    // Populate pages
    for (pages) |page| {
        try page_dependencies.put(page, try PageDependencyArray.init(0));
    }

    for (rules) |rule| {
        if (!page_dependencies.contains(rule.preceding))
            continue;

        if (page_dependencies.getPtr(rule.following)) |dependencies| {
            try dependencies.*.append(rule.preceding);
        }
    }

    var iterator = page_dependencies.iterator();
    while (iterator.next()) |entry| {
        const deps = entry.value_ptr.*.slice();
        const page = entry.key_ptr.*;

        std.log.debug("  {d}: {any}", .{page, deps});
    
        pages[deps.len] = page;
    }

    //if (try testPageOrdering(pages, rules)) {
    //    std.log.info("  Reorder successful.", .{});
    //} else {
    //    std.log.info("  Reorder failed.", .{});
    //}
}

fn retrieveMedian(items: []const u32) u32 {
    return items[items.len / 2];
}

pub fn main() !void {
    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    var rules = std.ArrayList(SortingRule).init(allocator);
    defer rules.deinit();

    var passedMedianAccum: u32 = 0;
    var passed: u32 = 0;
    var failedMedianAccum: u32 = 0;
    var failed: u32 = 0;

    var lineBuffer: [100]u8 = undefined;
    var readingRules = true;
    while (try inputFile.reader().readUntilDelimiterOrEof(&lineBuffer, '\n')) |line| {
        if (line.len == 0) {
            readingRules = false;
            continue;
        }

        if (readingRules) {
            var rule: SortingRule = undefined;
            var tokens = std.mem.tokenizeScalar(u8, line, '|');
            rule.preceding = try std.fmt.parseInt(u32, tokens.next().?, 10);
            rule.following = try std.fmt.parseInt(u32, tokens.next().?, 10);
            try rules.append(rule);
        } else {
            var pages = try std.BoundedArray(u32, 50).init(0);
            var tokens = std.mem.tokenizeScalar(u8, line, ',');
            while (tokens.next()) |pageNumStr| {
                try pages.append(try std.fmt.parseInt(u32, pageNumStr, 10));
            }

            if (try testPageOrdering(pages.slice(), rules.items)) {
                const median = retrieveMedian(pages.slice());
                std.log.info("Pass: {any} {d}", .{pages.slice(), median});
                passedMedianAccum += median;
                passed += 1;
            } else {
                std.log.info("Fail: {any}", .{pages.slice()});
                try reorderPages(pages.slice(), rules.items, allocator);
                std.log.info("   => {any}", .{pages.slice()});
                const median = retrieveMedian(pages.slice());
                failedMedianAccum += median;
                failed += 1;
            }
        }
    }

    std.log.info("Rules: {d}", .{rules.items.len});
    std.log.info("Passed: {d} / Failed: {d}", .{passed, failed});
    std.log.info("Median Accum: {d} + {d} = {d}", .{passedMedianAccum, failedMedianAccum, passedMedianAccum + failedMedianAccum});
}