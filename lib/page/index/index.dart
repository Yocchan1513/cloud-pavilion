import 'dart:convert';

import 'package:file_picker/file_picker.dart' hide FileType;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloudpavilion/api/FileApi.dart';
import 'package:cloudpavilion/api/WorkflowApi.dart';
import 'package:cloudpavilion/config/AppTheme.dart';
import 'package:cloudpavilion/config/AppWidgets.dart';
import 'package:cloudpavilion/enums/FileType.dart';
import 'package:cloudpavilion/model/FileItemModel.dart';
import 'package:cloudpavilion/model/FileListPage.dart';
import 'package:cloudpavilion/page/index/FileSelectionMixin.dart';
import 'package:cloudpavilion/page/index/trash.dart';
import 'package:cloudpavilion/page/index/search.dart';
import 'package:cloudpavilion/page/preview/AudioPlayerPage.dart';
import 'package:cloudpavilion/page/preview/PreviewPage.dart';
import 'package:cloudpavilion/page/tools/FolderPicker.dart';
import 'package:cloudpavilion/page/tools/OfflineDownloadPage.dart';
import '../../util/AudioPlayerService.dart';
import '../../util/DownloadManager.dart';
import '../../util/ErrorText.dart';
import '../../util/SpUtils.dart';
import '../../util/UploadManager.dart';
import '../../util/WorkflowTaskManager.dart';

/// 存储主页（列表 / 网格 / 多选）
/// 存储页视图：列表 / 网格 / 画廊（画廊为纯缩略图墙，全局共用）
enum _View { list, grid, gallery }

class Index extends StatefulWidget {
  /// 多选状态变化回调（用于隐藏底部主导航栏）
  final ValueChanged<bool>? onSelectionChanged;

  Index({super.key, this.onSelectionChanged});

  @override
  State<Index> createState() => _IndexState();
}

