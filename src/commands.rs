//! Subcommand implementations.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use crate::dashboard;
use crate::fetch;
use crate::json::Json;
use crate::enemy::{
    Enemy, EnemyDataset, EnemySource, DEFAULT_ENEMY_PATH, ENEMY_CATALOGUE_ID, ENEMY_CATALOGUE_URL,
    SCHEMA_VERSION as ENEMY_SCHEMA_VERSION,
};
use crate::model::*;
use crate::util::{now_iso, version_key};

pub struct Parsed {
    pub pos: Vec<String>,
    pub opts: Vec<(String, Option<String>)>,
}

impl Parsed {
    pub fn has(&self, name: &str) -> bool {
        self.opts.iter().any(|(k, _)| k == name)
    }

    pub fn get(&self, name: &str) -> Option<String> {
        self.opts
            .iter()
            .find(|(k, _)| k == name)
            .and_then(|(_, v)| v.clone())
    }

    pub fn get_or(&self, name: &str, default: &str) -> String {
        self.get(name).unwrap_or_else(|| default.to_string())
    }
}

pub fn parse_args(args: &[String], value_flags: &[&str]) -> Parsed {
    let mut pos = Vec::new();
    let mut opts = Vec::new();
    let mut i = 0;
    while i < args.len() {
        let a = &args[i];
        if let Some(body) = a.strip_prefix("--") {
            if let Some(eq) = body.find('=') {
                let (k, v) = body.split_at(eq);
                opts.push((k.to_string(), Some(v[1..].to_string())));
                i += 1;
            } else if value_flags.contains(&body) && i + 1 < args.len() {
                opts.push((body.to_string(), Some(args[i + 1].clone())));
                i += 2;
            } else {
                opts.push((body.to_string(), None));
                i += 1;
            }
        } else {
            pos.push(a.clone());
            i += 1;
        }
    }
    Parsed { pos, opts }
}

fn load_dataset(p: &Parsed) -> Result<Dataset, String> {
    Dataset::load(Path::new(&p.get_or("data", DEFAULT_DATA_PATH)))
}

fn load_progress(p: &Parsed) -> Progress {
    Progress::load(Path::new(&p.get_or("progress", DEFAULT_PROGRESS_PATH)))
}

fn progress_path(p: &Parsed) -> PathBuf {
    PathBuf::from(p.get_or("progress", DEFAULT_PROGRESS_PATH))
}

// ---------------------------------------------------------------- update

pub fn cmd_update(args: &[String]) -> Result<i32, String> {
    let p = parse_args(args, &["id", "data", "progress"]);
    let id = p.get_or("id", DEFAULT_WIKI_ITEM_ID);
    let data_path = PathBuf::from(p.get_or("data", DEFAULT_DATA_PATH));
    let check = p.has("check");

    println!("→ 正在拉取库街区 wiki 成就合集 (item {id}) ...");
    let pulled = fetch::pull(&id)?;

    let mut ds = Dataset {
        schema: SCHEMA_VERSION,
        source: Source {
            wiki_item_id: id.clone(),
            title: pulled.title.clone(),
            org: pulled.org.clone(),
            wiki_updated_at: pulled.wiki_updated_at.clone(),
            fetched_at: now_iso(),
            fingerprint: String::new(),
        },
        achievements: pulled.achievements,
    };
    ds.source.fingerprint = ds.compute_fingerprint();

    let wiki_updated = if ds.source.wiki_updated_at.is_empty() {
        "未知".to_string()
    } else {
        ds.source.wiki_updated_at.clone()
    };
    println!(
        "✓ 拉取成功：「{}」共 {} 条成就（wiki 最后更新 {}）",
        ds.source.title,
        ds.achievements.len(),
        wiki_updated
    );

    let old = Dataset::load(&data_path).ok();
    match &old {
        Some(old) => {
            let (added, removed, changed) = diff_datasets(old, &ds);
            if added.is_empty() && removed.is_empty() && changed.is_empty() {
                println!("· 与本地数据一致，没有更新（fingerprint {}）", ds.source.fingerprint);
                if check {
                    return Ok(0);
                }
                ds.save(&data_path)?;
                println!("✓ 已刷新 {}", data_path.display());
                return Ok(0);
            }
            println!(
                "· 发现更新：新增 {} 条，移除 {} 条，改动 {} 条",
                added.len(),
                removed.len(),
                changed.len()
            );
            for a in &added {
                println!("  + [v{}] {}（{}，{}）", a.version, a.title, a.collection, a.reward_text());
            }
            for a in &removed {
                println!("  - [v{}] {}（{}）", a.version, a.title, a.collection);
            }
            for (new_a, fields) in &changed {
                println!("  ~ [v{}] {}：{}", new_a.version, new_a.title, fields.join("，"));
            }
            if check {
                println!("（--check 模式：未写入本地数据）");
                return Ok(2);
            }
            ds.save(&data_path)?;
            println!("✓ 已更新 {}", data_path.display());
        }
        None => {
            if check {
                println!("· 本地尚无数据（{} 不存在）", data_path.display());
                return Ok(2);
            }
            ds.save(&data_path)?;
            println!("✓ 首次拉取，已写入 {}", data_path.display());
        }
    }
    Ok(0)
}

