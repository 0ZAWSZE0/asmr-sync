import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_sync/app/app_controller.dart';
import 'package:asmr_sync/app/rust_app_controller.dart';
import 'package:asmr_sync/src/rust/api.dart' as bridge;

class FakePlaylistSavedSearchGateway implements PlaylistSavedSearchGateway {
  List<PlaylistOption> playlistOptions = const [];
  Object? playlistsError;
  List<SavedSearchRule> rules = const [];
  List<PlaylistSourceConfig>? savedPlaylists;
  SavedSearchRuleInput? createdRule;
  String? updatedRuleId;
  SavedSearchRuleInput? updatedRule;
  String? toggledRuleId;
  bool? toggledEnabled;
  String? deletedRuleId;

  @override
  Future<List<PlaylistOption>> playlists() async {
    final error = playlistsError;
    if (error != null) {
      throw error;
    }
    return playlistOptions;
  }

  @override
  Future<List<PlaylistSourceConfig>> savePlaylistSources(
    List<PlaylistSourceConfig> sources,
  ) async {
    savedPlaylists = sources;
    return sources;
  }

  @override
  Future<List<SavedSearchRule>> createSavedSearchRule(
    SavedSearchRuleInput input,
  ) async {
    createdRule = input;
    final rule = SavedSearchRule(
      id: '1',
      name: input.name,
      enabled: input.enabled,
      keywords: input.keywords,
      topN: input.topN,
      pageStart: input.pageStart,
      pageEnd: input.pageEnd,
      filters: input.filters,
    );
    rules = [...rules, rule];
    return rules;
  }

  @override
  Future<List<SavedSearchRule>> updateSavedSearchRule(
    String id,
    SavedSearchRuleInput input,
  ) async {
    updatedRuleId = id;
    updatedRule = input;
    rules = [
      for (final rule in rules)
        if (rule.id == id)
          SavedSearchRule(
            id: id,
            name: input.name,
            enabled: input.enabled,
            keywords: input.keywords,
            topN: input.topN,
            pageStart: input.pageStart,
            pageEnd: input.pageEnd,
            filters: input.filters,
          )
        else
          rule,
    ];
    return rules;
  }

  @override
  Future<List<SavedSearchRule>> setSavedSearchRuleEnabled(
    String id,
    bool enabled,
  ) async {
    toggledRuleId = id;
    toggledEnabled = enabled;
    rules = [
      for (final rule in rules)
        if (rule.id == id)
          SavedSearchRule(
            id: rule.id,
            name: rule.name,
            enabled: enabled,
            keywords: rule.keywords,
            topN: rule.topN,
            pageStart: rule.pageStart,
            pageEnd: rule.pageEnd,
            filters: rule.filters,
          )
        else
          rule,
    ];
    return rules;
  }

  @override
  Future<List<SavedSearchRule>> deleteSavedSearchRule(String id) async {
    deletedRuleId = id;
    rules = rules.where((rule) => rule.id != id).toList(growable: false);
    return rules;
  }
}

class PreviewAutomaticSourceGateway implements AutomaticSourceGateway {
  AutomaticSourcePreview? result;

  @override
  Future<List<AutomaticSourceConfig>> save(AutomaticSourceConfig config) async {
    return [config];
  }

  @override
  Future<AutomaticSourcePreview> preview() async {
    return result ??
        const AutomaticSourcePreview(
          candidates: [],
          sources: [],
          accountStatus: AccountStatus.loggedOut,
          accountUserName: null,
        );
  }
}

SavedSearchRuleInput searchInput({String name = '社团新作'}) {
  return SavedSearchRuleInput(
    name: name,
    enabled: true,
    keywords: const ['耳舐め'],
    topN: 20,
    pageStart: 1,
    pageEnd: 2,
    filters: const AutomaticSourceFilterConfig(
      circles: ['HONEY NOIR'],
      voiceActors: ['Fixture VA'],
      tags: ['耳舐め'],
    ),
  );
}

