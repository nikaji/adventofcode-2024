const std = @import("std");

// vert up/down
// horiz forward/back
// diag

const Location = struct {
    col: i32,
    row: i32,

    pub fn offsetDir(self: Location, dir: Direction) Location {
        return .{
            .col = self.col + dir.toLocation().col,
            .row = self.row + dir.toLocation().row,
        };
    }
};
const Direction = enum {
    up,
    upRight,
    right,
    downRight,
    down,
    downLeft,
    left,
    upLeft,
    
    fn toLocation(self: Direction) Location {
        return switch (self) {
            Direction.up        => .{ .col =  0, .row = -1 },
            Direction.upRight   => .{ .col =  1, .row = -1 },
            Direction.right     => .{ .col =  1, .row =  0 },
            Direction.downRight => .{ .col =  1, .row =  1 },
            Direction.down      => .{ .col =  0, .row =  1 },
            Direction.downLeft  => .{ .col = -1, .row =  1 },
            Direction.left      => .{ .col = -1, .row =  0 },
            Direction.upLeft    => .{ .col = -1, .row = -1 },
        };
    }
};

fn Board(comptime T: type) type {
    return struct {
        rows: i32,
        cols: i32,
        data: []T,
        allocator: std.mem.Allocator,
        verbose: bool = false,

        const Self = @This();

        pub fn init(rows: i32, cols: i32, allocator: std.mem.Allocator) !Self {
            const data = try allocator.alloc(T, @intCast(rows * cols));
            @memset(data, '.');
            return Self{
                .allocator = allocator,
                .rows = rows,
                .cols = cols,
                .data = data
            };
        }

        pub fn deinit(self: Self) void {
            self.allocator.free(self.data);
        }

        pub fn set(self: Self, row: i32, col: i32, value: T) !void {
            self.data[@intCast(row * self.cols + col)] = value;
        }

        pub fn get(self: Self, row: i32, col: i32) !T {
            return self.data[@intCast(row * self.cols + col)];
        }

        pub fn insertPattern(self: Self, start: Location, dir: Direction, pattern: []const T) error{OutOfBounds}!void {
            const offset = dir.toLocation();
            var row = start.row;
            var col = start.col;

            const endRow = start.row + offset.row * @as(i32, @intCast(pattern.len - 1));
            const endCol = start.col + offset.col * @as(i32, @intCast(pattern.len - 1));
            if (endRow < 0 or endRow >= self.rows or endCol < 0 or endCol >= self.cols) {
                return error.OutOfBounds;
            }

            for (pattern) |value| {
                try self.set(row, col, value);
                row += offset.row;
                col += offset.col;
            }
        }

        pub fn checkDirection(self: Self, loc: Location, dir: Direction, pattern: []const T) bool {
            const offset = dir.toLocation();
            var row = loc.row;
            var col = loc.col;
            var index: usize = 0;

            while (col < self.cols and col >= 0 and row < self.rows and row >= 0 and index < pattern.len) : (index += 1) {
                const v = try self.get(row, col);
                const p = pattern[index];
                if (v != p) {
                    if (self.verbose)
                        std.log.debug("Failed matching {c} to {c}", .{v, p});
                    return false;
                }

                row += offset.row;
                col += offset.col;
            }

            if (index == pattern.len) {
                if (self.verbose)
                    std.log.debug("Match {d},{d} in {any}", .{loc.col, loc.row, dir});
                return true;
            }

            if (self.verbose)
                std.log.debug("Out of bounds checking: {d},{d}", .{loc.col, loc.row});
            return false;
        }

        pub fn checkAllDirections(self: Self, loc: Location, pattern: []const T, resultsBoard: ?Board(T)) u32 {
            var matches: u32 = 0;

            const directions = comptime [_]Direction{
                .up,
                .upRight,
                .right,
                .downRight,
                .down,
                .downLeft,
                .left,
                .upLeft,
            };

            for (directions) |dir| {
                if (!self.checkDirection(loc, dir, pattern))
                    continue;

                if (resultsBoard) |board| {
                    board.insertPattern(loc, dir, pattern) catch {};
                }

                matches += 1;
            }

            return matches;
        }

        pub fn checkX_MAS(self:Self, center: Location, resultsBoard: ?Board(u8)) bool {
            if (self.verbose) {
                std.log.debug("Checking X-MAS at {d},{d}", .{center.col, center.row});
            }

            const mas1 = center.offsetDir(Direction.upLeft);
            const mas2 = center.offsetDir(Direction.downLeft);

            const diagDownFwd = self.checkDirection(mas1, Direction.downRight, "MAS");
            const diagDownRev = self.checkDirection(mas1, Direction.downRight, "SAM");
            const diagUpFwd = self.checkDirection(mas2, Direction.upRight, "MAS");
            const diagUpRev = self.checkDirection(mas2, Direction.upRight, "SAM");

            const matched = (diagDownFwd or diagDownRev) and (diagUpFwd or diagUpRev);
            if (matched and resultsBoard != null) {
                if (diagDownFwd)
                    resultsBoard.?.insertPattern(mas1, Direction.downRight, "MAS") catch {};
                if (diagDownRev)
                    resultsBoard.?.insertPattern(mas1, Direction.downRight, "SAM") catch {};
                if (diagUpFwd)
                    resultsBoard.?.insertPattern(mas2, Direction.upRight, "MAS") catch {};
                if (diagUpRev)
                    resultsBoard.?.insertPattern(mas2, Direction.upRight, "SAM") catch {};
            }
            return matched;
        }

        pub fn debugPrint(self: Self) void {
            var row: i32 = 0;
            var col: i32 = 0;
            while (row < self.rows) : (row += 1) {
                col = 0;
                while (col < self.cols) : (col += 1) {
                    std.debug.print("{c}", .{try self.get(row, col)});
                }
                std.debug.print("\n", .{});
            }
        }
    };
}

