import '../src/rust/api.dart' as bridge;

const Map<String, String> _bridgeErrorMessages = {
  'application_shutting_down': '应用正在退出，暂时无法启动新的下载。',
  'asmr_one_invalid_response': 'ASMR.one 返回了无法识别的响应。',
  'asmr_one_unavailable': '无法连接 ASMR.one，请检查网络后重试。',
  'automatic_download_budget_accounting_error': '自动下载预算记账异常，任务已停止。',
  'automatic_download_budget_exhausted': '今日自动下载字节预算不足，任务已暂停或候选保持待处理。',
  'automatic_download_failed': '自动下载失败，请查看下载任务详情。',
  'automatic_new_work_budget_exhausted': '今日新自动作品数量已达上限，剩余候选已保留。',
  'automatic_sync_in_progress': '自动同步正在运行，请等待本次执行结束。',
  'automatic_sync_timeout': '自动同步等待下载超时，请检查下载任务状态。',
  'candidate_remote_tree_unavailable': '无法读取该作品的文件树，请稍后重试。',
  'catalog_malformed': 'ASMR.one 返回的数据为空或格式异常，请稍后重试。',
  'catalog_unavailable': '无法读取 ASMR.one 作品目录，请检查网络后重试。',
  'credential_storage_unavailable': '无法访问 Windows 凭据管理器。',
  'database_unavailable': '无法读写本地数据库，请检查程序目录权限。',
  'different_volumes': '媒体库根目录与网络盘最终目录必须位于同一磁盘卷。',
  'disk_space_unavailable': '无法检查磁盘剩余空间，请检查磁盘连接和权限。',
  'download_aborted': '同一作品中的其他文件已停止，当前下载已中止。',
  'download_client_unavailable': '无法创建下载网络客户端，请重启应用后重试。',
  'download_http_error': 'ASMR.one 拒绝或无法提供下载文件，请稍后重试。',
  'download_incomplete': '并非所有选中文件都已完成，任务未提交。',
  'download_in_progress': '已有下载任务正在运行，请等待其结束。',
  'download_network_error': '下载网络连接失败，请检查网络后重试。',
  'download_not_cleanable': '当前状态不能清理暂存文件。',
  'download_not_resumable': '当前任务状态不能继续或重试。',
  'download_not_running': '下载任务当前没有运行，无法暂停。',
  'download_range_error': '服务器未能按断点位置继续传输，请重试或清理暂存后重新下载。',
  'download_read_error': '读取下载数据失败，请检查网络后重试。',
  'download_size_overflow': '下载字节数超出支持范围，任务已停止。',
  'download_stopping': '下载正在停止，请稍后再继续。',
  'download_task_metadata_missing': '下载任务元数据缺失，无法继续；请清理暂存后重新创建任务。',
  'download_task_not_found': '下载任务已不存在，请刷新下载队列后重试。',
  'download_worker_unavailable': '下载工作线程启动失败，请重启应用后重试。',
  'duplicate_exclusion_rule': '已存在等效的排除规则。',
  'empty_download_selection': '该作品没有可下载的文件。',
  'empty_remote_tree': '该作品没有可预览的远程文件。',
  'exclusion_rule_not_found': '该排除规则已不存在，请刷新后重试。',
  'finalize_directory': '网络盘最终目录无效，请重新保存设置。',
  'finalize_failed': '无法把文件复制到网络盘最终目录，请检查空间和权限。',
  'finalize_rename_unsupported': '网络盘最终目录不支持在下载前验证的同卷重命名，任务未开始下载。',
  'finalize_unavailable': '无法写入网络盘最终目录，请检查空间和权限。',
  'insufficient_disk_space': '磁盘剩余空间不足，无法开始下载。请清理空间后重试。',
  'internal_download_error': '下载工作线程异常退出，请重启应用后重试。',
  'invalid_automatic_schedule': '自动同步设置无效，请检查时间、时区、每日作品数和下载上限。',
  'invalid_automatic_source': '自动来源配置无效，请检查 Top N、页码、日期与筛选值。',
  'invalid_credentials': '用户名或密码错误。',
  'invalid_download_selection': '选择中包含不属于该作品的文件，请重新选择。',
  'invalid_download_settings': '请先在设置中配置并保存有效的媒体库根目录和网络盘最终目录。',
  'invalid_exclusion_rule': '排除规则无效，请检查扩展名或 Work Root 内的相对文件夹路径。',
  'invalid_finalize_directory': '网络盘最终目录必须是媒体库父目录下的独立目录，不能位于媒体库内。',
  'invalid_library_root': '媒体库根目录无效，且不能包含应用数据目录。',
  'invalid_log_retention': '日志保留天数无效，请输入允许的整数天数。',
  'invalid_playlist_source': '播放列表配置无效，请选择实际 UUID 列表并检查最大页数。',
  'invalid_program_directory': '便携程序目录无效，请将程序放在可写目录后重试。',
  'invalid_remote_path': '作品文件树包含不安全或 Windows 不兼容的路径，下载已拒绝。',
  'invalid_remote_tree': '作品文件树包含不安全、重复或无效的路径，无法制定下载计划。',
  'invalid_saved_search_rule': '搜索规则无效，请检查关键词、页码、Top N 与日期。',
  'invalid_search_query': '请输入搜索关键词。',
  'invalid_settings': '目录或应用设置无效，请检查路径和权限后重试。',
  'invalid_work_id': '作品编号格式无效，请输入有效的 RJ、VJ 或 BJ 编号。',
  'invalid_work_input': '作品 ID 或链接无效，请输入 RJ/VJ/BJ 编号或 ASMR.one 作品链接。',
  'library_unavailable': '无法访问媒体库中的目标目录，请检查网络盘连接和权限。',
  'log_storage_unavailable': '无法访问本地日志数据库，请检查程序目录权限。',
  'log_write_failed': '无法写入本地日志，请检查程序目录权限和磁盘空间。',
  'login_required': '登录已失效，请重新登录。',
  'no_audio_format_available': '该作品没有 MP3、WAV 或 FLAC 音频可选。',
  'overlay_staging_cleanup_failed': 'Overlay 暂存清理失败；媒体库未写入临时文件，下次启动会重试清理。',
  'overlay_staging_unavailable':
      '无法创建 Library Root 外的同卷 Overlay 暂存，请检查父目录权限和卷一致性。',
  'overlay_parent_not_directory': '目标文件的父路径不是目录，无法安全覆盖。',
  'overlay_replace_failed': '无法安全替换目标文件，未替换的文件保持不变。',
  'overlay_target_not_file': '目标同名位置不是普通文件，无法安全覆盖。',
  'overlay_temporary_failed': '无法在网络盘上创建安全替换副本，未替换的文件保持不变。',
  'pending_candidate_not_found': '该待处理候选已不存在或状态已变化，请刷新后重试。',
  'playlist_access_denied': '当前账号无权访问该播放列表或收藏夹。',
  'playlist_not_found': '播放列表不存在或当前账号不可见，请刷新后重试。',
  'saved_search_rule_not_found': '该搜索规则已不存在，请刷新后重试。',
  'size_mismatch': '下载文件大小与作品目录不一致，任务已停止。',
  'source_query_invalid': '来源请求无效，请检查播放列表和搜索规则。',
  'staging_cleanup_failed': '无法清理下载暂存文件，请检查目录权限。',
  'staging_unavailable': '无法创建应用临时目录中的暂存目录。',
  'staging_work_exists': '该作品的暂存目录已存在，请继续或清理现有任务后再重新下载。',
  'staging_write_failed': '无法写入应用临时目录，请检查程序目录权限和磁盘空间。',
  'storage_unavailable': '无法写入应用数据或临时目录，请检查目录权限。',
  'work_not_found': '未找到该作品，请检查作品 ID 或链接。',
  'work_root_commit_failed': '无法原子提交 Work Root，请检查目标目录是否被占用。',
  'work_root_exists': '目标 Work Root 已存在，未覆盖现有目录。',
  'work_root_missing': '目标 Work Root 已不存在，无法覆盖下载。',
  'work_root_not_directory': '目标 Work Root 同名位置不是普通目录，无法覆盖下载。',
};