fn diff_datasets(old: &Dataset, new: &Dataset) -> (Vec<Achievement>, Vec<Achievement>, Vec<(Achievement, Vec<String>)>) {
    let old_map: HashMap<&str, &Achievement> = old.achievements.iter().map(|a| (a.id.as_str(), a)).collect();
    let new_map: HashMap<&str, &Achievement> = new.achievements.iter().map(|a| (a.id.as_str(), a)).collect();

    let added: Vec<Achievement> = new
        .achievements
        .iter()
        .filter(|a| !old_map.contains_key(a.id.as_str()))
        .cloned()
        .collect();
    let removed: Vec<Achievement> = old
        .achievements
        .iter()
        .filter(|a| !new_map.contains_key(a.id.as_str()))
        .cloned()
        .collect();
    let mut changed = Vec::new();
    for a in &new.achievements {
        if let Some(o) = old_map.get(a.id.as_str()) {
            let mut fields = Vec::new();
            if o.title != a.title {
                fields.push(format!("标题「{}」→「{}」", o.title, a.title));
            }
            if o.description != a.description {
                fields.push("描述变化".to_string());
            }
            if o.reward_text() != a.reward_text() {
                fields.push(format!("奖励 {} → {}", o.reward_text(), a.reward_text()));
            }
            if o.version != a.version {
                fields.push(format!("版本 {} → {}", o.version, a.version));
            }
            if o.collection != a.collection {
                fields.push(format!("合集 {} → {}", o.collection, a.collection));
            }
            if o.hidden != a.hidden {
                fields.push("隐藏标记变化".to_string());
            }
            if !fields.is_empty() {
                changed.push((a.clone(), fields));
            }
        }
    }
    (added, removed, changed)
}

// ---------------------------------------------------------------- list

pub fn cmd_list(args: &[String]) -> Result<i32, String> {
    let p = parse_args(
        args,
        &["data", "progress", "version", "section", "collection", "status", "search", "limit"],
    );
    let ds = load_dataset(&p)?;
    let pr = load_progress(&p);

    let version = p.get("version");
    let section = p.get("section");
    let collection = p.get("collection");
    let status = p.get("status");
    let search = p.get("search").map(|s| s.to_lowercase());
    let only_hidden = p.has("hidden");
    let limit: usize = p
        .get("limit")
        .and_then(|s| s.parse().ok())
        .unwrap_or(usize::MAX);

    let mut matched = 0usize;
    let mut shown = 0usize;
    for a in &ds.achievements {
        if let Some(v) = &version {
            if &a.version != v {
                continue;
            }
        }
        if let Some(s) = &section {
            if !a.section.contains(s.as_str()) {
                continue;
            }
        }
        if let Some(c) = &collection {
            if !a.collection.contains(c.as_str()) {
                continue;
            }
        }
        let st = pr.status(&a.id);
        if let Some(want) = &status {
            if st != want {
                continue;
            }
        }
        if only_hidden && !a.hidden {
            continue;
        }
        if let Some(q) = &search {
            let hay = format!(
                "{} {} {} {} {}",
                a.title, a.description, a.collection, a.section, a.tags.join(" ")
            )
            .to_lowercase();
            if !hay.contains(q) {
                continue;
            }
        }
        matched += 1;
        if shown >= limit {
            continue;
        }
        shown += 1;
        let mark = match st {
            "done" => "[✓]",
            "doing" => "[~]",
            _ => "[ ]",
        };
        let hidden_mark = if a.hidden { " 隐藏" } else { "" };
        println!(
            "{mark} {}  v{:<4} {}  ·  {}｜{}（{}）{}{}",
            a.id,
            a.version,
            a.title,
            a.collection,
            a.description,
            a.reward_text(),
            hidden_mark,
            if pr.note(&a.id).is_empty() {
                String::new()
            } else {
                format!("  备注：{}", pr.note(&a.id))
            }
        );
    }
    if matched == 0 {
        println!("（没有匹配的成就）");
    } else if matched > shown {
        println!("共 {matched} 条匹配，显示前 {shown} 条（用 --limit 调整）");
    } else {
        println!("共 {matched} 条");
    }
    Ok(0)
}