void main() {
  test('playlist listing auth failure exposes login-required state without selecting', () async {
    final gateway = FakePlaylistSavedSearchGateway()
      ..playlistsError = const bridge.AppError(
        code: 'login_required',
        message: 'expired',
      );
    final controller = RustAppController(
      playlistSavedSearchGateway: gateway,
      initialState: const AppState(
        initialized: true,
        accountStatus: AccountStatus.authenticated,
        accountUserName: 'alice',
      ),
    );
    addTearDown(controller.dispose);

    await controller.loadPlaylists();

    expect(controller.state.accountStatus, AccountStatus.loginExpired);
    expect(controller.state.playlistOptions, isEmpty);
    expect(controller.state.playlistOptionsError, contains('登录已失效'));
  });

  test(
    'controller loads playlist options and persists zero or more selections',
    () async {
      final gateway = FakePlaylistSavedSearchGateway()
        ..playlistOptions = const [
          PlaylistOption(
            playlistId: '00000000-0000-0000-0000-000000000001',
            name: '__SYS_PLAYLIST_MARKED',
            isSystem: true,
          ),
          PlaylistOption(
            playlistId: '00000000-0000-0000-0000-000000000002',
            name: 'Fixture playlist',
            isSystem: false,
          ),
        ];
      final controller = RustAppController(
        playlistSavedSearchGateway: gateway,
        initialState: const AppState(initialized: true),
      );
      addTearDown(controller.dispose);

      await controller.loadPlaylists();
      expect(controller.state.playlistOptions, gateway.playlistOptions);
      expect(controller.state.playlistOptionsError, isNull);

      const selected = [
        PlaylistSourceConfig(
          playlistId: '00000000-0000-0000-0000-000000000001',
          nameSnapshot: '__SYS_PLAYLIST_MARKED',
          maxPages: 3,
          filters: AutomaticSourceFilterConfig(),
        ),
      ];
      await controller.savePlaylistSources(selected);
      expect(gateway.savedPlaylists, selected);
      expect(controller.state.playlistSources, selected);

      await controller.savePlaylistSources(const []);
      expect(gateway.savedPlaylists, isEmpty);
      expect(controller.state.playlistSources, isEmpty);
    },
  );

  test(
    'controller creates edits toggles and deletes Saved Search Rules',
    () async {
      final gateway = FakePlaylistSavedSearchGateway();
      final controller = RustAppController(
        playlistSavedSearchGateway: gateway,
        initialState: const AppState(initialized: true),
      );
      addTearDown(controller.dispose);

      await controller.createSavedSearchRule(searchInput());
      expect(gateway.createdRule?.name, '社团新作');
      expect(controller.state.savedSearchRules.single.enabled, isTrue);

      final edit = searchInput(name: '编辑后的规则');
      await controller.updateSavedSearchRule('1', edit);
      expect(gateway.updatedRuleId, '1');
      expect(controller.state.savedSearchRules.single.name, '编辑后的规则');

      await controller.setSavedSearchRuleEnabled('1', false);
      expect(gateway.toggledRuleId, '1');
      expect(gateway.toggledEnabled, isFalse);
      expect(controller.state.savedSearchRules.single.enabled, isFalse);

      await controller.deleteSavedSearchRule('1');
      expect(gateway.deletedRuleId, '1');
      expect(controller.state.savedSearchRules, isEmpty);
    },
  );

  test('controller preview exposes playlist login state and public search candidates', () async {
    final automaticGateway = PreviewAutomaticSourceGateway()
      ..result = const AutomaticSourcePreview(
        candidates: [
          AutomaticCandidate(
            source: AutomaticSourceKind.savedSearch,
            sourceKey: 'saved-search:1',
            sourceLabel: '公开搜索',
            sourceRank: 1,
            workId: 'RJ01700554',
            title: '公开搜索结果',
            circle: 'Fixture circle',
            coverUrl: '',
            hasSubtitle: true,
            tags: ['耳舐め'],
            voiceActors: ['Fixture VA'],
            status: AutomaticCandidateStatus.included,
            filterReasons: [],
            excludedFiles: [],
            sizeBasis: CandidateSizeBasis.unavailable,
          ),
        ],
        sources: [
          AutomaticSourceResult(
            kind: AutomaticSourceKind.playlist,
            sourceKey: 'playlist:uuid',
            sourceLabel: '__SYS_PLAYLIST_MARKED',
            state: AutomaticSourcePreviewState.loginRequired,
            message: '请重新登录。',
            candidateCount: 0,
          ),
          AutomaticSourceResult(
            kind: AutomaticSourceKind.savedSearch,
            sourceKey: 'saved-search:1',
            sourceLabel: '公开搜索',
            state: AutomaticSourcePreviewState.ready,
            candidateCount: 1,
          ),
        ],
        accountStatus: AccountStatus.loginExpired,
        accountUserName: null,
      );
    final controller = RustAppController(
      automaticSourceGateway: automaticGateway,
      initialState: const AppState(initialized: true),
    );
    addTearDown(controller.dispose);

    await controller.previewAutomaticSources();

    expect(
      controller.state.automaticPreview?.sources.first.state,
      AutomaticSourcePreviewState.loginRequired,
    );
    expect(
      controller.state.automaticPreview?.candidates.single.source,
      AutomaticSourceKind.savedSearch,
    );
    expect(controller.state.accountStatus, AccountStatus.loginExpired);
  });
}