String localizedBridgeError(String? code) {
  final mapped = code == null ? null : _bridgeErrorMessages[code];
  if (mapped != null) {
    return mapped;
  }
  final errorCode = code == null || code.isEmpty ? 'unknown' : code;
  return '操作失败，请稍后重试（错误码：$errorCode）。';
}

String unexpectedOperationMessage(
  Object error, {
  String fallback = '操作失败，请稍后重试。',
}) {
  if (error is bridge.AppError) {
    return localizedBridgeError(error.code);
  }
  return fallback;
}

String localizeTaskFailure(String? code, String rawMessage) {
  final mapped = code == null ? null : _bridgeErrorMessages[code];
  if (mapped != null) {
    return mapped;
  }
  return localizedBridgeError(code);
}

String settingsBridgeErrorMessage(
  bridge.AppError error, {
  bool startup = false,
}) {
  final message = switch (error.code) {
    'storage_unavailable' => '无法写入应用数据或临时目录，请检查目录权限。',
    'database_unavailable' => '无法初始化或写入本地数据库。',
    'invalid_library_root' => '媒体库根目录不能包含应用数据目录。',
    'invalid_finalize_directory' => '网络盘最终目录必须是媒体库父目录下的独立目录，不能位于媒体库内。',
    'different_volumes' => '媒体库根目录与网络盘最终目录必须位于同一磁盘卷。',
    'invalid_settings' => localizedBridgeError(error.code),
    'invalid_credentials' => '用户名或密码错误。',
    'asmr_one_unavailable' => '无法连接 ASMR.one，请检查网络后重试。',
    'asmr_one_invalid_response' => 'ASMR.one 返回了无法识别的响应。',
    'credential_storage_unavailable' => '无法访问 Windows 凭据管理器。',
    'login_required' => '登录已失效，请重新登录。',
    _ => localizedBridgeError(error.code),
  };
  return startup ? '无法启动 ASMR Sync：$message' : message;
}