class _IndexState extends State<Index>
    with AutomaticKeepAliveClientMixin, FileSelectionMixin<Index> {
  late List<FileItemModel> currentList = [];
  // 视图与排序
  bool _isGridView = false;
  // 画廊模式（纯缩略图墙，全局共用）
  bool _isGallery = false;
  String _orderBy = '';
  String _orderDirection = '';
  // 文件夹导航栈（用于面包屑与返回上级）
  final List<FileItemModel> _folderStack = [];

  /// 下一页游标（游标分页；空串表示已到末页）
  String _nextToken = '';
  /// 列表总条数（服务端 pagination 返回值，0 表示未知）
  int _totalItems = 0;
  /// 是否正在加载下一页（防重复触发）
  bool _loadingMore = false;

  /// 是否还有更多文件可加载
  bool get _hasMore => _nextToken.isNotEmpty;

  /// 当前生效的视图
  _View get _currentView {
    if (_isGallery) return _View.gallery;
    return _isGridView ? _View.grid : _View.list;
  }

  /// 视图切换图标：显示「下一档」的图标（列表→网格→画廊→列表）
  IconData get _viewIcon {
    switch (_currentView) {
      case _View.list:
        return Icons.grid_view_outlined;
      case _View.grid:
        return Icons.photo_library_outlined;
      case _View.gallery:
        return Icons.view_list_outlined;
    }
  }

  @override
  ValueChanged<bool>? get onSelectionChanged => widget.onSelectionChanged;

  /// 批量操作完成后的列表刷新
  @override
  void afterAction() => _refresh();

  // 控件被创建的时候，会执行 initState
  @override
  void initState() {
    super.initState();
    // 文件夹打包下载（服务器压缩后自动下载）
    onFolderDownload = _downloadFolder;
    getRootFileList();
    _loadGridView();
    // 上传任务结束（完成/失败/取消）时刷新当前目录列表。
    // 监听 listChanged 而非 UploadManager 本身：后者在进度回调中每 250ms
    // 通知一次，直接监听会让上传期间持续重新拉取整个目录。
    UploadManager.instance.listChanged.addListener(_onUploadChanged);
    // 服务器端压缩/解压任务完成时刷新当前目录列表
    WorkflowTaskManager.instance.addListener(_onWorkflowTaskChanged);
  }

  /// 恢复全局视图模式（列表 / 网格 / 画廊）
  Future<void> _loadGridView() async {
    final values = await Future.wait([
      SpUtils.getBool('gridView'),
      SpUtils.getBool('galleryView'),
    ]);
    if (!mounted) return;
    setState(() {
      if (values[0] != _isGridView) _isGridView = values[0];
      if (values[1] != _isGallery) _isGallery = values[1];
    });
  }

  @override
  void dispose() {
    UploadManager.instance.listChanged.removeListener(_onUploadChanged);
    WorkflowTaskManager.instance.removeListener(_onWorkflowTaskChanged);
    super.dispose();
  }

  /// 上传任务结束时刷新当前目录列表
  void _onUploadChanged() {
    if (mounted) _refresh();
  }

  /// 服务器端压缩/解压任务完成时刷新当前目录列表
  void _onWorkflowTaskChanged() {
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // 订阅主题：深浅色切换时重建页面与文件图标配色
    Theme.of(context);
    return PopScope(
      canPop: !selectionMode && _folderStack.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (selectionMode) {
          // 多选模式下返回键优先退出多选
          setSelectionMode(false);
        } else if (_folderStack.isNotEmpty) {
          // 子目录内按系统返回键 → 返回上级
          _goUp();
        }
      },
      child: Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: pagePad),
            child: _buildHeader(),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (currentList.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(pagePad,
                            _folderStack.isEmpty ? 20 : 0, pagePad, 6),
                        child: SectionHeader(
                          title: 'すべてのファイル',
                          // 分页后 currentList 只是已加载部分：有总数时显示
                          // 「已加载/总数」，让用户知道下方还可继续加载
                          count: _totalItems > currentList.length
                              ? '${currentList.length}/$_totalItems'
                              : '${currentList.length}',
                          trailing: SortChip(
                            options: const [
                              SortOption('', 'デフォルト'),
                              SortOption('name', '名前順'),
                              SortOption('size', 'サイズ順'),
                              SortOption('updated_at', '更新日時順'),
                            ],
                            value: _orderBy,
                            direction: _orderDirection,
                            onChanged: _setOrder,
                            onToggleDirection: () {
                              setState(() {
                                _orderDirection = _orderDirection == 'desc'
                                    ? 'asc'
                                    : 'desc';
                              });
                              _refresh();
                            },
                          ),
                        ),
                      ),
                    ),
                  if (currentList.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: EmptyState(
                        icon: Icons.cloud_outlined,
                        title: 'ファイルがありません',
                        subtitle: '最初のファイルをアップロードしてみましょう',
                        actionLabel: 'ファイルをアップロード',
                        onAction: onUpload,
                      ),
                    )
                  else if (_currentView == _View.gallery)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 16),
                      sliver: SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4,
                          childAspectRatio: 1,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, index) =>
                              _buildGalleryItem(currentList[index]),
                          childCount: currentList.length,
                        ),
                      ),
                    )
                  else if (_isGridView)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                          pagePad, 6, pagePad, 16),
                      sliver: SliverGrid(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.82,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          _buildGridItem,
                          childCount: currentList.length,
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                          pagePad, 6, pagePad, 16),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          _buildListItem,
                          childCount: currentList.length,
                        ),
                      ),
                    ),
                  // 底部加载指示：还有下一页时展示，滚动到底自动续拉
                  if (_hasMore)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: selectionMode
          ? null
          : FloatingActionButton(
              onPressed: _showQuickMenu,
              backgroundColor: AppColors.primarySoft,
              foregroundColor: AppColors.primary,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              child: const Icon(Icons.add, size: 26),
            ),
      bottomNavigationBar: selectionMode ? buildActionBar() : null,
      ),
    );
  }

  /// 自定义头部
  Widget _buildHeader() {
    if (selectionMode) {
      return PageHeader(
        leading: IconTile(
          icon: Icons.close,
          onTap: exitSelection,
        ),
        title: '${selected.length}件選択中',
        actions: [
          TextButton(
            onPressed: () => selectAll(currentList),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              textStyle: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600),
            ),
            child: const Text('すべて選択'),
          ),
        ],
      );
    }
    // 顶部两行布局：上行返回箭头 + 右侧功能图标；下行独立面包屑
    return Padding(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 12,
        bottom: 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (_folderStack.isEmpty)
                Text(
                  'ファイル',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: AppColors.ink,
                  ),
                )
              else
                IconTile(
                  icon: Icons.arrow_back_ios_new,
                  filled: false,
                  compact: true,
                  onTap: _goUp,
                ),
              const Spacer(),
              // 音乐悬浮入口：仅后台播放时显示，节省顶部空间
              ListenableBuilder(
                listenable: AudioPlayerService.instance,
                builder: (context, _) {
                  if (!AudioPlayerService.instance.isActive) {
                    return const SizedBox.shrink();
                  }
                  return _headerAction(
                    IconTile(
                      icon: Icons.music_note,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const AudioPlayerPage()),
                      ),
                      child: Icon(Icons.music_note,
                          size: 22, color: AppColors.primary),
                    ),
                  );
                },
              ),
              _headerAction(
                IconTile(
                  icon: Icons.search,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SearchPage()),
                  ),
                ),
              ),
              // 视图切换：三态循环（列表→网格→画廊）
              _headerAction(
                IconTile(
                  icon: _viewIcon,
                  onTap: _cycleView,
                ),
              ),
              // 回收站入口（原三点菜单功能已分散到排序胶囊 / 悬浮按钮）
              _headerAction(
                IconTile(
                  icon: Icons.delete_outline,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TrashPage()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 面包屑独立成行，单行可横向滑动查看完整路径
          _buildBreadcrumb(),
        ],
      ),
    );
  }

  /// 头部操作项（与 PageHeader 一致的行间距）
  Widget _headerAction(Widget child) {
    return Padding(padding: const EdgeInsets.only(left: 6), child: child);
  }

  /// 悬浮按钮快捷菜单
  void _showQuickMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(pagePad),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              const SheetHandle(),
              const SizedBox(height: 16),
              Text(
                'クイック操作',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink3),
              ),
              const SizedBox(height: 12),
              _QuickAction(
                icon: Icons.file_upload_outlined,
                color: AppColors.primary,
                bg: AppColors.primarySoft,
                label: 'ファイルをアップロード',
                onTap: () {
                  Navigator.pop(ctx);
                  onUpload();
                },
              ),
              _QuickAction(
                icon: Icons.create_new_folder_outlined,
                color: FileType.IMAGE.fg,
                bg: FileType.IMAGE.bg,
                label: '新しいフォルダ',
                onTap: () {
                  Navigator.pop(ctx);
                  onCreateFolder();
                },
              ),
              _QuickAction(
                icon: Icons.note_add_outlined,
                color: FileType.AUDIO.fg,
                bg: FileType.AUDIO.bg,
                label: '新しいファイル',
                onTap: () {
                  Navigator.pop(ctx);
                  onCreateFile();
                },
              ),
              _QuickAction(
                icon: Icons.cloud_download_outlined,
                color: FileType.DOC.fg,
                bg: FileType.DOC.bg,
                label: 'オフラインダウンロード',
                onTap: () {
                  Navigator.pop(ctx);
                  _offlineDownload();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void getRootFileList() async {
    String menu = await SpUtils.getString('currentMenu');
    if (menu.isEmpty) {
      menu = FileApi.myRootUri;
      await SpUtils.setString('currentMenu', menu);
    }
    // 恢复上次浏览路径（面包屑栈）
    final restored = await _loadFolderStack();
    if (restored.isNotEmpty && restored.last.path != menu) {
      // 与当前目录不一致（如切换账号），丢弃旧栈
      restored.clear();
    }
    setState(() {
      _folderStack
        ..clear()
        ..addAll(restored);
    });
    _saveFolderStack();
    try {
      final data = await FileApi.listFiles(menu,
          orderBy: _orderBy, orderDirection: _orderDirection);
      if (!mounted) return;
      final page = FileListPage.fromData(data);
      setState(() {
        currentList = page.items;
        _nextToken = page.nextToken;
        _totalItems = page.totalItems;
      });
    } catch (e) {
      _showLoadError(e);
    }
  }

  void inDir(FileItemModel obj) async {
    if (!obj.isDir) return;
    await SpUtils.setString('currentMenu', obj.path);
    try {
      final data = await FileApi.listFiles(obj.path,
          orderBy: _orderBy, orderDirection: _orderDirection);
      if (!mounted) return;
      final page = FileListPage.fromData(data);
      setState(() {
        _folderStack.add(obj);
        currentList = page.items;
        _nextToken = page.nextToken;
        _totalItems = page.totalItems;
      });
      _saveFolderStack();
    } catch (e) {
      _showLoadError(e);
    }
  }

  /// 返回上级目录
  void _goUp() {
    if (_folderStack.isEmpty) return;
    final parent = _folderStack.length > 1
        ? _folderStack[_folderStack.length - 2]
        : null;
    _folderStack.removeLast();
    final menu = parent == null ? FileApi.myRootUri : parent.path;
    SpUtils.setString('currentMenu', menu);
    FileApi.listFiles(menu,
            orderBy: _orderBy, orderDirection: _orderDirection)
        .then((data) {
      if (!mounted) return;
      final page = FileListPage.fromData(data);
      setState(() {
        currentList = page.items;
        _nextToken = page.nextToken;
        _totalItems = page.totalItems;
      });
    }).catchError((Object e) {
      _showLoadError(e);
    });
    _saveFolderStack();
  }

  /// 面包屑导航（置于头部，每段可点击跳转；根目录显示「我的存储」）
  Widget _buildBreadcrumb() {
    final segments = <Widget>[
      _BreadcrumbSegment(
        label: 'マイファイル',
        active: _folderStack.isEmpty,
        onTap: _folderStack.isEmpty ? null : () => _jumpToLevel(0),
      ),
    ];
    for (var i = 0; i < _folderStack.length; i++) {
      final isLast = i == _folderStack.length - 1;
      segments.add(Text('›',
          style: TextStyle(
              fontSize: 16,
              height: 1,
              color: AppColors.ink3.withValues(alpha: 0.7))));
      segments.add(_BreadcrumbSegment(
        label: _folderStack[i].name,
        active: isLast,
        onTap: isLast ? null : () => _jumpToLevel(i + 1),
      ));
    }
    // 各段に左右 10px の余白を入れているため、全体を 10px 左へ寄せて
    // 文字の左端をタイトルと揃える
    return Transform.translate(
      offset: const Offset(-10, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: segments),
      ),
    );
  }

  /// 跳转到面包屑指定层级（index 为段序号，0 = 根目录）
  void _jumpToLevel(int index) {
    if (index < 0 || index > _folderStack.length) return;
    if (index == _folderStack.length) return;
    final target = index == 0 ? null : _folderStack[index - 1];
    _folderStack.removeRange(index, _folderStack.length);
    final menu = target == null ? FileApi.myRootUri : target.path;
    SpUtils.setString('currentMenu', menu);
    FileApi.listFiles(menu,
            orderBy: _orderBy, orderDirection: _orderDirection)
        .then((data) {
      if (!mounted) return;
      final page = FileListPage.fromData(data);
      setState(() {
        currentList = page.items;
        _nextToken = page.nextToken;
        _totalItems = page.totalItems;
      });
    }).catchError((Object e) {
      _showLoadError(e);
    });
    _saveFolderStack();
  }

  /// 持久化面包屑栈（保存 {name, path} 列表，重启后恢复）
  Future<void> _saveFolderStack() {
    final data =
        _folderStack.map((e) => {'name': e.name, 'path': e.path}).toList();
    return SpUtils.setString('folderStack', jsonEncode(data));
  }

  /// 读取持久化的面包屑栈
  Future<List<FileItemModel>> _loadFolderStack() async {
    final raw = await SpUtils.getString('folderStack');
    if (raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) {
        final m = e as Map<String, dynamic>;
        return FileItemModel(
          type: 1,
          id: '',
          name: m['name']?.toString() ?? '',
          size: 0,
          path: m['path']?.toString() ?? '',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _refresh() async {
    String menu = await SpUtils.getString('currentMenu');
    if (menu.isEmpty) menu = FileApi.myRootUri;
    // 下拉刷新：绕过列表缓存，成功后自动更新缓存
    try {
      final data = await FileApi.listFiles(menu,
          orderBy: _orderBy,
          orderDirection: _orderDirection,
          useCache: false);
      if (!mounted) return;
      final page = FileListPage.fromData(data);
      setState(() {
        currentList = page.items;
        _nextToken = page.nextToken;
        _totalItems = page.totalItems;
      });
    } catch (e) {
      _showLoadError(e);
    }
  }

  /// 加载下一页（滚动到底部时触发）
  ///
  /// Cloudreve V4 默认游标分页，翻页靠 [_nextToken]；末页时 [_nextToken]
  /// 为空串，直接短路。
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    _loadingMore = true;
    try {
      String menu = await SpUtils.getString('currentMenu');
      if (menu.isEmpty) menu = FileApi.myRootUri;
      final data = await FileApi.listFiles(menu,
          orderBy: _orderBy,
          orderDirection: _orderDirection,
          nextPageToken: _nextToken,
          useCache: false);
      if (!mounted) return;
      final page = FileListPage.fromData(data,
          loadedBefore: currentList.length);
      setState(() {
        currentList = [...currentList, ...page.items];
        _nextToken = page.nextToken;
        _totalItems = page.totalItems;
      });
      // 服务端返回空页但仍有 token：防止无限续拉，视为末页
      if (page.items.isEmpty) {
        setState(() => _nextToken = '');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(appSnack('続きを読み込めませんでした：${errorText(e, 'もう一度お試しください')}'));
      }
    } finally {
      _loadingMore = false;
    }
  }

  /// 列表加载失败提示（如登录态失效 / 网络异常），不打断页面状态
  void _showLoadError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appSnack('読み込みに失敗しました：${errorText(e, '下に引っ張って更新してください')}'));
  }

  /// 滚动到底部时自动加载下一页
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < 400) _loadMore();
    return false;
  }

  /// 设置排序字段并刷新
  void _setOrder(String field) {
    setState(() {
      _orderBy = field;
      if (field.isEmpty) _orderDirection = '';
    });
    _refresh();
  }

  /// 切换视图模式（全局生效并持久化）
  void _setGridView(bool grid) {
    setState(() => _isGridView = grid);
    SpUtils.setBool('gridView', grid);
  }

  /// 三态循环视图：列表→网格→画廊→列表
  void _cycleView() {
    switch (_currentView) {
      case _View.gallery:
        // 画廊 → 列表
        setState(() {
          _isGallery = false;
          _isGridView = false;
        });
        SpUtils.setBool('galleryView', false);
        SpUtils.setBool('gridView', false);
      case _View.grid:
        // 网格 → 画廊
        setState(() => _isGallery = true);
        SpUtils.setBool('galleryView', true);
      case _View.list:
        // 列表 → 网格
        _setGridView(true);
    }
  }

  /// 列表视图项
  Widget _buildListItem(BuildContext context, int index) {
    final obj = currentList[index];
    final isSelected = selectionMode && selected.contains(obj);
    return ItemEnter(
      child: FileRow(
      type: obj.type,
      name: obj.name,
      meta: _metaOf(obj),
      selected: isSelected,
      leading: selectionMode
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () => toggleSelect(obj),
                  child: RoundCheck(on: isSelected),
                ),
                const SizedBox(width: 12),
                FileTile(type: obj.type, name: obj.name),
              ],
            )
          : null,
      trailing: selectionMode
          ? null
          : Icon(Icons.chevron_right, size: 20, color: AppColors.ink3),
      onTap: () {
        if (selectionMode) {
          toggleSelect(obj);
        } else {
          _openFile(obj);
        }
      },
      onLongPress: (details) {
        // 与网格页一致：长按直接进入多选并选中当前项，底部展示操作栏
        if (!selectionMode) {
          setSelectionMode(true);
        }
        toggleSelect(obj);
      },
      ),
    );
  }

  /// 网格视图项
  Widget _buildGridItem(BuildContext context, int index) {
    final obj = currentList[index];
    final isSelected = selectionMode && selected.contains(obj);
    return ItemEnter(
      child: GestureDetector(
        onLongPressStart: (details) {
          if (!selectionMode) {
            setSelectionMode(true);
          }
          toggleSelect(obj);
        },
        onTap: () {
          if (selectionMode) {
            toggleSelect(obj);
          } else {
            _openFile(obj);
          }
        },
        child: Container(
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primarySoft : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                children: [
                  GridThumb(key: ValueKey(obj.path), file: obj, size: 58),
                  if (selectionMode)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: RoundCheck(on: isSelected),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                obj.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12, color: AppColors.ink, height: 1.3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 画廊项：方形大缩略图近全屏铺满、无文字；视频叠加小播放角标；支持多选
  Widget _buildGalleryItem(FileItemModel obj) {
    final isSelected = selectionMode && selected.contains(obj);
    return LayoutBuilder(
      builder: (context, constraints) {
        final tile = constraints.maxWidth;
        return GestureDetector(
          onLongPressStart: (details) {
            if (!selectionMode) {
              setSelectionMode(true);
            }
            toggleSelect(obj);
          },
          onTap: () {
            if (selectionMode) {
              toggleSelect(obj);
            } else {
              _openFile(obj);
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: AppColors.surface,
                child: GridThumb(
                    key: ValueKey(obj.path),
                    file: obj,
                    size: tile,
                    borderRadius: 0),
              ),
              // 视频小播放角标
              if (FileType.isVideo(obj.type, obj.name))
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.play_arrow,
                        size: 14, color: Colors.white),
                  ),
                ),
              // 多选勾选与选中高亮
              if (selectionMode)
                Positioned(
                  left: 6,
                  top: 6,
                  child: RoundCheck(on: isSelected),
                ),
              if (isSelected)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.22),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _metaOf(FileItemModel obj) {
    if (obj.isDir) {
      return 'フォルダ · ${_formatTime(obj.updatedAt)}';
    }
    return '${formatBytes(obj.size)} · ${_formatTime(obj.updatedAt)}';
  }

  /// 打开文件（文件夹进入，文件预览；音频进入播放页）
  void _openFile(FileItemModel obj) {
    if (obj.isDir) {
      inDir(obj);
      return;
    }
    if (FileType.isAudio(obj.type, obj.name)) {
      // 音频：以全站音频库为播放列表，定位到当前歌曲开始播放
      AudioPlayerService.instance.playFromLibrary(obj);
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AudioPlayerPage()),
      );
      return;
    }
    _openPreview(obj);
  }

  /// 打开文件预览（传入同目录列表以支持左右滑动切换；删除后返回刷新）
  Future<void> _openPreview(FileItemModel obj) async {
    final refreshed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PreviewPage(
          fileUri: obj.path,
          fileName: obj.name,
          siblings: currentList,
          initialIndex: currentList.indexOf(obj),
        ),
      ),
    );
    if (refreshed == true && mounted) _refresh();
  }

  /// 批量压缩为 ZIP
  Future<void> _batchCompress() async {
    final items = selected.toList();
    exitSelection();
    await onCompress(items);
  }

  /// 低频操作弹窗：压缩 / 解压
  void showMoreActions() {
    final hasArchive = selected.any((e) => _isArchiveFile(e.name));
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(pagePad),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              const SheetHandle(),
              const SizedBox(height: 16),
              Text(
                'その他の操作',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink3),
              ),
              const SizedBox(height: 12),
              _QuickAction(
                icon: Icons.drive_file_rename_outline,
                color: AppColors.primary,
                bg: AppColors.primarySoft,
                label: '名前を変更',
                onTap: () {
                  Navigator.pop(ctx);
                  batchRename(selected.toList());
                },
              ),
              _QuickAction(
                icon: Icons.drive_file_move_outline,
                color: FileType.IMAGE.fg,
                bg: FileType.IMAGE.bg,
                label: '移動 / コピー',
                onTap: () {
                  Navigator.pop(ctx);
                  batchMove(selected.toList());
                },
              ),
              _QuickAction(
                icon: Icons.archive_outlined,
                color: FileType.DOC.fg,
                bg: FileType.DOC.bg,
                label: 'ZIPに圧縮',
                onTap: () {
                  Navigator.pop(ctx);
                  _batchCompress();
                },
              ),
              if (hasArchive)
                _QuickAction(
                  icon: Icons.unarchive_outlined,
                  color: FileType.AUDIO.fg,
                  bg: FileType.AUDIO.bg,
                  label: '解凍',
                  onTap: () {
                    Navigator.pop(ctx);
                    _batchExtract();
                  },
                ),
              _QuickAction(
                icon: Icons.info_outline,
                color: AppColors.info,
                bg: AppColors.infoBg,
                label: '詳細',
                onTap: () {
                  Navigator.pop(ctx);
                  if (selected.length != 1) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context)
                        .showSnackBar(appSnack('詳細はファイルを1つだけ選んで表示してください'));
                    return;
                  }
                  final obj = selected.first;
                  showFileDetailSheet(context, obj.path, obj.name);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 批量解压（选中的压缩包解压到当前目录）
  Future<void> _batchExtract() async {
    final archives =
        selected.where((e) => _isArchiveFile(e.name)).toList();
    if (archives.isEmpty) return;
    final confirmed = await showConfirmDialog(
        '解凍', '選択した${archives.length}件の圧縮ファイルを、指定したフォルダに解凍しますか？');
    if (confirmed != true) return;
    final dir = await SpUtils.getString('currentMenu');
    if (!mounted) return;
    // 选择解压目标目录（默认当前目录）
    final pick = await FolderPicker.pick(
      context,
      startUri: dir.isEmpty ? FileApi.myRootUri : dir,
      allowCopy: false,
      title: '解凍先',
      confirmLabel: 'ここに解凍',
    );
    if (pick == null) return;
    exitSelection();
    for (final obj in archives) {
      try {
        final task = await WorkflowApi.extractArchive(obj.path, pick.uri);
        final id = task['id']?.toString() ?? '';
        WorkflowTaskManager.instance.track(id, '${obj.name} の解凍');
      } catch (_) {}
    }
    _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        appSnack('解凍を開始しました。完了したらお知らせします'));
  }

  /// 是否为可解压的压缩包
  bool _isArchiveFile(String name) {
    final dot = name.lastIndexOf('.');
    if (dot == -1 || dot == name.length - 1) return false;
    return const {'zip', '7z', 'rar'}
        .contains(name.substring(dot + 1).toLowerCase());
  }

  /// 轮询后台任务直到完成（超时返回 false）
  Future<bool> _pollTask(String id, {int timeoutSeconds = 120}) async {
    final deadline = DateTime.now().add(Duration(seconds: timeoutSeconds));
    while (DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(seconds: 2));
      try {
        final task = await WorkflowApi.findTaskById(id);
        if (task == null) continue;
        final status = task['status']?.toString() ?? '';
        if (status == 'completed') return true;
        if (status == 'error' || status == 'failed' || status == 'cancelled') {
          return false;
        }
      } catch (_) {}
    }
    return false;
  }

  String _formatTime(String? time) {
    if (time == null || time.isEmpty) return '';
    final dt = DateTime.tryParse(time);
    if (dt == null) return '';
    final local = dt.toLocal();
    return '${local.month.toString().padLeft(2, '0')}/${local.day.toString().padLeft(2, '0')}';
  }

  /// 文件夹打包下载：服务器压缩为 zip → 任务完成后自动下载
  Future<void> _downloadFolder(FileItemModel obj) async {
    final confirmed = await showConfirmDialog(
        'ZIPでダウンロード', '「${obj.name}」をZIPに圧縮して、この端末にダウンロードしますか？');
    if (confirmed != true) return;
    final dir = await SpUtils.getString('currentMenu');
    if (dir.isEmpty) return;
    final zipUri = '$dir/${Uri.encodeComponent('${obj.name}.zip')}';
    try {
      final task = await WorkflowApi.createArchive([obj.path], zipUri);
      final taskId = task['id']?.toString() ?? '';
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(appSnack('圧縮を開始しました。完了すると自動でダウンロードが始まります'));
      if (taskId.isNotEmpty) {
        final ok = await _pollTask(taskId);
        if (!mounted) return;
        if (!ok) {
          ScaffoldMessenger.of(context)
              .showSnackBar(appSnack('圧縮に失敗しました。しばらくしてから再度お試しください'));
          return;
        }
      }
      final url = await FileApi.getDownloadUrl(zipUri);
      DownloadManager.instance.startDownload('${obj.name}.zip', url, sourceUri: zipUri);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(appSnack('${obj.name}.zip のダウンロードを開始しました'));
      _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(appSnack('ZIPでのダウンロードに失敗しました：$e'));
    }
  }

  /// 压缩为 ZIP（单个或批量，可选输出目录）
  Future<void> onCompress(List<FileItemModel> items) async {
    final dir = await SpUtils.getString('currentMenu');
    if (!mounted) return;
    final pick = await FolderPicker.pick(
      context,
      startUri: dir.isEmpty ? FileApi.myRootUri : dir,
      allowCopy: false,
      title: '圧縮ファイルの保存先',
      confirmLabel: 'ここに保存',
    );
    if (pick == null) return;
    var name = await showInputDialog('ZIPに圧縮', '圧縮ファイル名',
        initial: 'archive.zip');
    if (name == null || name.isEmpty) return;
    if (!name.toLowerCase().endsWith('.zip')) name = '$name.zip';
    final dst = '${pick.uri}/${Uri.encodeComponent(name)}';
    try {
      final task = await WorkflowApi.createArchive(
          items.map((e) => e.path).toList(), dst);
      final id = task['id']?.toString() ?? '';
      WorkflowTaskManager.instance.track(id, '$name の圧縮');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(appSnack('圧縮を開始できませんでした：$e'));
      return;
    }
    _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appSnack('圧縮を開始しました。完了したらお知らせします'));
  }

  /// 新建文件夹
  void onCreateFolder() async {
    final name = await showInputDialog('新しいフォルダ', 'フォルダ名');
    if (name == null || name.isEmpty) return;
    final menu = await SpUtils.getString('currentMenu');
    if (menu.isEmpty) return;
    try {
      await FileApi.createFolder(menu, name);
    } catch (e) {
      // 网络 / 业务失败：明确提示，避免「已创建」但实际未创建
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(appSnack('フォルダを作成できませんでした：${errorText(e, '不明なエラー')}'));
      return;
    }
    _refresh();
  }

  /// 上传文件（后台静默，任务进入「传输」页，不阻塞操作）
  void onUpload() async {
    final picked = await FilePicker.platform
        .pickFiles(allowMultiple: true, withData: false);
    if (picked == null || picked.files.isEmpty) return;
    final menu = await SpUtils.getString('currentMenu');
    if (menu.isEmpty) return;

    var added = 0;
    for (final f in picked.files) {
      final path = f.path;
      if (path == null) continue;
      final uri = '$menu/${Uri.encodeComponent(f.name)}';
      UploadManager.instance.startUpload(
        name: f.name,
        uri: uri,
        sourcePath: path,
        size: f.size,
      );
      added++;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appSnack('$added件のアップロードを追加しました。進行状況は「転送」タブで確認できます'));
  }

  /// 新建文件（创建空文本文件）
  void onCreateFile() async {
    final name = await showInputDialog('新しいファイル', 'ファイル名（例：メモ.txt）',
        initial: '新しいファイル.txt');
    if (name == null || name.isEmpty) return;
    final menu = await SpUtils.getString('currentMenu');
    if (menu.isEmpty) return;
    final uri = '$menu/${Uri.encodeComponent(name)}';
    try {
      await FileApi.updateFileContent(uri, '');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(appSnack('ファイルを作成できませんでした：$e'));
      return;
    }
    _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appSnack('「$name」を作成しました'));
  }

  /// 离线下载：服务器后台下载链接到当前目录
  Future<void> _offlineDownload() async {
    final dir = await SpUtils.getString('currentMenu');
    if (dir.isEmpty) return;
    if (!mounted) return;
    final created = await showCreateRemoteDownloadDialog(
      context,
      startUri: dir,
    );
    // 创建成功后刷新列表（新文件会出现在当前目录）
    if (created && mounted) _refresh();
  }

  /// 保持页面状态
  @override
  bool get wantKeepAlive => true;
}

/// 面包屑段（可点击跳转；当前层级为高亮不可点）
class _BreadcrumbSegment extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _BreadcrumbSegment({
    required this.label,
    this.active = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        // 選択中の丸い背景から文字がはみ出さないよう左右にも余白を入れる
        // （左端の揃えは _buildBreadcrumb 側で全体を左へ寄せて調整）
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: active
            ? BoxDecoration(
                color: AppColors.primarySoft.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(999),
              )
            : null,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? AppColors.primary : AppColors.ink2,
          ),
        ),
      ),
    );
  }
}

/// 快捷操作行
class _QuickAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color bg;
  final String label;
  final VoidCallback onTap;

  const _QuickAction({
    required this.icon,
    required this.color,
    required this.bg,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 21, color: color),
            ),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: AppColors.ink),
            ),
          ],
        ),
      ),
    );
  }
}
