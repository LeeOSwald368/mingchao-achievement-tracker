//! 敌人图鉴（库街区 wiki 游戏图鉴 · 敌人 catalogue 1158）的数据模型与 JSON 读写。

use std::fs;
use std::path::Path;

use crate::json::Json;

pub const SCHEMA_VERSION: u32 = 1;
pub const ENEMY_CATALOGUE_ID: &str = "1158";
pub const DEFAULT_ENEMY_PATH: &str = "data/enemies.json";
pub const ENEMY_CATALOGUE_URL: &str = "https://wiki.kurobbs.com/mc/catalogue/list?fid=1099&sid=1158";

#[derive(Debug, Clone, PartialEq)]
pub struct Enemy {
    /// 图鉴条目 id（catalogue record id）。
    pub id: String,
    pub name: String,
    /// 敌人样貌图（库街区 CDN）。
    pub image: String,
    /// 对应的 wiki 词条 id；没有独立词条的敌人为空串。
    pub entry_id: String,
    /// 级别：海啸 / 怒涛 / 巨浪 / 轻波 / 人类敌对生物。
    pub level: String,
    /// 种类：呓语种 / 啸叫种 / … / 机傀。
    pub kind: String,
    /// 特殊分类：异相残象 / 梦魇残像。
    pub special: String,
    /// 掉落素材（wiki 标签）。
    pub materials: Vec<String>,
}

impl Enemy {
    pub fn to_json(&self) -> Json {
        Json::Obj(vec![
            ("id".into(), Json::Str(self.id.clone())),
            ("name".into(), Json::Str(self.name.clone())),
            ("image".into(), Json::Str(self.image.clone())),
            ("entryId".into(), Json::Str(self.entry_id.clone())),
            ("level".into(), Json::Str(self.level.clone())),
            ("kind".into(), Json::Str(self.kind.clone())),
            ("special".into(), Json::Str(self.special.clone())),
            (
                "materials".into(),
                Json::Arr(self.materials.iter().cloned().map(Json::Str).collect()),
            ),
        ])
    }

    pub fn from_json(v: &Json) -> Result<Enemy, String> {
        let id = v.get_str("id").ok_or("enemy.id missing")?;
        let materials = v
            .get("materials")
            .and_then(|m| m.as_arr())
            .map(|arr| {
                arr.iter()
                    .filter_map(|x| x.as_str().map(String::from))
                    .collect()
            })
            .unwrap_or_default();
        Ok(Enemy {
            id,
            name: v.str_or("name", ""),
            image: v.str_or("image", ""),
            entry_id: v.str_or("entryId", ""),
            level: v.str_or("level", ""),
            kind: v.str_or("kind", ""),
            special: v.str_or("special", ""),
            materials,
        })
    }
}

#[derive(Debug, Clone, Default)]
pub struct EnemySource {
    pub catalogue_id: String,
    pub title: String,
    pub url: String,
    pub fetched_at: String,
    pub fingerprint: String,
}

impl EnemySource {
    pub fn to_json(&self) -> Json {
        Json::Obj(vec![
            ("catalogueId".into(), Json::Str(self.catalogue_id.clone())),
            ("title".into(), Json::Str(self.title.clone())),
            ("url".into(), Json::Str(self.url.clone())),
            ("fetchedAt".into(), Json::Str(self.fetched_at.clone())),
            ("fingerprint".into(), Json::Str(self.fingerprint.clone())),
        ])
    }

    pub fn from_json(v: &Json) -> EnemySource {
        EnemySource {
            catalogue_id: v.str_or("catalogueId", ""),
            title: v.str_or("title", ""),
            url: v.str_or("url", ""),
            fetched_at: v.str_or("fetchedAt", ""),
            fingerprint: v.str_or("fingerprint", ""),
        }
    }
}

#[derive(Debug, Clone)]
pub struct EnemyDataset {
    pub schema: u32,
    pub source: EnemySource,
    /// wiki 分类顺序（「种类」标签顺序 + 异相残象 / 梦魇残像），用于图鉴分组排序。
    pub kinds: Vec<String>,
    pub enemies: Vec<Enemy>,
}

