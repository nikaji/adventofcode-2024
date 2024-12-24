const std = @import("std");

pub fn contains(comptime T: type, slice: []const T, value: T) bool {
    for (slice) |s| {
        if (s == value)
            return true;
    }
    return false;
}

const Location = struct {
    x: i32,
    y: i32,
};

const BoardParser = struct {
    max_loc: Location = .{ .x = 0, .y = 0 },
    current_loc: Location = .{ .x = 0, .y = 0},
    reader: std.fs.File.Reader,

    const CharLocation = struct {
        loc: Location,
        char: u8,
    };
    
    pub fn init(input: std.fs.File) !BoardParser {
        var parser = BoardParser{
            .reader = input.reader(),
        };

        try parser.reader.skipUntilDelimiterOrEof('\n');
        parser.max_loc.x = @as(i32, @intCast(try input.getPos())) - 1;
        parser.max_loc.y = @divTrunc(@as(i32, @intCast(try input.getEndPos())), (parser.max_loc.x + 1));
        try input.seekTo(0);

        parser.current_loc.x = 0;
        parser.current_loc.y = 0;

        return parser;
    }

    pub fn next(self: *BoardParser) ?CharLocation {
        while (true) {
            const char = self.reader.readByte() catch return null;
            if (char == '\n') {
                self.current_loc.x = 0;
                self.current_loc.y += 1;
            } else {
                const location = CharLocation{
                    .loc = self.current_loc,
                    .char = char,
                };

                self.current_loc.x += 1;

                if (std.ascii.isPrint(char))
                    return location;
            }
        }
        return null;
    }
};

pub fn BoardPlot(comptime Value: type) type {
    return struct {
        max_loc: Location = .{ .x = 0, .y = 0 },
        board: []Value,
        allocator: std.mem.Allocator,

        const Self = @This();

        pub fn init(max_loc: Location, allocator: std.mem.Allocator) !Self {
            const self = Self{
                .max_loc = max_loc,
                .allocator = allocator,
                .board = try allocator.alloc(Value, @intCast(max_loc.x * max_loc.y)),
            };
            @memset(self.board, '.');
            return self;
        }

        pub fn deinit(self: Self) void {
            self.allocator.free(self.board);
        }

        pub fn mark(self: Self, loc: Location, value: Value) error{OutOfBounds}!void {
            if (loc.x < 0 or loc.y < 0 or loc.x >= self.max_loc.x or loc.y >= self.max_loc.y)
                return error.OutOfBounds;

            const index: usize = @intCast(loc.y * self.max_loc.x + loc.x);
            self.board[index] = value;
        }

        pub fn get(self: Self, loc: Location) error{OutOfBounds}!Value {
            if (loc.x < 0 or loc.y < 0 or loc.x >= self.max_loc.x or loc.y >= self.max_loc.y)
                return error.OutOfBounds;

            const index: usize = @intCast(loc.y * self.max_loc.x + loc.x);
            return self.board[index];
        }

        pub fn count(self: Self, value: Value) u32 {
            var c: u32 = 0;
            var y: i32 = 0;
            while (y < self.max_loc.y) : (y += 1) {
                var x: i32 = 0;
                while (x < self.max_loc.x) : (x += 1) {
                    if (value == self.board[@intCast(y * self.max_loc.x + x)])
                        c += 1;
                }
            }
            return c;
        }

        pub fn debugPrint(self: Self) void {
            var x: i32 = 0;
            var y: i32 = 0;
            std.debug.print("Board ({d}x{d}):\n", .{self.max_loc.x, self.max_loc.y});
            while (y < self.max_loc.y) : (y += 1) {
                x = 0;
                while (x < self.max_loc.x) : (x += 1) {
                    std.debug.print("{c}", .{self.board[@intCast(y * self.max_loc.x + x)]});
                }
                std.debug.print("\n", .{});
            }
        }
    };
}

const AntennaFrequency = u8;

const AntennaInfo = struct {
    loc: Location,
    frequency: AntennaFrequency,
};

pub fn solution(inputFile: std.fs.File, allocator: std.mem.Allocator, enable_resonance: bool) !void {
    const LimitedLocationList = std.BoundedArray(Location, 50);
    var antennas = std.AutoHashMap(AntennaFrequency, LimitedLocationList).init(allocator);
    defer antennas.deinit();

    var parser = try BoardParser.init(inputFile);

    var antinodes = try BoardPlot(u8).init(parser.max_loc, allocator);
    defer antinodes.deinit();

    var antennaCount: usize = 0;
    while (parser.next()) |location| {
        if (std.ascii.isAlphanumeric(location.char)) {
            const result = try antennas.getOrPut(location.char);
            if (!result.found_existing)
                result.value_ptr.* = try LimitedLocationList.init(0);
            try result.value_ptr.*.append(location.loc);
            antennaCount += 1;
        }
    }

    std.log.info("Antennas: {d}", .{antennaCount});
    std.log.info("Unique frequencies: {d}", .{antennas.count()});

    var antenna_iter = antennas.iterator();
    while (antenna_iter.next()) |entry| {
        //const antenna_freq = entry.key_ptr.*;
        const antenna_list = entry.value_ptr.*.slice();

        //std.log.debug("Plotting antinodes for freq '{c}'", .{antenna_freq});

        for (antenna_list) |antenna| {
            for (antenna_list) |other_antenna| {
                if (antenna.x == other_antenna.x and antenna.y == other_antenna.y)
                    continue;

                //antinodes.mark(antenna, antenna_freq) catch {};

                // Start at the first antinode and continue until out of bounds
                var iteration: i32 = 1;
                while (true) {
                    const antinode = Location{
                        .x = ((other_antenna.x - antenna.x) * iteration) + antenna.x,
                        .y = ((other_antenna.y - antenna.y) * iteration) + antenna.y,
                    };

                    antinodes.mark(antinode, '#') catch break;

                    if (!enable_resonance)
                        break;

                    iteration += 1;
                }
            }
        }
    }

    //std.log.debug("Antinodes: ", .{});
    //antinodes.debugPrint();

    std.log.info("Unique antinodes: {d}", .{antinodes.count('#')});
}

pub fn main() !void {
    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    try solution(inputFile, allocator, true);
}