String rulesBridgeErrorMessage(Object error) {
  if (error is bridge.AppError) {
    return switch (error.code) {
      'invalid_exclusion_rule' => '规则值无效，请检查扩展名或 Work Root 内的相对文件夹路径。',
      'duplicate_exclusion_rule' => '已存在等效的排除规则。',
      'exclusion_rule_not_found' => '该排除规则已不存在，请刷新后重试。',
      'database_unavailable' => '无法读写本地数据库中的排除规则。',
      _ => localizedBridgeError(error.code),
    };
  }
  return unexpectedOperationMessage(error, fallback: '保存排除规则失败，请稍后重试。');
}

String automaticScheduleBridgeErrorMessage(bridge.AppError error) {
  return switch (error.code) {
    'invalid_automatic_schedule' => '自动同步设置无效，请检查时间（HH:mm）、时区、每日作品数和下载上限。',
    'automatic_sync_in_progress' => '自动同步正在运行，请等待本次执行结束。',
    'automatic_new_work_budget_exhausted' => '今日新自动作品数量已达上限，剩余候选已保留。',
    'automatic_download_budget_exhausted' => '今日自动下载字节预算不足，任务已暂停或候选保持待处理。',
    'automatic_download_failed' => localizedBridgeError(error.code),
    'automatic_sync_timeout' => '自动同步等待下载超时，请检查下载任务状态。',
    'database_unavailable' => '无法读写自动同步设置或预算账本。',
    'asmr_one_unavailable' => '无法连接 ASMR.one，请稍后重试。',
    _ => localizedBridgeError(error.code),
  };
}

String automaticSourceBridgeErrorMessage(bridge.AppError error) {
  return switch (error.code) {
    'invalid_automatic_source' => '自动来源配置无效，请检查 Top N、页码、日期与筛选值。',
    'invalid_exclusion_rule' => '来源级排除规则无效，请检查扩展名或相对文件夹路径。',
    'database_unavailable' => '无法读写本地数据库中的自动来源配置。',
    'login_required' => '个性化推荐需要重新登录 ASMR.one。',
    'asmr_one_unavailable' => '无法连接 ASMR.one，请稍后重试。',
    'asmr_one_invalid_response' => 'ASMR.one 返回了无法识别的来源数据。',
    _ => localizedBridgeError(error.code),
  };
}

String playlistSavedSearchBridgeErrorMessage(bridge.AppError error) {
  return switch (error.code) {
    'login_required' => 'ASMR.one 登录已失效，请重新登录后加载账户来源。',
    'playlist_access_denied' => '当前账号无权访问该播放列表/收藏夹。',
    'playlist_not_found' => '播放列表不存在或当前账号不可见，请刷新后重试。',
    'source_query_invalid' => '来源请求无效，请检查播放列表和搜索规则。',
    'invalid_playlist_source' => '播放列表配置无效，请选择实际 UUID 列表并检查最大页数。',
    'invalid_saved_search_rule' => '搜索规则无效，请检查关键词、页码、Top N 与日期。',
    'saved_search_rule_not_found' => '该搜索规则已不存在，请刷新后重试。',
    'asmr_one_unavailable' => '无法连接 ASMR.one，请稍后重试。',
    'asmr_one_invalid_response' => 'ASMR.one 返回了无法识别的来源数据。',
    'database_unavailable' => '无法读写本地自动来源数据库。',
    _ => localizedBridgeError(error.code),
  };
}

