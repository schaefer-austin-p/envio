//! RFC 3339 UTC timestamps, as Graph writes them (`2026-11-21T22:39:44Z`).

/// Days from 1970-01-01 to a civil date (proleptic Gregorian).
fn days(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y.rem_euclid(400);
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

fn num(s: &str) -> Option<i64> {
    (!s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()))
        .then(|| s.parse().ok())
        .flatten()
}

/// Milliseconds since the epoch for `YYYY-MM-DDTHH:MM:SS[.fff]Z`; `None` for
/// anything else (other offsets included: Graph sends UTC).
pub fn rfc3339_ms(s: &str) -> Option<i64> {
    let s = s.strip_suffix('Z')?;
    let (date, time) = s.split_once('T')?;
    let mut d = date.split('-');
    let (y, m, day) = (num(d.next()?)?, num(d.next()?)?, num(d.next()?)?);
    let (clock, frac) = time.split_once('.').unwrap_or((time, ""));
    let mut t = clock.split(':');
    let (h, min, sec) = (num(t.next()?)?, num(t.next()?)?, num(t.next()?)?);
    let valid = d.next().is_none()
        && t.next().is_none()
        && (1..=9999).contains(&y)
        && (1..=12).contains(&m)
        && (1..=31).contains(&day)
        && h < 24
        && min < 60
        && sec < 61;
    if !valid {
        return None;
    }
    // Digits only (so byte slicing is safe); beyond milliseconds is dropped.
    let ms: i64 = if frac.is_empty() && !time.contains('.') {
        0
    } else if frac.bytes().all(|b| b.is_ascii_digit()) && !frac.is_empty() {
        format!("{:0<3}", &frac[..frac.len().min(3)]).parse().ok()?
    } else {
        return None;
    };
    Some(((days(y, m, day) * 24 + h) * 60 + min) * 60_000 + sec * 1000 + ms)
}

/// An RFC 2822 `Date` value in UTC (`Sat, 21 Nov 2026 22:39:44 +0000`).
pub fn rfc2822(ms: i64) -> String {
    const DAYS: [&str; 7] = ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"];
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    let secs = ms.div_euclid(1000);
    let (day_n, rest) = (secs.div_euclid(86_400), secs.rem_euclid(86_400));
    // Civil date from a day count (inverse of `days`).
    let z = day_n + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + i64::from(m <= 2);
    format!(
        "{}, {d} {} {y:04} {:02}:{:02}:{:02} +0000",
        DAYS[usize::try_from(day_n.rem_euclid(7)).unwrap_or(0)],
        MONTHS[usize::try_from(m - 1).unwrap_or(0)],
        rest / 3600,
        rest % 3600 / 60,
        rest % 60
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn known_instants() {
        assert_eq!(rfc3339_ms("1970-01-01T00:00:00Z"), Some(0));
        assert_eq!(rfc3339_ms("2026-11-21T22:39:44Z"), Some(1_795_300_784_000));
        assert_eq!(rfc3339_ms("2000-02-29T12:00:00.5Z"), Some(951_825_600_500));
        assert_eq!(rfc3339_ms("1969-12-31T23:59:59Z"), Some(-1000));
    }

    #[test]
    fn rfc2822_spells_the_date_in_utc() {
        assert_eq!(rfc2822(0), "Thu, 1 Jan 1970 00:00:00 +0000");
        assert_eq!(
            rfc2822(1_795_300_784_000),
            "Sat, 21 Nov 2026 22:39:44 +0000"
        );
        assert_eq!(rfc2822(951_825_600_500), "Tue, 29 Feb 2000 12:00:00 +0000");
        assert_eq!(rfc2822(-1000), "Wed, 31 Dec 1969 23:59:59 +0000");
    }

    #[test]
    fn other_shapes_are_none() {
        for s in [
            "",
            "2026-11-21",
            "2026-11-21T22:39:44",
            "2026-11-21T22:39:44+01:00",
            "2026-13-01T00:00:00Z",
            "x-y-zT00:00:00Z",
            "2026-11-21T22:39:44.\u{e9}\u{e9}Z",
            "2026-11-21T22:39:44.Z",
            "2026-11-21T22:39:44.5xZ",
            "99999999999999999-01-01T00:00:00Z",
            "0000-01-01T00:00:00Z",
            "10000-01-01T00:00:00Z",
        ] {
            assert_eq!(rfc3339_ms(s), None, "{s}");
        }
    }
}
