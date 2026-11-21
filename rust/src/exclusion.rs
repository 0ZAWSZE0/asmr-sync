use std::collections::HashSet;

use crate::api::{
    AppError, ExclusionRuleInput, ExclusionRuleKind, ExclusionRuleMatch, ExclusionRuleView,
};

#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct NormalizedExclusionRule {
    pub(crate) kind: ExclusionRuleKind,
    pub(crate) value: String,
}

pub(crate) fn normalize_exclusion_rule(
    input: &ExclusionRuleInput,
) -> Result<NormalizedExclusionRule, AppError> {
    let value = match input.kind {
        ExclusionRuleKind::FileExtension => normalize_extension(&input.value)?,
        ExclusionRuleKind::FolderPrefix => normalize_folder_prefix(&input.value)?,
        ExclusionRuleKind::PathContains => normalize_path_contains(&input.value)?,
    };
    Ok(NormalizedExclusionRule {
        kind: input.kind,
        value,
    })
}

pub(crate) fn normalized_rule_from_view(rule: &ExclusionRuleView) -> NormalizedExclusionRule {
    NormalizedExclusionRule {
        kind: rule.kind,
        value: rule.value.clone(),
    }
}

pub(crate) fn append_supplemental_rules(
    rules: &mut Vec<NormalizedExclusionRule>,
    supplemental_rules: Vec<ExclusionRuleInput>,
) -> Result<(), AppError> {
    let mut seen = rules
        .iter()
        .map(|rule| (rule.kind, rule.value.clone()))
        .collect::<HashSet<_>>();
    for supplemental in supplemental_rules {
        let rule = normalize_exclusion_rule(&supplemental)?;
        if seen.insert((rule.kind, rule.value.clone())) {
            rules.push(rule);
        }
    }
    Ok(())
}

pub(crate) fn matching_rules(
    path: &str,
    rules: &[NormalizedExclusionRule],
) -> Vec<ExclusionRuleMatch> {
    let path = path.replace('\\', "/").to_lowercase();
    rules
        .iter()
        .filter(|rule| match rule.kind {
            ExclusionRuleKind::FileExtension => file_extension(&path) == rule.value,
            ExclusionRuleKind::FolderPrefix => path.starts_with(&format!("{}/", rule.value)),
            ExclusionRuleKind::PathContains => path.contains(&rule.value),
        })
        .map(|rule| ExclusionRuleMatch {
            kind: rule.kind,
            value: rule.value.clone(),
        })
        .collect()
}

fn file_extension(path: &str) -> String {
    path.rsplit('/')
        .next()
        .and_then(|name| name.rsplit_once('.'))
        .filter(|(stem, extension)| !stem.is_empty() && !extension.is_empty())
        .map(|(_, extension)| extension.to_owned())
        .unwrap_or_default()
}

fn normalize_extension(raw: &str) -> Result<String, AppError> {
    let value = raw.trim().trim_start_matches('.').to_lowercase();
    if value.is_empty()
        || value.contains(['/', '\\', '.'])
        || value.chars().any(invalid_windows_character)
    {
        return Err(invalid_rule(
            "Extension rules must contain one extension without a path or wildcard.",
        ));
    }
    Ok(value)
}

fn normalize_folder_prefix(raw: &str) -> Result<String, AppError> {
    let raw = raw.trim();
    if raw.is_empty()
        || raw.starts_with(['/', '\\'])
        || raw
            .split(['/', '\\'])
            .next()
            .is_some_and(|first| first.len() >= 2 && first.as_bytes()[1] == b':')
    {
        return Err(invalid_rule(
            "Folder rules must be relative to the Work Root.",
        ));
    }

    let mut components = Vec::new();
    for component in raw.split(['/', '\\']) {
        if component.is_empty() && !components.is_empty() {
            continue;
        }
        if component.is_empty() || component == "." || component == ".." {
            return Err(invalid_rule(
                "Folder rules cannot contain empty, current, or parent components.",
            ));
        }
        validate_windows_component(component)?;
        components.push(component);
    }
    if components.is_empty() {
        return Err(invalid_rule("Folder rules cannot be empty."));
    }
    Ok(components.join("/").to_lowercase())
}

fn invalid_windows_character(character: char) -> bool {
    character <= '\u{1f}' || matches!(character, '<' | '>' | ':' | '"' | '|' | '?' | '*')
}

fn normalize_path_contains(raw: &str) -> Result<String, AppError> {
    let value = raw.trim().replace('\\', "/").to_lowercase();
    if value.is_empty() || value.chars().any(|c| c <= '\u{1f}') {
        return Err(invalid_rule(
            "Keyword rules must contain non-empty characters.",
        ));
    }
    Ok(value)
}

fn validate_windows_component(component: &str) -> Result<(), AppError> {
    if component.chars().any(invalid_windows_character) {
        return Err(invalid_rule(
            "Folder rules cannot contain Windows forbidden characters.",
        ));
    }
    if component.ends_with('.') || component.ends_with(' ') {
        return Err(invalid_rule("Folder names cannot end with a dot or space."));
    }
    let base = component
        .split('.')
        .next()
        .unwrap_or_default()
        .trim_end_matches([' ', '.'])
        .to_ascii_uppercase();
    let reserved = matches!(base.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || (base.len() == 4
            && (base.starts_with("COM") || base.starts_with("LPT"))
            && base.as_bytes()[3].is_ascii_digit()
            && base.as_bytes()[3] != b'0');
    if reserved {
        return Err(invalid_rule(
            "Folder rules cannot use Windows reserved device names.",
        ));
    }
    Ok(())
}

fn invalid_rule(message: &str) -> AppError {
    AppError::new("invalid_exclusion_rule", message)
}
