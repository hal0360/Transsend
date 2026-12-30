//
//  ZinJavaSort.swift
//  Transsend iOS
//
//  Java's list sort and case-insensitive string order, where a template's
//  ordering has to come out as Android's does: `java.util.TimSort` (what
//  `Collections.sort` / `ArrayAdapter.sort` run) and
//  `String.CASE_INSENSITIVE_ORDER`. A comparator that is a proper order
//  sorts the same under any stable sort; one that isn't — a list card's
//  field sort, where a value that isn't a STRING compares equal to every
//  other (ListCardItemsAdaptor3.kt:178-190) — leaves an order only this
//  algorithm reproduces.
//

import Foundation

enum ZinJavaSort {

    /// `String.compareToIgnoreCase` (String.java:1191-1211): UTF-16 unit by
    /// unit, each pair that differs compared again upper-cased, then
    /// lower-cased, and the first pair still differing decides; otherwise
    /// the shorter string first. Negative, zero or positive.
    static func compareIgnoreCase(_ s1: String, _ s2: String) -> Int {
        let a = Array(s1.utf16), b = Array(s2.utf16)
        for i in 0..<min(a.count, b.count) where a[i] != b[i] {
            let u1 = upper(a[i]), u2 = upper(b[i])
            guard u1 != u2 else { continue }
            let l1 = lower(u1), l2 = lower(u2)
            if l1 != l2 { return Int(l1) - Int(l2) }
        }
        return a.count - b.count
    }

    /// `Character.toUpperCase(char)`: a unit's single-unit mapping. Swift
    /// exposes only the full mapping, which is the simple one wherever that
    /// is a single unit; a unit whose full mapping is longer (ß → "SS")
    /// keeps itself, as Java's simple mapping does for nearly all of them.
    /// Those it doesn't (the Greek ᾀ → ᾈ) differ only in upper case, which
    /// the lower-case step then settles as Java's does.
    private static func upper(_ unit: UInt16) -> UInt16 {
        caseMapped(unit) { $0.properties.uppercaseMapping }
    }

    /// `Character.toLowerCase(char)`. İ (U+0130) is the one unit whose full
    /// lower-case mapping is longer ("i̇") while its simple one isn't: Java
    /// gives "i", so "İ" and "i" compare equal (checked against Java 8).
    private static func lower(_ unit: UInt16) -> UInt16 {
        if unit == 0x0130 { return 0x0069 }
        return caseMapped(unit) { $0.properties.lowercaseMapping }
    }

    private static func caseMapped(_ unit: UInt16, _ mapping: (Unicode.Scalar) -> String) -> UInt16 {
        guard let scalar = Unicode.Scalar(unit) else { return unit }
        let mapped = Array(mapping(scalar).utf16)
        return mapped.count == 1 ? mapped[0] : unit
    }

    /// Sort `a` in place as `java.util.TimSort.sort` does (JDK 8), with a
    /// comparator returning a negative, zero or positive Int. Where Java
    /// finds the comparator breaks its contract and throws — which on
    /// Android crashes the screen sorting — this carries on: every element
    /// is still in place at that point, so nothing is lost.
    static func sort<T>(_ a: inout [T], by compare: (T, T) -> Int) {
        var lo = 0
        let hi = a.count
        var nRemaining = hi - lo
        guard nRemaining >= 2 else { return }
        if nRemaining < minMerge {
            let initRunLen = countRunAndMakeAscending(&a, lo, hi, compare)
            binarySort(&a, lo, hi, lo + initRunLen, compare)
            return
        }
        var ts = TimSort()
        let minRun = minRunLength(nRemaining)
        repeat {
            var runLen = countRunAndMakeAscending(&a, lo, hi, compare)
            if runLen < minRun {
                let force = nRemaining <= minRun ? nRemaining : minRun
                binarySort(&a, lo, lo + force, lo + runLen, compare)
                runLen = force
            }
            ts.pushRun(lo, runLen)
            ts.mergeCollapse(&a, compare)
            lo += runLen
            nRemaining -= runLen
        } while nRemaining != 0
        ts.mergeForceCollapse(&a, compare)
    }

    private static let minMerge = 32
    private static let minGallopDefault = 7

