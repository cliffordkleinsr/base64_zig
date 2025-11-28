const std = @import("std");
const base64_zig = @import("base64_zig");

pub fn main() !void {
    const heap = std.heap.page_allocator;
    const mem_buffer = try heap.alloc(u8, 0x400);
    var fba = std.heap.FixedBufferAllocator.init(mem_buffer);

    const allocator = fba.allocator();

    const string = "Juicy J";
    const b64 = base64_zig.Base64.init();

    const encoded_text = try b64.encode(allocator, string);

    std.debug.print("Encoded Text: {s}\n", .{encoded_text});
}