fn solveXMAS(inputFile: std.fs.File, allocator: std.mem.Allocator) !void {
    // Determine dimensions
    try inputFile.reader().skipUntilDelimiterOrEof('\n');
    const columns = try inputFile.getPos() - 1;
    const rows = try inputFile.getEndPos() / (columns + 1);
    try inputFile.seekTo(0);
    std.log.info("Dimensions: {d}x{d}", .{columns, rows});

    var board = try Board(u8).init(@intCast(rows), @intCast(columns), allocator);
    defer board.deinit();

    var xes = std.ArrayList(Location).init(allocator);
    defer xes.deinit();

    var col: i32 = 0;
    var row: i32 = 0;
    while (true) {
        const char = inputFile.reader().readByte() catch break;
        switch (char) {
            '\n' => { col = 0; row += 1; },
            else => {
                if (char == 'X') try xes.append(.{ .row = row, .col = col });
                try board.set(row, col, char); col += 1;
            }
        }
    }

    //std.log.debug("Board:", .{});
    //board.debugPrint();

    var results = try Board(u8).init(board.rows, board.cols, allocator);
    defer results.deinit();

    std.log.info("Detected Xs: {d}", .{xes.items.len});
    var matches: u32 = 0;
    for (xes.items) |xloc| {
        matches += board.checkAllDirections(xloc, "XMAS", results);
    }
    std.log.info("Matches: {d}", .{matches});
}

fn solveX_MAS(inputFile: std.fs.File, allocator: std.mem.Allocator) !void {
    try inputFile.reader().skipUntilDelimiterOrEof('\n');
    const columns = try inputFile.getPos() - 1;
    const rows = try inputFile.getEndPos() / (columns + 1);
    try inputFile.seekTo(0);
    std.log.info("Dimensions: {d}x{d}", .{columns, rows});

    var board = try Board(u8).init(@intCast(rows), @intCast(columns), allocator);
    defer board.deinit();

    var As = std.ArrayList(Location).init(allocator);
    defer As.deinit();

    var col: i32 = 0;
    var row: i32 = 0;
    while (true) {
        const char = inputFile.reader().readByte() catch break;
        switch (char) {
            '\n' => { col = 0; row += 1; },
            else => {
                if (char == 'A') try As.append(.{ .row = row, .col = col });
                try board.set(row, col, char); col += 1;
            }
        }
    }

    //std.log.debug("Board:", .{});
    //board.debugPrint();

    var results = try Board(u8).init(board.rows, board.cols, allocator);
    defer results.deinit();

    std.log.info("Detected As: {d}", .{As.items.len});
    var matches: u32 = 0;
    //board.verbose = true;
    for (As.items) |loc| {
        if (board.checkX_MAS(loc, results))
            matches += 1;
    }
    std.log.info("Matches: {d}", .{matches});

    if (board.verbose)
        results.debugPrint();
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    //try solveXMAS(inputFile, allocator);
    try solveX_MAS(inputFile, allocator);
}