// ---------------------------------------------------------------- resolve + annotate

fn resolve<'a>(ds: &'a Dataset, query: &str) -> Result<&'a Achievement, String> {
    let q = query.trim();
    if q.is_empty() {
        return Err("缺少成就 id 或标题关键词".to_string());
    }
    if let Some(a) = ds.achievements.iter().find(|a| a.id == q) {
        return Ok(a);
    }
    let lower = q.to_lowercase();
    let exact: Vec<&Achievement> = ds
        .achievements
        .iter()
        .filter(|a| a.title.to_lowercase() == lower)
        .collect();
    if exact.len() == 1 {
        return Ok(exact[0]);
    }
    let fuzzy: Vec<&Achievement> = ds
        .achievements
        .iter()
        .filter(|a| a.title.to_lowercase().contains(&lower))
        .collect();
    match fuzzy.len() {
        0 => Err(format!("找不到匹配「{query}」的成就")),
        1 => Ok(fuzzy[0]),
        n => {
            let mut msg = format!("「{query}」匹配到 {n} 条成就，请用 id 或更精确的标题：\n");
            for a in fuzzy.iter().take(10) {
                msg.push_str(&format!("  {}  v{}  {}（{}）\n", a.id, a.version, a.title, a.collection));
            }
            Err(msg.trim_end().to_string())
        }
    }
}

pub fn cmd_set_status(args: &[String], status: &str) -> Result<i32, String> {
    let p = parse_args(args, &["data", "progress"]);
    let query = p.pos.join(" ");
    let ds = load_dataset(&p)?;
    let mut pr = load_progress(&p);
    let a = resolve(&ds, &query)?;
    pr.set_status(&a.id, status);
    pr.save(&progress_path(&p))?;
    let label = match status {
        "done" => "已完成 ✓",
        "doing" => "进行中 ~",
        _ => "未完成",
    };
    println!("{} {} → {label}", a.id, a.title);
    Ok(0)
}

pub fn cmd_note(args: &[String]) -> Result<i32, String> {
    let p = parse_args(args, &["data", "progress"]);
    if p.pos.len() < 2 {
        return Err("用法: wuwa note <成就 id 或标题> <备注文字...>（备注传空串可清除）".to_string());
    }
    let query = p.pos[0].clone();
    let text = p.pos[1..].join(" ");
    let ds = load_dataset(&p)?;
    let mut pr = load_progress(&p);
    let a = resolve(&ds, &query)?;
    pr.set_note(&a.id, &text);
    pr.save(&progress_path(&p))?;
    if text.is_empty() {
        println!("{} {} → 已清除备注", a.id, a.title);
    } else {
        println!("{} {} → 备注已保存：{text}", a.id, a.title);
    }
    Ok(0)
}

// ---------------------------------------------------------------- stats

struct StatRow {
    label: String,
    done: usize,
    total: usize,
    reward_done: u32,
    reward_total: u32,
}

/// 星声合计：二选一组只计一次。
fn unique_reward<'a>(items: impl Iterator<Item = &'a Achievement>) -> u32 {
    let mut seen: std::collections::HashSet<&str> = std::collections::HashSet::new();
    let mut sum = 0u32;
    for a in items {
        if let Some(group) = a.exclusive.as_deref() {
            if !group.is_empty() && !seen.insert(group) {
                continue;
            }
        }
        sum += a.reward_amount;
    }
    sum
}

