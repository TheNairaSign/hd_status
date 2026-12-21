import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../brand.dart';
import '../engine/constants.dart';
import '../engine/segment_planner.dart';
import '../hd/hd_gate.dart';
import '../hd/hd_media.dart';
import '../hd/hd_prefetch.dart';
import '../hd/pending_post.dart';
import '../models/media_info.dart';
import '../hd/media_types.dart';
import '../services/backend.dart';
import '../services/incoming_share_service.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/home/home_widgets.dart';
import 'hd_post_flow_screen.dart';

/// S02 Home (HD Status 2.0): gallery-first. Tapping a photo or video goes
/// straight to Post confirm (or Long video); "Select" picks several to send
/// as a run. Server state (announcement, maintenance, reconnect, region)
/// shows as banners above the gallery; the gallery itself never depends on
/// the server, so the on-device path still works offline.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const _pageSize = 60;
  static const _dismissedKey = 'home_dismissed_announcement';

  final _backend = HdBackend.instance;
  final _picker = ImagePicker();
  final _scroll = ScrollController();
  final _thumbs = <String, Future<Uint8List?>>{};

  PermissionState? _permission;
  AssetPathEntity? _album;
  final List<AssetEntity> _assets = [];
  int _page = 0;
  bool _loading = false;
  bool _hasMore = true;
  MediaFilter _filter = MediaFilter.all;
  MediaSort _sort = MediaSort.newest;
  MediaLength _length = MediaLength.any;

  /// Album id to show, or null for everything.
  String? _albumId;
  List<AssetPathEntity> _albums = const [];

  /// Bumped on every reload so a page still loading for the previous
  /// sort/filter can't append into the new list.
  int _generation = 0;

  bool _selecting = false;
  final List<AssetEntity> _selected = [];
  bool _opening = false;
  StreamSubscription<List<SharedFile>>? _shareSub;

  /// A post the app stopped in the middle of, offered on Home.
  PendingPost? _pending;
  String? _dismissedAnnouncement;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _backend.addListener(_onBackend);
    _scroll.addListener(_onScroll);
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _dismissedAnnouncement = p.getString(_dismissedKey));
    });
    _initGallery();
    _shareSub = IncomingShareService.instance.shares.listen(_openShared);
    IncomingShareService.instance.takePending().then(_openShared);
    _loadPending();
  }

  Future<void> _loadPending() async {
    final pending = await PendingPostStore.instance.load();
    if (mounted) setState(() => _pending = pending);
  }

  /// Rebuilds the unsent items and reopens the post flow. The next item's
  /// prepared file (and upload) are reused when they still exist; items
  /// already sent aren't part of it.
  Future<void> _resumePending() async {
    if (_pending == null || _opening) return;
    // Re-read: a post started since Home loaded may have replaced or
    // finished the saved one.
    final pending = await PendingPostStore.instance.load();
    if (!mounted) return;
    if (pending == null) {
      setState(() => _pending = null);
      return;
    }
    final unavailable = HdGate.unavailableReason();
    if (unavailable != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(unavailable)));
      return;
    }
    setState(() => _opening = true);
    final sources = <HdPostSource>[];
    final probed = <String, MediaInfo>{};
    for (final item in pending.remaining) {
      try {
        final info = probed[item.path] ??= await probeForHd(item.path, item.name);
        sources.add(HdPostSource(
          info: info,
          start: item.start,
          end: item.end,
          clipNumber: item.clipNumber,
          caption: item.caption,
        ));
      } catch (_) {
        // The file is gone or unreadable: skip it.
      }
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      _pending = null;
    });
    if (sources.isEmpty) {
      await PendingPostStore.instance.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("We couldn't find those files on your phone any more.")),
      );
      return;
    }
    final prepared = pending.prepared;
    final firstIsSaved = sources.first.info.filePath == pending.remaining.first.path;
    final restored = prepared != null && firstIsSaved
        ? HdPrefetch.restored(sources.first, prepared, objectKey: pending.objectKey)
        : null;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => HdPostFlowScreen(sources: sources, prefetch: restored)),
    );
  }

  Future<void> _discardPending() async {
    setState(() => _pending = null);
    await PendingPostStore.instance.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shareSub?.cancel();
    _backend.removeListener(_onBackend);
    _scroll.dispose();
    super.dispose();
  }

  void _onBackend() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _backend.refreshAll();
      if (_permission?.hasAccess ?? false) _reload();
    }
  }

  // ------------------------------------------------------------- gallery

  Future<void> _initGallery() async {
    PermissionState state;
    try {
      state = await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
          androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: false),
        ),
      );
    } catch (_) {
      // No usable gallery (plugin error, unsupported platform): fall back
      // to the system-picker card instead of spinning forever.
      state = PermissionState.denied;
    }
    if (!mounted) return;
    setState(() => _permission = state);
    if (state.hasAccess) await _reload();
  }

  RequestType get _requestType => switch (_filter) {
        MediaFilter.all => RequestType.common,
        MediaFilter.photos => RequestType.image,
        MediaFilter.videos => RequestType.video,
      };

  /// Sort + video-length filter, applied by the media store itself.
  FilterOptionGroup get _filterOptions {
    final duration = switch (_length) {
      MediaLength.any => const DurationConstraint(),
      MediaLength.fitsOneStatus => const DurationConstraint(max: Duration(seconds: kSegmentSeconds)),
      MediaLength.needsSplitting => const DurationConstraint(min: Duration(seconds: kSegmentSeconds + 1)),
    };
    return FilterOptionGroup(
      videoOption: FilterOption(durationConstraint: duration),
      orders: [
        OrderOption(
          type: _sort == MediaSort.recentlyEdited ? OrderOptionType.updateDate : OrderOptionType.createDate,
          asc: _sort == MediaSort.oldest,
        ),
      ],
    );
  }

  /// A length filter only means something for videos.
  RequestType get _effectiveType => _length == MediaLength.any ? _requestType : RequestType.video;

  bool get _filtersActive => _albumId != null || _length != MediaLength.any;

  Future<void> _reload() async {
    final generation = ++_generation;
    final paths = await PhotoManager.getAssetPathList(
      type: _effectiveType,
      filterOption: _filterOptions,
    );
    if (!mounted || generation != _generation) return;
    final all = paths.where((p) => p.isAll).firstOrNull ?? paths.firstOrNull;
    AssetPathEntity? album = all;
    if (_albumId != null) {
      album = paths.where((p) => p.id == _albumId).firstOrNull;
      // The album may have nothing of the current type; fall back to all.
      if (album == null) _albumId = null;
      album ??= all;
    }
    setState(() {
      _albums = paths.where((p) => !p.isAll).toList();
      _album = album;
      _assets.clear();
      _page = 0;
      _hasMore = album != null;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    final album = _album;
    if (_loading || !_hasMore || album == null) return;
    final generation = _generation;
    _loading = true;
    try {
      final batch = await album.getAssetListPaged(page: _page, size: _pageSize);
      if (!mounted || generation != _generation) return;
      setState(() {
        _assets.addAll(batch);
        _page++;
        _hasMore = batch.length == _pageSize;
      });
    } finally {
      _loading = false;
    }
  }

  void _onScroll() {
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) _loadMore();
  }

  Future<Uint8List?> _thumb(AssetEntity a) =>
      _thumbs.putIfAbsent(a.id, () => a.thumbnailDataWithSize(_thumbSize(a), quality: 80));

  /// Thumbnails keep the item's proportions (the grid is staggered), about
  /// 360 px on the short side.
  static ThumbnailSize _thumbSize(AssetEntity a) {
    final aspect = _tileAspect(a);
    return aspect >= 1
        ? ThumbnailSize((360 * aspect).round(), 360)
        : ThumbnailSize(360, (360 / aspect).round());
  }

  // -------------------------------------------------------------- opening

  /// Resolves a gallery item to a local file (cloud-backed items may need
  /// a download first) behind the same "checking" dialog the picker used.
  Future<File?> _resolve(AssetEntity asset) async {
    var shown = false;
    final timer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      shown = true;
      CheckingFileDialog.show(context);
    });
    try {
      return await asset.originFile;
    } finally {
      timer.cancel();
      if (shown && mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  Future<void> _openAsset(AssetEntity asset) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final file = await _resolve(asset);
      if (!mounted) return;
      if (file == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("This file isn't available offline. Choose a file on your phone or try again online.")),
        );
        return;
      }
      if (!await _withinSizeLimit(file)) return;
      if (!mounted) return;
      await HdGate.openMedia(context, path: file.path, name: asset.title ?? file.uri.pathSegments.last);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<bool> _withinSizeLimit(File file) async {
    final size = await file.length();
    if (size <= kAbsMaxFileSizeBytes) return true;
    if (!mounted) return false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('File too large'),
        content: Text('This file is ${formatBytes(size)}. $kAppName can prepare files up to 4 GB. '
            'Please choose a shorter clip.'),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))],
      ),
    );
    return false;
  }

  /// System picker fallback for when gallery access is denied.
  Future<void> _browseFiles() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final picked = await _picker.pickMedia();
      if (picked == null || !mounted) return;
      if (!await _withinSizeLimit(File(picked.path))) return;
      if (!mounted) return;
      await HdGate.openMedia(context, path: picked.path, name: picked.name);
    } on PlatformException catch (e) {
      if (e.code != 'already_active' && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Couldn't open file: ${e.message ?? e.code}")));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _toggleSelect(AssetEntity a) {
    setState(() {
      if (_selected.any((s) => s.id == a.id)) {
        _selected.removeWhere((s) => s.id == a.id);
      } else {
        _selected.add(a);
      }
    });
  }

  /// Sends the selection as one run, in the order picked. Long videos are
  /// expanded into their Status clips.
  Future<void> _sendSelected() async {
    if (_selected.isEmpty || _opening) return;
    final unavailable = HdGate.unavailableReason();
    if (unavailable != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(unavailable)));
      return;
    }
    setState(() => _opening = true);
    final files = <(String, String)>[];
    try {
      for (final asset in _selected) {
        final file = await asset.originFile;
        if (file != null) files.add((file.path, asset.title ?? file.uri.pathSegments.last));
      }
    } catch (_) {
      // Keep whatever resolved.
    }
    final sources = await _sourcesFor(files);
    if (mounted) setState(() => _opening = false);
    if (!mounted) return;
    if (sources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("We couldn't read the selected items.")));
      return;
    }
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => HdPostFlowScreen(sources: sources)));
  }

  /// Probes each (path, name) into HD post sources, splitting long videos
  /// into Status-length clips. Unreadable or over-long items are skipped.
  Future<List<HdPostSource>> _sourcesFor(List<(String, String)> files) async {
    final sources = <HdPostSource>[];
    for (final (path, name) in files) {
      try {
        if (!isPhotoOrVideo(path) && !isPhotoOrVideo(name)) continue;
        final info = await probeForHd(path, name);
        if (info.exceedsMaxSourceDuration) continue;
        if (info.needsSplitting) {
          for (final s in SegmentPlanner().plan(info.duration!)) {
            sources.add(HdPostSource(info: info, start: s.start, end: s.end, clipNumber: s.index + 1));
          }
        } else {
          sources.add(HdPostSource(info: info));
        }
      } catch (_) {
        // A single unreadable item shouldn't sink the whole run.
      }
    }
    return sources;
  }

  /// Photos and videos shared into the app: one opens like a gallery tap,
  /// several go straight into the post flow as a run.
  Future<void> _openShared(List<SharedFile> files) async {
    if (files.isEmpty || !mounted) return;
    // A share can launch the app: wait for the server instead of failing
    // with "Still connecting".
    await HdGate.settleBackend();
    if (!mounted) return;
    if (files.length == 1) {
      await HdGate.openMedia(context, path: files.single.path, name: files.single.name);
      return;
    }
    final unavailable = HdGate.unavailableReason();
    if (unavailable != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(unavailable)));
      return;
    }
    setState(() => _opening = true);
    final sources = await _sourcesFor([for (final f in files) (f.path, f.name)]);
    if (!mounted) return;
    setState(() => _opening = false);
    if (sources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("We couldn't read the shared items.")));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => HdPostFlowScreen(sources: sources)));
  }

  Future<void> _showSortSheet() async {
    final picked = await SortBottomSheet.show(context, _sort);
    if (picked == null || picked == _sort) return;
    setState(() => _sort = picked);
    _reload();
  }

  Future<void> _showFilterSheet() async {
    final result = await FilterBottomSheet.show(
      context,
      currentLength: _length,
      currentAlbumId: _albumId,
      albums: _albums,
    );
    if (result == null) return;
    if (result.albumId == _albumId && result.length == _length) return;
    setState(() {
      _albumId = result.albumId;
      _length = result.length;
    });
    _reload();
  }

  void _clearFilters() {
    setState(() {
      _albumId = null;
      _length = MediaLength.any;
    });
    _reload();
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await _backend.refreshAll();
            if (_permission?.hasAccess ?? false) await _reload();
          },
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.lg, AppSpacing.screenPadding, 0),
                sliver: SliverList.list(
                  children: [
                    HomeHeader(
                      isPro: _backend.isPro,
                      onPaywallClosed: _backend.refreshAll,
                    ),
                    HomeBanners(
                      backend: _backend,
                      dismissedAnnouncement: _dismissedAnnouncement,
                      onDismissAnnouncement: (announcement) async {
                        setState(() => _dismissedAnnouncement = announcement);
                        (await SharedPreferences.getInstance()).setString(_dismissedKey, announcement);
                      },
                    ),
                    if (!HdGate.supportedOnThisDevice) ...[
                      const SizedBox(height: AppSpacing.lg),
                      const HomeBanner(text: HdGate.iosUnavailableMessage),
                    ],
                    if (_pending != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      ResumePostCard(
                        itemsLeft: _pending!.remaining.length,
                        busy: _opening,
                        onFinish: _resumePending,
                        onDiscard: _discardPending,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xxl),
                    HomeHero(
                      linked: _backend.linked,
                      windowRemaining: _backend.session.user?.windowRemaining ?? Duration.zero,
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    if (_permission?.hasAccess ?? false)
                      HomeFilterBar(
                        filter: _filter,
                        sort: _sort,
                        length: _length,
                        albumId: _albumId,
                        selecting: _selecting,
                        opening: _opening,
                        onFilterSelected: (f) {
                          setState(() => _filter = f);
                          _reload();
                        },
                        onSortPressed: _showSortSheet,
                        onFilterPressed: _showFilterSheet,
                        onBrowseFiles: _browseFiles,
                        onToggleSelect: () => setState(() {
                          _selecting = !_selecting;
                          _selected.clear();
                        }),
                      ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),
              ..._recent(context),
              ..._gallery(context),
              const SliverToBoxAdapter(child: SizedBox(height: 96)),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _selecting
          ? HomeSelectionBar(
              selectedCount: _selected.length,
              videoCount: _selected.where((a) => a.type == AssetType.video).length,
              opening: _opening,
              onNext: _sendSelected,
            )
          : null,
    );
  }

  List<Widget> _gallery(BuildContext context) {
    final permission = _permission;
    if (permission == null) {
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      ];
    }
    if (!permission.hasAccess) {
      return [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          sliver: SliverToBoxAdapter(
            child: GalleryPermissionCard(
              onAllowAccess: PhotoManager.openSetting,
              onBrowseFiles: _browseFiles,
              opening: _opening,
            ),
          ),
        ),
      ];
    }

    return [
      if (permission == PermissionState.limited)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, 0, AppSpacing.screenPadding, AppSpacing.sm),
          sliver: SliverToBoxAdapter(
            child: GalleryLimitedBanner(
              onManage: () async {
                await PhotoManager.presentLimited(type: RequestType.common);
                _reload();
              },
            ),
          ),
        ),
      if (_assets.isEmpty && !_loading)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          sliver: SliverToBoxAdapter(
            child: GalleryEmptyView(
              filtersActive: _filtersActive,
              onClearFilters: _clearFilters,
              onBrowseFiles: _browseFiles,
            ),
          ),
        ),
      if (_showRecent)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.xl, AppSpacing.screenPadding, AppSpacing.md),
          sliver: SliverToBoxAdapter(
            child: Text('All media', style: Theme.of(context).textTheme.titleLarge),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding - 4),
        sliver: SliverMasonryGrid.count(
          crossAxisCount: 3,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childCount: _assets.length,
          itemBuilder: (context, i) {
            final a = _assets[i];
            final order = _selected.indexWhere((s) => s.id == a.id);
            return AspectRatio(
              aspectRatio: _tileAspect(a),
              child: MediaTile(
              asset: a,
              thumb: _thumb(a),
              selecting: _selecting,
              selectedOrder: order < 0 ? null : order + 1,
              onTap: () => _selecting ? _toggleSelect(a) : _openAsset(a),
              onLongPress: () {
                if (!_selecting) setState(() => _selecting = true);
                _toggleSelect(a);
              },
              ),
            );
          },
        ),
      ),
    ];
  }

  /// Tile shape for the staggered grid: the item's own proportions, kept
  /// between a wide 4:3 and a tall 3:5 so no tile becomes a sliver.
  static double _tileAspect(AssetEntity a) {
    if (a.width <= 0 || a.height <= 0) return 1;
    final w = a.orientatedWidth.toDouble();
    final h = a.orientatedHeight.toDouble();
    return (w / h).clamp(0.6, 4 / 3);
  }

  /// The Recent strip shows the newest items, so only while the gallery is
  /// in its default order and unfiltered.
  bool get _showRecent =>
      !_selecting &&
      (_permission?.hasAccess ?? false) &&
      _filter == MediaFilter.all &&
      _sort == MediaSort.newest &&
      !_filtersActive &&
      _assets.length >= 6;

  List<Widget> _recent(BuildContext context) {
    if (!_showRecent) return const [];
    final items = _assets.take(8).toList();
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.sm, AppSpacing.screenPadding, AppSpacing.md),
        sliver: SliverToBoxAdapter(
          child: Text('Recent', style: Theme.of(context).textTheme.titleLarge),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 190,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.md),
            itemBuilder: (context, i) => SizedBox(
              width: 148,
              child: MediaTile(
                asset: items[i],
                thumb: _thumb(items[i]),
                selecting: false,
                selectedOrder: null,
                radius: AppRadius.card,
                onTap: () => _openAsset(items[i]),
                onLongPress: () {
                  setState(() => _selecting = true);
                  _toggleSelect(items[i]);
                },
              ),
            ),
          ),
        ),
      ),
    ];
  }
}
