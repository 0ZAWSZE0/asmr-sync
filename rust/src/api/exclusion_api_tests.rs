use std::path::Path;
use std::sync::Arc;

use tempfile::TempDir;

use super::{
    AppError, ApplicationApi, ExclusionRuleInput, ExclusionRuleKind, RemoteFileEntry, WorkDetail,
};
use crate::application::PlatformVolumeResolver;
use crate::asmr_one::{AsmrOneApi, AsmrOneError, LoginSession, UserState};
use crate::credential_vault::CredentialVault;

struct OfflineAsmrOneApi;

impl AsmrOneApi for OfflineAsmrOneApi {
    fn login(&self, _name: &str, _password: &str) -> Result<LoginSession, AsmrOneError> {
        unreachable!("exclusion API tests do not log in")
    }

    fn current_user(&self, _token: &str) -> Result<Option<UserState>, AsmrOneError> {
        unreachable!("exclusion API tests have no stored session")
    }
}

struct EmptyCredentialVault;

impl CredentialVault for EmptyCredentialVault {
    fn read_token(&self) -> Result<Option<String>, AppError> {
        Ok(None)
    }

    fn write_token(&self, _token: &str) -> Result<(), AppError> {
        unreachable!("exclusion API tests do not write credentials")
    }

    fn delete_token(&self) -> Result<(), AppError> {
        unreachable!("exclusion API tests do not delete credentials")
    }
}

fn initialize_test_api(program_dir: &Path) -> Result<ApplicationApi, AppError> {
    ApplicationApi::initialize_with_dependencies(
        program_dir.to_string_lossy().into_owned(),
        Arc::new(PlatformVolumeResolver),
        Arc::new(OfflineAsmrOneApi),
        Arc::new(EmptyCredentialVault),
    )
}

fn entry(path: &str, size_bytes: i64) -> RemoteFileEntry {
    let name = path
        .rsplit('/')
        .next()
        .expect("fixture file name")
        .to_owned();
    RemoteFileEntry {
        path: path.to_owned(),
        name,
        depth: i32::try_from(path.matches('/').count()).expect("fixture depth"),
        is_directory: false,
        size_bytes,
        download_url: Some(format!("https://fixture.invalid/{path}")),
    }
}

fn work(entries: Vec<RemoteFileEntry>) -> WorkDetail {
    WorkDetail {
        work_id: "RJ01700554".to_owned(),
        title: "Exclusion fixture".to_owned(),
        circle: "Fixture circle".to_owned(),
        cover_url: String::new(),
        has_subtitle: true,
        file_count: i32::try_from(entries.len()).expect("fixture file count"),
        total_size_bytes: entries.iter().map(|entry| entry.size_bytes).sum(),
        tree: entries,
    }
}

#[test]
fn exclusion_rules_are_normalized_persisted_updated_and_deleted() {
    let program_dir = TempDir::new().expect("program directory");
    let library_root = program_dir.path().join("library");
    let finalize_directory = program_dir.path().join("finalize");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    api.save_settings(
        library_root.to_string_lossy().into_owned(),
        finalize_directory.to_string_lossy().into_owned(),
    )
    .expect("settings should save");

    assert!(api.exclusion_rules().expect("rules should load").is_empty());

    let with_extension = api
        .add_exclusion_rule(ExclusionRuleInput {
            kind: ExclusionRuleKind::FileExtension,
            value: " .MP3 ".to_owned(),
        })
        .expect("an extension rule should be accepted");
    assert_eq!(with_extension.len(), 1);
    assert_eq!(with_extension[0].kind, ExclusionRuleKind::FileExtension);
    assert_eq!(with_extension[0].value, "mp3");

    let with_folder = api
        .add_exclusion_rule(ExclusionRuleInput {
            kind: ExclusionRuleKind::FolderPrefix,
            value: " Bonus\\CD2\\ ".to_owned(),
        })
        .expect("a relative folder rule should be accepted");
    assert_eq!(with_folder.len(), 2);
    let folder_rule = with_folder
        .iter()
        .find(|rule| rule.kind == ExclusionRuleKind::FolderPrefix)
        .expect("folder rule should be listed");
    assert_eq!(folder_rule.value, "bonus/cd2");

    assert_eq!(
        std::fs::read_dir(&library_root)
            .expect("library root should exist")
            .count(),
        0,
        "saved exclusion rules must not write into the Library Root"
    );

    let restarted = initialize_test_api(program_dir.path()).expect("application should restart");
    assert_eq!(
        restarted.exclusion_rules().expect("rules should reload"),
        with_folder
    );

    let edited = restarted
        .update_exclusion_rule(
            folder_rule.id,
            ExclusionRuleInput {
                kind: ExclusionRuleKind::FolderPrefix,
                value: "Extras/".to_owned(),
            },
        )
        .expect("the folder rule should be editable");
    assert!(
        edited.iter().any(|rule| {
            rule.id == folder_rule.id
                && rule.kind == ExclusionRuleKind::FolderPrefix
                && rule.value == "extras"
        }),
        "the normalized edited value should be returned"
    );

    let remaining = restarted
        .delete_exclusion_rule(folder_rule.id)
        .expect("the folder rule should be deletable");
    assert_eq!(remaining.len(), 1);
    assert_eq!(remaining[0].kind, ExclusionRuleKind::FileExtension);
    assert_eq!(
        initialize_test_api(program_dir.path())
            .expect("application should restart")
            .exclusion_rules()
            .expect("rules should reload"),
        remaining
    );
}

