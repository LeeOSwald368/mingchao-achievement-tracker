//! Generate a self-contained offline HTML dashboard from the dataset + progress.

use std::fs;
use std::path::PathBuf;

use crate::model::{Dataset, Progress};
use crate::util::now_iso;

const TEMPLATE: &str = include_str!("../templates/dashboard.html");

pub fn generate(ds: &Dataset, pr: &Progress, out: &str) -> Result<PathBuf, String> {
    let data_js = ds.to_json().to_compact().replace("</", "<\\/");
    let prog_js = pr.to_json().to_compact().replace("</", "<\\/");
    let html = TEMPLATE
        .replace("__WUWA_DATA__", &data_js)
        .replace("__WUWA_PROGRESS__", &prog_js)
        .replace("__WUWA_BUILT_AT__", &now_iso());

    let path = PathBuf::from(out);
    if let Some(parent) = path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("无法创建目录 {}: {e}", parent.display()))?;
        }
    }
    fs::write(&path, html).map_err(|e| format!("无法写入 {}: {e}", path.display()))?;
    Ok(path)
}
