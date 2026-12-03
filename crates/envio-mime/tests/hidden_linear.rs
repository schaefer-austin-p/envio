//! Removing hidden elements is linear in the input, also for void tags and
//! for tags that never close.
//!
//! Each shape is checked twice. The work counter (`envio_mime::take_work`,
//! see `linear_growth.rs`) is the guard: it is exact, so doubling the input
//! must about double it whatever the machine is doing. A rescan through
//! the counted primitives (as `skip_len` did before the fix) makes it 4x.
//!
//! The counter misses a rescan written with a plain `str` method, so a
//! coarse timing check backs it up: 16 times the input takes about 16
//! times as long when linear. A plain `str::find` rescan per hidden tag is
//! fast next to the debug-built sanitizer: at these sizes it measured a
//! time ratio of 73 to 117 on an idle machine, not the 256 of a fully
//! quadratic pass, while linear growth measured 16 idle and up to 39 with
//! 16 copies of the test under `stress -c 16`. The bound of 64 sits
//! between; under coverage or heavy load the backstop may miss such a
//! rescan, the counter never misses a counted one. The old 4x-input,
//! bound-8 timing check flaked there (#506).

use std::time::{Duration, Instant};

use envio_mime::{RenderOptions, sanitize_html, take_work};

/// Doubling may cost this much more than double; a quadratic pass gives
/// about 4.
const MAX_WORK_RATIO: f64 = 2.2;
/// Linear growth gives a time ratio near 16 for 16 times the input; see
/// the module docs for what a rescan gives.
const MAX_TIME_RATIO: f64 = 64.0;
/// The short timed input, in tags; the long one is 16 times this. Smaller
/// inputs hide a plain `str` rescan behind the sanitizer's linear cost.
const TIMED: usize = 2_000;

fn sanitize(html: &str) -> String {
    sanitize_html(html, &RenderOptions::default()).html
}

fn work(html: &str) -> u64 {
    take_work();
    std::hint::black_box(sanitize(std::hint::black_box(html)));
    take_work()
}

/// The fastest of five runs: the least disturbed by the rest of the machine.
fn fastest(html: &str) -> Duration {
    (0..5)
        .map(|_| {
            let began = Instant::now();
            std::hint::black_box(sanitize(std::hint::black_box(html)));
            began.elapsed()
        })
        .min()
        .unwrap()
}

/// Checks the output of `make(n)` at two sizes, then that its work and its
/// time grow linearly.
fn assert_linear(label: &str, make: impl Fn(usize) -> String, expected: &str) {
    const N: usize = 2_000;
    let (small, large) = (make(N), make(2 * N));
    assert_eq!(sanitize(&small), expected, "{label} (small)");
    assert_eq!(sanitize(&large), expected, "{label} (large)");

    let (w1, w2) = (work(&small), work(&large));
    // `sanitize_html` ticks once per input byte at entry; the passes after
    // the parser (here the hidden drop) add several more.
    assert!(
        w1 > 2 * small.len() as u64,
        "{label}: counter saw {w1} units for {} bytes: it is not wired in",
        small.len()
    );
    let ratio = w2 as f64 / w1 as f64;
    assert!(
        ratio <= MAX_WORK_RATIO,
        "{label}: work grew {ratio:.2}x for 2x input ({w1} -> {w2})"
    );

    let short = fastest(&make(TIMED));
    let long = fastest(&make(16 * TIMED));
    let ratio = long.as_secs_f64() / short.as_secs_f64().max(1e-9);
    assert!(
        ratio < MAX_TIME_RATIO,
        "{label}: {short:?} for {TIMED}, {long:?} for {} (time ratio {ratio:.1})",
        16 * TIMED
    );
}

#[test]
fn hidden_void_tags_stay_linear() {
    // Not `frame`: html5ever ignores it outside a frameset, so it never
    // reaches the hidden drop.
    for tag in ["bgsound", "basefont", "input", "wbr"] {
        assert_linear(
            tag,
            |n| {
                format!(
                    "{}<p>after</p>",
                    format!(r#"<{tag} style="display:none">"#).repeat(n)
                )
            },
            "<p>after</p>",
        );
    }
}

#[test]
fn many_hidden_elements_stay_linear() {
    assert_linear(
        "span",
        |n| {
            format!(
                "{}<p>after</p>",
                r#"<span style="display:none">x</span>"#.repeat(n)
            )
        },
        "<p>after</p>",
    );
}

#[test]
fn nested_hidden_elements_are_removed() {
    let html = format!(
        "{}x{}<p>after</p>",
        r#"<span style="display:none">"#.repeat(200),
        "</span>".repeat(200)
    );
    let out = sanitize_html(&html, &RenderOptions::default()).html;
    assert_eq!(out, "<p>after</p>");
}
