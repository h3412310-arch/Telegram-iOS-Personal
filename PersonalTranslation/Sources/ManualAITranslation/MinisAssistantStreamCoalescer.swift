// SPDX-License-Identifier: GPL-3.0-only
// Adapted from OpenMinis/OpenMinis, commit 1a71df0f381cefde80bf912b723de6f9831bc177,
// src/ios/Agent/Chat/AIChatViewModel+SSEStream.swift, lines 685-718.
// The upstream file starts with Foundation/UIKit imports and has no copyright header.
// No individual copyright notice appears in that upstream file; none is invented here.
// Modified 2026-12-02: extract the tiered throttle and bounded newline fast-path into a
// Foundation-only value type, use an injected monotonic clock, and expose an
// explicit validated final flush. See PersonalTranslation/MINIS-SOURCE-REUSE.md
// and PersonalTranslation/ThirdParty/Minis/LICENSE for provenance and license.

import Foundation

/// Request-local UI snapshot gate. The parser, not this gate, owns accumulated
/// text and protocol validation. No timers, tasks, logging, tools or UI ownership.
struct MinisAssistantStreamCoalescer {
    private var lastFlushTime: TimeInterval?
    private var lastFlushedLength = 0
    private var finished = false

    /// Preserve Minis' exact character-count tiers (not UTF-8 byte limits).
    static func interval(forLength length: Int) -> TimeInterval {
        return length < 500 ? 0.20
            : length < 2000 ? 0.30
            : length < 32_000 ? 0.50
            : length < 64_000 ? 1.00
            : length < 128_000 ? 1.50
            : 2.00
    }

    mutating func offer(_ text: String, deltaContainsNewline: Bool,
                        now: TimeInterval) -> String? {
        guard !finished else { return nil }
        let length = text.count
        let unflushed = length - lastFlushedLength
        guard unflushed > 0 else { return nil }
        // Minis disables the newline shortcut for long tables/ASCII art so a
        // newline on every tiny delta cannot bypass the length-tier throttle.
        let newlineFlush = length < 5000 && deltaContainsNewline && unflushed >= 50
        let elapsed = lastFlushTime.map { now - $0 } ?? .infinity
        guard elapsed >= Self.interval(forLength: length) || newlineFlush else { return nil }
        lastFlushTime = now
        lastFlushedLength = length
        return text
    }

    /// Call ONLY after parser.finish succeeds and cancellation has been checked.
    /// The tail bypasses all time tiers. A failed/truncated/cancelled stream must
    /// never reach this path. Idempotent so accidental duplicate finish is inert.
    mutating func finish(validatedText: String) -> String? {
        guard !finished else { return nil }
        finished = true
        return validatedText
    }
}
