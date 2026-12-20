//! Pull the 鸣潮 achievement collection from the kurobbs wiki API and parse its HTML tables.

use std::collections::HashMap;
use std::process::Command;

use crate::json::Json;
use crate::model::Achievement;
use crate::util::{clean_inline, clean_lines, fnv1a_hex};

pub const API_URL: &str = "https://api.kurobbs.com/wiki/core/catalogue/item/getEntryDetail";
const UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
const HIDDEN_PREFIX: &str = "「隐藏成就」";

pub struct Pulled {
    pub title: String,
    pub org: String,
    pub wiki_updated_at: String,
    pub achievements: Vec<Achievement>,
}

/// Fetch the wiki entry and turn its tables into achievements.
pub fn pull(wiki_item_id: &str) -> Result<Pulled, String> {
    let body = post_form(wiki_item_id)?;
    let root = Json::parse(&body).map_err(|e| format!("kurobbs 响应不是合法 JSON: {e}"))?;
    let code = root.get("code").and_then(|c| c.as_f64()).unwrap_or(0.0) as i64;
    if code != 200 {
        return Err(format!(
            "kurobbs 返回 code={code} msg={}",
            root.str_or("msg", "")
        ));
    }
    let data = root.get("data").ok_or("响应缺少 data")?;
    let title = data.str_or("name", "成就合集");
    let org = data.str_or("orgFullName", "");
    let wiki_updated_at = data.str_or("lastUpdateTime", "");
    let modules = data
        .get("content")
        .and_then(|c| c.get("modules"))
        .and_then(|m| m.as_arr())
        .ok_or("响应缺少 content.modules")?;

    let mut html = String::new();
    for m in modules {
        if let Some(comps) = m.get("components").and_then(|c| c.as_arr()) {
            for comp in comps {
                if let Some(content) = comp.get("content").and_then(|x| x.as_str()) {
                    if content.contains("<tr") {
                        html.push_str(content);
                        html.push('\n');
                    }
                }
            }
        }
    }
    if !html.contains("<tr") {
        return Err("wiki 页面里没有找到成就表格（页面结构可能变了）".to_string());
    }
    let achievements = parse_achievements(&html);
    if achievements.is_empty() {
        return Err("解析到 0 条成就（表格结构可能变了）".to_string());
    }
    Ok(Pulled {
        title,
        org,
        wiki_updated_at,
        achievements,
    })
}