#[test]
fn exclusion_rules_reject_unsafe_values_duplicates_and_unknown_ids() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");

    for (kind, value) in [
        (ExclusionRuleKind::FileExtension, ""),
        (ExclusionRuleKind::FileExtension, " . "),
        (ExclusionRuleKind::FileExtension, ".tar.gz"),
        (ExclusionRuleKind::FileExtension, "mp3/wav"),
        (ExclusionRuleKind::FileExtension, "*"),
        (ExclusionRuleKind::FolderPrefix, ""),
        (ExclusionRuleKind::FolderPrefix, "."),
        (ExclusionRuleKind::FolderPrefix, ".."),
        (ExclusionRuleKind::FolderPrefix, "/absolute"),
        (ExclusionRuleKind::FolderPrefix, r"\\server\share"),
        (ExclusionRuleKind::FolderPrefix, r"C:\absolute"),
        (ExclusionRuleKind::FolderPrefix, "extras/../secret"),
        (ExclusionRuleKind::FolderPrefix, "extras/*"),
        (ExclusionRuleKind::FolderPrefix, "CON"),
        (ExclusionRuleKind::FolderPrefix, "trailing."),
    ] {
        let error = api
            .add_exclusion_rule(ExclusionRuleInput {
                kind,
                value: value.to_owned(),
            })
            .expect_err("unsafe exclusion rule must be rejected");
        assert_eq!(error.code, "invalid_exclusion_rule", "value: {value:?}");
    }
    assert!(
        api.exclusion_rules().expect("rules should load").is_empty(),
        "rejected rules must not be persisted"
    );

    api.add_exclusion_rule(ExclusionRuleInput {
        kind: ExclusionRuleKind::FileExtension,
        value: "mp3".to_owned(),
    })
    .expect("valid rule should save");
    let duplicate = api
        .add_exclusion_rule(ExclusionRuleInput {
            kind: ExclusionRuleKind::FileExtension,
            value: ".MP3".to_owned(),
        })
        .expect_err("equivalent normalized rule must be rejected");
    assert_eq!(duplicate.code, "duplicate_exclusion_rule");

    let unknown = api
        .update_exclusion_rule(
            999_999,
            ExclusionRuleInput {
                kind: ExclusionRuleKind::FolderPrefix,
                value: "extras".to_owned(),
            },
        )
        .expect_err("an unknown rule id must not create a rule");
    assert_eq!(unknown.code, "exclusion_rule_not_found");
}

#[test]
fn default_manual_selection_matches_global_and_supplemental_rules_case_insensitively() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    api.add_exclusion_rule(ExclusionRuleInput {
        kind: ExclusionRuleKind::FileExtension,
        value: ".MP3".to_owned(),
    })
    .expect("extension rule should save");
    api.add_exclusion_rule(ExclusionRuleInput {
        kind: ExclusionRuleKind::FolderPrefix,
        value: "Bonus\\CD2".to_owned(),
    })
    .expect("folder rule should save");

    let plan = api
        .plan_manual_download_defaults(
            work(vec![
                entry("disc/A.MP3", 10),
                entry("disc/notes.TXT", 20),
                entry("Bonus/CD2/secret.txt", 30),
                entry("Bonus/CD2-extra/keep.txt", 40),
                entry("Bonus/README.txt", 50),
            ]),
            vec![ExclusionRuleInput {
                kind: ExclusionRuleKind::FolderPrefix,
                value: "DISC/".to_owned(),
            }],
        )
        .expect("the selection should be planned");

    assert_eq!(
        plan.selected_paths,
        vec![
            "Bonus/CD2-extra/keep.txt".to_owned(),
            "Bonus/README.txt".to_owned(),
        ]
    );
    assert_eq!(plan.selected_count, 2);
    assert_eq!(plan.selected_size_bytes, 90);
    assert_eq!(plan.excluded_files.len(), 3);
    assert_eq!(plan.excluded_files[0].path, "disc/A.MP3");
    assert_eq!(
        plan.excluded_files[0].matched_rules,
        vec![
            super::ExclusionRuleMatch {
                kind: ExclusionRuleKind::FileExtension,
                value: "mp3".to_owned(),
            },
            super::ExclusionRuleMatch {
                kind: ExclusionRuleKind::FolderPrefix,
                value: "disc".to_owned(),
            },
        ]
    );
    assert_eq!(plan.excluded_files[1].path, "disc/notes.TXT");
    assert_eq!(plan.excluded_files[2].path, "Bonus/CD2/secret.txt");
    assert_eq!(
        api.exclusion_rules().expect("global rules should remain"),
        vec![
            super::ExclusionRuleView {
                id: 1,
                kind: ExclusionRuleKind::FileExtension,
                value: "mp3".to_owned(),
            },
            super::ExclusionRuleView {
                id: 2,
                kind: ExclusionRuleKind::FolderPrefix,
                value: "bonus/cd2".to_owned(),
            },
        ],
        "supplemental rules must not be persisted as global rules"
    );
}

