//! Text/HTML helpers, FNV fingerprint, UTC timestamp helpers.

use std::time::{SystemTime, UNIX_EPOCH};

/// Remove every `<...>` tag, keeping inner text.
pub fn strip_tags(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let mut in_tag = false;
    for c in html.chars() {
        match c {
            '<' => in_tag = true,
            '>' => in_tag = false,
            c if !in_tag => out.push(c),
            _ => {}
        }
    }
    out
}

/// Decode the HTML entities that appear in kurobbs wiki tables.
pub fn decode_entities(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let chars: Vec<char> = s.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '&' {
            let mut end = None;
            let upper = (i + 1 + 12).min(chars.len());
            for j in i + 1..upper {
                if chars[j] == ';' {
                    end = Some(j);
                    break;
                }
                if chars[j] == '&' || chars[j] == ' ' {
                    break;
                }
            }
            if let Some(e) = end {
                let name: String = chars[i + 1..e].iter().collect();
                let decoded = match name.as_str() {
                    "amp" => Some('&'),
                    "lt" => Some('<'),
                    "gt" => Some('>'),
                    "quot" => Some('"'),
                    "apos" => Some('\''),
                    "nbsp" | "ensp" | "emsp" | "thinsp" => Some(' '),
                    "middot" | "bull" => Some('·'),
                    "times" => Some('×'),
                    "divide" => Some('÷'),
                    "hellip" => Some('…'),
                    "mdash" => Some('—'),
                    "ndash" => Some('–'),
                    "ldquo" => Some('“'),
                    "rdquo" => Some('”'),
                    "lsquo" => Some('‘'),
                    "rsquo" => Some('’'),
                    "copy" => Some('©'),
                    "reg" => Some('®'),
                    "trade" => Some('™'),
                    "yen" => Some('¥'),
                    _ => {
                        if let Some(rest) = name.strip_prefix("#x").or_else(|| name.strip_prefix("#X")) {
                            u32::from_str_radix(rest, 16).ok().and_then(char::from_u32)
                        } else if let Some(rest) = name.strip_prefix('#') {
                            rest.parse::<u32>().ok().and_then(char::from_u32)
                        } else {
                            None
                        }
                    }
                };
                if let Some(c) = decoded {
                    out.push(c);
                    i = e + 1;
                    continue;
                }
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

/// A cell as one clean line: tags removed, entities decoded, whitespace collapsed.
pub fn clean_inline(html: &str) -> String {
    let text = decode_entities(&strip_tags(html));
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// A cell as clean lines (empty lines dropped).
pub fn clean_lines(html: &str) -> Vec<String> {
    let text = decode_entities(&strip_tags(html));
    text.lines()
        .map(|l| l.split_whitespace().collect::<Vec<_>>().join(" "))
        .filter(|l| !l.is_empty())
        .collect()
}

/// FNV-1a 64-bit, hex string of 16 chars.
pub fn fnv1a_hex(bytes: &[u8]) -> String {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for b in bytes {
        hash ^= *b as u64;
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    format!("{hash:016x}")
}

pub fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// "2026-12-20T15:04:05Z"
pub fn now_iso() -> String {
    iso_from_unix(now_unix())
}

pub fn iso_from_unix(secs: u64) -> String {
    let days = (secs / 86_400) as i64;
    let rem = secs % 86_400;
    let (y, m, d) = civil_from_days(days);
    format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}Z",
        y,
        m,
        d,
        rem / 3600,
        (rem % 3600) / 60,
        rem % 60
    )
}

/// Howard Hinnant's civil_from_days.
fn civil_from_days(z: i64) -> (i64, u32, u32) {
    let z = z + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097; // [0, 146096]
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365; // [0, 399]
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100); // [0, 365]
    let mp = (5 * doy + 2) / 153; // [0, 11]
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = (if mp < 10 { mp + 3 } else { mp - 9 }) as u32;
    (if m <= 2 { y + 1 } else { y }, m, d)
}

/// Compare versions like "1.0", "3.8", "10.2" numerically.
pub fn version_key(v: &str) -> (u32, u32) {
    let mut parts = v.split('.');
    let major = parts
        .next()
        .and_then(|p| p.trim().parse::<u32>().ok())
        .unwrap_or(0);
    let minor = parts
        .next()
        .and_then(|p| p.parse::<u32>().ok())
        .unwrap_or(0);
    (major, minor)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn entities_and_tags() {
        assert_eq!(clean_inline("<b>往日之音&middot;今州 Ⅰ</b>"), "往日之音·今州 Ⅰ");
        assert_eq!(clean_inline("星声*5&nbsp;"), "星声*5");
        assert_eq!(clean_inline("&#x4e2d;&#25991;"), "中文");
    }

    #[test]
    fn version_order() {
        let mut v = vec!["3.10", "1.0", "3.8", "2.0"];
        v.sort_by_key(|s| version_key(s));
        assert_eq!(v, vec!["1.0", "2.0", "3.8", "3.10"]);
    }

    #[test]
    fn iso_known_dates() {
        assert_eq!(iso_from_unix(0), "1970-01-01T00:00:00Z");
        assert_eq!(iso_from_unix(1_700_000_000), "2023-11-14T22:13:20Z");
    }
}