fn post_form(wiki_item_id: &str) -> Result<String, String> {
    let output = Command::new("curl")
        .args([
            "-sS",
            "--max-time",
            "45",
            "--retry",
            "2",
            "--retry-delay",
            "2",
            "-A",
            UA,
            "-H",
            "wiki_type: 9",
            "-H",
            "Content-Type: application/x-www-form-urlencoded",
            "-X",
            "POST",
            "--data",
            &format!("id={wiki_item_id}"),
            API_URL,
        ])
        .output()
        .map_err(|e| format!("无法执行 curl（需要系统里有 curl）: {e}"))?;
    if !output.status.success() {
        return Err(format!(
            "curl 请求失败: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        ));
    }
    let text = String::from_utf8(output.stdout).map_err(|e| format!("响应不是 UTF-8: {e}"))?;
    if text.trim().is_empty() {
        return Err("kurobbs 返回了空响应".to_string());
    }
    Ok(text)
}

/// Parse every `<details>` section in the filter component into achievements.
pub fn parse_achievements(html: &str) -> Vec<Achievement> {
    let mut out = Vec::new();
    let mut seen: HashMap<String, u32> = HashMap::new();
    let mut pos = 0;
    while let Some(d) = find_from(html, pos, "<details") {
        let Some(gt) = find_from(html, d, ">") else { break };
        let Some(end) = find_from(html, gt, "</details>") else { break };
        let block = &html[gt + 1..end];
        let section = summary_of(block).unwrap_or_else(|| "未分组".to_string());
        for row in extract_rows(block) {
            out.extend(row_to_achievements(&section, &row, &mut seen));
        }
        pos = end + "</details>".len();
    }
    out
}

fn summary_of(block: &str) -> Option<String> {
    let s = find_from(block, 0, "<summary")?;
    let gt = find_from(block, s, ">")?;
    let close = find_from(block, gt, "</summary>")?;
    let name = clean_inline(&block[gt + 1..close]);
    if name.is_empty() {
        None
    } else {
        Some(name)
    }
}

struct HtmlRow {
    cells: Vec<String>,
    tags: Vec<String>,
}

/// 把一行转成 1 条或 2 条成就：`二选一` 的行按「或」拆成两条并共用互斥组。
fn row_to_achievements(
    section: &str,
    row: &HtmlRow,
    seen: &mut HashMap<String, u32>,
) -> Vec<Achievement> {
    let cells = &row.cells;
    if cells.len() < 5 {
        return Vec::new();
    }
    let title_lines = cell_lines(&cells[0]);
    if title_lines.is_empty() || title_lines[0] == "成就名称" {
        return Vec::new();
    }
    let version = clean_inline(&cells[1]);
    let cell_collection = clean_inline(&cells[2]);
    if version.is_empty() && cell_collection.is_empty() {
        return Vec::new();
    }
    let desc_lines = cell_lines(&cells[3]);
    let (reward_item, reward_amount) = parse_reward(&clean_inline(&cells[4]));

    let mut tags = row.tags.clone();
    if tags.is_empty() {
        if let Some(cell) = cells.get(5) {
            tags = parse_tags(cell);
        }
    }
    let is_pair = tags.iter().any(|t| t == "特殊-二选一");
    let row_hidden = tags.iter().any(|t| t == "特殊-隐藏成就");
    // 合集名以 data-filter-tag 的「合集-XXX」为准（表格单元格里的名字可能缺编号，如「漂泊之旅」实为「漂泊之旅·一」）。
    let collection = tags
        .iter()
        .find_map(|t| t.strip_prefix("合集-"))
        .map(str::to_string)
        .unwrap_or_else(|| cell_collection.clone());

    let pairs: Vec<(String, String)> = match (is_pair, split_or(&title_lines)) {
        (true, Some((left, right))) => {
            let (left_desc, right_desc) = match split_or(&desc_lines) {
                Some((l, r)) => (l, r),
                None => (desc_lines.join(" "), String::new()),
            };
            vec![(left, left_desc), (right, right_desc)]
        }
        _ => vec![(title_lines.join(" "), desc_lines.join(" "))],
    };

    let exclusive = if pairs.len() == 2 {
        Some(format!(
            "x{}",
            &fnv1a_hex(format!("{section}|{cell_collection}|{}|{}", pairs[0].0, pairs[1].0).as_bytes())[..12]
        ))
    } else {
        None
    };

    let mut out = Vec::new();
    for (raw_title, description) in pairs {
        let (hidden, title) = match raw_title.strip_prefix(HIDDEN_PREFIX) {
            Some(rest) => (true, rest.trim().to_string()),
            None => (row_hidden, raw_title.trim().to_string()),
        };
        if title.is_empty() {
            continue;
        }
        let base = format!("a{}", &fnv1a_hex(format!("{section}|{cell_collection}|{title}").as_bytes())[..12]);
        let count = seen.entry(base.clone()).or_insert(0);
        *count += 1;
        let id = if *count == 1 {
            base
        } else {
            format!("{base}-{count}")
        };
        out.push(Achievement {
            id,
            section: section.to_string(),
            version: version.clone(),
            collection: collection.clone(),
            title,
            description,
            reward_item: reward_item.clone(),
            reward_amount,
            hidden,
            tags: tags.clone(),
            exclusive: exclusive.clone(),
        });
    }
    out
}

/// 单元格按行拆：`</p>`、`<br>` 等块级标签视为换行。
fn cell_lines(html: &str) -> Vec<String> {
    let with_breaks = html
        .replace("</p>", "\n")
        .replace("</div>", "\n")
        .replace("<br>", "\n")
        .replace("<br/>", "\n")
        .replace("<br />", "\n");
    clean_lines(&with_breaks)
}


/// 多行单元格里用单独一行「或」分隔左右两项。
fn split_or(lines: &[String]) -> Option<(String, String)> {
    let pos = lines.iter().position(|line| line == "或")?;
    let left = lines[..pos].join(" ");
    let right = lines[pos + 1..].join(" ");
    if left.is_empty() || right.is_empty() {
        None
    } else {
        Some((left, right))
    }
}

/// "星声*5" -> ("星声", 5)
fn parse_reward(cell: &str) -> (Option<String>, u32) {
    let cell = cell.trim();
    if cell.is_empty() || cell == "-" || cell == "—" {
        return (None, 0);
    }
    let mut parts = cell.splitn(2, |c| c == '*' || c == '×');
    let item = parts.next().unwrap_or("").trim().to_string();
    let amount = parts
        .next()
        .and_then(|a| a.trim().parse::<u32>().ok())
        .unwrap_or(0);
    (if item.is_empty() { None } else { Some(item) }, amount)
}

/// The wiki tags cell contains a "选择标签" prompt plus one "group-tag" token per line.
fn parse_tags(cell: &str) -> Vec<String> {
    clean_lines(cell)
        .into_iter()
        .filter(|line| line != "选择标签")
        .flat_map(|line| {
            line.split_whitespace()
                .map(String::from)
                .collect::<Vec<_>>()
        })
        .filter(|t| !t.is_empty() && t != "选择标签")
        .collect()
}

fn find_from(s: &str, from: usize, pat: &str) -> Option<usize> {
    if from >= s.len() {
        return None;
    }
    s[from..].find(pat).map(|i| i + from)
}

fn extract_rows(html: &str) -> Vec<HtmlRow> {
    let mut rows = Vec::new();
    let mut pos = 0;
    while let Some(start) = find_from(html, pos, "<tr") {
        let Some(open_end) = find_from(html, start, ">") else { break };
        if html.as_bytes().get(open_end.wrapping_sub(1)) == Some(&b'/') {
            pos = open_end + 1;
            continue;
        }
        let Some(close) = find_from(html, open_end, "</tr>") else { break };
        let open_tag = &html[start..open_end];
        rows.push(HtmlRow {
            cells: extract_cells(&html[open_end + 1..close]),
            tags: parse_filter_tags_attr(open_tag),
        });
        pos = close + "</tr>".len();
    }
    rows
}

/// `<tr data-filter-tag="全部-全部成就,版本-3.0,合集-世间百态&middot;二,特殊-隐藏成就,特殊-二选一">`
fn parse_filter_tags_attr(open_tag: &str) -> Vec<String> {
    let Some(at) = open_tag.find("data-filter-tag=\"") else { return Vec::new() };
    let rest = &open_tag[at + "data-filter-tag=\"".len()..];
    let Some(end) = rest.find('"') else { return Vec::new() };
    rest[..end]
        .split(',')
        .map(|t| clean_inline(t))
        .filter(|t| !t.is_empty())
        .collect()
}

fn extract_cells(row: &str) -> Vec<String> {
    let mut cells = Vec::new();
    let mut pos = 0;
    loop {
        let td = find_from(row, pos, "<td");
        let th = find_from(row, pos, "<th");
        let start = match (td, th) {
            (Some(a), Some(b)) => a.min(b),
            (Some(a), None) => a,
            (None, Some(b)) => b,
            (None, None) => break,
        };
        let Some(gt) = find_from(row, start, ">") else { break };
        let close_tag = if row[start..].starts_with("<th") { "</th>" } else { "</td>" };
        let Some(close) = find_from(row, gt + 1, close_tag) else { break };
        cells.push(row[gt + 1..close].to_string());
        pos = close + close_tag.len();
    }
    cells
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = r#"<details class=" kr-collapse-details" open=""><summary class="kr-collapse-summary">索拉漫行</summary>
<table><tbody>
<tr><td>成就名称</td><td>版本</td><td>合集</td><td>成就描述</td><td>奖励</td><td></td></tr>
<tr data-filter-tag="全部-全部成就,版本-1.0"><td>往日之音&middot;今州 Ⅰ</td><td>1.0</td><td>索拉的大地&middot;瑝珑</td><td>向陈皮交付30个声匣。</td><td>星声*5</td><td>选择标签\n\n全部-全部成就</td></tr>
<tr data-filter-tag="全部-全部成就,特殊-隐藏成就"><td>「隐藏成就」向着明天</td><td>3.8</td><td>潮汐万象</td><td>完成活动。</td><td>星声*20&nbsp;</td><td>选择标签\n\n全部-全部成就</td></tr>
<tr><td>存在的视界线</td><td>2.0</td><td>拉海洛</td><td>甲</td><td>星声*10</td><td>x</td></tr>
<tr><td>存在的视界线</td><td>2.0</td><td>拉海洛</td><td>乙</td><td>星声*10</td><td>x</td></tr>
</tbody></table></details>"#;

    #[test]
    fn parses_rows_and_variants() {
        let items = parse_achievements(&SAMPLE.replace("\\n", "\n"));
        assert_eq!(items.len(), 4);
        assert_eq!(items[0].title, "往日之音·今州 Ⅰ");
        assert_eq!(items[0].collection, "索拉的大地·瑝珑");
        assert_eq!(items[0].reward_amount, 5);
        assert_eq!(items[0].tags, vec!["全部-全部成就".to_string(), "版本-1.0".to_string()]);
        assert_eq!(items[0].exclusive, None);
        assert_eq!(items[0].hidden, false);
        assert_eq!(items[1].title, "向着明天");
        assert_eq!(items[1].hidden, true);
        assert_eq!(items[1].reward_amount, 20);
        // duplicate (section, collection, title) still gets distinct ids
        assert_ne!(items[2].id, items[3].id);
        assert_eq!(items[2].description, "甲");
        assert_eq!(items[3].description, "乙");
    }

    #[test]
    fn splits_exclusive_pairs() {
        let html = r#"<details><summary class="kr-collapse-summary">长路留迹</summary>
<table><tbody>
<tr data-filter-tag="全部-全部成就,版本-3.0,合集-世间百态&middot;二,特殊-隐藏成就,特殊-二选一">
<td><p>「隐藏成就」独自凝望的星海</p><p>或</p><p>「隐藏成就」恒定不变的星海</p></td>
<td>3.0</td><td>世间百态&middot;二</td>
<td><p>选择告知真相。</p><p>或</p><p>选择隐瞒真相。</p></td>
<td>星声*5</td><td>选择标签\n\n全部-全部成就</td></tr>
</tbody></table></details>"#;
        let items = parse_achievements(&html.replace("\\n", "\n"));
        assert_eq!(items.len(), 2);
        assert_eq!(items[0].title, "独自凝望的星海");
        assert_eq!(items[1].title, "恒定不变的星海");
        assert_eq!(items[0].description, "选择告知真相。");
        assert_eq!(items[1].description, "选择隐瞒真相。");
        assert!(items[0].hidden && items[1].hidden);
        assert!(items[0].exclusive.is_some());
        assert_eq!(items[0].exclusive, items[1].exclusive);
        assert_ne!(items[0].id, items[1].id);
        assert!(items[0].tags.contains(&"特殊-二选一".to_string()));
        assert!(items[0].tags.contains(&"合集-世间百态·二".to_string()));
    }

    #[test]
    fn collection_from_filter_tag() {
        let html = r#"<details><summary class="kr-collapse-summary">长路留迹</summary>
<table><tbody>
<tr data-filter-tag="全部-全部成就,版本-1.0,合集-漂泊之旅&middot;一"><td>自新世界</td><td>1.0</td><td>漂泊之旅</td><td>完成「万象新声」。</td><td>星声*10</td><td>选择标签</td></tr>
<tr data-filter-tag="全部-全部成就,版本-2.0,合集-世间百态&middot;一"><td>泡泡浴时刻</td><td>2.0</td><td>世间百态</td><td>与浴缸犬互动一次。</td><td>星声*5</td><td>选择标签</td></tr>
<tr><td>无标签行</td><td>2.0</td><td>世间百态</td><td>甲。</td><td>星声*5</td><td>选择标签</td></tr>
</tbody></table></details>"#;
        let items = parse_achievements(html);
        assert_eq!(items.len(), 3);
        assert_eq!(items[0].collection, "漂泊之旅·一");
        assert_eq!(items[1].collection, "世间百态·一");
        assert_eq!(items[2].collection, "世间百态"); // 无 tag 时回退到单元格
    }

    #[test]
    fn reward_variants() {
        assert_eq!(parse_reward("星声*5"), (Some("星声".into()), 5));
        assert_eq!(parse_reward(""), (None, 0));
        assert_eq!(parse_reward("—"), (None, 0));
    }
}