    private static func binarySort<T>(_ a: inout [T], _ lo: Int, _ hi: Int, _ startIn: Int, _ c: (T, T) -> Int) {
        var start = startIn
        if start == lo { start += 1 }
        while start < hi {
            let pivot = a[start]
            var left = lo
            var right = start
            while left < right {
                let mid = (left + right) >> 1
                if c(pivot, a[mid]) < 0 {
                    right = mid
                } else {
                    left = mid + 1
                }
            }
            var i = start
            while i > left {
                a[i] = a[i - 1]
                i -= 1
            }
            a[left] = pivot
            start += 1
        }
    }

    private static func countRunAndMakeAscending<T>(_ a: inout [T], _ lo: Int, _ hi: Int, _ c: (T, T) -> Int) -> Int {
        var runHi = lo + 1
        if runHi == hi { return 1 }
        let descending = c(a[runHi], a[lo]) < 0
        runHi += 1
        if descending {
            while runHi < hi && c(a[runHi], a[runHi - 1]) < 0 { runHi += 1 }
            a[lo..<runHi].reverse()
        } else {
            while runHi < hi && c(a[runHi], a[runHi - 1]) >= 0 { runHi += 1 }
        }
        return runHi - lo
    }

    private static func minRunLength(_ nIn: Int) -> Int {
        var n = nIn
        var r = 0
        while n >= minMerge {
            r |= (n & 1)
            n >>= 1
        }
        return n + r
    }

    /// `gallopLeft`: where `key` goes in the sorted `a[base..<base+len]`,
    /// before any equal element, searching out from `hint`.
    private static func gallopLeft<T>(_ key: T, _ a: [T], _ base: Int, _ len: Int, _ hint: Int, _ c: (T, T) -> Int) -> Int {
        var lastOfs = 0
        var ofs = 1
        if c(key, a[base + hint]) > 0 {
            let maxOfs = len - hint
            while ofs < maxOfs && c(key, a[base + hint + ofs]) > 0 {
                lastOfs = ofs
                ofs = (ofs << 1) + 1
            }
            if ofs > maxOfs { ofs = maxOfs }
            lastOfs += hint
            ofs += hint
        } else {
            let maxOfs = hint + 1
            while ofs < maxOfs && c(key, a[base + hint - ofs]) <= 0 {
                lastOfs = ofs
                ofs = (ofs << 1) + 1
            }
            if ofs > maxOfs { ofs = maxOfs }
            let tmp = lastOfs
            lastOfs = hint - ofs
            ofs = hint - tmp
        }
        lastOfs += 1
        while lastOfs < ofs {
            let m = lastOfs + ((ofs - lastOfs) >> 1)
            if c(key, a[base + m]) > 0 {
                lastOfs = m + 1
            } else {
                ofs = m
            }
        }
        return ofs
    }

    /// `gallopRight`: as `gallopLeft`, after any equal element.
    private static func gallopRight<T>(_ key: T, _ a: [T], _ base: Int, _ len: Int, _ hint: Int, _ c: (T, T) -> Int) -> Int {
        var ofs = 1
        var lastOfs = 0
        if c(key, a[base + hint]) < 0 {
            let maxOfs = hint + 1
            while ofs < maxOfs && c(key, a[base + hint - ofs]) < 0 {
                lastOfs = ofs
                ofs = (ofs << 1) + 1
            }
            if ofs > maxOfs { ofs = maxOfs }
            let tmp = lastOfs
            lastOfs = hint - ofs
            ofs = hint - tmp
        } else {
            let maxOfs = len - hint
            while ofs < maxOfs && c(key, a[base + hint + ofs]) >= 0 {
                lastOfs = ofs
                ofs = (ofs << 1) + 1
            }
            if ofs > maxOfs { ofs = maxOfs }
            lastOfs += hint
            ofs += hint
        }
        lastOfs += 1
        while lastOfs < ofs {
            let m = lastOfs + ((ofs - lastOfs) >> 1)
            if c(key, a[base + m]) < 0 {
                ofs = m
            } else {
                lastOfs = m + 1
            }
        }
        return ofs
    }

    /// The run stack and gallop threshold of one sort (TimSort's instance).
    private struct TimSort {
        var minGallop = ZinJavaSort.minGallopDefault
        var runBase: [Int] = []
        var runLen: [Int] = []

        var stackSize: Int { runLen.count }

        mutating func pushRun(_ base: Int, _ len: Int) {
            runBase.append(base)
            runLen.append(len)
        }