#[test]
fn audio_priority_applies_rules_before_format_fallback_and_variant_filtering() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    api.add_exclusion_rule(ExclusionRuleInput {
        kind: ExclusionRuleKind::FileExtension,
        value: "mp3".to_owned(),
    })
    .expect("extension rule should save");

    let fallback_to_wav = api
        .plan_audio_priority_download(work(vec![
            entry("disc/track.mp3", 10),
            entry("disc/track.mp3.vtt", 1),
            entry("disc/track.wav", 20),
            entry("disc/track.wav.vtt", 2),
            entry("disc/track.flac", 30),
            entry("disc/track.flac.vtt", 3),
            entry("cover.jpg", 4),
        ]))
        .expect("WAV should be used after MP3 is excluded");
    assert_eq!(
        fallback_to_wav.selected_paths,
        vec![
            "disc/track.wav".to_owned(),
            "disc/track.wav.vtt".to_owned(),
            "cover.jpg".to_owned(),
        ]
    );

    api.add_exclusion_rule(ExclusionRuleInput {
        kind: ExclusionRuleKind::FileExtension,
        value: "wav".to_owned(),
    })
    .expect("WAV exclusion should save");
    let fallback_to_flac = api
        .plan_audio_priority_download(work(vec![
            entry("track.wav", 20),
            entry("track.wav.vtt", 2),
            entry("track.flac", 30),
            entry("track.flac.vtt", 3),
            entry("script.txt", 5),
        ]))
        .expect("FLAC should remain available");
    assert_eq!(
        fallback_to_flac.selected_paths,
        vec![
            "track.flac".to_owned(),
            "track.flac.vtt".to_owned(),
            "script.txt".to_owned(),
        ]
    );

    let supplemental_program_dir = TempDir::new().expect("supplemental program directory");
    let supplemental_api = initialize_test_api(supplemental_program_dir.path())
        .expect("supplemental application should initialize");
    let supplemental_exclusion = supplemental_api
        .plan_audio_priority_download_with_supplemental_rules(
            work(vec![entry("track.mp3", 10), entry("track.flac", 30)]),
            vec![ExclusionRuleInput {
                kind: ExclusionRuleKind::FileExtension,
                value: "flac".to_owned(),
            }],
        )
        .expect("supplemental rules should participate in audio planning");
    assert_eq!(supplemental_exclusion.selected_paths, vec!["track.mp3"]);

    for extension in ["flac"] {
        api.add_exclusion_rule(ExclusionRuleInput {
            kind: ExclusionRuleKind::FileExtension,
            value: extension.to_owned(),
        })
        .expect("audio exclusion should save");
    }
    let no_allowed_audio = api
        .plan_audio_priority_download(work(vec![
            entry("track.mp3", 10),
            entry("track.wav", 20),
            entry("track.flac", 30),
            entry("cover.jpg", 5),
        ]))
        .expect_err("all excluded audio formats should leave no priority choice");
    assert_eq!(no_allowed_audio.code, "no_audio_format_available");
}

#[test]
fn path_contains_rule_matches_folder_and_file_names_case_insensitively() {
    let program_dir = TempDir::new().expect("program directory");
    let api = initialize_test_api(program_dir.path()).expect("application should initialize");
    api.add_exclusion_rule(ExclusionRuleInput {
        kind: ExclusionRuleKind::PathContains,
        value: "SEなし".to_owned(),
    })
    .expect("keyword rule should save");
    api.add_exclusion_rule(ExclusionRuleInput {
        kind: ExclusionRuleKind::PathContains,
        value: "Bonus".to_owned(),
    })
    .expect("case-insensitive keyword rule should save");

    let plan = api
        .plan_manual_download_defaults(
            work(vec![
                entry("01_通常版/track.mp3", 10),
                entry("02_SEなし版/track.mp3", 10),
                entry("01_通常版/track_seなし.mp3", 10),
                entry("extra/my_bonus_cover.jpg", 10),
            ]),
            Vec::new(),
        )
        .expect("manual defaults should plan");

    assert_eq!(plan.selected_paths, vec!["01_通常版/track.mp3"]);
    assert_eq!(plan.excluded_files.len(), 3);
}
