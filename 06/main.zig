const std = @import("std");

// register barriers
// compute area dimensions
// "ray cast" along an axis
//   return 

const Location = struct { x: i32, y: i32 };
const Direction = enum { up, right, down, left };

fn advanceLocation(dir: Direction, loc: Location) Location {
    return switch (dir) {
        Direction.up    => .{ .x = loc.x, .y = loc.y - 1 },
        Direction.down  => .{ .x = loc.x, .y = loc.y + 1 },
        Direction.left  => .{ .x = loc.x - 1, .y = loc.y },
        Direction.right => .{ .x = loc.x + 1, .y = loc.y },
    };
}

fn rotateDirection(dir: Direction) Direction {
    return switch (dir) {
        Direction.up    => Direction.right,
        Direction.right => Direction.down,
        Direction.down  => Direction.left,
        Direction.left  => Direction.up,
    };
}

fn hitBarrier(loc: Location, barriers: []const Location) bool {
    for (barriers) |barrier| {
        if (barrier.x == loc.x and barrier.y == loc.y)
            return true;
    }
    return false;
}

fn traverse(areaSize: Location, spawnLocation: Location, spawnDirection: Direction, barriers: []const Location, allocator: std.mem.Allocator) u32 {
    var visited = std.AutoHashMap(Location, bool).init(allocator);
    defer visited.deinit();



    var currentDirection = spawnDirection;
    var currentLocation = spawnLocation;
    while (true) {
        const tryLocation = advanceLocation(currentDirection, currentLocation);

        // Check map bounds
        if (tryLocation.x < 0 or tryLocation.y < 0 or tryLocation.x >= areaSize.x or tryLocation.y >= areaSize.y)
            break;

        // check barriers
        if (hitBarrier(tryLocation, barriers)) {
            std.log.debug("hit: {d},{d}", .{tryLocation.x, tryLocation.y});
            currentDirection = rotateDirection(currentDirection);
            continue;
        }

        currentLocation = tryLocation;
        visited.put(currentLocation, true) catch {};
    }
    return visited.count();
}

pub fn main() !void {
    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    var barriers = std.ArrayList(Location).init(allocator);
    defer barriers.deinit();

    var spawnLocation = Location{ .x = 0, .y = 0 };
    var currentLocation = Location{ .x = 0, .y = 0 };
    var areaWidth: i32 = 0;
    while (true) {
        const byte = inputFile.reader().readByte() catch break;
        switch (byte) {
            '.'  => { currentLocation.x += 1; },
            '\n' => { currentLocation.y += 1; areaWidth = @max(areaWidth, currentLocation.x); currentLocation.x = 0; },
            '#'  => { try barriers.append(currentLocation); currentLocation.x += 1; },
            '^'  => { spawnLocation = currentLocation; currentLocation.x += 1; },
            else => {},
        }
    }

    std.log.info("Barriers: {d}", .{barriers.items.len});
    std.log.info("Spawn: {d}, {d}", .{spawnLocation.x, spawnLocation.y});
    std.log.info("Area: {d}x{d}", .{areaWidth, currentLocation.y});

    const steps = traverse(.{ .x = areaWidth, .y = currentLocation.y }, spawnLocation, Direction.up, barriers.items, allocator);
    std.log.info("Exited after {d} steps.", .{steps});
}