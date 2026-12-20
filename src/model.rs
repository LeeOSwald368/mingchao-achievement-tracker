//! Data model + JSON (de)serialization for the achievement dataset and progress file.

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

use crate::json::Json;

pub const SCHEMA_VERSION: u32 = 1;
pub const DEFAULT_WIKI_ITEM_ID: &str = "1220879855033786368";
pub const DEFAULT_DATA_PATH: &str = "data/achievements.json";
pub const DEFAULT_PROGRESS_PATH: &str = "data/progress.json";

#[derive(Debug, Clone, PartialEq)]
pub struct Achievement {
    pub id: String,
    pub section: String,
    pub version: String,
    pub collection: String,
    pub title: String,
    pub description: String,
    pub reward_item: Option<String>,
    pub reward_amount: u32,
    pub hidden: bool,
    pub tags: Vec<String>,
    /// 二选一互斥组 id：同组的另一条成就与自己互斥。
    pub exclusive: Option<String>,
}

impl Achievement {
    pub fn reward_text(&self) -> String {
        match &self.reward_item {
            Some(item) if self.reward_amount > 0 => format!("{item}×{}", self.reward_amount),
            Some(item) => item.clone(),
            None => "—".to_string(),
        }
    }

    pub fn to_json(&self) -> Json {
        Json::Obj(vec![
            ("id".into(), Json::Str(self.id.clone())),
            ("section".into(), Json::Str(self.section.clone())),
            ("version".into(), Json::Str(self.version.clone())),
            ("collection".into(), Json::Str(self.collection.clone())),
            ("title".into(), Json::Str(self.title.clone())),
            ("description".into(), Json::Str(self.description.clone())),
            (
                "reward".into(),
                match &self.reward_item {
                    Some(item) => Json::Obj(vec![
                        ("item".into(), Json::Str(item.clone())),
                        ("amount".into(), Json::Num(self.reward_amount as f64)),
                    ]),
                    None => Json::Null,
                },
            ),
            ("hidden".into(), Json::Bool(self.hidden)),
            (
                "tags".into(),
                Json::Arr(self.tags.iter().cloned().map(Json::Str).collect()),
            ),
            (
                "exclusive".into(),
                match &self.exclusive {
                    Some(group) => Json::Str(group.clone()),
                    None => Json::Null,
                },
            ),
        ])
    }

    pub fn from_json(v: &Json) -> Result<Achievement, String> {
        let id = v.get_str("id").ok_or("achievement.id missing")?;
        let reward = v.get("reward");
        let (reward_item, reward_amount) = match reward {
            Some(r) if r.get_str("item").is_some() => (
                r.get_str("item"),
                r.get("amount").and_then(|a| a.as_f64()).unwrap_or(0.0) as u32,
            ),
            _ => (None, 0),
        };
        let tags = v
            .get("tags")
            .and_then(|t| t.as_arr())
            .map(|arr| arr.iter().filter_map(|x| x.as_str().map(String::from)).collect())
            .unwrap_or_default();
        Ok(Achievement {
            id,
            section: v.str_or("section", ""),
            version: v.str_or("version", ""),
            collection: v.str_or("collection", ""),
            title: v.str_or("title", ""),
            description: v.str_or("description", ""),
            reward_item,
            reward_amount,
            hidden: v.get("hidden").and_then(|h| h.as_bool()).unwrap_or(false),
            tags,
            exclusive: v.get_str("exclusive"),
        })
    }
}

#[derive(Debug, Clone, Default)]
pub struct Source {
    pub wiki_item_id: String,
    pub title: String,
    pub org: String,
    pub wiki_updated_at: String,
    pub fetched_at: String,
    pub fingerprint: String,
}

impl Source {
    pub fn to_json(&self) -> Json {
        Json::Obj(vec![
            ("wikiItemId".into(), Json::Str(self.wiki_item_id.clone())),
            ("title".into(), Json::Str(self.title.clone())),
            ("org".into(), Json::Str(self.org.clone())),
            ("wikiUpdatedAt".into(), Json::Str(self.wiki_updated_at.clone())),
            ("fetchedAt".into(), Json::Str(self.fetched_at.clone())),
            ("fingerprint".into(), Json::Str(self.fingerprint.clone())),
        ])
    }

    pub fn from_json(v: &Json) -> Source {
        Source {
            wiki_item_id: v.str_or("wikiItemId", ""),
            title: v.str_or("title", ""),
            org: v.str_or("org", ""),
            wiki_updated_at: v.str_or("wikiUpdatedAt", ""),
            fetched_at: v.str_or("fetchedAt", ""),
            fingerprint: v.str_or("fingerprint", ""),
        }
    }
}

#[derive(Debug, Clone)]
pub struct Dataset {
    pub schema: u32,
    pub source: Source,
    pub achievements: Vec<Achievement>,
}

impl Dataset {
    pub fn load(path: &Path) -> Result<Dataset, String> {
        let text = fs::read_to_string(path)
            .map_err(|e| format!("无法读取 {}: {e}（先运行 `wuwa update`）", path.display()))?;
        let root = Json::parse(&text).map_err(|e| format!("{} JSON 解析失败: {e}", path.display()))?;
        Dataset::from_json(&root)
    }

