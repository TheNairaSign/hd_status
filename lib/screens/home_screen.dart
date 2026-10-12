import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_models.dart';
import '../engine/constants.dart';
import '../engine/segment_planner.dart';
import '../hd/hd_gate.dart';
import '../hd/hd_media.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/primary_button.dart';
import 'hd_post_flow_screen.dart';
import 'paywall_screen.dart';
import 'settings_screen.dart';

enum _Filter { all, photos, videos }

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
  _Filter _filter = _Filter.all;

  bool _selecting = false;
  final List<AssetEntity> _selected = [];
  bool _opening = false;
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
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
        _Filter.all => RequestType.common,
        _Filter.photos => RequestType.image,
        _Filter.videos => RequestType.video,
      };

  Future<void> _reload() async {
    final paths = await PhotoManager.getAssetPathList(onlyAll: true, type: _requestType);
    if (!mounted) return;
    setState(() {
      _album = paths.isEmpty ? null : paths.first;
      _assets.clear();
      _page = 0;
      _hasMore = paths.isNotEmpty;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    final album = _album;
    if (_loading || !_hasMore || album == null) return;
    _loading = true;
    try {
      final batch = await album.getAssetListPaged(page: _page, size: _pageSize);
      if (!mounted) return;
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
      _thumbs.putIfAbsent(a.id, () => a.thumbnailDataWithSize(const ThumbnailSize.square(300), quality: 80));

  // -------------------------------------------------------------- opening

  /// Resolves a gallery item to a local file (cloud-backed items may need
  /// a download first) behind the same "checking" dialog the picker used.
  Future<File?> _resolve(AssetEntity asset) async {
    var shown = false;
    final timer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      shown = true;
      showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const _CheckingFileDialog());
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
        content: Text('This file is ${formatBytes(size)}. HD Status can prepare files up to 4 GB. '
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
    if (!_backend.hdAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('HD posting is unavailable right now. Open items one at a time to share them.')),
      );
      return;
    }
    setState(() => _opening = true);
    final sources = <HdPostSource>[];
    try {
      for (final asset in _selected) {
        final file = await asset.originFile;
        if (file == null) continue;
        final info = await probeForHd(file.path, asset.title ?? file.uri.pathSegments.last);
        if (info.exceedsMaxSourceDuration) continue;
        if (info.needsSplitting) {
          for (final s in SegmentPlanner().plan(info.duration!)) {
            sources.add(HdPostSource(info: info, start: s.start, end: s.end, clipNumber: s.index + 1));
          }
        } else {
          sources.add(HdPostSource(info: info));
        }
      }
    } catch (_) {
      // A single unreadable item shouldn't sink the whole run.
    } finally {
      if (mounted) setState(() => _opening = false);
    }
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

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.appPalette;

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
                    _header(context),
                    ..._banners(context),
                    const SizedBox(height: AppSpacing.xl),
                    Text(
                      'Ready for your next Status?',
                      style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 28, height: 1.2),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _backend.hdAvailable
                          ? 'Tap a photo or video to post it in HD.'
                          : 'Tap a photo or video to prepare it for Status.',
                      style: TextStyle(fontSize: 14, color: palette.secondaryText),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    if (_permission?.hasAccess ?? false) _filterRow(context),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),
              ..._gallery(context),
              const SliverToBoxAdapter(child: SizedBox(height: 96)),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _selecting ? _selectionBar(context) : null,
    );
  }

  Widget _header(BuildContext context) {
    final palette = context.appPalette;
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(color: primary, borderRadius: BorderRadius.circular(8)),
          child: Center(
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.onPrimary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text('HD Status', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 17)),
        const Spacer(),
        if (_backend.isPro)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
            child: Text('Pro', style: TextStyle(fontWeight: FontWeight.w700, color: primary)),
          )
        else
          OutlinedButton(
            onPressed: () async {
              await PaywallScreen.show(context);
              _backend.refreshAll();
            },
            style: OutlinedButton.styleFrom(side: BorderSide(color: palette.border), minimumSize: const Size(0, 36)),
            child: const Text('Go Pro'),
          ),
        const SizedBox(width: AppSpacing.sm),
        IconButton.outlined(
          tooltip: 'Settings',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          icon: const Icon(Icons.more_horiz_rounded),
          style: IconButton.styleFrom(side: BorderSide(color: palette.border)),
        ),
      ],
    );
  }

  List<Widget> _banners(BuildContext context) {
    final banners = <Widget>[];
    final config = _backend.config;

    final announcement = config?.announcement;
    if (announcement != null && announcement.isNotEmpty && announcement != _dismissedAnnouncement) {
      banners.add(_Banner(
        text: announcement,
        onClose: () async {
          setState(() => _dismissedAnnouncement = announcement);
          (await SharedPreferences.getInstance()).setString(_dismissedKey, announcement);
        },
      ));
    }

    if (_backend.status == BackendStatus.offline) {
      banners.add(_Banner(
        text: "Can't reach HD Status right now. You can still share without HD.",
        actionLabel: 'Retry',
        onAction: _backend.start,
      ));
    } else if (config?.maintenanceMode ?? false) {
      banners.add(const _Banner(
        text: "HD posting is paused for maintenance. You can still share without HD, and we'll be back soon.",
      ));
    } else if (config != null && (!config.serverHdEnabled || _backend.quota?.next == QuotaNext.unavailable)) {
      banners.add(const _Banner(
        text: "HD posting isn't available in your region yet. You can still prepare and share posts without HD.",
      ));
    } else if (_backend.linked && !_backend.windowOpen) {
      banners.add(_Banner(
        text: 'Your WhatsApp connection paused. Send us one message to keep posting in HD.',
        actionLabel: 'Reconnect',
        onAction: () async {
          final link = _backend.reconnectLink;
          if (link != null) await HdGate.openExternal(link);
        },
      ));
    } else if (_backend.linked) {
      final left = _backend.session.user?.windowRemaining ?? Duration.zero;
      if (left > Duration.zero && left < const Duration(hours: 2)) {
        banners.add(_Banner(
          text: 'Your WhatsApp connection pauses in ${formatWindow(left)}. Reconnect now to keep posting.',
          actionLabel: 'Reconnect',
          onAction: () async {
            final link = _backend.reconnectLink;
            if (link != null) await HdGate.openExternal(link);
          },
        ));
      }
    }

    return [
      for (final b in banners) ...[const SizedBox(height: AppSpacing.lg), b],
    ];
  }

  Widget _filterRow(BuildContext context) {
    Widget chip(_Filter f, String label) {
      final selected = _filter == f;
      final primary = Theme.of(context).colorScheme.onSurface;
      return Padding(
        padding: const EdgeInsets.only(right: AppSpacing.sm),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) {
            setState(() => _filter = f);
            _reload();
          },
          selectedColor: primary,
          labelStyle: TextStyle(
            color: selected ? Theme.of(context).scaffoldBackgroundColor : null,
            fontWeight: FontWeight.w500,
          ),
          shape: StadiumBorder(side: BorderSide(color: context.appPalette.border)),
        ),
      );
    }

    return Row(
      children: [
        chip(_Filter.all, 'All'),
        chip(_Filter.photos, 'Photos'),
        chip(_Filter.videos, 'Videos'),
        const Spacer(),
        TextButton(
          onPressed: () => setState(() {
            _selecting = !_selecting;
            _selected.clear();
          }),
          child: Text(_selecting ? 'Cancel' : 'Select', style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }

  List<Widget> _gallery(BuildContext context) {
    final permission = _permission;
    if (permission == null) {
      return const [SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())))];
    }
    if (!permission.hasAccess) {
      return [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          sliver: SliverToBoxAdapter(
            child: HdCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('See your photos and videos here',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Allow access to pick straight from your gallery, or browse your files instead.',
                    style: TextStyle(fontSize: 13, color: context.appPalette.secondaryText),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PrimaryButton(label: 'Allow access', onPressed: () async {
                    await PhotoManager.openSetting();
                  }),
                  const SizedBox(height: AppSpacing.sm),
                  OutlineActionButton(label: 'Browse files', onPressed: _opening ? null : _browseFiles),
                ],
              ),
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
            child: Row(
              children: [
                Expanded(
                  child: Text('Showing the photos and videos you allowed.',
                      style: TextStyle(fontSize: 12, color: context.appPalette.secondaryText)),
                ),
                TextButton(onPressed: () async {
                  await PhotoManager.presentLimited(type: RequestType.common);
                  _reload();
                }, child: const Text('Manage')),
              ],
            ),
          ),
        ),
      if (_assets.isEmpty && !_loading)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: AppSpacing.xl),
                Text('No photos or videos yet', style: TextStyle(color: context.appPalette.secondaryText)),
                const SizedBox(height: AppSpacing.md),
                OutlineActionButton(label: 'Browse files', onPressed: _browseFiles),
              ],
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemCount: _assets.length,
          itemBuilder: (context, i) {
            final a = _assets[i];
            final order = _selected.indexWhere((s) => s.id == a.id);
            return _Tile(
              asset: a,
              thumb: _thumb(a),
              selecting: _selecting,
              selectedOrder: order < 0 ? null : order + 1,
              onTap: () => _selecting ? _toggleSelect(a) : _openAsset(a),
              onLongPress: () {
                if (!_selecting) setState(() => _selecting = true);
                _toggleSelect(a);
              },
            );
          },
        ),
      ),
    ];
  }

  Widget _selectionBar(BuildContext context) {
    final count = _selected.length;
    final videos = _selected.where((a) => a.type == AssetType.video).length;
    final summary = count == 0
        ? 'Tap items to select them'
        : '$count selected · ${count - videos} ${count - videos == 1 ? 'photo' : 'photos'} · $videos ${videos == 1 ? 'video' : 'videos'}';
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.md, AppSpacing.screenPadding, AppSpacing.sm),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          border: Border(top: BorderSide(color: context.appPalette.border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(summary, style: monoStyle(context)),
            const SizedBox(height: AppSpacing.sm),
            PrimaryButton(
              label: _opening ? 'Preparing…' : 'Next',
              onPressed: count == 0 || _opening ? null : _sendSelected,
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.asset,
    required this.thumb,
    required this.selecting,
    required this.selectedOrder,
    required this.onTap,
    required this.onLongPress,
  });

  final AssetEntity asset;
  final Future<Uint8List?> thumb;
  final bool selecting;
  final int? selectedOrder;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final isVideo = asset.type == AssetType.video;
    final long = isVideo && asset.duration > kSegmentSeconds;
    final selected = selectedOrder != null;

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List?>(
            future: thumb,
            builder: (context, snap) {
              final bytes = snap.data;
              if (bytes == null) return Container(color: context.appPalette.border.withValues(alpha: 0.4));
              return Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
            },
          ),
          if (selected)
            DecoratedBox(decoration: BoxDecoration(border: Border.all(color: primary, width: 3))),
          if (isVideo)
            Positioned(
              left: 6,
              bottom: 6,
              child: _Badge(text: formatClock(asset.videoDuration)),
            ),
          if (long && !selecting)
            Positioned(right: 6, top: 6, child: _Badge(text: 'Split', color: primary)),
          if (selecting)
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? primary : Colors.black.withValues(alpha: 0.15),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: selected
                    ? Center(
                        child: Text('$selectedOrder',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.onPrimary)),
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color ?? Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color != null ? Theme.of(context).colorScheme.onPrimary : Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, this.onClose, this.actionLabel, this.onAction});

  final String text;
  final VoidCallback? onClose;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return HdCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, height: 1.4))),
          if (actionLabel != null) TextButton(onPressed: onAction, child: Text(actionLabel!)),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              icon: Icon(Icons.close, size: 18, color: context.appPalette.secondaryText),
              tooltip: 'Dismiss',
            ),
        ],
      ),
    );
  }
}

/// Shown while a picked/gallery file is being made local (cloud downloads
/// can take a moment).
class _CheckingFileDialog extends StatelessWidget {
  const _CheckingFileDialog();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.appPalette;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3)),
              const SizedBox(height: 20),
              Text('Getting your file…', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text('Large files can take a little longer', style: textTheme.bodySmall?.copyWith(color: palette.secondaryText)),
            ],
          ),
        ),
      ),
    );
  }
}