        mutating func mergeCollapse<T>(_ a: inout [T], _ c: (T, T) -> Int) {
            while stackSize > 1 {
                var n = stackSize - 2
                if n > 0 && runLen[n - 1] <= runLen[n] + runLen[n + 1] {
                    if runLen[n - 1] < runLen[n + 1] { n -= 1 }
                    mergeAt(n, &a, c)
                } else if runLen[n] <= runLen[n + 1] {
                    mergeAt(n, &a, c)
                } else {
                    break
                }
            }
        }

        mutating func mergeForceCollapse<T>(_ a: inout [T], _ c: (T, T) -> Int) {
            while stackSize > 1 {
                var n = stackSize - 2
                if n > 0 && runLen[n - 1] < runLen[n + 1] { n -= 1 }
                mergeAt(n, &a, c)
            }
        }

        mutating func mergeAt<T>(_ i: Int, _ a: inout [T], _ c: (T, T) -> Int) {
            var base1 = runBase[i]
            var len1 = runLen[i]
            let base2 = runBase[i + 1]
            var len2 = runLen[i + 1]
            runLen[i] = len1 + len2
            if i == stackSize - 3 {
                runBase[i + 1] = runBase[i + 2]
                runLen[i + 1] = runLen[i + 2]
            }
            runBase.removeLast()
            runLen.removeLast()

            let k = ZinJavaSort.gallopRight(a[base2], a, base1, len1, 0, c)
            base1 += k
            len1 -= k
            if len1 == 0 { return }
            len2 = ZinJavaSort.gallopLeft(a[base1 + len1 - 1], a, base2, len2, len2 - 1, c)
            if len2 == 0 { return }
            if len1 <= len2 {
                mergeLo(base1, len1, base2, len2, &a, c)
            } else {
                mergeHi(base1, len1, base2, len2, &a, c)
            }
        }

        mutating func mergeLo<T>(_ base1: Int, _ len1In: Int, _ base2: Int, _ len2In: Int, _ a: inout [T], _ c: (T, T) -> Int) {
            var len1 = len1In, len2 = len2In
            let tmp = Array(a[base1..<(base1 + len1)])
            var cursor1 = 0
            var cursor2 = base2
            var dest = base1
            a[dest] = a[cursor2]; dest += 1; cursor2 += 1
            len2 -= 1
            if len2 == 0 {
                copy(tmp, cursor1, &a, dest, len1)
                return
            }
            if len1 == 1 {
                move(&a, cursor2, dest, len2)
                a[dest + len2] = tmp[cursor1]
                return
            }
            var minGallop = self.minGallop
            outer: while true {
                var count1 = 0
                var count2 = 0
                repeat {
                    if c(a[cursor2], tmp[cursor1]) < 0 {
                        a[dest] = a[cursor2]; dest += 1; cursor2 += 1
                        count2 += 1
                        count1 = 0
                        len2 -= 1
                        if len2 == 0 { break outer }
                    } else {
                        a[dest] = tmp[cursor1]; dest += 1; cursor1 += 1
                        count1 += 1
                        count2 = 0
                        len1 -= 1
                        if len1 == 1 { break outer }
                    }
                } while (count1 | count2) < minGallop
                repeat {
                    count1 = ZinJavaSort.gallopRight(a[cursor2], tmp, cursor1, len1, 0, c)
                    if count1 != 0 {
                        copy(tmp, cursor1, &a, dest, count1)
                        dest += count1
                        cursor1 += count1
                        len1 -= count1
                        if len1 <= 1 { break outer }
                    }
                    a[dest] = a[cursor2]; dest += 1; cursor2 += 1
                    len2 -= 1
                    if len2 == 0 { break outer }
                    count2 = ZinJavaSort.gallopLeft(tmp[cursor1], a, cursor2, len2, 0, c)
                    if count2 != 0 {
                        move(&a, cursor2, dest, count2)
                        dest += count2
                        cursor2 += count2
                        len2 -= count2
                        if len2 == 0 { break outer }
                    }
                    a[dest] = tmp[cursor1]; dest += 1; cursor1 += 1
                    len1 -= 1
                    if len1 == 1 { break outer }
                    minGallop -= 1
                } while count1 >= ZinJavaSort.minGallopDefault || count2 >= ZinJavaSort.minGallopDefault
                if minGallop < 0 { minGallop = 0 }
                minGallop += 2
            }
            self.minGallop = minGallop < 1 ? 1 : minGallop
            if len1 == 1 {
                move(&a, cursor2, dest, len2)
                a[dest + len2] = tmp[cursor1]
            } else if len1 == 0 {
                // Java throws here: the comparator broke its contract. The
                // second run's rest is already in place.
                return
            } else {
                copy(tmp, cursor1, &a, dest, len1)
            }
        }