/// 二选一里因对方已完成而无法获得的成就 id（与 App 的口径一致）。
fn blocked_ids<'a>(ds: &'a Dataset, pr: &Progress) -> std::collections::HashSet<&'a str> {
    let mut groups: HashMap<&str, Vec<&'a Achievement>> = HashMap::new();
    for a in &ds.achievements {
        if let Some(group) = a.exclusive.as_deref() {
            if !group.is_empty() {
                groups.entry(group).or_default().push(a);
            }
        }
    }
    let mut blocked = std::collections::HashSet::new();
    for members in groups.values() {
        if members.len() != 2 {
            continue;
        }
        let a_done = pr.status(&members[0].id) == "done";
        let b_done = pr.status(&members[1].id) == "done";
        if a_done && !b_done {
            blocked.insert(members[1].id.as_str());
        } else if b_done && !a_done {
            blocked.insert(members[0].id.as_str());
        }
    }
    blocked
}

fn summarize<'a, I>(
    items: I,
    pr: &Progress,
    blocked: &std::collections::HashSet<&str>,
    label_of: impl Fn(&Achievement) -> String,
) -> Vec<StatRow>
where
    I: Iterator<Item = &'a Achievement>,
{
    let mut order: Vec<String> = Vec::new();
    let mut map: HashMap<String, StatRow> = HashMap::new();
    for a in items {
        if blocked.contains(a.id.as_str()) {
            continue;  // 无法获得的条目不计入总数与百分比
        }
        let key = label_of(a);
        let row = map.entry(key.clone()).or_insert_with(|| {
            order.push(key.clone());
            StatRow {
                label: key,
                done: 0,
                total: 0,
                reward_done: 0,
                reward_total: 0,
            }
        });
        row.total += 1;
        row.reward_total += a.reward_amount;
        if pr.status(&a.id) == "done" {
            row.done += 1;
            row.reward_done += a.reward_amount;
        }
    }
    order.into_iter().filter_map(|k| map.remove(&k)).collect()
}

fn pct(done: usize, total: usize) -> f64 {
    if total == 0 {
        0.0
    } else {
        done as f64 * 100.0 / total as f64
    }
}

pub fn cmd_stats(args: &[String]) -> Result<i32, String> {
    let p = parse_args(args, &["data", "progress"]);
    let ds = load_dataset(&p)?;
    let pr = load_progress(&p);

    let blocked = blocked_ids(&ds, &pr);
    let total = ds.achievements.len() - blocked.len();
    let done = ds.achievements.iter().filter(|a| pr.status(&a.id) == "done").count();
    let doing = total - done;
    let reward_total: u32 = unique_reward(ds.achievements.iter());
    let reward_done: u32 = ds
        .achievements
        .iter()
        .filter(|a| pr.status(&a.id) == "done")
        .map(|a| a.reward_amount)
        .sum();

    let by_section = summarize(ds.achievements.iter(), &pr, &blocked, |a| a.section.clone());
    let mut by_version = summarize(ds.achievements.iter(), &pr, &blocked, |a| a.version.clone());
    by_version.sort_by(|a, b| version_key(&a.label).cmp(&version_key(&b.label)));

    if p.has("json") {
        let row_json = |rows: &[StatRow]| {
            Json::Arr(
                rows.iter()
                    .map(|r| {
                        Json::Obj(vec![
                            ("label".into(), Json::Str(r.label.clone())),
                            ("done".into(), Json::Num(r.done as f64)),
                            ("total".into(), Json::Num(r.total as f64)),
                            ("rewardDone".into(), Json::Num(r.reward_done as f64)),
                            ("rewardTotal".into(), Json::Num(r.reward_total as f64)),
                        ])
                    })
                    .collect(),
            )
        };
        let out = Json::Obj(vec![
            ("total".into(), Json::Num(total as f64)),
            ("done".into(), Json::Num(done as f64)),
            ("doing".into(), Json::Num(doing as f64)),
            ("blocked".into(), Json::Num(blocked.len() as f64)),
            ("rewardTotal".into(), Json::Num(reward_total as f64)),
            ("rewardDone".into(), Json::Num(reward_done as f64)),
            ("bySection".into(), row_json(&by_section)),
            ("byVersion".into(), row_json(&by_version)),
        ]);
        println!("{}", out.to_compact());
        return Ok(0);
    }

    println!(
        "鸣潮成就进度 · 数据源：库街区 wiki「{}」（wiki 更新于 {}）",
        ds.source.title,
        if ds.source.wiki_updated_at.is_empty() { "未知" } else { &ds.source.wiki_updated_at }
    );
    println!(
        "总进度   {done} / {total}（{:.1}%）   星声 {reward_done} / {reward_total}   进行中 {doing}{}",
        pct(done, total),
        if blocked.is_empty() { String::new() } else { format!("   无法获得 {}", blocked.len()) }
    );
    println!();
    println!("按分组：");
    for r in &by_section {
        println!(
            "  {:<10} {:>4} / {:<4} {:>5.1}%   星声 {}/{}",
            r.label,
            r.done,
            r.total,
            pct(r.done, r.total),
            r.reward_done,
            r.reward_total
        );
    }
    println!();
    println!("按版本：");
    for r in &by_version {
        println!(
            "  v{:<5} {:>4} / {:<4} {:>5.1}%   星声 {}/{}",
            r.label,
            r.done,
            r.total,
            pct(r.done, r.total),
            r.reward_done,
            r.reward_total
        );
    }
    Ok(0)
}

