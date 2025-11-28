//! By convention, root.zig is the root source file when making a library.
const std = @import("std");

pub const Base64 = struct {
    _table: *const [0x40]u8,

    pub fn init() Base64 {
        const upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
        const lower = "abcdefghijklmnopqrstuvwxyz";
        const digits = "0123456789+/";

        return Base64{ ._table = upper ++ lower ++ digits };
    }

    /// Gets the base64 char at from table's index
    fn _char_at(self: Base64, index: usize) u8 {
        return self._table[index];
    }
    /// Gets the index from the base64 char in the table
    fn _char_at_index(self: Base64, char: u8) u8 {
        if (char == '=') {
            return 0x40;
        }

        var index: u8 = 0;
        for (self._table, 0..) |_, i| {
            if (self._char_at(i) == char) {
                break;
            }
            index += 1;
        }

        return index;
    }
    /// Base64 encodes data in chunks of 3 bytes → 4 chars.
    ///
    /// *Examples*:
    /// ```zig
    /// "A".len = 1 → ceil(1 / 3) = 1 → 1 × 4 = 4
    /// "AB".len = 2 → ceil(2 / 3) = 1 → 1 × 4 = 4
    /// "ABC".len = 3 → ceil(3 / 3) = 1 → 1 × 4 = 4
    /// "ABCD".len = 4 → ceil(4 / 3) = 2 → 2 x 4 = 8
    /// "ABCDEFG".len = 7 → ceil(7 / 3) = 3 → 3 x 4 = 12
    /// ```
    fn _calc_encode_length(input: []const u8) !usize {
        // If input is less than 3 bytes, you still need 4 chars (with padding).
        if (input.len < 0x3) {
            return 0x4;
        }
        // Otherwise, it calculates how many groups of 3 fit into the input (divCeil ensures any leftover <3 bytes still counts as a full group).
        const n_groups = try std.math.divCeil(usize, input.len, 3);
        // Final encoded length
        return n_groups * 4;
    }
    /// Base64 input is valid in groups of 4 characters.
    ///
    /// *Example `TWFu`*:
    /// ```zig
    /// "TWFu".len = 4 → divFloor(4, 4) = 1 → 1 × 4 = 4 → multi_groups = 4
    /// "TWFu".len - 1 = 3
    /// input[3] is 'u' breaks and returns 4
    ///```
    /// *Example `TWE=`*:
    /// ```zig
    /// "TWE=".len = 4 → divFloor(4, 4) = 1 → 1 × 4 = 4 → multi_groups = 4
    /// "TWE=".len - 1 = 3
    /// input[3] == '=' → multi_groups -= 1 → 3
    /// input[2] == 'E' breaks and returns 3
    /// ```
    /// *Example: `TQ==`*
    /// ```zig
    /// "TQ==".len = 4 → divFloor(4, 4) = 1 → 1 × 4 = 4 → multi_groups = 4
    /// "TQ==".len - 1 = 3
    /// input[3] == '=' → multi_groups -= 1 → 3
    /// input[2] == '=' → multi_groups -= 1 → 2
    /// input[1] == 'E' breaks and returns 2
    fn _calc_decode_length(input: []const u8) !usize {
        // If fewer than 4 chars, it just assumes 3 bytes (smallest non-padded decode).
        if (input.len < 0x4) {
            return 0x3;
        }
        // Otherwise:
        // Finds how many full 4-char groups exist `(divFloor)`.
        const n_groups = try std.math.divFloor(usize, input.len, 4);
        // Starts with `n_groups * 4` as a working length.
        var multi_groups = n_groups * 4;
        var i = input.len - 1;
        // Walks backwards over the string, checking for padding '='. (Each `=` means one less decoded byte.)
        //(Base64 padding can be 1 or 2 = at the end.)
        while (i > 0) : (i -= 1) {
            if (input[i] == '=') {
                multi_groups -= 1;
            } else {
                break;
            }
        }

        return multi_groups;
    }

    pub fn encode(self: Base64, allocator: std.mem.Allocator, input: []const u8) ![]u8 {
        // If input is empty, return empty string.
        if (input.len == 0) {
            return "";
        }
        // Calculates how long the encoded output should be based on the input.
        const n_out = try _calc_encode_length(input);
        // allocates a buffer big enough to hold it.
        var out = try allocator.alloc(u8, n_out);
        // buf is a small buffer of up to 3 bytes (what we’ll encode).
        var buf = [3]u8{ 0, 0, 0 };
        // count tracks how many bytes are in `buf`.
        var count: u8 = 0;
        // iout is the current index in the output.
        var iout: usize = 0;

        // for (input, 0..) |_, i| {
        for (input) |ch| {
            buf[count] = ch; //input[i];
            count += 1;
            //lets take an example: kay
            //buf[0] = 0b01001011   (K)
            //buf[1] = 0b01100001   (a)
            //buf[2] = 0b01111001   (y)
            if (count == 3) {
                // Group 1 (first 6 bits
                // `buf[0] >> 2`
                // buf[0] has 8 bits.
                // Shifting right by 2 drops the last 2 bits, leaving the top 6.
                // `0b01001011 >> 2` = `0b00010010`
                //      →↑                 |↑↑ moves it further left by 2
                // this gives the first 6-bit value.
                // ____________
                // Group1: 0b00010010
                out[iout] = self._char_at(buf[0] >> 2);
                // Group 2 (crosses buf[0] and buf[1])
                // buf[0] & 3 keeps the last 2 bits of buf[0].
                // mask `0b01001011 & 0b00000011` → `0b00000011`.
                //   0b01001011
                // & 0b00000011
                // ____________
                // = 0b00000011
                // why 0x3? because `0x3 = 00000011` → keep 2 bits (for when we only want buf[0]’s 2 lowest bits).
                // `<< 4` moves those 2 bits into the top of a 6-bit group.
                // `0b00000011 << 4` = `0b00110000`
                //     |↑↑|←|←             |↑↑ moves it to the start of the 6bit group
                // buf[1] >> 4 takes the top 4 bits of buf[1].
                // `0b01100001 >> 4` = `0b00000110`
                //     →|→|↑↑|             |↑↑↑↑ moves it further left by 4
                // Adding them combines to form the next 6-bit chunk.
                //         0b00110000
                //       + 0b00000110
                //       ____________
                // Group2: 0b00110110
                out[iout + 1] = self._char_at(((buf[0] & 0x3) << 4) + (buf[1] >> 4));
                // Group 3 (crosses buf[1] and buf[2])
                // buf[1] & 15 keeps the last 4 bits (15 = 0b00001111).
                // mask `0b01100001 & 0b00001111` → `0b00000001`.
                //   0b01100001
                // & 0b00001111
                // ____________
                // = 0b00000001
                // why 0xF? because `0xF = 00001111` → keep 4 bits.
                // `<< 2` shifts them into the top of a 6-bit group.
                // `0b00000001 << 2` = `0b00000100`
                //         ↑|←                 |↑ moves it to the start of the 6bit group
                // buf[2] >> 6 keeps the top 2 bits of buf[2].
                // `0b01111001 >> 6` = 0b00000001
                //     →|→|↑↑|                 |↑
                // Together that’s 4 bits from buf[1] + 2 bits from buf[2].
                //         0b00000100
                //       + 0b00000001
                //        ____________
                // Group3: 0b00000101
                out[iout + 2] = self._char_at(((buf[1] & 0xF) << 2) + (buf[2] >> 6));
                // Group 4 (last 6 bits of buf[2])
                // 0x3f = binary 0b00111111 = 63.
                // `buf[2] & 0x3F` keeps the last 6 bits of buf[2].
                // mask `0b01111001 & 0b00111111` → `0b00111001`.
                //  0b01111001
                // & 0b00111111
                // ____________
                // = 0b00111001
                // Why 0x3F? because `0x3F = 00111111` → keep 6 bits (max base64 chunk).
                // This keeps the last 6 bits of buf[2].
                // ____________
                // Group4: 0b00111001
                out[iout + 3] = self._char_at(buf[2] & 0x3F);
                iout += 4;
                count = 0;

                // results = 0b00010010 0b00110110 0b00000101 0b00111001
            }
        }
        // Lets take an example of S
        // buf[0] = 0b01010011  (S)
        if (count == 1) {
            // Group 1 (first 6 bits)
            // `buf[0] >> 2`
            // buf[0] has 8 bits.
            // Shifting right by 2 drops the last 2 bits, leaving the top 6.
            // `0b01010011 >> 2 = 0b00010100`
            //      →↑                |↑↑ moves it further left by 2
            // this gives the first 6-bit value.
            // ____________
            // Group1: 0b00010100
            out[iout] = self._char_at(buf[0] >> 2);
            // Group 2 (masks the last 2 bits of buf[0] and moves the bits to the start of the 6bit group)
            // buf[0] & 0x3 keeps the last 2 bits of buf[0].
            // mask `0b01010011 & 0b00000011` → `0b00000011`.
            //   0b01010011
            // & 0b00000011
            // ____________
            // = 0b00000011
            // `<< 4 moves those 2 bits into the top of a 6-bit group.`
            // `0b00000011 << 4` = `0b00110000`
            //     |↑↑|←|←             |↑↑ moves it to the start of the 6bit group
            // This mask forms the next 6-bit chunk.
            // ____________
            // Group2: 0b00110000
            out[iout + 1] = self._char_at((buf[0] & 0x3) << 4);
            // Group3: (padds the next 6bit group since we have no bits to encode)
            // ____________
            // Group3: =
            out[iout + 2] = '=';
            // Group4: (padds the last 6bit group since we have no bits to encode)
            // ____________
            // Group4: =
            out[iout + 3] = '=';

            // results = 0b00010100 0b00110000 = =
        }

        // Lets take an example of Su
        // buf[0] = 0b01010011  (S)
        // buf[1] = 0b01110101  (u)
        if (count == 2) {
            // Group 1 (first 6 bits)
            // Shifting right by 2 drops the last 2 bits, leaving the top 6.
            // `0b01010011 >> 2 = 0b00010100`
            //      →↑                |↑↑ moves it further left by 2
            // this gives the first 6-bit value.
            // ____________
            // Group1: 0b00010100
            out[iout] = self._char_at(buf[0] >> 2);
            // Group 2 (crosses buf[0] and buf[1])
            // buf[0] & 0x3 keeps the last 2 bits of buf[0].
            // mask `0b01010011 & 0b00000011` → `0b00000011`.
            //   0b01010011
            // & 0b00000011
            // ____________
            // = 0b00000011
            // `<< 4 moves those 2 bits into the top of a 6-bit group.`
            // `0b00000011 << 4` = `0b00110000`
            //     |↑↑|←|←             |↑↑ moves it to the start of the 6bit group
            //
            // `buf[1] >> 4` takes the top 4 bits of buf[1].
            // `0b01110101 >> 4 = 0b00000111`
            //     →|→|↑↑|             |↑↑↑↑ moves it further left by 4
            // Adding them combines to form the next 6-bit chunk.
            //         0b00110000
            //       + 0b00000111
            //       ____________
            // Group2: 0b00110111
            out[iout + 1] = self._char_at(((buf[0] & 0x3) << 4) + (buf[1] >> 4));
            // Group 3 (masks the last 4 bits of buf[1] and moves the bits to the start of the 6bit group)
            // mask `0b01110101 & 0b00001111` → `0b00000101`.
            //   0b01110101
            // & 0b00001111
            // ____________
            // = 0b00000101
            // `<< 2` shifts them into the top of a 6-bit group.
            // `0b00000101 << 2 = 0b00010100`
            //        |↑|←            |↑↑↑ moves it further right by 2
            // This gives the next 6-bit value.
            // ____________
            // Group3: 0b00010100
            out[iout + 2] = self._char_at((buf[1] & 0xF) << 2);
            // Group4: (padds the last 6bit group since we have no bits to encode)
            // ____________
            // Group4: =
            out[iout + 3] = '=';
            iout += 4;

            // results = 0b00010100 0b00110111 0b00010100 =
        }

        return out;
    }

    pub fn decode(self: Base64, allocator: std.mem.Allocator, input: []const u8) ![]u8 {
        if (input.len == 0) {
            return "";
        }
        // computes how many bytes the decoded output will have accounting for any '=' padding at the end
        const n_out = try _calc_decode_length(input);
        // allocates a buffer big enough to hold it.
        var output = try allocator.alloc(u8, n_out);

        var count: u8 = 0;
        var iout: usize = 0;
        // We read 4 Base64 characters at a time into this buffer
        var buf = [4]u8{ 0, 0, 0, 0 };

        for (input) |ch| {
            buf[count] = self._char_at_index(ch);
            count += 1;

            // lets take an example of the b64 chars = U3Vu
            // buf = [20, 55, 21, 46]
            if (count == 4) {
                // buf[0] = 20
                // 0b00010100 << 2 = 0b01010000
                //       |↑|←            |↑ Shift left 2 to move into top of an 8-bit group
                // buf[1] = 55
                // 0b00110111 >> 4 = 0b00000011
                //     →|→|↑|            |↑↑↑↑ Take top 2 bits
                // Adding them combines to form the first 8-bit chunk.
                //         0b01010000
                //       + 0b00000011
                //       ____________
                // Char1:  0b01010011
                output[iout] = (buf[0] << 2) + (buf[1] >> 4);
                // buf[2] = 21 = 0b00010101
                if (buf[2] != 64) {
                    // buf[1] = 55
                    // 0b00110111 << 4 = 0b0011_0111_0000
                    //      ↑|←|←                 |↑ Shift left 4 to move into top of an 8-bit group
                    // this will result in an integer with 12 bit precision we therefore the cpu will only take the fixed width, typically 8 bits Specified in the buffer.
                    // buf[2] = 21
                    // 0b00010101 >> 2 = 0b00000101
                    //    →|↑|            |↑↑↑↑ Take top 2 bits
                    // Adding them combines to form the next 8-bit chunk.
                    // We need to add only the 8-bit overlapping region
                    // 0b0011_0111_0000 → 0b01110000
                    //         0b01110000
                    //       + 0b00000101
                    //       ____________
                    // Char2:  0b01110101
                    output[iout + 1] = (buf[1] << 4) + (buf[2] >> 2);
                }
                // buf[3] = 46
                if (buf[3] != 64) {
                    // buf[2] = 21
                    // 0b00010101 << 6 = 0b0000_0101_0100_0000
                    // this will result in an integer with 16 bit precision we therefore the cpu will only take the fixed width, typically 8 bits Specified in the buffer.
                    // Adding them combines to form the last 8-bit chunk.
                    // We need to add only the 8-bit overlapping region
                    // 0b0000_0101_0100_0000 → 0b01000000
                    //         0b01000000
                    //       + 0b00101110
                    //       ____________
                    // Char3:  0b01101110
                    output[iout + 2] = (buf[2] << 6) + buf[3];
                }

                iout += 3;
                count = 0;
                // results = 0b01010011 0b01110101 0b01101110 = S u n
            }
        }
        return output;
    }
};

test "char at 28 is c" {
    const base64 = Base64.init();
    try std.testing.expectEqual(base64._char_at(28), 'c');
}

test "our b64 vs std.b64" {
    var buffer: [0x400]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&buffer);
    const allocator = fba.allocator();

    const text = "Sun";

    // our b64 setup
    const base64 = Base64.init();
    // std.b64 setup
    const encoded_len = std.base64.standard.Encoder.calcSize(text.len);
    const encode_buffer = try allocator.alloc(u8, encoded_len);
    // encoding
    const std_encoded_text = std.base64.standard.Encoder.encode(encode_buffer, text);
    const encoded_text = try base64.encode(allocator, text);

    try std.testing.expectEqualStrings(std_encoded_text, encoded_text);
}
