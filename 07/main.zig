const std = @import("std");
// total: op1 op2 opN
// which eval true with + or *

// Parse into equations
// permute operators
// sum valid

const CalibrationEquationParams = struct {
    const Operation = enum {
        add,
        mul,
        concat,
    };
    const OperandArray = std.BoundedArray(i64, 20);

    total: i64,
    operands: OperandArray,
    verbose: bool = false,

    pub fn init() !CalibrationEquationParams {
        return .{
            .total = 0,
            .operands = try OperandArray.init(0),
        };
    }

    pub fn parseLine(line: []const u8) ?CalibrationEquationParams {
        var tokens = std.mem.tokenizeScalar(u8, line, ' ');
        if (tokens.next()) |tokenTotal| {
            if (!std.mem.endsWith(u8, tokenTotal, ":"))
                return null;
            
            var eq = CalibrationEquationParams.init() catch return null;
            eq.total = std.fmt.parseInt(i64, tokenTotal[0..tokenTotal.len - 1], 10) catch return null;

            while (tokens.next()) |tokenOperand| {
                const operand = std.fmt.parseInt(i64, tokenOperand, 10) catch return null;
                eq.operands.append(operand) catch return null;
            }

            return eq;
        }
        return null;
    }

    // 2 operands -> 1 bit
    // 3 operands -> 2 bits
    // 6 operands -> 5 bits -> max (1 << 6)

    pub fn evaluateEquation(self: CalibrationEquationParams, operators: []const Operation) !bool {
        if (self.operands.len == 0)
            return false;

        std.debug.assert(self.operands.len - 1 == operators.len);

        if (self.verbose)
            std.log.debug("evaluate op: {any}", .{operators});

        var operandStack = try OperandArray.init(0);
        for (0..self.operands.len) |index| {
            try operandStack.append(self.operands.get(self.operands.len - (index + 1)));
        }

        var operationIndex: usize = 0;
        while (operandStack.len > 1) {
            //std.log.debug("Op stack: {any}", .{operandStack.slice()});
            const op1 = operandStack.pop();
            const op2 = operandStack.pop();
            const operation = operators[operationIndex];
            operationIndex += 1;

            switch (operation) {
                Operation.add => { try operandStack.append(op1 + op2); },
                Operation.mul => { try operandStack.append(op1 * op2); },
                Operation.concat => {
                    var buffer: [20]u8 = undefined;
                    const concatenated = try std.fmt.bufPrint(&buffer, "{d}{d}", .{op1, op2});
                    const result = try std.fmt.parseInt(i64, concatenated, 10);
                    try operandStack.append(result);
                },
            }
        }
        return self.total == operandStack.pop();
    }

    pub fn permuteEquationOperators(self: CalibrationEquationParams, comptime useOperators: []const Operation) !bool {
        if (self.operands.len == 0)
            return false;

        if (self.verbose)
            std.log.debug("Permuting for {any}", .{self.operands.slice()});

        var operators = try std.BoundedArray(Operation, 20).init(self.operands.len - 1);

        const max = std.math.pow(usize, useOperators.len, self.operands.len - 1);
        var permutation: usize = 0;
        while (permutation < max) : (permutation += 1) {
            for (operators.slice(), 0..) |*operator, index| {
                const segment = permutation / std.math.pow(usize, useOperators.len, index);
                operator.* = useOperators[segment % useOperators.len];
            }

            if (try self.evaluateEquation(operators.slice())) {
                return true;
            }
        }

        return false;
    }
};

fn solution(inputFile: std.fs.File, partTwo: bool) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        _ = gpa.deinit();
    }
    const allocator = gpa.allocator();

    var equationParams = std.ArrayList(CalibrationEquationParams).init(allocator);
    defer equationParams.deinit();

    var lineBuffer: [128]u8 = undefined;
    while (try inputFile.reader().readUntilDelimiterOrEof(&lineBuffer, '\n')) |line| {
        if (CalibrationEquationParams.parseLine(line)) |equation| {
            try equationParams.append(equation);
        } else {
            std.log.err("Failed parsing line: {s}", .{line});
        }
    }

    std.log.info("Calibration Equations: {d}", .{equationParams.items.len});

    const partOneOperators = [_]CalibrationEquationParams.Operation{
        .add, .mul,
    };
    const partTwoOperators = [_]CalibrationEquationParams.Operation{
        .add, .mul, .concat,
    };

    var validEquations: u32 = 0;
    var accumulatedResults: i64 = 0;
    for (equationParams.items) |equation| {
        const valid = if (partTwo) try equation.permuteEquationOperators(&partTwoOperators)
            else try equation.permuteEquationOperators(&partOneOperators);
        if (valid) {
            validEquations += 1;
            accumulatedResults += equation.total;
        }
    }

    std.log.info("Valid Equations: {d}", .{validEquations});
    std.log.info("Result: {d}", .{accumulatedResults});
}

pub fn main() !void {
    const inputFile = try std.fs.cwd().openFile("input.txt", .{ .mode = .read_only });
    defer inputFile.close();

    try solution(inputFile, true);
}