// ---------------------------------------------------------------- export

fn md_escape(s: &str) -> String {
    s.replace('|', "\\|").replace('\n', " ")
}

pub fn cmd_export(args: &[String]) -> Result<i32, String> {
    let p = parse_args(args, &["data", "progress", "out"]);
    let ds = load_dataset(&p)?;
    let pr = load_progress(&p);
    let include_all = p.has("all");

    let blocked = blocked_ids(&ds, &pr);
    let total = ds.achievements.len() - blocked.len();
    let done: Vec<&Achievement> = ds.achievements.iter().filter(|a| pr.status(&a.id) == "done").collect();
    let doing: Vec<&Achievement> = ds
        .achievements
        .iter()
        .filter(|a| pr.status(&a.id) != "done" && !blocked.contains(a.id.as_str()))
        .collect();
    let reward_total: u32 = unique_reward(ds.achievements.iter());
    let reward_done: u32 = done.iter().map(|a| a.reward_amount).sum();
    let by_section = summarize(ds.achievements.iter(), &pr, &blocked, |a| a.section.clone());
    let mut by_version = summarize(ds.achievements.iter(), &pr, &blocked, |a| a.version.clone());
    by_version.sort_by(|a, b| version_key(&a.label).cmp(&version_key(&b.label)));

    let mut md = String::new();
    md.push_str("# 鸣潮成就进度报告\n\n");
    md.push_str(&format!(
        "- 数据源：库街区 wiki「{}」（item {}，wiki 更新于 {}）\n",
        ds.source.title,
        ds.source.wiki_item_id,
        if ds.source.wiki_updated_at.is_empty() { "未知" } else { &ds.source.wiki_updated_at }
    ));
    md.push_str(&format!("- 拉取时间：{}\n", ds.source.fetched_at));
    md.push_str(&format!("- 生成时间：{}\n", now_iso()));
    md.push_str(&format!(
        "- 总进度：**{} / {}（{:.1}%）**，星声 **{} / {}**，进行中 {}\n\n",
        done.len(),
        total,
        pct(done.len(), total),
        reward_done,
        reward_total,
        doing.len()
    ));

    md.push_str("## 分组进度\n\n| 分组 | 已完成 | 总数 | 完成率 | 星声 |\n|---|---:|---:|---:|---:|\n");
    for r in &by_section {
        md.push_str(&format!(
            "| {} | {} | {} | {:.1}% | {} / {} |\n",
            md_escape(&r.label),
            r.done,
            r.total,
            pct(r.done, r.total),
            r.reward_done,
            r.reward_total
        ));
    }
    md.push_str("\n## 版本进度\n\n| 版本 | 已完成 | 总数 | 完成率 | 星声 |\n|---|---:|---:|---:|---:|\n");
    for r in &by_version {
        md.push_str(&format!(
            "| {} | {} | {} | {:.1}% | {} / {} |\n",
            md_escape(&r.label),
            r.done,
            r.total,
            pct(r.done, r.total),
            r.reward_done,
            r.reward_total
        ));
    }

    md.push_str("\n## 已完成成就\n\n| 版本 | 分组 | 合集 | 成就 | 奖励 | 备注 |\n|---|---|---|---|---|---|\n");
    for a in &done {
        md.push_str(&format!(
            "| {} | {} | {} | {} | {} | {} |\n",
            a.version,
            md_escape(&a.section),
            md_escape(&a.collection),
            md_escape(&a.title),
            a.reward_text(),
            md_escape(pr.note(&a.id))
        ));
    }
    if done.is_empty() {
        md.push_str("| — | — | — | （暂无） | — | — |\n");
    }

    if !doing.is_empty() {
        md.push_str("\n## 进行中\n\n| 版本 | 分组 | 合集 | 成就 | 备注 |\n|---|---|---|---|---|\n");
        for a in &doing {
            md.push_str(&format!(
                "| {} | {} | {} | {} | {} |\n",
                a.version,
                md_escape(&a.section),
                md_escape(&a.collection),
                md_escape(&a.title),
                md_escape(pr.note(&a.id))
            ));
        }
    }

    if include_all {
        md.push_str("\n## 全部成就\n\n| 状态 | id | 版本 | 分组 | 合集 | 成就 | 描述 | 奖励 | 备注 |\n|---|---|---|---|---|---|---|---|---|\n");
        for a in &ds.achievements {
            let st = match pr.status(&a.id) {
                "done" => "✓",
                "doing" => "~",
                _ => " ",
            };
            md.push_str(&format!(
                "| {} | {} | {} | {} | {} | {} | {} | {} | {} |\n",
                st,
                a.id,
                a.version,
                md_escape(&a.section),
                md_escape(&a.collection),
                md_escape(&a.title),
                md_escape(&a.description),
                a.reward_text(),
                md_escape(pr.note(&a.id))
            ));
        }
    }

    match p.get("out") {
        Some(out) if out != "-" => {
            let path = PathBuf::from(&out);
            if let Some(parent) = path.parent() {
                if !parent.as_os_str().is_empty() {
                    std::fs::create_dir_all(parent)
                        .map_err(|e| format!("无法创建目录 {}: {e}", parent.display()))?;
                }
            }
            std::fs::write(&path, md).map_err(|e| format!("无法写入 {}: {e}", path.display()))?;
            println!("✓ 已导出报告：{}", path.display());
        }
        _ => print!("{md}"),
    }
    Ok(0)
}

