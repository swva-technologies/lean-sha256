// SPDX-License-Identifier: MIT
//! The bare-metal form: entry, console, exit, and counting instructions.
//!
//! It runs at EL1 on QEMU's `virt` board, with semihosting. Its counts are exact when QEMU runs with `-icount`.

#![allow(unsafe_code)]

use core::arch::{asm, global_asm};
use core::fmt::{self, Write};
use core::hint::black_box;
use core::panic::PanicInfo;

use crate::replay_all;

/// How many bytes are hashed to count instructions.
const BYTES: u64 = 65_536;
/// The most instructions for each byte. It is Odo's budget.
const BUDGET: u64 = 80;

global_asm!(
    ".section .text.entry, \"ax\"",
    ".global entry",
    "entry:",
    "adrp x9, stack_top",
    "add x9, x9, :lo12:stack_top",
    "mov sp, x9",
    "bl {run}",
    ".text",
    run = sym run,
);

/// Replays, measures and stops the machine with the result.
extern "C" fn run() -> ! {
    let good = replay_all(&mut Console);
    let start = retired();
    black_box(lean_sha256::digest_of(black_box(BYTES), black_box));
    let count = retired().wrapping_sub(start);
    let _ = writeln!(
        Console,
        "{BYTES} bytes: {count} instructions, and at most {BUDGET} for each byte are allowed"
    );
    let cheap = count != 0 && count <= BUDGET.saturating_mul(BYTES);
    if !cheap {
        let _ = writeln!(Console, "over budget, or nothing was counted");
    }
    stop(u64::from(!(good && cheap)))
}

/// Instructions retired so far, from performance counter 0, which has 32 bits.
fn retired() -> u64 {
    /// The architectural event "instruction architecturally executed".
    const INST_RETIRED: u64 = 8;
    let count;
    // SAFETY: the program owns the performance monitor, and these registers affect no memory. Setting them again to
    // the same values keeps the count. Without `nomem`, no load or store moves across.
    unsafe {
        asm!(
            "msr pmevtyper0_el0, {event}",
            "msr pmcntenset_el0, {one}",
            "msr pmcr_el0, {one}",
            "isb",
            "mrs {count}, pmevcntr0_el0",
            event = in(reg) INST_RETIRED,
            one = in(reg) 1_u64,
            count = lateout(reg) count,
            options(nostack, preserves_flags),
        );
    }
    count
}

/// The host's terminal, through semihosting.
struct Console;

impl Write for Console {
    fn write_str(&mut self, text: &str) -> fmt::Result {
        /// `SYS_WRITEC`: print the byte at the given address.
        const WRITE_BYTE: u64 = 3;
        for byte in text.as_bytes() {
            semihost(WRITE_BYTE, core::ptr::from_ref(byte).cast());
        }
        Ok(())
    }
}

/// Ends the run with an exit code.
fn stop(code: u64) -> ! {
    /// `SYS_EXIT`, whose argument is a reason and a code.
    const EXIT: u64 = 0x18;
    /// `ADP_Stopped_ApplicationExit`.
    const FINISHED: u64 = 0x2_0026;
    let argument = [FINISHED, code];
    loop {
        semihost(EXIT, argument.as_ptr());
    }
}

/// Makes a semihosting call.
fn semihost(operation: u64, argument: *const u64) {
    // SAFETY: every caller passes a pointer to live data of the size that its operation reads, and neither operation
    // writes to memory.
    unsafe {
        asm!(
            "hlt #0xf000",
            inout("x0") operation => _,
            in("x1") argument,
            options(nostack),
        );
    }
}

#[panic_handler]
fn panic(info: &PanicInfo<'_>) -> ! {
    let _ = writeln!(Console, "{info}");
    stop(1)
}
