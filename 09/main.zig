const std = @import("std");

// Map: UFUFUFU..
//

const FileID = u32;

const FileBlock = struct {
    value: u32,

    pub fn isFree(self: FileBlock) bool {
        return self.value == 0;
    }

    pub fn getFileID(self: FileBlock) error{BlockIsFree}!FileID {
        if (self.value == 0) return error.BlockIsFree;
        return self.value - 1;
    }

    pub fn swap(self: *FileBlock, other: *FileBlock) void {
        const value = other.value;
        other.value = self.value;
        self.value = value;
    }
};
// Offset number in FileBlock by -1 to get file ID

fn calculateImageSize(disk_image: []const u8, used_blocks: ?*usize, free_blocks: ?*usize) usize {
    var next_is_free: bool = false;
    var used: usize = 0;
    var free: usize = 0;
    for (disk_image) |entry| {
        const num = std.fmt.charToDigit(entry, 10) catch continue;
        if (next_is_free) {
            free += num;
        } else {
            used += num;
        }

        next_is_free = !next_is_free;
    }

    if (used_blocks != null)
        used_blocks.?.* = used;
    if (free_blocks != null)
        free_blocks.?.* = free;
    return used + free;
}

fn unpackDiskImage(disk_image: []const u8, allocator: std.mem.Allocator) ![]FileBlock {
    const total_blocks = calculateImageSize(disk_image, null, null);

    var disk_blocks: []FileBlock = try allocator.alloc(FileBlock, total_blocks);
    var next_block_index: usize = 0;
    var next_is_free = false;
    var next_file_id: FileID = 0;
    for (disk_image) |image_entry| {
        const block_count = std.fmt.charToDigit(image_entry, 10) catch break;

        const file_id = if (next_is_free) 0 else next_file_id + 1;
        for (0..block_count) |index| {
            disk_blocks[next_block_index + index] = .{ .value = file_id };
        }
        next_block_index += block_count;

        if (!next_is_free)
            next_file_id += 1;

        next_is_free = !next_is_free;
    }

    return disk_blocks;
}

fn defragBlocks(disk_blocks: []FileBlock) void {
    var front_index: usize = 0;
    var rear_index: usize = disk_blocks.len - 1;
    while (front_index < rear_index) {
        if (!disk_blocks[front_index].isFree()) {
            front_index += 1;
            continue;
        }
        if (!disk_blocks[rear_index].isFree()) {
            disk_blocks[rear_index].swap(&disk_blocks[front_index]);
        }
        rear_index -= 1;
    }
}

fn defragFiles(disk_blocks: []FileBlock) void {
    var file_end_index: usize = disk_blocks.len - 1;
    while (true) {
        // loop until a file
        while (file_end_index > 0 and disk_blocks[file_end_index].isFree())
            file_end_index -= 1;

        if (file_end_index <= 1)
            return;

        // Find beginning of file
        const file_block_value = disk_blocks[file_end_index].value;
        var file_start_index = file_end_index - 1;
        while (file_start_index > 0 and disk_blocks[file_start_index].value == file_block_value)
            file_start_index -= 1;
        
        if (file_start_index == 0)
            return;
        
        // Index is past the start, so move it
        const file_length = file_end_index - file_start_index;
        file_start_index += 1;

        // Loop from start to find free index that has enough space
        var free_index: usize = 0;
        findFree: while (free_index < file_start_index) {
            if (!disk_blocks[free_index].isFree()) {
                free_index += 1;
                continue;
            }

            // check free length
            for (1..file_length) |index| {
                if (!disk_blocks[free_index + index].isFree()) {
                    free_index += index + 1;
                    continue :findFree;
                }
            }

            //std.log.debug("Moving file {d} at ({d}-{d}) to ({d}-{d})", .{ file_block_value - 1, file_start_index, file_end_index, free_index, free_index + file_length});

            // Enough space, move
            for (0..file_length) |index| {
                disk_blocks[free_index + index].value = file_block_value;
                disk_blocks[file_start_index + index].value = 0;
            }

            break;
        }

        file_end_index = file_start_index - 1;
    }
}

fn calculateChecksum(disk_blocks: []FileBlock) usize {
    var sum: usize = 0;
    for (disk_blocks, 0..) |block, index| {
        const file_id = block.getFileID() catch continue;
        sum += file_id * index;
    }
    return sum;
}

fn debugPrintBlocks(disk_blocks: []const FileBlock) void {
    for (disk_blocks) |block| {
        if (block.isFree()) {
            std.debug.print(".", .{});
        } else {
            const file_id = block.getFileID() catch break;
            std.debug.print("{x}", .{ file_id % 16 });
        }
    }
    std.debug.print("\n", .{});
}

pub fn main() !void {
    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    const disk_image = try inputFile.reader().readAllAlloc(allocator, 40_000);
    defer allocator.free(disk_image);

    std.log.debug("disk_image len: {d}", .{disk_image.len});

    var used_blocks: usize = 0;
    var free_blocks: usize = 0;
    const total_blocks = calculateImageSize(disk_image, &used_blocks, &free_blocks);
    std.log.info("Total: {d}  Used: {d}  Free: {d}", .{total_blocks, used_blocks, free_blocks});

    const disk_blocks = try unpackDiskImage(disk_image, allocator);
    defer allocator.free(disk_blocks);

    const verbose_debug = false;

    if (verbose_debug) {
        std.log.debug("Blocks:", .{});
        debugPrintBlocks(disk_blocks);
    }
    std.log.debug("Checksum: {d}", .{calculateChecksum(disk_blocks)});

    const block_defrag = false;
    if (block_defrag) {
        defragBlocks(disk_blocks);
    } else {
        defragFiles(disk_blocks);
    }

    if (verbose_debug) {
        std.log.debug("Blocks:", .{});
        debugPrintBlocks(disk_blocks);
    }
    std.log.debug("Checksum: {d}", .{calculateChecksum(disk_blocks)});
}

const expectEqual = std.testing.expectEqual;

test "disk map" {
    var used: usize = 0;
    var free: usize = 0;
    const total = calculateImageSize("12345", &used, &free);

    try expectEqual(15, total);
    try expectEqual(9, used);
    try expectEqual(6, free);
}