    pub fn from_json(root: &Json) -> Result<Dataset, String> {
        let schema = root.get("schema").and_then(|x| x.as_f64()).unwrap_or(0.0) as u32;
        let source = root
            .get("source")
            .map(Source::from_json)
            .unwrap_or_default();
        let arr = root
            .get("achievements")
            .and_then(|x| x.as_arr())
            .ok_or("achievements 缺失")?;
        let mut achievements = Vec::with_capacity(arr.len());
        for item in arr {
            achievements.push(Achievement::from_json(item)?);
        }
        Ok(Dataset {
            schema,
            source,
            achievements,
        })
    }

    pub fn to_json(&self) -> Json {
        Json::Obj(vec![
            ("schema".into(), Json::Num(self.schema as f64)),
            ("source".into(), self.source.to_json()),
            (
                "achievements".into(),
                Json::Arr(self.achievements.iter().map(|a| a.to_json()).collect()),
            ),
        ])
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)
                    .map_err(|e| format!("无法创建目录 {}: {e}", parent.display()))?;
            }
        }
        fs::write(path, self.to_json().to_pretty())
            .map_err(|e| format!("无法写入 {}: {e}", path.display()))
    }

    /// Stable content fingerprint over the achievement set.
    pub fn compute_fingerprint(&self) -> String {
        let mut buf = String::new();
        for a in &self.achievements {
            buf.push_str(&a.id);
            buf.push('\t');
            buf.push_str(&a.title);
            buf.push('\t');
            buf.push_str(&a.description);
            buf.push('\t');
            buf.push_str(&a.reward_text());
            buf.push('\n');
        }
        crate::util::fnv1a_hex(buf.as_bytes())
    }
}

#[derive(Debug, Clone)]
pub struct Entry {
    pub status: String,
    pub note: String,
    pub updated_at: String,
}

impl Default for Entry {
    fn default() -> Self {
        Entry {
            status: "todo".to_string(),
            note: String::new(),
            updated_at: String::new(),
        }
    }
}

impl Entry {
    pub fn to_json(&self) -> Json {
        Json::Obj(vec![
            ("status".into(), Json::Str(self.status.clone())),
            ("note".into(), Json::Str(self.note.clone())),
            ("updatedAt".into(), Json::Str(self.updated_at.clone())),
        ])
    }

    pub fn from_json(v: &Json) -> Entry {
        Entry {
            status: v.str_or("status", "todo"),
            note: v.str_or("note", ""),
            updated_at: v.str_or("updatedAt", ""),
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct Progress {
    pub entries: BTreeMap<String, Entry>,
}

impl Progress {
    pub fn load(path: &Path) -> Progress {
        match fs::read_to_string(path) {
            Ok(text) => match Json::parse(&text) {
                Ok(root) => Progress::from_json(&root),
                Err(_) => Progress::default(),
            },
            Err(_) => Progress::default(),
        }
    }

    pub fn from_json(root: &Json) -> Progress {
        let mut entries = BTreeMap::new();
        if let Some(Json::Obj(map)) = root.get("entries") {
            for (k, v) in map {
                entries.insert(k.clone(), Entry::from_json(v));
            }
        }
        Progress { entries }
    }

    pub fn to_json(&self) -> Json {
        let mut map = Vec::with_capacity(self.entries.len());
        for (k, v) in &self.entries {
            map.push((k.clone(), v.to_json()));
        }
        Json::Obj(vec![
            ("schema".into(), Json::Num(SCHEMA_VERSION as f64)),
            ("updatedAt".into(), Json::Str(crate::util::now_iso())),
            ("entries".into(), Json::Obj(map)),
        ])
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)
                    .map_err(|e| format!("无法创建目录 {}: {e}", parent.display()))?;
            }
        }
        fs::write(path, self.to_json().to_pretty())
            .map_err(|e| format!("无法写入 {}: {e}", path.display()))
    }

    /// Status of an achievement: "todo" when absent or reset.
    pub fn status(&self, id: &str) -> &str {
        self.entries
            .get(id)
            .map(|e| e.status.as_str())
            .unwrap_or("todo")
    }

    pub fn note(&self, id: &str) -> &str {
        self.entries.get(id).map(|e| e.note.as_str()).unwrap_or("")
    }

    pub fn set_status(&mut self, id: &str, status: &str) {
        let entry = self.entries.entry(id.to_string()).or_default();
        entry.status = status.to_string();
        entry.updated_at = crate::util::now_iso();
        if entry.status == "todo" && entry.note.is_empty() {
            self.entries.remove(id);
        }
    }

    pub fn set_note(&mut self, id: &str, note: &str) {
        let entry = self.entries.entry(id.to_string()).or_default();
        entry.note = note.to_string();
        entry.updated_at = crate::util::now_iso();
        if entry.status == "todo" && entry.note.is_empty() {
            self.entries.remove(id);
        }
    }
}