        mutating func mergeHi<T>(_ base1: Int, _ len1In: Int, _ base2: Int, _ len2In: Int, _ a: inout [T], _ c: (T, T) -> Int) {
            var len1 = len1In, len2 = len2In
            let tmp = Array(a[base2..<(base2 + len2)])
            var cursor1 = base1 + len1 - 1
            var cursor2 = len2 - 1
            var dest = base2 + len2 - 1
            a[dest] = a[cursor1]; dest -= 1; cursor1 -= 1
            len1 -= 1
            if len1 == 0 {
                copy(tmp, 0, &a, dest - (len2 - 1), len2)
                return
            }
            if len2 == 1 {
                dest -= len1
                cursor1 -= len1
                move(&a, cursor1 + 1, dest + 1, len1)
                a[dest] = tmp[cursor2]
                return
            }
            var minGallop = self.minGallop
            outer: while true {
                var count1 = 0
                var count2 = 0
                repeat {
                    if c(tmp[cursor2], a[cursor1]) < 0 {
                        a[dest] = a[cursor1]; dest -= 1; cursor1 -= 1
                        count1 += 1
                        count2 = 0
                        len1 -= 1
                        if len1 == 0 { break outer }
                    } else {
                        a[dest] = tmp[cursor2]; dest -= 1; cursor2 -= 1
                        count2 += 1
                        count1 = 0
                        len2 -= 1
                        if len2 == 1 { break outer }
                    }
                } while (count1 | count2) < minGallop
                repeat {
                    count1 = len1 - ZinJavaSort.gallopRight(tmp[cursor2], a, base1, len1, len1 - 1, c)
                    if count1 != 0 {
                        dest -= count1
                        cursor1 -= count1
                        len1 -= count1
                        move(&a, cursor1 + 1, dest + 1, count1)
                        if len1 == 0 { break outer }
                    }
                    a[dest] = tmp[cursor2]; dest -= 1; cursor2 -= 1
                    len2 -= 1
                    if len2 == 1 { break outer }
                    count2 = len2 - ZinJavaSort.gallopLeft(a[cursor1], tmp, 0, len2, len2 - 1, c)
                    if count2 != 0 {
                        dest -= count2
                        cursor2 -= count2
                        len2 -= count2
                        copy(tmp, cursor2 + 1, &a, dest + 1, count2)
                        if len2 <= 1 { break outer }
                    }
                    a[dest] = a[cursor1]; dest -= 1; cursor1 -= 1
                    len1 -= 1
                    if len1 == 0 { break outer }
                    minGallop -= 1
                } while count1 >= ZinJavaSort.minGallopDefault || count2 >= ZinJavaSort.minGallopDefault
                if minGallop < 0 { minGallop = 0 }
                minGallop += 2
            }
            self.minGallop = minGallop < 1 ? 1 : minGallop
            if len2 == 1 {
                dest -= len1
                cursor1 -= len1
                move(&a, cursor1 + 1, dest + 1, len1)
                a[dest] = tmp[cursor2]
            } else if len2 == 0 {
                // Java throws here (see mergeLo); the first run's rest is
                // already in place.
                return
            } else {
                copy(tmp, 0, &a, dest - (len2 - 1), len2)
            }
        }

        /// `System.arraycopy` from the temporary run into `a`.
        private func copy<T>(_ src: [T], _ from: Int, _ a: inout [T], _ to: Int, _ count: Int) {
            for i in 0..<max(0, count) { a[to + i] = src[from + i] }
        }

        /// `System.arraycopy` within `a`, overlapping ranges included.
        private func move<T>(_ a: inout [T], _ from: Int, _ to: Int, _ count: Int) {
            guard count > 0 else { return }
            if to < from {
                for i in 0..<count { a[to + i] = a[from + i] }
            } else {
                for i in stride(from: count - 1, through: 0, by: -1) { a[to + i] = a[from + i] }
            }
        }
    }
}