// ---------------------------------------------------------------- enemies

pub fn cmd_enemies(args: &[String]) -> Result<i32, String> {
    let p = parse_args(args, &["data", "catalogue", "search", "kind", "level"]);
    let catalogue = p.get_or("catalogue", ENEMY_CATALOGUE_ID);
    let data_path = PathBuf::from(p.get_or("data", DEFAULT_ENEMY_PATH));
    println!("→ 正在拉取库街区 wiki 敌人图鉴 (catalogue {catalogue}) ...");
    let pulled = fetch::pull_enemies(&catalogue)?;
    let mut ds = EnemyDataset {
        schema: ENEMY_SCHEMA_VERSION,
        source: EnemySource {
            catalogue_id: pulled.catalogue_id.clone(),
            title: pulled.title.clone(),
            url: ENEMY_CATALOGUE_URL.to_string(),
            fetched_at: now_iso(),
            fingerprint: String::new(),
        },
        kinds: pulled.kinds,
        enemies: pulled.enemies,
    };
    ds.source.fingerprint = ds.compute_fingerprint();

    if let Ok(old) = EnemyDataset::load(&data_path) {
        if old.source.fingerprint == ds.source.fingerprint {
            println!("· 与本地图鉴一致，没有更新");
        } else {
            let added: Vec<&Enemy> = ds
                .enemies
                .iter()
                .filter(|e| !old.enemies.iter().any(|o| o.id == e.id))
                .collect();
            let removed: Vec<&Enemy> = old
                .enemies
                .iter()
                .filter(|o| !ds.enemies.iter().any(|e| e.id == o.id))
                .collect();
            println!(
                "· 发现更新：新增 {} 个敌人，移除 {} 个",
                added.len(),
                removed.len()
            );
            for e in added.iter().take(20) {
                println!("  + {}", e.name);
            }
            for e in removed.iter().take(20) {
                println!("  - {}", e.name);
            }
        }
    }
    ds.save(&data_path)?;

    let want_list =
        p.has("list") || p.has("json") || p.has("search") || p.has("kind") || p.has("level");
    if want_list {
        let search = p.get("search").map(|s| s.to_lowercase());
        let kind = p.get("kind");
        let level = p.get("level");
        let matched: Vec<&Enemy> = ds
            .enemies
            .iter()
            .filter(|e| {
                if let Some(k) = &kind {
                    if &e.kind != k && &e.special != k {
                        return false;
                    }
                }
                if let Some(l) = &level {
                    if &e.level != l {
                        return false;
                    }
                }
                if let Some(q) = &search {
                    let hay = format!(
                        "{} {} {} {} {}",
                        e.name,
                        e.level,
                        e.kind,
                        e.special,
                        e.materials.join(" ")
                    )
                    .to_lowercase();
                    if !hay.contains(q) {
                        return false;
                    }
                }
                true
            })
            .collect();
        if p.has("json") {
            let out = Json::Arr(matched.iter().map(|e| e.to_json()).collect());
            println!("{}", out.to_compact());
            return Ok(0);
        }
        for e in &matched {
            let level_text = if e.level.is_empty() { "—" } else { &e.level };
            let group_text = if !e.kind.is_empty() {
                e.kind.as_str()
            } else if !e.special.is_empty() {
                e.special.as_str()
            } else {
                "其他"
            };
            println!("{}  {}  [{}｜{}]  {}", e.id, e.name, level_text, group_text, e.image);
        }
        if matched.is_empty() {
            println!("（没有匹配的敌人）");
        } else {
            println!("共 {} 个敌人", matched.len());
        }
    }

    println!(
        "✓ 敌人图鉴：「{}」共 {} 个，已写入 {}",
        ds.source.title,
        ds.enemies.len(),
        data_path.display()
    );
    Ok(0)
}