String discoveryBridgeErrorMessage(bridge.AppError error) {
  return switch (error.code) {
    'invalid_work_input' => '作品 ID 或链接无效，请输入 RJ/VJ/BJ 编号或 ASMR.one 作品链接。',
    'work_not_found' => '未找到该作品，请检查作品 ID 或链接。',
    'catalog_unavailable' => '无法连接 ASMR.one，请检查网络后重试。',
    'catalog_malformed' => 'ASMR.one 返回的数据为空或格式异常，请稍后重试。',
    'empty_remote_tree' => '该作品没有可预览的远程文件。',
    'invalid_search_query' => '请输入搜索关键词。',
    _ => localizedBridgeError(error.code),
  };
}

String selectionBridgeErrorMessage(bridge.AppError error) {
  return switch (error.code) {
    'empty_download_selection' => '请至少选择一个文件。',
    'invalid_download_selection' => '选择中包含不属于该作品的文件，请重新选择。',
    'no_audio_format_available' => '该作品没有 MP3、WAV 或 FLAC 音频可选。',
    'invalid_remote_path' ||
    'invalid_remote_tree' => '作品文件树包含不安全或重复的路径，无法制定下载计划。',
    _ => localizedBridgeError(error.code),
  };
}

String downloadBridgeErrorMessage(bridge.AppError error) {
  return downloadFailureMessage(error.code, error.message);
}

String downloadFailureMessage(String? code, String rawMessage) {
  return switch (code) {
    'invalid_download_settings' => '请先在设置中配置并保存有效的媒体库根目录和网络盘最终目录。',
    'work_root_exists' => '下载完成前目标 Work Root 已出现，未覆盖现有目录。请检查媒体库后重试。',
    'work_root_not_directory' => '目标 Work Root 同名位置是文件或其他非目录，无法覆盖下载。请移走后重试。',
    'work_root_missing' => '目标 Work Root 已不存在，无法覆盖下载。请重新检查媒体库。',
    'invalid_remote_path' ||
    'invalid_remote_tree' => '作品文件树包含不安全、重复或 Windows 不兼容的路径，下载已拒绝。',
    'empty_download_selection' => '该作品没有可下载的文件。',
    'download_in_progress' => '已有下载任务正在运行，请等待其结束。',
    'download_network_error' || 'download_read_error' => '下载网络连接失败，请检查网络后重试。',
    'download_http_error' => 'ASMR.one 拒绝或无法提供下载文件，请稍后重试。',
    'download_range_error' => '服务器未能按断点位置继续传输，请重试或清理暂存后重新下载。',
    'insufficient_disk_space' ||
    'disk_space_unavailable' => '磁盘剩余空间不足，无法开始下载。请清理空间后重试。',
    'download_stopping' => '下载正在停止，请稍后再继续。',
    'download_not_cleanable' => '当前状态不能清理暂存文件。',
    'staging_cleanup_failed' => '无法清理下载暂存文件，请检查目录权限。',
    'size_mismatch' => '下载文件大小与作品目录不一致，任务已停止。',
    'invalid_library_root' ||
    'invalid_finalize_directory' ||
    'different_volumes' => '媒体库根目录或网络盘最终目录无效，请重新保存设置。',
    'staging_unavailable' ||
    'staging_write_failed' => '无法写入应用临时目录，请检查程序目录权限和磁盘空间。',
    'finalize_unavailable' || 'finalize_failed' => '无法写入网络盘最终目录，请检查磁盘空间和目录权限。',
    'overlay_temporary_failed' ||
    'overlay_replace_failed' ||
    'overlay_parent_not_directory' ||
    'overlay_target_not_file' =>
      '无法安全替换目标文件，任务已停止；尚未替换的文件保持不变。请检查目标文件是否被占用或路径冲突。',
    'overlay_staging_cleanup_failed' => 'Overlay 暂存清理失败；媒体库未写入临时文件，下次启动会重试清理。',
    'overlay_staging_unavailable' =>
      '无法创建 Library Root 外的同卷 Overlay 暂存，请检查父目录权限和卷一致性。',
    'work_root_commit_failed' => '无法原子提交 Work Root，请检查目标目录是否被占用。',
    'download_worker_unavailable' ||
    'internal_download_error' => '下载工作线程失败，请重启应用后重试。',
    'download_paused' => '下载已暂停，可从暂存文件继续。',
    'download_cancelled' => '下载已取消，已完成的部分保留在应用暂存目录。',
    _ => localizeTaskFailure(code, rawMessage),
  };
}
