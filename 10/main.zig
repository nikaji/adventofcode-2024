const std = @import("std");

const Text2D = struct {
    width: usize = 0,
    height: usize = 0,
    file: std.fs.File,
    next_x: usize = 0,
    next_y: usize = 0,

    const Symbol = struct {
        x: usize,
        y: usize,
        value: u8,
    };

    pub fn init(file: std.fs.File) !Text2D {
        var w: usize = 0;
        var h: usize = 0;
        try file.reader().skipUntilDelimiterOrEof('\n');
        w = try file.getPos() - 1;
        h = @divTrunc(try file.getEndPos(), w + 1);
        try file.seekTo(0);

        return .{
            .file = file,
            .width = w,
            .height = h,
        };
    }

    pub fn nextSymbol(self: *Text2D) ?Symbol {
        while (true) {
            const value = self.file.reader().readByte() catch return null;
            if (value == '\n') {
                self.next_y += 1;
                self.next_x = 0;
            } else if (std.ascii.isControl(value)) {
                continue;
            } else {
                const symbol = Symbol{
                    .x = self.next_x,
                    .y = self.next_y,
                    .value = value,
                };
                self.next_x += 1;
                return symbol;
            }
        }
        return null;
    }
};

const Coord2D = struct {
    x: i32,
    y: i32,

    pub fn same(lhs: Coord2D, rhs: Coord2D) bool {
        return lhs.x == rhs.x and lhs.y == rhs.y;
    }
};

const Elevation = u4;

const SurroundingPoints = [4]Coord2D;

const TopographicMap = struct {
    dimensions: Coord2D,
    elevations: []Elevation,
    allocator: std.mem.Allocator,
    trailheads: []Coord2D,

    pub fn init(mapFile: std.fs.File, allocator: std.mem.Allocator) !TopographicMap {
        var textMap = try Text2D.init(mapFile);
        const elevations = try allocator.alloc(Elevation, textMap.width * textMap.height);
        var trailhead_count: usize = 0;

        while (textMap.nextSymbol()) |symbol| {
            switch (symbol.value) {
                '0'...'9' => {
                    elevations[symbol.x + symbol.y * textMap.width] = @intCast(symbol.value - '0');
                    if (symbol.value == '0')
                        trailhead_count += 1;
                },
                else => {}
            }
        }

        const trailheads = allocator.alloc(Coord2D, trailhead_count) catch |err| {
            allocator.free(elevations);
            return err;
        };

        var trailhead_index: usize = 0;
        for (elevations, 0..) |elevation, index| {
            if (elevation != 0)
                continue;
            
            trailheads[trailhead_index] = .{
                .x = @intCast(index % textMap.width),
                .y = @intCast(index / textMap.width),
            };
            trailhead_index += 1;
        }

        return .{
            .allocator = allocator,
            .dimensions = .{ .x = @intCast(textMap.width), .y = @intCast(textMap.height) },
            .elevations = elevations,
            .trailheads = trailheads,
        };
    }

    pub fn deinit(self: TopographicMap) void {
        self.allocator.free(self.elevations);
        self.allocator.free(self.trailheads);
    }

    pub fn getElevation(self: TopographicMap, location: Coord2D) error{InvalidLocation}!Elevation {
        if (location.x >= self.dimensions.x or location.x < 0)
            return error.InvalidLocation;
        if (location.y >= self.dimensions.y or location.y < 0)
            return error.InvalidLocation;
        return self.elevations[@intCast(location.x + location.y * self.dimensions.x)];
    }

    pub fn getSurroundingAtElevation(self: TopographicMap, center: Coord2D, locations: *SurroundingPoints, match_elevation: Elevation) usize {
        const center_x: i32 = @intCast(center.x);
        const center_y: i32 = @intCast(center.y);
        var location_count: usize = 0;
        const surrounding_offsets = SurroundingPoints{
            .{ .x = -1, .y =  0 },
            .{ .x =  1, .y =  0 },
            .{ .x =  0, .y = -1 },
            .{ .x =  0, .y =  1 },
        };

        for (surrounding_offsets) |offset| {
            const location = Coord2D{
                .x = center_x + offset.x,
                .y = center_y + offset.y,
            };

            const elevation = self.getElevation(location) catch continue;
            if (elevation != match_elevation)
                continue;
            
            locations[location_count] = location;
            location_count += 1;
        }

        return location_count;
    }
};

