//! Deflate (RFC 1951) compression: LZ77 with hash chains, then Huffman blocks, each block
//! stored, fixed or dynamic, whichever is smallest. The unit of work is a *segment*: a run of
//! bytes that may match back into the bytes before it (the history), so a long stream can be
//! cut into segments compressed on different threads, and joined with no loss in ratio
//! beyond a few bytes. Each non-final segment ends on a byte boundary.
//!
//! Nothing here allocates while compressing: the caller gives the output buffer
//! (`boundSize` bytes are always enough) and a `Scratch`, one per thread.

const std = @import("std");
const Allocator = std.mem.Allocator;
const huffman = @import("huffman.zig");

/// How hard to look for matches: speed against size.
pub const Level = enum {
    /// Stored blocks only (the data is copied).
    store,
    /// Greedy parsing, short chains.
    fast,
    /// Lazy parsing, medium chains.
    default,
    /// Lazy parsing, long chains.
    best,
};

const window = 32768;
const min_match = 4;
const max_match = 258;
const hash_bits = 15;
const no_pos: u32 = 0xffff_ffff;
/// Symbols per block: the Huffman tables are rebuilt after this many.
const block_tokens = 1 << 15;
const max_stored = 65535;

const Params = struct { lazy: bool, chain: u16, nice: u16, max_lazy: u16, skip_shift: u5 };

fn paramsOf(level: Level) Params {
    return switch (level) {
        .store => unreachable,
        .fast => .{ .lazy = false, .chain = 6, .nice = 32, .max_lazy = 0, .skip_shift = 4 },
        .default => .{ .lazy = true, .chain = 16, .nice = 64, .max_lazy = 16, .skip_shift = 6 },
        .best => .{ .lazy = true, .chain = 600, .nice = max_match, .max_lazy = max_match, .skip_shift = 31 },
    };
}

/// Per-thread working memory of the compressor. Allocate once, reuse for every segment.
pub const Scratch = struct {
    head: [1 << hash_bits]u32,
    prev: [window]u32,
    tokens: [block_tokens]u32,
    lit_freq: [286]u32,
    dist_freq: [30]u32,

    pub fn create(gpa: Allocator) Allocator.Error!*Scratch {
        return gpa.create(Scratch);
    }

    pub fn destroy(s: *Scratch, gpa: Allocator) void {
        gpa.destroy(s);
    }
};

/// Bytes of output that compressing `len` bytes can never exceed (any level, any content,
/// including the zlib header and trailer the caller adds around the segments).
pub fn boundSize(len: usize) usize {
    return len + (len >> 10) + 128;
}

// --- Tables of the format.

