const std = @import("std");

fn CommandDefinition(comptime IDEnum: type) type {
    return struct {
        id: IDEnum,
        name: []const u8,
        operands: u32,

        const CommandID = IDEnum;
    };
}

fn CommandParser(comptime IDEnum: type, comptime commands: []const CommandDefinition(IDEnum)) type {
    var operand_max = 0;
    for (commands) |cmd| {
        operand_max = @max(operand_max, cmd.operands);
    }

    const op_max = operand_max;

    return struct {
        commands: []const CommandDefinition(IDEnum) = commands,
        file: std.fs.File,
        file_reader: std.fs.File.Reader,

        const Self = @This();
        const ParsedCommand = struct {
            const OperandList = std.BoundedArray(i32, op_max);

            def: CommandDefinition(IDEnum),
            operands: OperandList,

            pub fn init(def: CommandDefinition(IDEnum)) !ParsedCommand {
                return .{
                    .def = def,
                    .operands = try OperandList.init(0),
                };
            }
        };

        pub fn init(input: std.fs.File) Self {
            return .{
                .file = input,
                .file_reader = input.reader(),
            };
        }

        pub fn nextCommand(self: Self) ?ParsedCommand {
            var parsing_cmd: ?ParsedCommand = null;
            var read_buffer = std.BoundedArray(u8, 20).init(0) catch return null;

            reading: while (true) {
                const next_char = self.file_reader.readByte() catch return null;
                switch (next_char) {
                    '(' => {
                        // mark beginning
                        for (self.commands) |cmd| {
                            const buffer_len = read_buffer.len;
                            if (buffer_len < cmd.name.len)
                                continue; // not enough read yet
                            
                            // Compare trailing
                            const offset = buffer_len - cmd.name.len;
                            const buffer_cmd = read_buffer.buffer[offset..buffer_len];
                            if (!std.mem.eql(u8, buffer_cmd, cmd.name))
                                continue;
                            
                            parsing_cmd = ParsedCommand.init(cmd) catch null;
                            read_buffer.len = 0;
                            break;
                        }
                    },
                    ')' => {
                        if (parsing_cmd) |*cmd| {
                            // if room for an ops
                            if (cmd.operands.len + 1 == cmd.def.operands) {
                                if (std.fmt.parseInt(i32, read_buffer.slice(), 10)) |next_op| {
                                    cmd.operands.appendAssumeCapacity(next_op);
                                    read_buffer.len = 0;
                                } else |_| {
                                    parsing_cmd = null;
                                    read_buffer.len = 0;
                                    continue :reading;
                                }
                            } else if (read_buffer.len != 0 or cmd.operands.len != cmd.def.operands) {
                                parsing_cmd = null;
                                read_buffer.len = 0;
                                continue :reading;
                            }

                            // finished assembling
                            break :reading;
                        }
                    },
                    ',' => {
                        if (parsing_cmd) |*cmd| {
                            if (cmd.operands.len < cmd.def.operands) {
                                if (std.fmt.parseInt(i32, read_buffer.slice(), 10)) |next_op| {
                                    cmd.operands.appendAssumeCapacity(next_op);
                                    read_buffer.len = 0;
                                    continue :reading;
                                } else |_| {}
                            }

                            parsing_cmd = null;
                        }

                        read_buffer.len = 0;
                    },
                    else => {
                        if (parsing_cmd) |_| {
                            // reading operands, discard/err if not encountering digits
                            if (!std.ascii.isDigit(next_char)) {
                                parsing_cmd = null;
                                read_buffer.len = 0;
                            }
                        }

                        if (read_buffer.len == read_buffer.capacity())
                            _ = read_buffer.orderedRemove(0);
                        read_buffer.appendAssumeCapacity(next_char);
                    }
                }
            }

            return parsing_cmd;
        }

    };
}

fn partOne(inputFile: std.fs.File) !void {
    const PartOneCommandType = enum {
        mul,
    };

    const commands = [_]CommandDefinition(PartOneCommandType){
        .{ .id = PartOneCommandType.mul, .name = "mul", .operands = 2 },
    };

    var parser = CommandParser(PartOneCommandType, &commands).init(inputFile);

    var accumulation: i64 = 0;
    var mulCommands: usize = 0;

    while (parser.nextCommand()) |command| {
        if (command.def.id == PartOneCommandType.mul) {
            const operands = command.operands.slice();
            const value = operands[0] * operands[1];
            std.log.debug("mul({any}) = {d}", .{operands, value});
            accumulation += value;
            mulCommands += 1;
        }
    }

    std.log.info("Multiplies: {d}", .{mulCommands});
    std.log.info("Accumulation Total: {d}", .{accumulation});
}

fn partTwo(inputFile: std.fs.File) !void {
    const CommandType = enum {
        mul,
        do,
        dont,
    };

    const commands = [_]CommandDefinition(CommandType){
        .{ .id = CommandType.mul, .name = "mul", .operands = 2 },
        .{ .id = CommandType.do, .name = "do", .operands = 0 },
        .{ .id = CommandType.dont, .name = "don't", .operands = 0 },
    };

    var parser = CommandParser(CommandType, &commands).init(inputFile);

    var accumulation: i64 = 0;
    var mulCommands: usize = 0;
    var mulSkips: usize = 0;
    var doCommands: usize = 0;
    var dontCommands: usize = 0;
    var mulEnabled = true;

    while (parser.nextCommand()) |command| {
        switch (command.def.id) {
            CommandType.mul => {
                if (mulEnabled) {
                    const operands = command.operands.slice();
                    const value = operands[0] * operands[1];
                    std.log.debug("mul({any}) = {d}", .{operands, value});
                    accumulation += value;
                    mulCommands += 1;
                } else {
                    mulSkips += 1;
                }
            },
            CommandType.do => {
                mulEnabled = true;
                doCommands += 1;
            },
            CommandType.dont => {
                mulEnabled = false;
                dontCommands += 1;
            }
        }
    }

    std.log.info("Multiplies: {d} / {d}", .{mulCommands, mulSkips});
    std.log.info("Do / Don't: {d} / {d}", .{doCommands, dontCommands});
    std.log.info("Accumulation Total: {d}", .{accumulation});
}

pub fn main() !void {
    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    //try partOne(inputFile);
    try partTwo(inputFile);
}