fn partOne(filename: []const u8, allocator: std.mem.Allocator, verbose: bool) !void {
    const inputFile = try std.fs.cwd().openFile(filename, .{ .mode = .read_only });
    defer inputFile.close();

    var map = try TopographicMap.init(inputFile, allocator);
    defer map.deinit();

    std.log.info("Loaded topographic map {d}x{d}", .{map.dimensions.x, map.dimensions.y});

    const TrailSegment = struct {
        trailhead: Coord2D,
        location: Coord2D,
    };
    var segments = std.ArrayList(TrailSegment).init(allocator);
    defer segments.deinit();

    for (map.trailheads) |trailhead| {
        try segments.append(.{
            .trailhead = trailhead,
            .location = trailhead,
        });
    }

    const Trail = struct {
        trailhead: Coord2D,
        trailend: Coord2D,
    };
    var trails = std.ArrayList(Trail).init(allocator);
    defer trails.deinit();

    next_segment: while (segments.items.len > 0) {
        const segment = segments.pop();
        const elevation = map.getElevation(segment.location) catch continue;

        if (elevation == 9) {
            for (trails.items) |trail| {
                if (trail.trailhead.same(segment.trailhead) and trail.trailend.same(segment.location))
                    continue :next_segment;
            }

            try trails.append(.{
                .trailhead = segment.trailhead,
                .trailend = segment.location,
            });
            continue :next_segment;
        }

        var surrounding_points: SurroundingPoints = undefined;
        const surrounding_count = map.getSurroundingAtElevation(segment.location, &surrounding_points, elevation + 1);
        for (0..surrounding_count) |index| {
            if (verbose) {
                std.log.debug("{d},{d} @ {d}: {d},{d}", .{ segment.trailhead.x, segment.trailhead.y,
                    elevation + 1, surrounding_points[index].x, surrounding_points[index].y});
            }
            try segments.append(.{
                .trailhead = segment.trailhead,
                .location = surrounding_points[index],
            });
        }
    }

    var scores = std.AutoHashMap(Coord2D, usize).init(allocator);
    defer scores.deinit();

    std.log.info("Trails: {d}:", .{trails.items.len});

    for (trails.items) |trail| {
        const entry = try scores.getOrPut(trail.trailhead);
        if (!entry.found_existing)
            entry.value_ptr.* = 0;
        entry.value_ptr.* += 1;

        if (verbose) {
            std.log.debug("Trail {d},{d}-{d},{d}", .{trail.trailhead.x, trail.trailhead.y, trail.trailend.x, trail.trailend.y});
        }
    }

    var total_score: usize = 0;

    var score_iter = scores.iterator();
    while (score_iter.next()) |entry| {
        std.log.info(" {d},{d}: {d}", .{entry.key_ptr.x, entry.key_ptr.y, entry.value_ptr.*});
        total_score += entry.value_ptr.*;
    }

    std.log.info("Score: {d}", .{total_score});
}

fn partTwo(filename: []const u8, allocator: std.mem.Allocator, verbose: bool) !void {
    const inputFile = try std.fs.cwd().openFile(filename, .{ .mode = .read_only });
    defer inputFile.close();

    var map = try TopographicMap.init(inputFile, allocator);
    defer map.deinit();

    std.log.info("Loaded topographic map {d}x{d}", .{map.dimensions.x, map.dimensions.y});

    const TrailSegment = struct {
        trailhead: Coord2D,
        location: Coord2D,
    };
    var segments = std.ArrayList(TrailSegment).init(allocator);
    defer segments.deinit();

    for (map.trailheads) |trailhead| {
        try segments.append(.{
            .trailhead = trailhead,
            .location = trailhead,
        });
    }

    const Trail = struct {
        trailhead: Coord2D,
        trailend: Coord2D,
    };
    var trail_ratings = std.AutoHashMap(Trail, usize).init(allocator); // trail + rating
    defer trail_ratings.deinit();

    next_segment: while (segments.items.len > 0) {
        const segment = segments.pop();
        const elevation = map.getElevation(segment.location) catch continue;

        if (elevation == 9) {
            const entry = try trail_ratings.getOrPut(.{
                .trailhead = segment.trailhead,
                .trailend = segment.location,
            });

            if (!entry.found_existing) {
                entry.value_ptr.* = 0;
            }

            entry.value_ptr.* += 1;
            continue :next_segment;
        }

        var surrounding_points: SurroundingPoints = undefined;
        const surrounding_count = map.getSurroundingAtElevation(segment.location, &surrounding_points, elevation + 1);
        for (0..surrounding_count) |index| {
            if (verbose) {
                std.log.debug("{d},{d} @ {d}: {d},{d}", .{ segment.trailhead.x, segment.trailhead.y,
                    elevation + 1, surrounding_points[index].x, surrounding_points[index].y});
            }
            try segments.append(.{
                .trailhead = segment.trailhead,
                .location = surrounding_points[index],
            });
        }
    }

    var total_ratings: usize = 0;

    var rating_iter = trail_ratings.iterator();
    while (rating_iter.next()) |trail_rating| {
        if (verbose) {
            std.log.debug("{d},{d}-{d},{d}: {d}", .{
                trail_rating.key_ptr.trailhead.x,
                trail_rating.key_ptr.trailhead.y,
                trail_rating.key_ptr.trailend.x,
                trail_rating.key_ptr.trailend.y,
                trail_rating.value_ptr.*,
            });
        }

        total_ratings += trail_rating.value_ptr.*;
    }

    std.log.info("Total rating: {d}", .{total_ratings});
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    //try partOne("input_tiny.txt", allocator, true);
    //try partTwo("input_small.txt", allocator, true);
    try partTwo("input.txt", allocator, false);
}