// ---------------------------------------------------------------- dashboard

pub fn cmd_dashboard(args: &[String]) -> Result<i32, String> {
    let p = parse_args(args, &["data", "progress", "out"]);
    let ds = load_dataset(&p)?;
    let pr = load_progress(&p);
    let out = p.get_or("out", "web/index.html");
    let path = dashboard::generate(&ds, &pr, &out)?;
    println!("✓ 已生成仪表盘：{}", path.display());
    println!("  用浏览器打开即可（数据与进度已内嵌，离线可用）");
    Ok(0)
}

pub fn help_text() -> String {
    let mut s = String::new();
    s.push_str("wuwa — 鸣朝成就标注系统（命令行引擎）\n\n");
    s.push_str("用法: wuwa <命令> [参数]\n\n");
    s.push_str("命令:\n");
    s.push_str("  update [--id <wikiId>] [--check] [--data <path>]   拉取库街区 wiki 最新成就合集并更新本地数据\n");
    s.push_str("                                                   --check 只比对不写入，有更新时退出码为 2\n");
    s.push_str("  list [--version v] [--section s] [--collection c]\n");
    s.push_str("       [--status todo|doing|done] [--hidden] [--search q] [--limit n]   按条件列出成就\n");
    s.push_str("  done <id|标题>     标记为已完成\n");
    s.push_str("  doing <id|标题>    标记为进行中\n");
    s.push_str("  todo <id|标题>     标记为未完成\n");
    s.push_str("  note <id|标题> <备注文字...>   写入攻略/备注（传空串清除）\n");
    s.push_str("  stats [--json]     进度与星声统计（按分组、按版本）\n");
    s.push_str("  export [--out <file.md>] [--all]   导出 Markdown 进度报告\n");
    s.push_str("  dashboard [--out <file.html>]      生成离线 HTML 仪表盘（默认 web/index.html）\n");
    s.push_str("  enemies [--data <path>] [--catalogue id]   拉取库街区 wiki 敌人图鉴（含样貌图）并更新本地数据\n");
    s.push_str("       [--search q] [--kind 种类] [--level 级别] [--json]   列出敌人（默认只拉取并写入）\n");
    s.push_str("  help               显示本帮助\n\n");
    s.push_str("通用参数:\n");
    s.push_str("  --data <path>       成就数据集路径（默认 data/achievements.json）\n");
    s.push_str("  --progress <path>   进度文件路径（默认 data/progress.json）\n");
    s
}