impl EnemyDataset {
    pub fn load(path: &Path) -> Result<EnemyDataset, String> {
        let text = fs::read_to_string(path)
            .map_err(|e| format!("无法读取 {}: {e}（先运行 `wuwa enemies`）", path.display()))?;
        let root = Json::parse(&text).map_err(|e| format!("{} JSON 解析失败: {e}", path.display()))?;
        EnemyDataset::from_json(&root)
    }

    pub fn from_json(root: &Json) -> Result<EnemyDataset, String> {
        let schema = root.get("schema").and_then(|x| x.as_f64()).unwrap_or(0.0) as u32;
        let source = root.get("source").map(EnemySource::from_json).unwrap_or_default();
        let kinds = root
            .get("kinds")
            .and_then(|k| k.as_arr())
            .map(|arr| {
                arr.iter()
                    .filter_map(|x| x.as_str().map(String::from))
                    .collect()
            })
            .unwrap_or_default();
        let arr = root
            .get("enemies")
            .and_then(|x| x.as_arr())
            .ok_or("enemies 缺失")?;
        let mut enemies = Vec::with_capacity(arr.len());
        for item in arr {
            enemies.push(Enemy::from_json(item)?);
        }
        Ok(EnemyDataset {
            schema,
            source,
            kinds,
            enemies,
        })
    }

    pub fn to_json(&self) -> Json {
        Json::Obj(vec![
            ("schema".into(), Json::Num(self.schema as f64)),
            ("source".into(), self.source.to_json()),
            (
                "kinds".into(),
                Json::Arr(self.kinds.iter().cloned().map(Json::Str).collect()),
            ),
            (
                "enemies".into(),
                Json::Arr(self.enemies.iter().map(|e| e.to_json()).collect()),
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

    /// 图鉴内容指纹：名字 + 样貌图 + 分类变化才算更新。
    pub fn compute_fingerprint(&self) -> String {
        let mut buf = String::new();
        for e in &self.enemies {
            buf.push_str(&e.id);
            buf.push('\t');
            buf.push_str(&e.name);
            buf.push('\t');
            buf.push_str(&e.image);
            buf.push('\t');
            buf.push_str(&e.level);
            buf.push('\t');
            buf.push_str(&e.kind);
            buf.push('\t');
            buf.push_str(&e.special);
            buf.push('\n');
        }
        crate::util::fnv1a_hex(buf.as_bytes())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_dataset() {
        let ds = EnemyDataset {
            schema: SCHEMA_VERSION,
            source: EnemySource {
                catalogue_id: "1158".into(),
                title: "敌人".into(),
                url: ENEMY_CATALOGUE_URL.into(),
                fetched_at: "2026-12-21T00:00:00Z".into(),
                fingerprint: "abc".into(),
            },
            kinds: vec!["机傀".into(), "梦魇残像".into()],
            enemies: vec![Enemy {
                id: "24204".into(),
                name: "玉冥蛇".into(),
                image: "https://example.invalid/a.png".into(),
                entry_id: "1553881580937854976".into(),
                level: "轻波".into(),
                kind: "机傀".into(),
                special: String::new(),
                materials: vec!["机傀枢芯".into()],
            }],
        };
        let json = ds.to_json();
        let back = EnemyDataset::from_json(&json).unwrap();
        assert_eq!(back.enemies, ds.enemies);
        assert_eq!(back.kinds, ds.kinds);
        assert_eq!(back.source.catalogue_id, "1158");
        assert_eq!(back.compute_fingerprint(), ds.compute_fingerprint());
    }

    #[test]
    fn missing_keys_default() {
        let v = Json::parse(r#"{"id":"1","name":"甲"}"#).unwrap();
        let e = Enemy::from_json(&v).unwrap();
        assert_eq!(e.name, "甲");
        assert_eq!(e.image, "");
        assert_eq!(e.entry_id, "");
        assert!(e.materials.is_empty());
    }
}