const len_base = [29]u16{ 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
const len_extra = [29]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
const dist_base = [30]u16{ 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
const dist_extra = [30]u8{ 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };

/// Length code (0 to 28) of each length 3 to 258, indexed by length.
const len_code: [max_match + 1]u8 = blk: {
    var t: [max_match + 1]u8 = @splat(0);
    for (0..29) |c| {
        const count = @as(usize, 1) << @intCast(len_extra[c]);
        for (len_base[c]..@min(len_base[c] + count, max_match + 1)) |l| t[l] = @intCast(c);
    }
    t[max_match] = 28; // 258 has a code of its own
    break :blk t;
};

/// Distance code of a distance: `dist_code_low[d - 1]` up to 256, then
/// `dist_code_high[(d - 1) >> 7]`.
const dist_codes = blk: {
    @setEvalBranchQuota(100_000);
    var low: [256]u8 = @splat(0);
    var high: [256]u8 = @splat(0);
    for (0..30) |c| {
        const count = @as(usize, 1) << @intCast(dist_extra[c]);
        for (dist_base[c]..dist_base[c] + count) |d| {
            if (d <= 256) low[d - 1] = @intCast(c) else if (d <= window) high[(d - 1) >> 7] = @intCast(c);
        }
    }
    break :blk .{ .low = low, .high = high };
};

inline fn distCode(dist: u32) u8 {
    return if (dist <= 256) dist_codes.low[dist - 1] else dist_codes.high[(dist - 1) >> 7];
}

const fixed_lit_lens: [288]u8 = blk: {
    var t: [288]u8 = undefined;
    for (&t, 0..) |*l, s| l.* = if (s < 144) 8 else if (s < 256) 9 else if (s < 280) 7 else 8;
    break :blk t;
};

const fixed_lit_codes: [288]u16 = blk: {
    @setEvalBranchQuota(10_000);
    var c: [288]u16 = undefined;
    huffman.codes(&fixed_lit_lens, &c);
    for (&c, fixed_lit_lens) |*v, l| v.* = huffman.reversed(v.*, l);
    break :blk c;
};

const fixed_dist_codes: [30]u16 = blk: {
    var c: [30]u16 = undefined;
    for (&c, 0..) |*v, s| v.* = huffman.reversed(@intCast(s), 5);
    break :blk c;
};

/// The order in which the lengths of the code-length code are sent.
const cl_order = [19]u8{ 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };

// --- Bits out.

const BitWriter = struct {
    out: []u8,
    len: usize = 0,
    acc: u64 = 0,
    n: u8 = 0,

    /// Appends the low `bits` (at most 32) bits of `value`, least significant first.
    inline fn put(w: *BitWriter, value: u32, bits: u8) void {
        w.acc |= @as(u64, value) << @intCast(w.n);
        w.n += bits;
        if (w.n >= 32) {
            std.mem.writeInt(u32, w.out[w.len..][0..4], @truncate(w.acc), .little);
            w.len += 4;
            w.acc >>= 32;
            w.n -= 32;
        }
    }

    /// Pads with zero bits to a byte boundary and writes what is held.
    fn alignToByte(w: *BitWriter) void {
        while (w.n > 0) {
            w.out[w.len] = @truncate(w.acc);
            w.len += 1;
            w.acc >>= 8;
            w.n -|= 8;
        }
        w.acc = 0;
    }

    fn bytes(w: *BitWriter, data: []const u8) void {
        std.debug.assert(w.n == 0);
        @memcpy(w.out[w.len..][0..data.len], data);
        w.len += data.len;
    }
};

// --- The compressor.

/// Compresses `data[start..]` as raw deflate into `out` (at least `boundSize(data.len - start)`
/// bytes) and returns the bytes written. `data[0..start]` is history the output may refer to
/// (the last 32 KiB of it count), and the decoder must have produced it from earlier segments
/// of the same stream. With `last` false the output ends on a byte boundary and the stream
/// goes on with another segment; with `last` true it ends with the final block.
pub fn compress(s: *Scratch, level: Level, out: []u8, data: []const u8, start: usize, last: bool) usize {
    std.debug.assert(start <= data.len and data.len < no_pos);
    std.debug.assert(out.len >= boundSize(data.len - start));
    var w: BitWriter = .{ .out = out };
    if (level == .store) {
        storedBlocks(&w, data[start..], last);
    } else {
        var enc: Encoder = .{ .s = s, .w = &w, .data = data, .params = paramsOf(level) };
        enc.run(start, last);
    }
    if (!last) {
        // A sync flush: an empty stored block puts the stream on a byte boundary.
        w.put(0, 3);
        w.alignToByte();
        w.bytes(&.{ 0, 0, 0xff, 0xff });
    } else {
        w.alignToByte();
    }
    return w.len;
}

/// Stored blocks for all of `data`, the last of them final when `last`.
fn storedBlocks(w: *BitWriter, data: []const u8, last: bool) void {
    var rest = data;
    while (true) {
        const n: usize = @min(rest.len, max_stored);
        const final = last and n == rest.len;
        w.put(@intFromBool(final), 3);
        w.alignToByte();
        var header: [4]u8 = undefined;
        std.mem.writeInt(u16, header[0..2], @intCast(n), .little);
        std.mem.writeInt(u16, header[2..4], @intCast(~n & 0xffff), .little);
        w.bytes(&header);
        w.bytes(rest[0..n]);
        rest = rest[n..];
        if (rest.len == 0) break;
    }
}

const Match = struct { len: u32, dist: u32 };

const Encoder = struct {
    s: *Scratch,
    w: *BitWriter,
    data: []const u8,
    params: Params,
    tokens: usize = 0,
    block_start: usize = 0,

    inline fn hashAt(e: *const Encoder, pos: usize) u32 {
        const v = std.mem.readInt(u32, e.data[pos..][0..4], .little);
        return (v *% 0x9E3779B1) >> (32 - hash_bits);
    }

    /// Makes `pos` findable (needs 4 bytes from it).
    inline fn insert(e: *Encoder, pos: usize) void {
        const h = e.hashAt(pos);
        e.s.prev[pos & (window - 1)] = e.s.head[h];
        e.s.head[h] = @intCast(pos);
    }

    /// Inserts `pos` if 4 bytes remain from it.
    inline fn insertChecked(e: *Encoder, pos: usize) void {
        if (pos + 4 <= e.data.len) e.insert(pos);
    }

    /// The longest earlier match of the bytes at `pos` longer than `beat`, if any.
    fn longest(e: *const Encoder, pos: usize, beat: u32) Match {
        const data = e.data;
        const max_len: u32 = @intCast(@min(max_match, data.len - pos));
        var best: Match = .{ .len = beat, .dist = 0 };
        if (max_len <= beat) return .{ .len = 0, .dist = 0 };
        const lowest: usize = pos -| window;
        var cand = e.s.head[e.hashAt(pos)];
        var steps = e.params.chain;
        const first = std.mem.readInt(u32, data[pos..][0..4], .little);
        while (cand != no_pos and cand >= lowest and steps > 0) : (steps -= 1) {
            const c: usize = cand;
            // The byte that would make this candidate longer, then the first four.
            if (data[c + best.len] == data[pos + best.len] and std.mem.readInt(u32, data[c..][0..4], .little) == first) {
                const l = matchLength(data, c, pos, max_len);
                if (l > best.len) {
                    best = .{ .len = l, .dist = @intCast(pos - c) };
                    if (l >= e.params.nice or l == max_len) break;
                }
            }
            cand = e.s.prev[c & (window - 1)];
        }
        return if (best.dist == 0) .{ .len = 0, .dist = 0 } else best;
    }

    inline fn literal(e: *Encoder, byte: u8) void {
        e.s.tokens[e.tokens] = byte;
        e.tokens += 1;
        e.s.lit_freq[byte] += 1;
    }

    inline fn match(e: *Encoder, m: Match) void {
        e.s.tokens[e.tokens] = 0x8000_0000 | (m.len - 3) << 16 | (m.dist - 1);
        e.tokens += 1;
        e.s.lit_freq[@as(usize, 257) + len_code[m.len]] += 1;
        e.s.dist_freq[distCode(m.dist)] += 1;
    }

    /// After a long run of positions with no match, data is unlikely to repeat (noise, grain):
    /// the next `count` bytes go out as literals unsearched and unindexed.
    inline fn skipLiterals(e: *Encoder, pos: usize, count: u32) usize {
        if (count == 0) return pos;
        const room = block_tokens - e.tokens;
        const n: usize = @min(count, room, e.data.len - pos);
        for (e.data[pos..][0..n]) |byte| e.literal(byte);
        return pos + n;
    }

    /// Ends the block if it is full; `pos` is where the next one would begin.
    inline fn maybeFlush(e: *Encoder, pos: usize) void {
        if (e.tokens == block_tokens) {
            e.flush(pos, false);
            e.block_start = pos;
        }
    }

    fn run(e: *Encoder, start: usize, last: bool) void {
        const n = e.data.len;
        @memset(&e.s.head, no_pos);
        @memset(&e.s.lit_freq, 0);
        @memset(&e.s.dist_freq, 0);
        e.block_start = start;
        // The history: what a match may point into.
        var p = start -| window;
        while (p < start) : (p += 1) e.insertChecked(p);

        var pos = start;
        if (e.params.lazy) {
            pos = e.parseLazy(pos);
        } else {
            pos = e.parseGreedy(pos);
        }
        std.debug.assert(pos == n);
        // The last block of the segment (also when the segment is empty).
        e.flush(n, last);
    }

    fn parseGreedy(e: *Encoder, start: usize) usize {
        const data = e.data;
        const n = data.len;
        var pos = start;
        var misses: u32 = 0;
        while (pos < n) {
            var m: Match = .{ .len = 0, .dist = 0 };
            if (pos + 4 <= n) {
                m = e.longest(pos, min_match - 1);
                e.insert(pos);
            }
            if (m.len >= min_match) {
                misses = 0;
                e.match(m);
                const end = pos + m.len;
                pos += 1;
                // A long match is not worth indexing in full: skip the inside of the longest.
                if (m.len > e.params.nice / 2) {
                    pos = end;
                    e.insertChecked(end - 1);
                } else {
                    while (pos < end) : (pos += 1) e.insertChecked(pos);
                }
            } else {
                e.literal(data[pos]);
                pos += 1;
                misses += 1;
                pos = e.skipLiterals(pos, misses >> e.params.skip_shift);
            }
            e.maybeFlush(pos);
        }
        return pos;
    }

    fn parseLazy(e: *Encoder, start: usize) usize {
        const data = e.data;
        const n = data.len;
        const params = e.params;
        var pos = start;
        var misses: u32 = 0;
        var cur: Match = if (pos + 4 <= n) e.longest(pos, min_match - 1) else .{ .len = 0, .dist = 0 };
        while (pos < n) {
            e.insertChecked(pos);
            if (cur.len >= min_match) {
                if (cur.len < params.max_lazy and pos + 1 + 4 <= n) {
                    // Would starting one byte later give a longer match?
                    const next = e.longest(pos + 1, cur.len);
                    if (next.len > cur.len) {
                        e.literal(data[pos]);
                        pos += 1;
                        cur = next;
                        e.maybeFlush(pos);
                        continue;
                    }
                }
                misses = 0;
                e.match(cur);
                const end = pos + cur.len;
                pos += 1;
                if (cur.len > params.nice / 2) {
                    pos = end;
                    e.insertChecked(end - 1);
                } else {
                    while (pos < end) : (pos += 1) e.insertChecked(pos);
                }
            } else {
                e.literal(data[pos]);
                pos += 1;
                misses += 1;
                pos = e.skipLiterals(pos, misses >> params.skip_shift);
            }
            e.maybeFlush(pos);
            cur = if (pos + 4 <= n) e.longest(pos, min_match - 1) else .{ .len = 0, .dist = 0 };
        }
        return pos;
    }

    // --- Blocks.

    /// Writes the pending tokens (covering `data[block_start..end]`) as the smallest of a
    /// stored, a fixed and a dynamic block, and clears the tallies.
    fn flush(e: *Encoder, end: usize, final: bool) void {
        const s = e.s;
        defer {
            e.tokens = 0;
            @memset(&s.lit_freq, 0);
            @memset(&s.dist_freq, 0);
        }
        const raw = e.data[e.block_start..end];
        if (e.tokens == 0 and raw.len == 0 and !final) return;
        s.lit_freq[256] = 1;

        // What each kind of block would cost, in bits.
        var extra_bits: u64 = 0;
        for (0..29) |c| extra_bits += @as(u64, s.lit_freq[257 + c]) * len_extra[c];
        for (0..30) |c| extra_bits += @as(u64, s.dist_freq[c]) * dist_extra[c];
        var fixed_bits: u64 = 3 + extra_bits;
        for (s.lit_freq, 0..) |f, sym| fixed_bits += @as(u64, f) * fixed_lit_lens[sym];
        for (s.dist_freq) |f| fixed_bits += @as(u64, f) * 5;

        var dyn: Dynamic = undefined;
        dyn.build(s);
        const dynamic_bits = 3 + dyn.header_bits + dyn.body_bits + extra_bits;
        const stored_blocks: u64 = @max(1, (raw.len + max_stored - 1) / max_stored);
        const stored_bits: u64 = (@as(u64, raw.len) + 5 * stored_blocks) * 8 + 7;

        const w = e.w;
        if (stored_bits < dynamic_bits and stored_bits < fixed_bits) {
            storedBlocks(w, raw, final);
        } else if (fixed_bits <= dynamic_bits) {
            w.put(@as(u32, @intFromBool(final)) | 1 << 1, 3);
            e.emit(&fixed_lit_codes, &fixed_lit_lens, &fixed_dist_codes, &@as([30]u8, @splat(5)));
        } else {
            w.put(@as(u32, @intFromBool(final)) | 2 << 1, 3);
            dyn.writeHeader(w);
            e.emit(&dyn.lit_codes, &dyn.lit_lens, &dyn.dist_codes, &dyn.dist_lens);
        }
    }

    /// The tokens, then the end-of-block code, with the given codes (already reversed).
    fn emit(e: *Encoder, lit_codes: []const u16, lit_lens: []const u8, dist_codes_: []const u16, dist_lens: []const u8) void {
        const w = e.w;
        for (e.s.tokens[0..e.tokens]) |t| {
            if (t & 0x8000_0000 == 0) {
                w.put(lit_codes[t], lit_lens[t]);
            } else {
                const len: u32 = ((t >> 16) & 0xff) + 3;
                const dist: u32 = (t & 0xffff) + 1;
                const lc = len_code[len];
                const sym = 257 + @as(usize, lc);
                const ll: u8 = lit_lens[sym];
                const le: u8 = len_extra[lc];
                w.put(@as(u32, lit_codes[sym]) | (len - len_base[lc]) << @intCast(ll), ll + le);
                const dc = distCode(dist);
                const dl: u8 = dist_lens[dc];
                const de: u8 = dist_extra[dc];
                w.put(@as(u32, dist_codes_[dc]) | (dist - dist_base[dc]) << @intCast(dl), dl + de);
            }
        }
        w.put(lit_codes[256], lit_lens[256]);
    }
};

inline fn matchLength(data: []const u8, a: usize, b: usize, max_len: u32) u32 {
    var l: usize = 0;
    while (l + 8 <= max_len) : (l += 8) {
        const x = std.mem.readInt(u64, data[a + l ..][0..8], .little) ^ std.mem.readInt(u64, data[b + l ..][0..8], .little);
        if (x != 0) return @intCast(l + (@ctz(x) >> 3));
    }
    while (l < max_len and data[a + l] == data[b + l]) l += 1;
    return @intCast(l);
}

/// A dynamic block's tables: lengths and codes of both alphabets, the code-length code and the
/// run-length coded list of lengths that goes in the header.
const Dynamic = struct {
    lit_lens: [286]u8,
    dist_lens: [30]u8,
    lit_codes: [286]u16,
    dist_codes: [30]u16,
    hlit: u32,
    hdist: u32,
    hclen: u32,
    /// The code lengths of both alphabets in run-length form: a code-length symbol (0 to 18)
    /// and its extra bits.
    cl_syms: [286 + 30]u8,
    cl_extra: [286 + 30]u8,
    cl_count: usize,
    cl_lens: [19]u8,
    cl_codes: [19]u16,
    header_bits: u64,
    body_bits: u64,

    /// Gives a code of at least two symbols: deflate decoders reject an incomplete code.
    fn ensureTwo(freq: []u32) void {
        var used: usize = 0;
        for (freq) |f| used += @intFromBool(f != 0);
        var k: usize = 0;
        while (used < 2) : (k += 1) {
            if (freq[k] == 0) {
                freq[k] = 1;
                used += 1;
            }
        }
    }

    fn build(d: *Dynamic, s: *Scratch) void {
        // The tallies are not needed again after this block: fix them in place.
        var dist_freq = s.dist_freq;
        ensureTwo(s.lit_freq[0..286]);
        ensureTwo(&dist_freq);
        huffman.lengths(s.lit_freq[0..286], 15, &d.lit_lens);
        huffman.lengths(&dist_freq, 15, &d.dist_lens);
        huffman.codes(&d.lit_lens, &d.lit_codes);
        huffman.codes(&d.dist_lens, &d.dist_codes);
        for (&d.lit_codes, d.lit_lens) |*c, l| c.* = huffman.reversed(c.*, l);
        for (&d.dist_codes, d.dist_lens) |*c, l| c.* = huffman.reversed(c.*, l);

        d.hlit = 286;
        while (d.hlit > 257 and d.lit_lens[d.hlit - 1] == 0) d.hlit -= 1;
        d.hdist = 30;
        while (d.hdist > 1 and d.dist_lens[d.hdist - 1] == 0) d.hdist -= 1;

        // Run-length coding of the lengths, runs allowed across the two alphabets.
        var all: [286 + 30]u8 = undefined;
        @memcpy(all[0..d.hlit], d.lit_lens[0..d.hlit]);
        @memcpy(all[d.hlit..][0..d.hdist], d.dist_lens[0..d.hdist]);
        const total = d.hlit + d.hdist;
        var cl_freq: [19]u32 = @splat(0);
        var n: usize = 0;
        var i: usize = 0;
        while (i < total) {
            const v = all[i];
            var run: usize = 1;
            while (i + run < total and all[i + run] == v) run += 1;
            i += run;
            if (v == 0) {
                while (run >= 11) {
                    const r = @min(run, 138);
                    d.cl_syms[n] = 18;
                    d.cl_extra[n] = @intCast(r - 11);
                    n += 1;
                    cl_freq[18] += 1;
                    run -= r;
                }
                if (run >= 3) {
                    d.cl_syms[n] = 17;
                    d.cl_extra[n] = @intCast(run - 3);
                    n += 1;
                    cl_freq[17] += 1;
                    run = 0;
                }
            } else {
                d.cl_syms[n] = v;
                n += 1;
                cl_freq[v] += 1;
                run -= 1;
                while (run >= 3) {
                    const r = @min(run, 6);
                    d.cl_syms[n] = 16;
                    d.cl_extra[n] = @intCast(r - 3);
                    n += 1;
                    cl_freq[16] += 1;
                    run -= r;
                }
            }
            while (run > 0) : (run -= 1) {
                d.cl_syms[n] = v;
                n += 1;
                cl_freq[v] += 1;
            }
        }
        d.cl_count = n;
        ensureTwo(&cl_freq);
        huffman.lengths(&cl_freq, 7, &d.cl_lens);
        huffman.codes(&d.cl_lens, &d.cl_codes);
        for (&d.cl_codes, d.cl_lens) |*c, l| c.* = huffman.reversed(c.*, l);
        d.hclen = 19;
        while (d.hclen > 4 and d.cl_lens[cl_order[d.hclen - 1]] == 0) d.hclen -= 1;

        // Sizes, in bits.
        var header: u64 = 5 + 5 + 4 + 3 * @as(u64, d.hclen);
        for (d.cl_syms[0..n]) |sym| {
            header += d.cl_lens[sym] + @as(u64, switch (sym) {
                16 => 2,
                17 => 3,
                18 => 7,
                else => 0,
            });
        }
        d.header_bits = header;
        var body: u64 = 0;
        for (s.lit_freq[0..286], d.lit_lens) |f, l| body += @as(u64, f) * l;
        // The distance tally is the real one (`ensureTwo` worked on a copy); the literal tally
        // may hold one invented symbol, a few bits too many in this estimate, never in the output.
        for (s.dist_freq, d.dist_lens) |f, l| body += @as(u64, f) * l;
        d.body_bits = body;
    }

    fn writeHeader(d: *const Dynamic, w: *BitWriter) void {
        w.put(d.hlit - 257, 5);
        w.put(d.hdist - 1, 5);
        w.put(d.hclen - 4, 4);
        for (0..d.hclen) |k| w.put(d.cl_lens[cl_order[k]], 3);
        for (d.cl_syms[0..d.cl_count], d.cl_extra[0..d.cl_count]) |sym, extra| {
            w.put(d.cl_codes[sym], d.cl_lens[sym]);
            switch (sym) {
                16 => w.put(extra, 2),
                17 => w.put(extra, 3),
                18 => w.put(extra, 7),
                else => {},
            }
        }
    }
};

// --- zlib wrapper (RFC 1950).

/// The two bytes that open a zlib stream (32 KiB window, no preset dictionary).
pub fn zlibHeader(level: Level) [2]u8 {
    return switch (level) {
        .store, .fast => .{ 0x78, 0x01 },
        .default => .{ 0x78, 0x9c },
        .best => .{ 0x78, 0xda },
    };
}

/// The Adler-32 of two joined runs of bytes, from the checksums of the runs and the length
/// of the second.
pub fn adlerCombine(a: u32, b: u32, len_b: usize) u32 {
    const base: u32 = 65521;
    const rem: u32 = @intCast(len_b % base);
    var sum1: u32 = a & 0xffff;
    var sum2: u32 = (rem * sum1) % base;
    sum1 += (b & 0xffff) + base - 1;
    sum2 += (a >> 16) + (b >> 16) + base - rem;
    if (sum1 >= base) sum1 -= base;
    if (sum1 >= base) sum1 -= base;
    if (sum2 >= base << 1) sum2 -= base << 1;
    if (sum2 >= base) sum2 -= base;
    return sum1 | sum2 << 16;
}

/// All of `data` as one zlib stream, into a new buffer the caller frees with `gpa`.
pub fn zlibCompress(gpa: Allocator, level: Level, data: []const u8) Allocator.Error![]u8 {
    const s = try Scratch.create(gpa);
    defer s.destroy(gpa);
    const buf = try gpa.alloc(u8, boundSize(data.len) + 6);
    errdefer gpa.free(buf);
    buf[0..2].* = zlibHeader(level);
    const n = compress(s, level, buf[2..], data, 0, true);
    std.mem.writeInt(u32, buf[2 + n ..][0..4], std.hash.Adler32.hash(data), .big);
    return gpa.realloc(buf, 2 + n + 4);
}

const testing = std.testing;
const flate = std.compress.flate;

/// Decompresses a zlib stream with the standard library: the reference the tests compare to.
fn inflate(gpa: Allocator, stream: []const u8) ![]u8 {
    var in: std.Io.Reader = .fixed(stream);
    var dec: flate.Decompress = .init(&in, .zlib, &.{});
    return dec.reader.allocRemaining(gpa, .unlimited);
}

fn expectRoundTrip(level: Level, data: []const u8) !void {
    const z = try zlibCompress(testing.allocator, level, data);
    defer testing.allocator.free(z);
    try testing.expect(z.len <= boundSize(data.len) + 6);
    const back = try inflate(testing.allocator, z);
    defer testing.allocator.free(back);
    try testing.expectEqualSlices(u8, data, back);
}

const all_levels = [_]Level{ .store, .fast, .default, .best };

test "edge sizes round trip at every level" {
    var prng = std.Random.DefaultPrng.init(7);
    var buf: [300]u8 = undefined;
    prng.random().bytes(&buf);
    for (all_levels) |level| {
        for ([_]usize{ 0, 1, 2, 3, 4, 5, 17, 258, 259, 300 }) |n| try expectRoundTrip(level, buf[0..n]);
    }
}

test "text, runs and noise round trip and compress as they should" {
    const gpa = testing.allocator;
    const sentence = "It was the best of times, it was the worst of times, it was the age of wisdom. ";
    const text = try gpa.alloc(u8, sentence.len * 400);
    defer gpa.free(text);
    for (0..400) |k| @memcpy(text[k * sentence.len ..][0..sentence.len], sentence);
    const zeros = try gpa.alloc(u8, 200_000);
    defer gpa.free(zeros);
    @memset(zeros, 0);
    const noise = try gpa.alloc(u8, 150_000);
    defer gpa.free(noise);
    var prng = std.Random.DefaultPrng.init(3);
    prng.random().bytes(noise);

    for (all_levels) |level| {
        try expectRoundTrip(level, text);
        try expectRoundTrip(level, zeros);
        try expectRoundTrip(level, noise);
        if (level == .store) continue;
        const zt = try zlibCompress(gpa, level, text);
        defer gpa.free(zt);
        try testing.expect(zt.len < text.len / 20);
        const zz = try zlibCompress(gpa, level, zeros);
        defer gpa.free(zz);
        try testing.expect(zz.len < 1000);
        // Noise is stored: the cost is the framing only.
        const zn = try zlibCompress(gpa, level, noise);
        defer gpa.free(zn);
        try testing.expect(zn.len <= noise.len + 6 + 5 * 8);
    }
}

test "a larger skewed input uses dynamic blocks and many blocks" {
    const gpa = testing.allocator;
    const n = 600_000;
    const data = try gpa.alloc(u8, n);
    defer gpa.free(data);
    var prng = std.Random.DefaultPrng.init(11);
    const rand = prng.random();
    for (data, 0..) |*b, k| {
        // A smooth ramp with some grain, like a filtered photograph.
        b.* = @intCast(@as(u32, @truncate(k / 7)) % 40 + rand.uintLessThan(u8, 4));
    }
    for (all_levels[1..]) |level| {
        try expectRoundTrip(level, data);
        const z = try zlibCompress(gpa, level, data);
        defer gpa.free(z);
        try testing.expect(z.len < n / 2);
    }
}

test "segments join into one valid stream" {
    const gpa = testing.allocator;
    const n = 400_000;
    const data = try gpa.alloc(u8, n);
    defer gpa.free(data);
    var prng = std.Random.DefaultPrng.init(5);
    const rand = prng.random();
    for (data, 0..) |*b, k| b.* = @intCast((k / 3 + rand.uintLessThan(usize, 3)) & 0xff);

    const s = try Scratch.create(gpa);
    defer s.destroy(gpa);
    for (all_levels) |level| {
        const out = try gpa.alloc(u8, boundSize(n) + 64);
        defer gpa.free(out);
        out[0..2].* = zlibHeader(level);
        var len: usize = 2;
        var start: usize = 0;
        // Uneven segments, one empty, each matching into everything before it.
        for ([_]usize{ 100_000, 0, 1, 99_999, 200_000 }, 0..) |size, k| {
            const end = start + size;
            len += compress(s, level, out[len..], data[0..end], start, k == 4);
            start = end;
        }
        try testing.expectEqual(n, start);
        std.mem.writeInt(u32, out[len..][0..4], std.hash.Adler32.hash(data), .big);
        len += 4;
        const back = try inflate(gpa, out[0..len]);
        defer gpa.free(back);
        try testing.expectEqualSlices(u8, data, back);
    }
}

test "adlerCombine" {
    var prng = std.Random.DefaultPrng.init(2);
    var buf: [20_000]u8 = undefined;
    prng.random().bytes(&buf);
    for ([_]usize{ 0, 1, 77, 5552, 5553, 19_999, 20_000 }) |cut| {
        const a = std.hash.Adler32.hash(buf[0..cut]);
        const b = std.hash.Adler32.hash(buf[cut..]);
        try testing.expectEqual(std.hash.Adler32.hash(&buf), adlerCombine(a, b, buf.len - cut));
    }
}

test "length and distance code tables" {
    // Every length and distance maps to a code whose range holds it.
    for (3..max_match + 1) |l| {
        const c = len_code[l];
        try testing.expect(l >= len_base[c] and l < len_base[c] + (@as(usize, 1) << @intCast(len_extra[c])) or (l == 258 and c == 28));
    }
    for (1..window + 1) |d| {
        const c = distCode(@intCast(d));
        try testing.expect(d >= dist_base[c] and d < dist_base[c] + (@as(usize, 1) << @intCast(dist_extra[c])));
    }
}

/// Data with matches in it, built from the bytes read as a small program: below 128 a literal
/// byte, above a copy of `(b & 63) + 3` bytes from the distance given by the next byte (times
/// the byte after, for far ones).
fn fuzzData(gpa: Allocator, bytes: []const u8) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        const b = bytes[i];
        if (b < 128 or out.items.len == 0 or i + 2 >= bytes.len) {
            try out.append(gpa, b);
            continue;
        }
        const dist = @min(out.items.len, 1 + @as(usize, bytes[i + 1]) * (1 + @as(usize, bytes[i + 2]) % 130));
        i += 2;
        for (0..(b & 63) + 3) |_| try out.append(gpa, out.items[out.items.len - dist]);
    }
    return out.toOwnedSlice(gpa);
}

fn fuzzOne(gpa: Allocator, bytes: []const u8) anyerror!void {
    const data = try fuzzData(gpa, bytes);
    defer gpa.free(data);
    for (all_levels) |level| {
        const z = try zlibCompress(gpa, level, data);
        defer gpa.free(z);
        const back = inflate(gpa, z) catch @panic("the stream written does not inflate");
        defer gpa.free(back);
        if (!std.mem.eql(u8, data, back)) @panic("the stream written inflates to other data");
    }
}

test "fuzz: any data inflates back to itself" {
    try @import("bz_core").testing.fuzzParser(fuzzOne, &.{
        "hello hello hello hello",
        &.{ 1, 2, 3, 200, 1, 1, 130, 4, 2, 255, 255, 255 },
        &.{ 0, 0, 0, 0, 0, 0, 0, 0, 0 },
    });
}
